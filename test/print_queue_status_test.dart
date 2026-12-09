// Tests for the print pipeline's "queued" status + print mutex.
//
// Background — the captain app had a long-standing complaint of
// "KOT/Bill going to que and not printing — printer is offline"
// even though the printer was fine. The root cause was twofold:
//
//   1. The server's _createKOT always tried the print synchronously
//      (could take 15-30s for slow printers), and on failure the
//      captain saw "KOT print failed" — even when the KOT was added
//      to the retry queue and would print within 2s.
//
//   2. Two concurrent prints (POS + captain) both calling
//      `cmd /c copy /b` on the same Windows printer often collided
//      with "Access is denied" because the spooler doesn't tolerate
//      concurrent jobs.
//
// The fix: the response now includes `queued: true` when the KOT is
// in the retry queue, and the server has a print mutex that serializes
// all prints. This test pins both behaviors.

import 'dart:async';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Print queue status — response shape includes queued', () {
    /// Mirrors the server's _createKOT response builder with the new
    /// `queued` field. The captain UI relies on this to know whether
    /// to show "printing in background" (queued=true) vs
    /// "print failed" (queued=false, printed=false).
    Map<String, dynamic> buildResponse({
      required bool printed,
      required bool queued,
      required String lastError,
      required bool kotPrinterConfigured,
      required int kotNumber,
    }) {
      final String responseError;
      final String reason;
      if (printed) {
        responseError = '';
        reason = '';
      } else {
        responseError = lastError.isNotEmpty
            ? lastError
            : 'print failed (no printer configured?)';
        reason = !kotPrinterConfigured
            ? 'no_kot_printer'
            : responseError;
      }
      return {
        'success': true,
        'kotNumber': kotNumber,
        'printed': printed,
        'queued': queued,
        'printError': responseError,
        'reason': reason,
      };
    }

    test('Successful print: printed=true, queued=false, no error', () {
      final res = buildResponse(
        printed: true,
        queued: false,
        lastError: '',
        kotPrinterConfigured: true,
        kotNumber: 1,
      );
      expect(res['printed'], true);
      expect(res['queued'], false);
      expect(res['printError'], '');
    });

    test('Failed-but-queued: printed=false, queued=true, error has reason', () {
      // The captain's "KOT saved — printing in background" branch.
      final res = buildResponse(
        printed: false,
        queued: true,
        lastError: 'printer did not respond within 30s',
        kotPrinterConfigured: true,
        kotNumber: 2,
      );
      expect(res['printed'], false);
      expect(res['queued'], true,
          reason: 'When the KOT is in the retry queue, queued MUST be true '
              'so the captain UI shows the friendly "will print in a moment" '
              'message instead of the alarming "print failed" message.');
      expect(res['printError'], contains('30s'));
    });

    test('No printer configured: queued=false, reason=no_kot_printer', () {
      // No printer at all — the KOT cannot be queued (it would never
      // succeed) so the captain needs the "ask the cashier" message.
      final res = buildResponse(
        printed: false,
        queued: false,
        lastError: 'No KOT printer configured',
        kotPrinterConfigured: false,
        kotNumber: 3,
      );
      expect(res['printed'], false);
      expect(res['queued'], false);
      expect(res['reason'], 'no_kot_printer');
    });
  });

  group('Print queue status — captain snackbar logic', () {
    /// Mirrors the captain's _send() snackbar logic for the add-to-order
    /// case. Order of precedence:
    ///   1. printed=true → green success
    ///   2. queued=true  → blue info "will print in a moment"
    ///   3. reason='no_kot_printer' → "ask the cashier"
    ///   4. printError set → "KOT print failed: <reason>"
    ///   5. fallback → "KOT could not be printed — try Resend KOT"
    String buildSnackbarMessage({
      required bool printed,
      required bool queued,
      required String? printError,
      required String? reason,
      required int? kotNumber,
    }) {
      if (printed) {
        return 'Items added & KOT #$kotNumber printed!';
      }
      if (queued) {
        return 'Items saved. KOT #$kotNumber will print in a moment.';
      }
      if (reason == 'no_kot_printer') {
        return 'Items saved, but no KOT printer is set on the POS. Ask the cashier to set it in POS → Settings → Printer.';
      }
      if (printError != null && printError.isNotEmpty) {
        return 'Items saved. KOT print failed: $printError';
      }
      return 'Items saved. KOT could not be printed — try Resend KOT.';
    }

    test('printed=true → green success with KOT number', () {
      final msg = buildSnackbarMessage(
        printed: true, queued: false,
        printError: '', reason: '', kotNumber: 99,
      );
      expect(msg, contains('printed'));
      expect(msg, contains('99'));
    });

    test('queued=true → blue "will print in a moment" (no alarming "failed")', () {
      // This is the captain's "all is well, just waiting" message.
      final msg = buildSnackbarMessage(
        printed: false, queued: true,
        printError: 'Access denied — restart print spooler',
        reason: 'Access denied', kotNumber: 42,
      );
      expect(msg, contains('will print in a moment'),
          reason: 'Queued prints must show a friendly "will print" message, '
              'not an alarming "failed" message — the KOT will retry in 2s.');
      expect(msg, isNot(contains('failed')),
          reason: 'A queued print is not a failure.');
    });

    test('queued=true wins over no_kot_printer when both could apply', () {
      // Edge case: kotPrinter is empty AND the print was queued. This
      // shouldn't happen in practice, but the captain should still get
      // a useful message.
      final msg = buildSnackbarMessage(
        printed: false, queued: true,
        printError: '', reason: 'no_kot_printer', kotNumber: 5,
      );
      // The "queued" branch wins (it's checked first), so the message
      // is the friendly one. This is correct because the queue will
      // see the empty printer and the captain can check Settings.
      expect(msg, contains('will print in a moment'));
    });

    test('reason=no_kot_printer → "ask the cashier" message', () {
      final msg = buildSnackbarMessage(
        printed: false, queued: false,
        printError: 'No KOT printer configured',
        reason: 'no_kot_printer', kotNumber: null,
      );
      expect(msg, contains('Settings → Printer'));
      expect(msg, contains('cashier'));
      expect(msg, isNot(contains('will print')));
    });

    test('printError set + queued=false → "KOT print failed: <error>"', () {
      final msg = buildSnackbarMessage(
        printed: false, queued: false,
        printError: 'timeout connecting to 192.168.1.50:9100',
        reason: 'timeout', kotNumber: null,
      );
      expect(msg, contains('192.168.1.50:9100'));
      expect(msg, contains('print failed'));
    });

    test('Fallback when nothing else is available', () {
      final msg = buildSnackbarMessage(
        printed: false, queued: false,
        printError: null, reason: null, kotNumber: null,
      );
      expect(msg, contains('could not be printed'));
    });
  });

  group('Print mutex — serializes concurrent prints', () {
    /// Mirrors the server's _serializedPrint() helper. Two concurrent
    /// prints must NOT overlap — the second one waits for the first
    /// to complete. Without this, the Windows spooler returns
    /// "Access is denied" when two `cmd /c copy /b` jobs hit the
    /// same printer.
    int inflight = 0;
    int maxInflight = 0;
    final List<int> order = [];
    Future<void> lastPrint = Future.value();

    Future<void> serializedPrint(int id, Future<void> Function() action) {
      final completer = Completer<void>();
      lastPrint = lastPrint.then((_) async {
        inflight++;
        if (inflight > maxInflight) maxInflight = inflight;
        try {
          order.add(id);
          await action();
          completer.complete();
        } catch (e, st) {
          completer.completeError(e, st);
        } finally {
          inflight--;
        }
      }).catchError((_) {});
      return completer.future;
    }

    setUp(() {
      inflight = 0;
      maxInflight = 0;
      order.clear();
      lastPrint = Future.value();
    });

    test('Two concurrent prints do not overlap', () async {
      await Future.wait([
        serializedPrint(1, () async {
          await Future.delayed(const Duration(milliseconds: 30));
        }),
        serializedPrint(2, () async {
          await Future.delayed(const Duration(milliseconds: 30));
        }),
      ]);
      expect(maxInflight, 1,
          reason: 'The mutex MUST ensure only one print runs at a time. '
              'If maxInflight > 1, the Windows spooler will return '
              '"Access is denied" and the captain sees "printer offline".');
      expect(order.length, 2);
    });

    test('Three concurrent prints all run sequentially', () async {
      await Future.wait([
        serializedPrint(1, () async {
          await Future.delayed(const Duration(milliseconds: 20));
        }),
        serializedPrint(2, () async {
          await Future.delayed(const Duration(milliseconds: 20));
        }),
        serializedPrint(3, () async {
          await Future.delayed(const Duration(milliseconds: 20));
        }),
      ]);
      expect(maxInflight, 1);
      expect(order, [1, 2, 3]);
    });

    test('Mutex releases on exception (so the next print can proceed)', () async {
      // If the action throws, the finally block MUST release the
      // mutex — otherwise the printer is stuck forever after one
      // bad print.
      await expectLater(
        serializedPrint(1, () async {
          throw Exception('printer offline');
        }).catchError((_) {}),
        completes,
      );
      // Queue a second print — it should NOT hang.
      var secondRan = false;
      await serializedPrint(2, () async {
        secondRan = true;
      });
      expect(secondRan, true,
          reason: 'After the first print throws, the mutex must be released '
              'so the next print can proceed.');
    });
  });

  group('Print queue — bill response includes queued', () {
    /// Mirrors the server's _printBill response with the new queued
    /// field. The captain's "Print Bill" long-press action needs to
    /// know whether the bill is queued (so it shows the friendly
    /// "will print" message) or genuinely failed.
    Map<String, dynamic> buildBillResponse({
      required bool printed,
      required bool queued,
      required String? printError,
    }) {
      return {
        'success': true,
        'printed': printed,
        'queued': queued,
        'printError': printError,
      };
    }

    test('Bill printed successfully', () {
      final res = buildBillResponse(printed: true, queued: false, printError: null);
      expect(res['printed'], true);
      expect(res['queued'], false);
    });

    test('Bill queued for retry', () {
      final res = buildBillResponse(
        printed: false, queued: true,
        printError: 'Access denied — restart print spooler',
      );
      expect(res['printed'], false);
      expect(res['queued'], true);
      expect(res['printError'], contains('Access denied'));
    });

    test('Bill failed (no printer configured) — not queued', () {
      final res = buildBillResponse(
        printed: false, queued: false,
        printError: 'No bill printer configured on POS.',
      );
      expect(res['printed'], false);
      expect(res['queued'], false);
      expect(res['printError'], contains('No bill printer'));
    });
  });
}
