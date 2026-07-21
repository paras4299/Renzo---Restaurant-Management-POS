import 'dart:io';
import 'package:flutter/material.dart';
import 'screens/home_screen.dart';
import 'screens/captain/captain_connect.dart';
import 'theme/app_theme.dart';

class RenzoPOSApp extends StatelessWidget {
  const RenzoPOSApp({super.key});

  @override
  Widget build(BuildContext context) {
    final isMobile = Platform.isAndroid || Platform.isIOS;

    return MaterialApp(
      title: isMobile ? 'Renzo Captain' : 'Renzo POS',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: isMobile ? const CaptainConnectScreen() : const HomeScreen(),
    );
  }
}
