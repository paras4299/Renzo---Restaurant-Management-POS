import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'app.dart';
import 'data/database_helper.dart';
import 'providers/menu_provider.dart';
import 'providers/order_provider.dart';
import 'providers/table_provider.dart';
import 'server/pos_server.dart' show posServer;
import 'utils/error_reporter.dart';
import 'utils/print_service.dart';

void main() async {
  // Initialize the global error reporter first — this is the safety net for
  // every error in the app. From this point on, every exception in any
  // async operation or build method gets caught and logged.
  ErrorReporter.instance.init();

  // Schedule a periodic log roll so the file doesn't grow unbounded.
  Timer.periodic(const Duration(minutes: 5), (_) => ErrorReporter.instance.rollIfNeeded());

  // CRITICAL: runZonedGuarded catches anything that escapes even the global
  // handlers. We pass `true` to onError so the app never crashes.
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();

    // Custom ErrorWidget builder so any failed build shows a friendly
    // inline error instead of the red-screen-of-death.
    ErrorWidget.builder = (FlutterErrorDetails details) => dsErrorWidget(details);

    // The handlers in ErrorReporter.init() already cover FlutterError.onError
    // and PlatformDispatcher.onError, but we also keep a logger here as a
    // belt-and-braces backup in case init() is bypassed.
    FlutterError.onError = (FlutterErrorDetails details) {
      ErrorReporter.instance.report(
        details.exceptionAsString(),
        stack: details.stack,
        source: 'FlutterError',
      );
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      ErrorReporter.instance.report('$error', stack: stack, source: 'PlatformDispatcher', fatal: true);
      return true;
    };

    final isDesktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;

    if (isDesktop) {
      // Desktop: FFI SQLite + start server. Each step is wrapped in
      // safeAsync so a failure here NEVER prevents the app from running.
      await safeAsync(() async {
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
        await DatabaseHelper.database;
      }, source: 'main:db-init', fallback: null);

      // POS server for captain-app connectivity. Best-effort — if the port
      // is in use or the network is unavailable, the cashier can still
      // take orders; the captain app just won't auto-sync.
      unawaited(safeAsync(() async {
        await posServer.start();
        await posServer.startDiscovery();
        debugPrint('POS Server running at ${posServer.serverUrl}');
      }, source: 'main:server-start', fallback: null));

      // Initialize print service — fallback to defaults if it fails.
      unawaited(safeAsync(() async {
        await PrintService().loadSettings();
      }, source: 'main:print-init', fallback: null));

      // Build the providers. Each `load*` is fire-and-forget; the loaders
      // already swallow their own errors and leave the lists empty.
      runApp(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => MenuProvider()..loadMenu()),
            ChangeNotifierProvider(create: (_) => TableProvider()..loadTables()),
            ChangeNotifierProvider(create: (_) => OrderProvider()..loadOrders()),
          ],
          child: const RenzoPOSApp(),
        ),
      );
    } else {
      // Mobile: Captain app only.
      runApp(const RenzoPOSApp());
    }
  }, (error, stack) {
    // Last-resort: anything that escaped EVERYTHING ends up here.
    // We never rethrow — the app must keep running.
    ErrorReporter.instance.report('$error', stack: stack, source: 'runZonedGuarded', fatal: true);
  });
}
