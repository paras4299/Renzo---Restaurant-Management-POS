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

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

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
