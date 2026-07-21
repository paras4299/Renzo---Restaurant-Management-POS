import 'package:flutter/material.dart';
import '../screens/orders_screen.dart';
import '../screens/hold_orders_screen.dart';
import '../screens/item_toggle_screen.dart';
import '../screens/live_view_screen.dart';
import '../theme/app_theme.dart';
import '../utils/print_service.dart';
import 'renzo_logo.dart';

class TopNavBar extends StatefulWidget implements PreferredSizeWidget {
  final VoidCallback? onMenuTap;
  final VoidCallback? onNewOrder;
  final VoidCallback? onOrdersTap;
  final VoidCallback? onRecentTap;
  final VoidCallback? onHoldTap;

  const TopNavBar({super.key, this.onMenuTap, this.onNewOrder, this.onOrdersTap, this.onRecentTap, this.onHoldTap});

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  State<TopNavBar> createState() => _TopNavBarState();
}

class _TopNavBarState extends State<TopNavBar> {
  String _phone = '9316424297';

  @override
  void initState() {
    super.initState();
    _loadPhone();
  }

  Future<void> _loadPhone() async {
    final svc = PrintService();
    await svc.loadSettings();
    if (mounted && svc.restaurantPhone.isNotEmpty) {
      setState(() => _phone = svc.restaurantPhone);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    final double scale = w >= 1900 ? 1.30 : w >= 1600 ? 1.18 : w >= 1366 ? 1.08 : 1.0;
    final double h = 56 * scale;
    return Container(
      height: h,
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
        boxShadow: AppShadows.sm,
      ),
      padding: EdgeInsets.symmetric(horizontal: 18 * scale),
      child: Row(
        children: [
          // Hamburger menu
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: InkWell(
              onTap: widget.onMenuTap,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 40 * scale, height: 40 * scale,
                alignment: Alignment.center,
                child: Icon(Icons.menu, color: AppColors.textPrimary, size: 22 * scale),
              ),
            ),
          ),
          SizedBox(width: 8 * scale),
          // Logo
          const RenzoLogoInline(),
          SizedBox(width: 18 * scale),
          // Vertical divider
          Container(width: 1, height: 28 * scale, color: AppColors.border),
          SizedBox(width: 18 * scale),
          // New Order button - primary CTA
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: ElevatedButton.icon(
              onPressed: widget.onNewOrder,
              icon: Icon(Icons.add, size: 18 * scale, color: Colors.white),
              label: Text('New Order', style: TextStyle(fontSize: 13 * scale, fontWeight: FontWeight.w600, color: Colors.white)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                padding: EdgeInsets.symmetric(horizontal: 16 * scale, vertical: 10 * scale),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                elevation: 0,
                shadowColor: AppColors.primary.withValues(alpha: 0.3),
                minimumSize: Size(0, 40 * scale),
              ),
            ),
          ),
          SizedBox(width: 16 * scale),
          // Search fields - compact pill style
          _buildSearchField('Bill No', Icons.receipt_outlined, scale),
          SizedBox(width: 8 * scale),
          _buildSearchField('KOT No', Icons.restaurant_menu, scale),
          const Spacer(),
          // Right side icons - more spacious
          _buildNavIcon(Icons.power_settings_new, 'Item On/Off', () {
            Navigator.push(context, MaterialPageRoute(builder: (_) => const ItemToggleScreen()));
          }, scale),
          _buildNavIcon(Icons.storefront_outlined, 'Store', null, scale),
          _buildNavIcon(Icons.wifi_tethering, 'Live View', () {
            Navigator.push(context, MaterialPageRoute(builder: (_) => const LiveViewScreen()));
          }, scale),
          _buildNavIcon(Icons.receipt_long_outlined, 'Orders', () {
            if (widget.onOrdersTap != null) {
              widget.onOrdersTap!();
            } else {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const OrdersScreen()));
            }
          }, scale),
          _buildNavIcon(Icons.history, 'Recent', () {
            if (widget.onRecentTap != null) {
              widget.onRecentTap!();
            } else if (widget.onOrdersTap != null) {
              widget.onOrdersTap!();
            } else {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const OrdersScreen()));
            }
          }, scale),
          _buildNavIcon(Icons.pause_circle_outline, 'Hold', () {
            if (widget.onHoldTap != null) {
              widget.onHoldTap!();
            } else {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const HoldOrdersScreen()));
            }
          }, scale),
          _buildNavIcon(Icons.notifications_none_outlined, 'Alerts', null, scale),
          _buildNavIcon(Icons.logout, 'Logout', null, scale),
          SizedBox(width: 12 * scale),
          // Vertical divider
          Container(width: 1, height: 28 * scale, color: AppColors.border),
          SizedBox(width: 12 * scale),
          // Phone number / support
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  _phone,
                  style: TextStyle(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                    fontSize: 13 * scale,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Request Support',
                  style: TextStyle(
                    color: AppColors.textTertiary,
                    fontSize: 10 * scale,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField(String hint, IconData icon, [double scale = 1.0]) {
    return Container(
      width: 150 * scale,
      height: 38 * scale,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          SizedBox(width: 10 * scale),
          Icon(icon, size: 15 * scale, color: AppColors.textSecondary),
          SizedBox(width: 8 * scale),
          Expanded(
            child: TextField(
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(fontSize: 12 * scale, color: AppColors.textTertiary, fontWeight: FontWeight.w500),
                filled: false,
                fillColor: Colors.transparent,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 0, vertical: 10),
                isDense: true,
              ),
              style: TextStyle(fontSize: 13 * scale, color: AppColors.textPrimary, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavIcon(IconData icon, String label, VoidCallback? onTap, [double scale = 1.0]) {
    return MouseRegion(
      cursor: onTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: Tooltip(
        message: label,
        textStyle: const TextStyle(color: Colors.white, fontSize: 11),
        decoration: BoxDecoration(color: AppColors.darkBg, borderRadius: BorderRadius.circular(6)),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          hoverColor: AppColors.surfaceAlt,
          child: Container(
            width: 52 * scale, height: 44 * scale,
            padding: EdgeInsets.symmetric(horizontal: 4 * scale, vertical: 4 * scale),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20 * scale, color: AppColors.textSecondary),
                SizedBox(height: 3 * scale),
                Text(
                  label,
                  style: TextStyle(fontSize: 9 * scale, color: AppColors.textTertiary, fontWeight: FontWeight.w500),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
