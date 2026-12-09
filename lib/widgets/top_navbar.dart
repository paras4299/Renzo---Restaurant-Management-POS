import 'package:flutter/material.dart';
import '../components/ds_components.dart';
import '../screens/orders_screen.dart';
import '../screens/hold_orders_screen.dart';
import '../screens/item_toggle_screen.dart';
import '../screens/live_view_screen.dart';
import '../theme/design_system.dart';
import '../utils/print_service.dart';
import 'renzo_logo.dart';

/// Theme color groups for the icon toolbar — each cluster of related actions
/// gets its own accent color so the cashier can scan the navbar faster.
enum NavIconGroup { brand, primary, blue, purple, neutral }

/// Top navigation bar. Migrated to the unified design system tokens and
/// DS components (DSButton, DSToast, etc.).
class TopNavBar extends StatefulWidget implements PreferredSizeWidget {
  final VoidCallback? onMenuTap;
  final VoidCallback? onNewOrder;
  final VoidCallback? onOrdersTap;
  final VoidCallback? onRecentTap;
  final VoidCallback? onHoldTap;
  final String? activePanel; // 'sidebar' | 'orders' | 'recent' | 'hold' | null
  final int alertsCount;
  final int holdCount;
  final int ordersCount;
  final int recentCount;

  const TopNavBar({
    super.key,
    this.onMenuTap,
    this.onNewOrder,
    this.onOrdersTap,
    this.onRecentTap,
    this.onHoldTap,
    this.activePanel,
    this.alertsCount = 0,
    this.holdCount = 0,
    this.ordersCount = 0,
    this.recentCount = 0,
  });

  @override
  Size get preferredSize => const Size.fromHeight(64);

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
    final double scale = w >= 1900 ? 1.18 : w >= 1600 ? 1.08 : w >= 1366 ? 1.04 : 1.0;
    final double h = 64 * scale;
    return Container(
      height: h,
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border, width: 1)),
        boxShadow: [
          BoxShadow(color: Color(0x0A000000), blurRadius: 12, offset: Offset(0, 2)),
        ],
      ),
      padding: EdgeInsets.symmetric(horizontal: 18 * scale),
      child: Row(
        children: [
          // Hamburger menu — active when sidebar is open
          _iconBtn(
            icon: widget.activePanel == 'sidebar' ? Icons.menu_open_rounded : Icons.menu_rounded,
            tooltip: 'Menu',
            onTap: widget.onMenuTap,
            scale: scale,
            size: 40,
            color: AppColors.brand,
            active: widget.activePanel == 'sidebar',
          ),
          SizedBox(width: 12 * scale),
          const RenzoLogoInline(),
          SizedBox(width: 14 * scale),
          // Brand tag
          Container(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm + 1, vertical: AppSpacing.xs),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: AppColors.warningGradient,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(AppRadius.sm),
              boxShadow: AppShadows.colored(AppColors.warning, blur: 5, dy: 2, alpha: 0.25),
            ),
            child: const Text('POS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 1.0)),
          ),
          SizedBox(width: AppSpacing.lg),
          _groupDivider(scale),
          SizedBox(width: AppSpacing.lg),
          // New Order button - primary CTA using DSButton
          DSButton(
            label: 'New Order',
            icon: Icons.add_rounded,
            size: DSButtonSize.md,
            onPressed: widget.onNewOrder,
          ),
          SizedBox(width: AppSpacing.md),
          _buildSearchField('Bill No', Icons.receipt_outlined, scale),
          SizedBox(width: AppSpacing.sm),
          _buildSearchField('KOT No', Icons.restaurant_menu, scale),
          const Spacer(),
          // ─── Right side icon groups ───
          _iconGroup(scale, NavIconGroup.primary, [
            _NavIconSpec(
              icon: Icons.receipt_long_rounded,
              activeIcon: Icons.receipt_long,
              label: 'Orders',
              badge: widget.ordersCount,
              active: widget.activePanel == 'orders',
              onTap: () {
                if (widget.onOrdersTap != null) {
                  widget.onOrdersTap!();
                } else {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const OrdersScreen()));
                }
              },
            ),
            _NavIconSpec(
              icon: Icons.history_rounded,
              activeIcon: Icons.history,
              label: 'Recent',
              badge: widget.recentCount,
              active: widget.activePanel == 'recent',
              onTap: () {
                if (widget.onRecentTap != null) {
                  widget.onRecentTap!();
                } else if (widget.onOrdersTap != null) {
                  widget.onOrdersTap!();
                } else {
                  DSToast.show(context, message: 'Recent orders panel is not available on this screen', type: DSToastType.info);
                }
              },
            ),
            _NavIconSpec(
              icon: Icons.pause_circle_outline_rounded,
              activeIcon: Icons.pause_circle_filled_rounded,
              label: 'Hold',
              badge: widget.holdCount,
              active: widget.activePanel == 'hold',
              onTap: () {
                if (widget.onHoldTap != null) {
                  widget.onHoldTap!();
                } else {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const HoldOrdersScreen()));
                }
              },
            ),
          ]),
          _groupDivider(scale),
          _iconGroup(scale, NavIconGroup.blue, [
            _NavIconSpec(
              icon: Icons.power_settings_new_rounded,
              label: 'Item On/Off',
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ItemToggleScreen())),
            ),
            _NavIconSpec(
              icon: Icons.wifi_tethering_rounded,
              activeIcon: Icons.wifi_tethering,
              label: 'Live View',
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LiveViewScreen())),
            ),
          ]),
          _groupDivider(scale),
          _iconGroup(scale, NavIconGroup.neutral, [
            _NavIconSpec(
              icon: Icons.notifications_none_rounded,
              activeIcon: Icons.notifications_active_rounded,
              label: 'Alerts',
              badge: widget.alertsCount,
              badgeColor: AppColors.brand,
              onTap: () {},
              disabled: true,
            ),
            _NavIconSpec(
              icon: Icons.logout_rounded,
              label: 'Logout',
              color: AppColors.textTertiary,
              onTap: () {},
              disabled: true,
            ),
          ]),
          SizedBox(width: AppSpacing.sm),
          _groupDivider(scale),
          SizedBox(width: AppSpacing.md - 2),
          _userCluster(scale),
        ],
      ),
    );
  }

  Widget _userCluster(double scale) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: 'Support: $_phone',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {},
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: Container(
                padding: EdgeInsets.all(7 * scale),
                decoration: BoxDecoration(
                  color: AppColors.infoLight,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: AppColors.info.withValues(alpha: 0.25)),
                ),
                child: Icon(Icons.support_agent_rounded, size: 16 * scale, color: AppColors.info),
              ),
            ),
          ),
        ),
        SizedBox(width: AppSpacing.md - 2),
        Tooltip(
          message: 'Cashier',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {},
              borderRadius: BorderRadius.circular(AppRadius.xxl),
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: AppColors.brandGradient,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                ),
                child: Container(
                  width: 32 * scale,
                  height: 32 * scale,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: AppColors.surface, shape: BoxShape.circle),
                  child: Text('C', style: TextStyle(fontSize: 14 * scale, fontWeight: FontWeight.w900, color: AppColors.brand)),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _groupDivider(double scale) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: AppSpacing.xs + 2),
      child: Container(
        width: 1,
        height: 32 * scale,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0x00EDF0F2), AppColors.borderStrong, Color(0x00EDF0F2)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
      ),
    );
  }

  Widget _iconGroup(double scale, NavIconGroup group, List<_NavIconSpec> specs) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < specs.length; i++) ...[
          _navIconV2(specs[i], group, scale),
          if (i < specs.length - 1) SizedBox(width: AppSpacing.xs),
        ],
      ],
    );
  }

  Widget _buildSearchField(String hint, IconData icon, [double scale = 1.0]) {
    return Container(
      width: 130 * scale,
      height: 36 * scale,
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          SizedBox(width: AppSpacing.sm + 1),
          Icon(icon, size: 14 * scale, color: AppColors.textTertiary),
          SizedBox(width: AppSpacing.xs + 3),
          Expanded(
            child: TextField(
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(fontSize: 12 * scale, color: AppColors.textDisabled, fontWeight: FontWeight.w500),
                filled: false,
                fillColor: Colors.transparent,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 0, vertical: 10),
                isDense: true,
              ),
              style: TextStyle(fontSize: 13 * scale, color: AppColors.textPrimary, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _iconBtn({
    required IconData icon,
    required String tooltip,
    VoidCallback? onTap,
    double scale = 1.0,
    double size = 40,
    Color? color,
    bool active = false,
  }) {
    final c = color ?? AppColors.textSecondary;
    return Tooltip(
      message: tooltip,
      child: MouseRegion(
        cursor: onTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppRadius.md + 1),
            child: AnimatedContainer(
              duration: AppMotion.fast,
              curve: AppMotion.easeOut,
              width: size * scale,
              height: size * scale,
              decoration: BoxDecoration(
                gradient: active
                    ? LinearGradient(
                        colors: [c.withValues(alpha: 0.18), c.withValues(alpha: 0.08)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      )
                    : null,
                color: active ? null : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.md + 1),
                border: active
                    ? Border.all(color: c.withValues(alpha: 0.35), width: 1.2)
                    : Border.all(color: Colors.transparent, width: 1.2),
              ),
              alignment: Alignment.center,
              child: Icon(icon, color: c, size: 21 * scale),
            ),
          ),
        ),
      ),
    );
  }

  Widget _navIconV2(_NavIconSpec spec, NavIconGroup group, double scale) {
    final groupColor = _groupColor(group, spec.color);
    final isActive = spec.active;
    final isDisabled = spec.disabled;
    final iconData = isActive && spec.activeIcon != null ? spec.activeIcon! : spec.icon;
    final badge = spec.badge;
    final showBadge = badge > 0;

    return Tooltip(
      message: spec.label,
      child: MouseRegion(
        cursor: isDisabled ? SystemMouseCursors.basic : SystemMouseCursors.click,
        child: _NavIconHover(
          baseColor: groupColor,
          builder: (hover) {
            return AnimatedContainer(
              duration: AppMotion.fast,
              curve: AppMotion.easeOut,
              padding: EdgeInsets.symmetric(horizontal: 10 * scale, vertical: 6 * scale),
              decoration: BoxDecoration(
                gradient: isActive
                    ? LinearGradient(
                        colors: [groupColor, groupColor.withValues(alpha: 0.85)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      )
                    : (hover
                        ? LinearGradient(
                            colors: [groupColor.withValues(alpha: 0.12), groupColor.withValues(alpha: 0.05)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          )
                        : null),
                borderRadius: BorderRadius.circular(AppRadius.md + 1),
                boxShadow: isActive ? AppShadows.colored(groupColor, blur: 6, dy: 2, alpha: 0.35) : null,
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        iconData,
                        size: 18 * scale,
                        color: isDisabled
                            ? AppColors.textDisabled
                            : (isActive ? Colors.white : groupColor),
                      ),
                      SizedBox(width: AppSpacing.xs + 2),
                      Text(
                        spec.label,
                        style: TextStyle(
                          fontSize: 10.5 * scale,
                          fontWeight: isActive ? FontWeight.w800 : FontWeight.w700,
                          color: isDisabled
                              ? AppColors.textDisabled
                              : (isActive
                                  ? Colors.white
                                  : (hover ? groupColor : AppColors.textSecondary)),
                          letterSpacing: 0.2,
                          height: 1.0,
                        ),
                      ),
                    ],
                  ),
                  if (showBadge)
                    Positioned(
                      top: -6,
                      right: -8,
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 1),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [spec.badgeColor ?? AppColors.brand, (spec.badgeColor ?? AppColors.brand).withValues(alpha: 0.85)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          border: Border.all(color: Colors.white, width: 1.5),
                          boxShadow: AppShadows.colored(spec.badgeColor ?? AppColors.brand, blur: 3, dy: 1, alpha: 0.4),
                        ),
                        child: Center(
                          child: Text(badge > 99 ? '99+' : '$badge', style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900, height: 1.0)),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
          onTap: isDisabled ? null : spec.onTap,
        ),
      ),
    );
  }

  Color _groupColor(NavIconGroup g, Color? override) {
    if (override != null) return override;
    switch (g) {
      case NavIconGroup.brand:
        return AppColors.brand;
      case NavIconGroup.primary:
        return AppColors.brand;
      case NavIconGroup.blue:
        return AppColors.info;
      case NavIconGroup.purple:
        return AppColors.purple;
      case NavIconGroup.neutral:
        return AppColors.textSecondary;
    }
  }
}

class _NavIconHover extends StatefulWidget {
  final Color baseColor;
  final Widget Function(bool hover) builder;
  final VoidCallback? onTap;
  const _NavIconHover({required this.baseColor, required this.builder, this.onTap});

  @override
  State<_NavIconHover> createState() => _NavIconHoverState();
}

class _NavIconHoverState extends State<_NavIconHover> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.onTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(AppRadius.md + 1),
        child: widget.builder(_hover),
      ),
    );
  }
}

class _NavIconSpec {
  final IconData icon;
  final IconData? activeIcon;
  final String label;
  final VoidCallback onTap;
  final int badge;
  final Color? badgeColor;
  final Color? color;
  final bool active;
  final bool disabled;

  _NavIconSpec({
    required this.icon,
    required this.label,
    required this.onTap,
    this.activeIcon,
    this.badge = 0,
    this.badgeColor,
    this.color,
    this.active = false,
    this.disabled = false,
  });
}
