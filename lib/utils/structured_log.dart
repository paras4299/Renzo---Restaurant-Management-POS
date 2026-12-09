import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';

/// Structured log for backend operations. Every bill save, item add, item
/// remove, payment, KOT generation, etc. is logged with a consistent
/// shape so debugging an issue is "grep the log" instead of "reproduce
/// the bug".
///
/// Output goes to:
///   - debugPrint (visible in console / log)
///   - <workdir>/logs/renzo_backend.log (rotated, see [rollIfNeeded])
///
/// Format (one line per event):
///   [2026-07-26 11:23:45.123] [INFO ] [order.save] orderId=abc-123 type=dineIn total=240.00 items=3
///
/// Fields are space-separated `key=value` with no embedded spaces in
/// values (so log lines are easy to grep). Use [esc] for unsafe values.
class StructuredLog {
  static const String _fileName = 'renzo_backend.log';
  static const int _maxBytes = 2 * 1024 * 1024; // 2 MB

  /// Log directory (created lazily on first write).
  static String? _logDir;
  static String get logDir {
    return _logDir ??= _resolveLogDir();
  }

  static String _resolveLogDir() {
    try {
      // Project root / logs/. Same as the error_reporter's logs/ dir.
      final cwd = Directory.current.path;
      final dir = Directory('$cwd${Platform.pathSeparator}logs');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return dir.path;
    } catch (_) {
      return Directory.systemTemp.path;
    }
  }

  /// Write one log line. Safe to call from any isolate.
  static void log(
    String event, {
    LogLevel level = LogLevel.info,
    Map<String, Object?> fields = const {},
  }) {
    final now = DateTime.now();
    final stamp = now.toIso8601String().replaceFirst('T', ' ').substring(0, 23);
    final sb = StringBuffer()
      ..write('[$stamp] ')
      ..write('[${level.label}] ')
      ..write('[$event] ');
    fields.forEach((k, v) {
      sb
        ..write(k)
        ..write('=')
        ..write(esc(v))
        ..write(' ');
    });
    final line = sb.toString().trimRight();

    // Console / debugger
    debugPrint(line);

    // File (best-effort; never block on file IO)
    unawaited(_writeToFile(line));
  }

  /// Escape a value for the log. Strings with spaces or `=` get
  /// wrapped in quotes; null becomes "-"; everything else toString().
  static String esc(Object? v) {
    if (v == null) return '-';
    if (v is num || v is bool) return v.toString();
    final s = v.toString();
    if (s.contains(' ') || s.contains('=') || s.contains('"')) {
      return '"${s.replaceAll('"', '\\"')}"';
    }
    return s;
  }

  static Future<void> _writeToFile(String line) async {
    try {
      final f = File('$logDir${Platform.pathSeparator}$_fileName');
      await f.writeAsString('$line\n', mode: FileMode.append, flush: false);
    } catch (_) {
      // Never let logging crash the app.
    }
  }

  /// Roll the log file if it exceeds [_maxBytes]. Keeps the last 50%
  /// of the file so we don't lose context. Called from a periodic
  /// timer in main.dart and after each order save.
  static Future<void> rollIfNeeded() async {
    try {
      final f = File('$logDir${Platform.pathSeparator}$_fileName');
      if (!f.existsSync()) return;
      final size = await f.length();
      if (size < _maxBytes) return;
      // Keep last 1MB
      final raf = await f.open();
      try {
        await raf.setPosition(size - (1024 * 1024));
        // find next newline so we don't cut mid-line
        var foundNewline = false;
        while (!foundNewline) {
          final b = await raf.read(1);
          if (b.isEmpty) break;
          if (b[0] == 0x0A) { foundNewline = true; break; }
        }
        final tail = await raf.read(size);
        await f.writeAsBytes(tail, flush: true);
      } finally {
        await raf.close();
      }
    } catch (_) {
      // ignore
    }
  }
}

enum LogLevel {
  debug('DEBUG'),
  info('INFO '),
  warn('WARN '),
  error('ERROR');

  final String label;
  const LogLevel(this.label);
}

// ─── Convenience helpers for the most common events ──────────────
// One-line calls at the call site. Easier to grep, easier to add a
// new event without inventing an event name.

void logOrderCreate({required String orderId, required String type, required double total, required int items, String? tableId, String? source}) {
  StructuredLog.log('order.create', fields: {
    'orderId': orderId, 'type': type, 'total': total.toStringAsFixed(2),
    'items': items, if (tableId != null) 'tableId': tableId, if (source != null) 'source': source,
  });
}

void logOrderAppend({required String orderId, required int newItems, required double addedAmount, required double newTotal, int? kotNumber}) {
  StructuredLog.log('order.append', fields: {
    'orderId': orderId, 'newItems': newItems, 'addedAmount': addedAmount.toStringAsFixed(2),
    'newTotal': newTotal.toStringAsFixed(2), if (kotNumber != null) 'kotNumber': kotNumber,
  });
}

void logOrderSettle({required String orderId, required int billNumber, required String method, required double total, required double paid, double? change}) {
  StructuredLog.log('order.settle', level: LogLevel.info, fields: {
    'orderId': orderId, 'billNumber': billNumber, 'method': method,
    'total': total.toStringAsFixed(2), 'paid': paid.toStringAsFixed(2),
    if (change != null) 'change': change.toStringAsFixed(2),
  });
}

void logItemAdd({required String orderId, required String name, required double qty, required double price, required String? note, required bool parcel}) {
  StructuredLog.log('item.add', fields: {
    'orderId': orderId, 'name': name, 'qty': qty, 'price': price.toStringAsFixed(2),
    'parcel': parcel, if (note != null && note.isNotEmpty) 'note': note,
  });
}

void logItemRemove({required String orderId, required String name, required double qty}) {
  StructuredLog.log('item.remove', fields: {
    'orderId': orderId, 'name': name, 'qty': qty,
  });
}

void logHoldCreate({required String holdId, required String type, required double total, required int items}) {
  StructuredLog.log('hold.create', fields: {
    'holdId': holdId, 'type': type, 'total': total.toStringAsFixed(2), 'items': items,
  });
}

void logHoldResume({required String holdId, required int items}) {
  StructuredLog.log('hold.resume', fields: {'holdId': holdId, 'items': items});
}

void logHoldDelete({required String holdId}) {
  StructuredLog.log('hold.delete', fields: {'holdId': holdId});
}

void logKotPrint({required int kotNumber, required String? tableLabel, required int items, required bool success, String? error}) {
  StructuredLog.log('kot.print', level: success ? LogLevel.info : LogLevel.warn, fields: {
    'kotNumber': kotNumber, 'items': items, 'success': success,
    if (tableLabel != null) 'tableLabel': tableLabel,
    if (error != null) 'error': error,
  });
}

void logBillPrint({required int billNumber, required double grandTotal, required int items, required bool success, String? error}) {
  StructuredLog.log('bill.print', level: success ? LogLevel.info : LogLevel.warn, fields: {
    'billNumber': billNumber, 'items': items, 'grandTotal': grandTotal.toStringAsFixed(2),
    'success': success, if (error != null) 'error': error,
  });
}

void logCalcError({required String where, required String why, Map<String, Object?> ctx = const {}}) {
  StructuredLog.log('calc.error', level: LogLevel.error, fields: {
    'where': where, 'why': why, ...ctx,
  });
}

void logDbError({required String op, required String table, required String? sql, required String error}) {
  StructuredLog.log('db.error', level: LogLevel.error, fields: {
    'op': op, 'table': table, if (sql != null) 'sql': sql, 'error': error,
  });
}
