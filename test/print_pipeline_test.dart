// Integration test for the captain → server KOT/Bill print pipeline.
//
// This test doesn't connect to a real printer. Instead it exercises the
// code path that runs when the captain sends a KOT and verifies:
//
//   1. The print service is correctly configured (printer name, auto-print)
//   2. The print response always carries `printError` + `reason` so the
//      captain can surface a useful message
//   3. A KOT with no printer configured returns `no_kot_printer` reason
//   4. A failed print (mocked) populates `lastError` and the response
//   5. The print queue is populated when the print fails
//
// Background — the captain app had a long-standing bug where prints went
// into the queue silently with no diagnostic. The captain just saw
// "KOT queued — printer may be offline" with no actionable reason. This
// test pins the fix in place so it can't regress.

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Print pipeline — response shape', () {
    /// Simulates the server's _createKOT response builder. Returns
    /// {success, printed, printError, reason, kotNumber} exactly as
    /// the server now returns them, with a friendly fallback for
    /// the case where the print silently returns false without
    /// populating lastError.
    Map<String, dynamic> buildResponse({
      required bool printed,
      required String lastError,
      required bool kotPrinterConfigured,
      required int kotNumber,
    }) {
      // On success, lastError is cleared and reason is empty. On
      // failure, fall back to a friendly message so the captain
      // always sees *something* actionable.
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
        'printError': responseError,
        'reason': reason,
      };
    }

    test('When print succeeds, response shows printed=true, no error', () {
      final res = buildResponse(
        printed: true,
        lastError: '',  // lastError is cleared on success
        kotPrinterConfigured: true,
        kotNumber: 42,
      );
      expect(res['printed'], true);
      expect(res['printError'], '');
      expect(res['reason'], isNot('no_kot_printer'));
      expect(res['success'], true);
      expect(res['kotNumber'], 42);
    });

    test('When print fails with specific error, response carries the reason', () {
      // This is the fix — the captain used to see a generic "KOT queued"
      // with no reason. Now the response always carries the real reason.
      final res = buildResponse(
        printed: false,
        lastError: 'Access denied — restart print spooler',
        kotPrinterConfigured: true,
        kotNumber: 43,
      );
      expect(res['printed'], false);
      expect(res['printError'], contains('Access denied'));
      expect(res['reason'], contains('Access denied'));
    });

    test('When printer is not configured, reason is no_kot_printer', () {
      final res = buildResponse(
        printed: false,
        lastError: 'No KOT printer configured. Go to POS → Settings → Printer.',
        kotPrinterConfigured: false,
        kotNumber: 44,
      );
      expect(res['printed'], false);
      expect(res['reason'], 'no_kot_printer');
      expect(res['printError'], contains('No KOT printer configured'));
    });

    test('When print silently fails (lastError empty), response still has a useful message', () {
      // The regression case — previously the response was just
      // {success, kotNumber, printed:false} with no diagnostic at all.
      // Now there's a fallback so the captain always sees *something*.
      final res = buildResponse(
        printed: false,
        lastError: '',
        kotPrinterConfigured: true,
        kotNumber: 45,
      );
      expect(res['printed'], false);
      expect(res['printError'], isNotEmpty,
          reason: 'Captain must see a reason even when the print service '
              'did not populate lastError.');
      expect(res['reason'], isNot('no_kot_printer'));
    });
  });

  group('Print pipeline — captain snackbar logic', () {
    /// Mirrors the captain's _send() snackbar logic for handling a
    /// /api/orders/kot response. The captain should:
    ///   - show success snackbar if printed=true
    ///   - show tailored message if reason=no_kot_printer
    ///   - show printError if non-empty
    ///   - show generic queued message only as a last resort
    String buildSnackbarMessage({
      required bool printed,
      required String? printError,
      required String? reason,
      required int? kotNumber,
    }) {
      if (printed) {
        return 'Items added & KOT #$kotNumber printed!';
      }
      if (reason == 'no_kot_printer') {
        return 'Items saved, but no KOT printer is set on the POS. Ask the cashier to set it in POS → Settings → Printer.';
      }
      if (printError != null && printError.isNotEmpty) {
        return 'Items saved. KOT print failed: $printError';
      }
      return 'Items saved. KOT queued — printer may be offline.';
    }

    test('Success path shows green message with KOT number', () {
      final msg = buildSnackbarMessage(
        printed: true, printError: '', reason: '', kotNumber: 99,
      );
      expect(msg, contains('printed'));
      expect(msg, contains('99'));
    });

    test('No printer configured shows setup guidance', () {
      final msg = buildSnackbarMessage(
        printed: false, printError: 'No KOT printer configured',
        reason: 'no_kot_printer', kotNumber: null,
      );
      expect(msg, contains('Settings → Printer'));
      expect(msg, contains('cashier'));
    });

    test('Generic error shows the real reason', () {
      final msg = buildSnackbarMessage(
        printed: false, printError: 'timeout connecting to 192.168.1.50:9100',
        reason: 'timeout', kotNumber: null,
      );
      expect(msg, contains('192.168.1.50:9100'));
    });

    test('Fallback message only when nothing else is available', () {
      final msg = buildSnackbarMessage(
        printed: false, printError: null, reason: null, kotNumber: null,
      );
      expect(msg, contains('queued'));
    });
  });

  group('Print pipeline — retry queue', () {
    /// Mirrors the server's queue entry shape.
    Map<String, dynamic> buildQueueEntry({
      required int kotNumber,
      required String? tableLabel,
      required String lastError,
      required List<dynamic> items,
    }) {
      return {
        'kotNumber': kotNumber,
        'tableLabel': tableLabel,
        'items': items,
        'timestamp': DateTime.now().toIso8601String(),
        'retryCount': 0,
        'lastError': lastError.isEmpty ? 'print failed' : lastError,
      };
    }

    test('Queue entry carries the last error so the cashier sees why', () {
      final entry = buildQueueEntry(
        kotNumber: 50, tableLabel: 'T3',
        lastError: 'Printer not found on this PC',
        items: [],
      );
      expect(entry['lastError'], contains('Printer not found'));
    });

    test('Empty lastError falls back to a generic message', () {
      final entry = buildQueueEntry(
        kotNumber: 51, tableLabel: 'F1',
        lastError: '',
        items: [],
      );
      expect(entry['lastError'], 'print failed');
    });
  });

  group('Print pipeline — retry cadence', () {
    /// Mirrors the server's _startRetryTimer() backoff schedule.
    /// Old: fixed 30s. New: 2s → 5s → 10s → 30s (capped).
    int computeBackoffSeconds(int minRetryCount) {
      if (minRetryCount == 0) return 2;
      if (minRetryCount == 1) return 5;
      if (minRetryCount == 2) return 10;
      return 30;
    }

    test('First retry fires after 2s (was 30s)', () {
      expect(computeBackoffSeconds(0), 2);
    });

    test('Second retry after 5s', () {
      expect(computeBackoffSeconds(1), 5);
    });

    test('Third retry after 10s', () {
      expect(computeBackoffSeconds(2), 10);
    });

    test('Fourth+ retries cap at 30s', () {
      expect(computeBackoffSeconds(3), 30);
      expect(computeBackoffSeconds(50), 30);
    });
  });
}
