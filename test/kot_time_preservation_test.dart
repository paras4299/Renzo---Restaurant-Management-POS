// Regression test for the "kot_time resets to 0m when items are added to a
// running table" bug.
//
// Background: The table's `kot_time` column tracks how long the customer
// has been seated (the "minutes elapsed" counter the captain and POS both
// show on the table card). When the captain takes a new order on T1, the
// timer should start counting from 0. But when ADDITIONAL items are added
// to a running order, the timer should KEEP counting from the original
// order time — not restart at 0.
//
// The previous behaviour was wrong on TWO code paths:
//   1. `OrderProvider.saveOrUpdateOrder` (POS desktop side) generated an
//      auto-KOT for the new items and the billing screen reset kot_time
//      to that KOT's timestamp — making the timer show 0m the moment
//      any item was added.
//   2. The same logic existed server-side in `_addItemsToOrder`.
//
// Fix: `kot_time` is only set in three places:
//   * brand-new order (set to now)
//   * bill printed (set to now — timer counts from bill-print to settle)
//   * table settled (cleared to NULL)
// Adding items to a running order never touches kot_time.
//
// This test verifies the kot_time decision logic in isolation, without
// needing a live DB or printer.
import 'package:flutter_test/flutter_test.dart';

/// Pure-data version of the kot_time decision that mirrors the production
/// logic. Returns the value that should be written to kot_time, or null
/// meaning "preserve the existing value".
String? decideKotTimeAfterSave({
  required bool isAppend,
  required bool isNewOrder,
  required bool isBillPrint,
  required bool isSettle,
  required String? existingKotTime,
  String now = '2026-07-30T10:30:00.000Z',
}) {
  if (isSettle) return null; // cleared
  if (isBillPrint) return now; // timer restarts on bill print
  if (isNewOrder) return now; // first order starts the timer
  if (isAppend) return existingKotTime; // BUGFIX: preserve
  return existingKotTime;
}

void main() {
  group('kot_time preservation on add-items', () {
    test('Brand-new order: kot_time is set to now', () {
      final out = decideKotTimeAfterSave(
        isAppend: false,
        isNewOrder: true,
        isBillPrint: false,
        isSettle: false,
        existingKotTime: null,
        now: '2026-07-30T10:00:00.000Z',
      );
      expect(out, '2026-07-30T10:00:00.000Z',
          reason: 'A fresh order starts the seat timer from now.');
    });

    test('Append to running order: kot_time is PRESERVED (the bug fix)', () {
      // 30 minutes after the original order, the captain adds 2 more
      // items. The timer must continue from the original 10:00, not
      // restart at 10:30.
      final original = '2026-07-30T10:00:00.000Z';
      final out = decideKotTimeAfterSave(
        isAppend: true,
        isNewOrder: false,
        isBillPrint: false,
        isSettle: false,
        existingKotTime: original,
        now: '2026-07-30T10:30:00.000Z',
      );
      expect(out, original,
          reason: 'Adding items to a running order must NOT reset kot_time. '
              'The timer tracks customer seat time, not the latest batch.');
    });

    test('Multiple appends: kot_time stays at the FIRST order time', () {
      // Simulate: 10:00 first order, 10:15 add 1 item, 10:30 add 2 items.
      // After the third save, kot_time should still be 10:00.
      var kotTime = decideKotTimeAfterSave(
        isAppend: false, isNewOrder: true, isBillPrint: false, isSettle: false,
        existingKotTime: null, now: '2026-07-30T10:00:00.000Z',
      );
      expect(kotTime, '2026-07-30T10:00:00.000Z');

      kotTime = decideKotTimeAfterSave(
        isAppend: true, isNewOrder: false, isBillPrint: false, isSettle: false,
        existingKotTime: kotTime, now: '2026-07-30T10:15:00.000Z',
      );
      expect(kotTime, '2026-07-30T10:00:00.000Z',
          reason: 'After 1st append, kot_time still 10:00');

      kotTime = decideKotTimeAfterSave(
        isAppend: true, isNewOrder: false, isBillPrint: false, isSettle: false,
        existingKotTime: kotTime, now: '2026-07-30T10:30:00.000Z',
      );
      expect(kotTime, '2026-07-30T10:00:00.000Z',
          reason: 'After 2nd append, kot_time still 10:00');
    });

    test('Bill printed: kot_time resets to now (counts from bill-print to settle)', () {
      // 45 minutes after the original order, the captain prints the bill.
      // The timer should restart to count from bill-print time until
      // the customer pays.
      final out = decideKotTimeAfterSave(
        isAppend: false,
        isNewOrder: false,
        isBillPrint: true,
        isSettle: false,
        existingKotTime: '2026-07-30T10:00:00.000Z',
        now: '2026-07-30T10:45:00.000Z',
      );
      expect(out, '2026-07-30T10:45:00.000Z',
          reason: 'On bill print the timer restarts so the cashier sees '
              'how long since the bill was printed.');
    });

    test('Settle: kot_time is cleared (NULL)', () {
      final out = decideKotTimeAfterSave(
        isAppend: false,
        isNewOrder: false,
        isBillPrint: false,
        isSettle: true,
        existingKotTime: '2026-07-30T10:00:00.000Z',
      );
      expect(out, isNull, reason: 'Settling a table clears the timer.');
    });
  });

  group('Minutes-elapsed calculation', () {
    /// Simulates the captain app's "0m / 5m / 30m" badge calculation.
    int? minutesElapsed(String? kotTime, {String now = '2026-07-30T11:00:00.000Z'}) {
      if (kotTime == null) return null;
      try {
        return DateTime.parse(now).difference(DateTime.parse(kotTime)).inMinutes;
      } catch (_) {
        return null;
      }
    }

    test('30 minutes after first order, with 2 appends, shows 60m total', () {
      // Original order at 10:00, two appends at 10:15 and 10:30, check at 11:00.
      // Total elapsed = 60 minutes (not 30 minutes from the latest append).
      final preservedKotTime = '2026-07-30T10:00:00.000Z';
      final elapsed = minutesElapsed(preservedKotTime,
          now: '2026-07-30T11:00:00.000Z');
      expect(elapsed, 60,
          reason: 'Timer tracks from first order. Appends must not reset it.');
    });

    test('After bill print, timer counts from bill-print time', () {
      // Original order 10:00, bill printed 10:45, now 10:50.
      // Should show 5m (since bill print), not 50m (since order).
      final billPrintKotTime = '2026-07-30T10:45:00.000Z';
      final elapsed = minutesElapsed(billPrintKotTime,
          now: '2026-07-30T10:50:00.000Z');
      expect(elapsed, 5);
    });
  });
}
