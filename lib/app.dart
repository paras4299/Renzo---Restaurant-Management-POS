import 'dart:io';
import 'package:flutter/material.dart';
import 'components/error_boundary.dart';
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
      // Wrap the home screen in an ErrorBoundary so a build-time crash in
      // HomeScreen (or any sub-screen) shows a friendly reload button
      // instead of the red-screen-of-death.
      home: ErrorBoundary(
        label: isMobile ? 'Captain App' : 'Billing',
        child: isMobile ? const CaptainConnectScreen() : const HomeScreen(),
      ),
    );
  }
}
