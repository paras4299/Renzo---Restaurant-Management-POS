import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'app.dart';
import 'data/database_helper.dart';
import 'providers/menu_provider.dart';
import 'providers/order_provider.dart';
import 'providers/table_provider.dart';
import 'server/pos_server.dart';
import 'utils/print_service.dart';

final POSServer posServer = POSServer();

/// Appends an error to logs/renzo_crash.log next to the exe. Never throws.
void logCrash(String where, Object error, StackTrace? stack) {
  try {
    final dir = Directory('${Directory.current.path}${Platform.pathSeparator}logs');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final f = File('${dir.path}${Platform.pathSeparator}renzo_crash.log');
    f.writeAsStringSync('---\n[${DateTime.now().toIso8601String()}] [$where] $error\n${stack ?? ''}\n', mode: FileMode.append);
  } catch (_) {}
  debugPrint('[$where] $error');
}

void main() {
  // Any uncaught error is logged instead of killing the POS mid-service.
  runZonedGuarded(_main, (e, st) => logCrash('zone', e, st));
}

Future<void> _main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    logCrash('flutter', details.exception, details.stack);
  };

  final isDesktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  if (isDesktop) {
    // Desktop: use FFI SQLite + start server
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await DatabaseHelper.database;

    try {
      await posServer.start();
      await posServer.startDiscovery();
      debugPrint('POS Server running at ${posServer.serverUrl}');
    } catch (e) {
      debugPrint('Failed to start POS server: $e');
    }

    // Initialize print service
    await PrintService().loadSettings();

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
    // Mobile: Captain app only (no local DB needed)
    runApp(const RenzoPOSApp());
  }
}
