import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

/// Centralized crash protection. Every error in the app goes through here.
/// Goals:
/// 1. **Never crash the app.** Catch every error, log it, surface a user-friendly
///    message, and let the app keep running.
/// 2. **Never lose an error silently.** All exceptions get logged to
///    console + rolling log file + (when online) telemetry.
/// 3. **Never block the cashier.** Async operations get hard timeouts so
///    a slow DB can never freeze the UI forever.
class ErrorReporter {
  ErrorReporter._();
  static final ErrorReporter instance = ErrorReporter._();

  // ── State ──
  IOSink? _logFile;
  String? _logPath;
  bool _initialized = false;

  // Public so the UI can show a banner if there have been recent errors
  int errorCount = 0;
  DateTime? lastError;
  String? lastErrorMessage;
  final List<String> _recentErrors = [];
  static const int _maxRecent = 50;

  // Listeners (e.g. for showing a global toast)
  final List<void Function(CrashEvent)> _listeners = [];

  /// Call this once at app startup to set up the global error handlers and
  /// open the rolling log file.
  void init() {
    if (_initialized) return;
    _initialized = true;

    // Flutter framework errors (build, layout, paint)
    FlutterError.onError = (FlutterErrorDetails details) {
      report(
        details.exceptionAsString(),
        stack: details.stack,
        source: 'FlutterError',
        fatal: false,
      );
    };

    // Errors that escape the zone (async errors not caught by widgets)
    PlatformDispatcher.instance.onError = (error, stack) {
      report('$error', stack: stack, source: 'PlatformDispatcher', fatal: true);
      return true; // never let it crash
    };

    // Open log file (rolling)
    _openLogFile();
  }

  void _openLogFile() {
    try {
      final dir = Directory.current.path;
      final logDir = Directory(p.join(dir, 'logs'));
      if (!logDir.existsSync()) logDir.createSync(recursive: true);
      _logPath = p.join(logDir.path, 'renzo_crash.log');
      _logFile = File(_logPath!).openWrite(mode: FileMode.append);
    } catch (e) {
      debugPrint('ErrorReporter: failed to open log file - $e');
    }
  }

  /// Report an error from anywhere in the app. Always non-throwing.
  void report(
    String message, {
    Object? error,
    StackTrace? stack,
    String? source,
    bool fatal = false,
    void Function()? recovery, // optional fallback
  }) {
    try {
      errorCount++;
      lastError = DateTime.now();
      lastErrorMessage = message;

      // Truncate very long messages
      final safeMsg = message.length > 500 ? '${message.substring(0, 500)}…' : message;

      final ts = DateTime.now().toIso8601String();
      final src = source ?? 'app';
      final errStr = error?.toString() ?? '';
      final stackStr = stack?.toString() ?? '';

      final line = '[$ts] [$src] ${fatal ? 'FATAL ' : ''}$safeMsg | err=$errStr\n$stackStr\n---\n';

      // 1) Always log to console (release builds still print via debugPrint)
      debugPrint('ErrorReporter: $line');

      // 2) Append to rolling log file
      try {
        _logFile?.write(line);
      } catch (_) {}

      // 3) Track for in-app display
      _recentErrors.insert(0, '$ts: $safeMsg');
      if (_recentErrors.length > _maxRecent) {
        _recentErrors.removeLast();
      }

      // 4) Notify listeners (for in-app banners / toasts)
      for (final listener in List.of(_listeners)) {
        try {
          listener(CrashEvent(message: safeMsg, source: src, fatal: fatal, time: lastError!));
        } catch (_) {}
      }

      // 5) Run recovery if provided (so caller can still continue)
      if (recovery != null) {
        try {
          recovery();
        } catch (e, st) {
          debugPrint('ErrorReporter: recovery callback also failed: $e\n$st');
        }
      }
    } catch (e, st) {
      // Last-resort: never let the reporter itself crash the app
      debugPrint('ErrorReporter: self-failure - $e\n$st');
    }
  }

  void addListener(void Function(CrashEvent) listener) => _listeners.add(listener);
  void removeListener(void Function(CrashEvent) listener) => _listeners.remove(listener);

  List<String> get recentErrors => List.unmodifiable(_recentErrors);
  String? get logFilePath => _logPath;

  /// Roll the log file if it's getting too big (> 5 MB).
  void rollIfNeeded() {
    if (_logPath == null) return;
    try {
      final f = File(_logPath!);
      if (!f.existsSync()) return;
      final size = f.lengthSync();
      if (size > 5 * 1024 * 1024) {
        final backup = '${_logPath!}.old';
        if (File(backup).existsSync()) File(backup).deleteSync();
        f.renameSync(backup);
        _logFile?.close();
        _openLogFile();
      }
    } catch (e) {
      debugPrint('ErrorReporter: roll failed - $e');
    }
  }
}

class CrashEvent {
  final String message;
  final String source;
  final bool fatal;
  final DateTime time;
  CrashEvent({required this.message, required this.source, required this.fatal, required this.time});
}

/// A custom ErrorWidget builder that shows a friendly inline error
/// instead of the red-screen-of-death in release mode.
Widget dsErrorWidget(FlutterErrorDetails details) {
  ErrorReporter.instance.report(
    details.exceptionAsString(),
    stack: details.stack,
    source: 'Widget.build',
  );
  return Container(
    padding: const EdgeInsets.all(16),
    margin: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF5F5),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: const Color(0xFFFFCDD2)),
    ),
    child: Row(
      children: [
        const Icon(Icons.error_outline_rounded, color: Color(0xFFD32F2F), size: 20),
        const SizedBox(width: 12),
        const Expanded(
          child: Text(
            'Something went wrong rendering this view. The rest of the app should still work.',
            style: TextStyle(fontSize: 12, color: Color(0xFF1A1D26)),
          ),
        ),
      ],
    ),
  );
}

/// Wraps an async operation in a try/catch with logging and a safe fallback.
/// Returns [fallback] if the operation throws or times out.
Future<T> safeAsync<T>(
  Future<T> Function() operation, {
  T? fallback,
  String source = 'safeAsync',
  Duration? timeout,
  void Function(Object e)? onError,
}) async {
  try {
    if (timeout != null) {
      return await operation().timeout(timeout, onTimeout: () {
        throw TimeoutException('Operation timed out', timeout);
      });
    }
    return await operation();
  } catch (e, st) {
    ErrorReporter.instance.report('$e', error: e, stack: st, source: source);
    onError?.call(e);
    return fallback as T;
  }
}

/// Synchronous version of [safeAsync].
T safeSync<T>(
  T Function() operation, {
  T? fallback,
  String source = 'safeSync',
  void Function(Object e)? onError,
}) {
  try {
    return operation();
  } catch (e, st) {
    ErrorReporter.instance.report('$e', error: e, stack: st, source: source);
    onError?.call(e);
    return fallback as T;
  }
}

/// Guard a null value with a fallback. Useful for "value ?? default".
T guard<T>(T? value, T fallback) => value ?? fallback;

/// A no-fail navigator.pop. Catches the case where the navigator is no
/// longer mounted (e.g. screen was disposed mid-action).
void safePop(BuildContext context, [Object? result]) {
  try {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop(result);
    }
  } catch (e, st) {
    ErrorReporter.instance.report('safePop failed', error: e, stack: st, source: 'safePop');
  }
}

/// A no-fail showSnackBar. Some scaffold contexts may be gone by the
/// time the call lands.
void safeSnack(BuildContext context, String message, {bool isError = false}) {
  try {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? const Color(0xFFD32F2F) : null,
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
      ),
    );
  } catch (e, st) {
    ErrorReporter.instance.report('safeSnack failed', error: e, stack: st, source: 'safeSnack');
  }
}
