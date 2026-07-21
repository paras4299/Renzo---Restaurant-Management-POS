import 'package:flutter/material.dart';
import '../main.dart';
import '../screens/settings_screen.dart';
import '../screens/reports_screen.dart';
import '../screens/live_view_screen.dart';
import '../screens/orders_screen.dart';
import '../screens/history_screen.dart';

class AppSidebar extends StatelessWidget {
  final VoidCallback? onClose;

  const AppSidebar({super.key, this.onClose});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 230,
      color: const Color(0xFF2B2B2B),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Container(
            height: 54,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: const BoxDecoration(
              color: Color(0xFF222222),
              border: Border(bottom: BorderSide(color: Color(0xFF3A3A3A))),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Image.asset('assets/images/renzo_logo.png', width: 28, height: 28, fit: BoxFit.contain),
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  'Renzo',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: InkWell(
                    onTap: onClose,
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        border: Border.all(color: const Color(0xFF555555)),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Icon(Icons.close, color: Colors.white, size: 18),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          // Menu items
          _buildMenuItem(context, Icons.receipt_outlined, 'Billing', isSelected: true, onTap: () {
            _handleNavigation(context, 'billing');
          }),
          _buildMenuItem(context, Icons.tune_outlined, 'Operations', onTap: () {
            _handleNavigation(context, 'operations');
          }),
          _buildMenuItem(context, Icons.bar_chart_outlined, 'Reports', onTap: () {
            _handleNavigation(context, 'reports');
          }),
          _buildMenuItem(context, Icons.wifi_tethering, 'Live View', onTap: () {
            _handleNavigation(context, 'live_view');
          }),
          _buildMenuItem(context, Icons.phone_android_outlined, 'Captain App', onTap: () {
            _handleNavigation(context, 'captain');
          }),
          _buildMenuItem(context, Icons.history_outlined, 'History', onTap: () {
            _handleNavigation(context, 'history');
          }),
          _buildMenuItem(context, Icons.settings_outlined, 'Settings', onTap: () {
            _handleNavigation(context, 'settings');
          }),
          _buildMenuItem(context, Icons.system_update_outlined, 'Check Updates', onTap: () {
            _handleNavigation(context, 'check_updates');
          }),
          _buildMenuItem(context, Icons.logout_outlined, 'Logout', onTap: () {
            _handleNavigation(context, 'logout');
          }),
          const Spacer(),
          // Footer info
          Container(
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Color(0xFF3A3A3A))),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ref ID : A336197R   Version : 122.0.1',
                  style: TextStyle(color: Color(0xFF888888), fontSize: 10),
                ),
                SizedBox(height: 4),
                Text(
                  'Biller Name : biller',
                  style: TextStyle(color: Color(0xFF888888), fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _handleNavigation(BuildContext context, String route) {
    // Capture navigator and scaffold messenger before closing sidebar
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    // Close sidebar first
    if (onClose != null) onClose!();

    switch (route) {
      case 'billing':
        navigator.popUntil((route) => route.isFirst);
        break;
      case 'operations':
        navigator.push(MaterialPageRoute(builder: (_) => const OrdersScreen()));
        break;
      case 'reports':
        navigator.push(MaterialPageRoute(builder: (_) => const ReportsScreen()));
        break;
      case 'live_view':
        navigator.push(MaterialPageRoute(builder: (_) => const LiveViewScreen()));
        break;
      case 'captain':
        _showCaptainInfo(navigator);
        break;
      case 'history':
        navigator.push(MaterialPageRoute(builder: (_) => const HistoryScreen()));
        break;
      case 'settings':
        navigator.push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
        break;
      case 'check_updates':
        messenger.showSnackBar(
          const SnackBar(
            content: Text("You're on latest version"),
            behavior: SnackBarBehavior.floating,
          ),
        );
        break;
      case 'logout':
        _showLogoutDialogWithNavigator(navigator, messenger);
        break;
    }
  }

  void _showCaptainInfo(NavigatorState navigator) {
    showDialog(
      context: navigator.context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: const Row(
          children: [
            Icon(Icons.phone_android, color: Color(0xFFD32F2F)),
            SizedBox(width: 10),
            Text('Captain App', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ],
        ),
        content: SizedBox(
          width: 350,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Connect your waiter\'s phone to take orders:', style: TextStyle(fontSize: 13, color: Color(0xFF666666))),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: const Color(0xFFF5F5F5), borderRadius: BorderRadius.circular(8)),
                child: Column(
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.wifi, color: Color(0xFF43A047), size: 20),
                        SizedBox(width: 8),
                        Text('Server Status: ', style: TextStyle(fontSize: 13)),
                        Text('Online', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF43A047))),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(Icons.link, color: Color(0xFF1565C0), size: 20),
                        const SizedBox(width: 8),
                        const Text('IP: ', style: TextStyle(fontSize: 13)),
                        SelectableText(
                          posServer.isRunning ? posServer.serverUrl : 'Not running',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF1565C0)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text('Steps:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              const Text('1. Connect phone to same WiFi network', style: TextStyle(fontSize: 12, color: Color(0xFF555555))),
              const Text('2. Open Captain app on phone', style: TextStyle(fontSize: 12, color: Color(0xFF555555))),
              const Text('3. Enter the IP address shown above', style: TextStyle(fontSize: 12, color: Color(0xFF555555))),
              const Text('4. Start taking orders!', style: TextStyle(fontSize: 12, color: Color(0xFF555555))),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  void _showLogoutDialogWithNavigator(NavigatorState navigator, ScaffoldMessengerState messenger) {
    showDialog(
      context: navigator.context,
      builder: (ctx) => AlertDialog(
        title: const Text('Logout', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        content: const Text('Are you sure you want to logout?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              messenger.showSnackBar(
                const SnackBar(content: Text('Logged out successfully'), behavior: SnackBarBehavior.floating),
              );
            },
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
            child: const Text('Logout', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Widget _buildMenuItem(BuildContext context, IconData icon, String label, {bool isSelected = false, VoidCallback? onTap}) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: isSelected ? const Color(0xFF3A3A3A) : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
      ),
      child: ListTile(
        dense: true,
        leading: Icon(icon, color: isSelected ? Colors.white : const Color(0xFFAAAAAA), size: 20),
        title: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : const Color(0xFFCCCCCC),
            fontSize: 13,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
        onTap: onTap,
        visualDensity: const VisualDensity(vertical: -1),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        hoverColor: const Color(0xFF3A3A3A),
      ),
    );
  }
}
