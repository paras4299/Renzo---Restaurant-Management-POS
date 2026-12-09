import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../components/ds_components.dart';
import '../providers/order_provider.dart';
import '../screens/settings_screen.dart';
import '../screens/reports_screen.dart';
import '../screens/live_view_screen.dart';
import '../screens/orders_screen.dart';
import '../screens/history_screen.dart';
import '../screens/hold_orders_screen.dart';
import '../server/pos_server.dart' show posServer;
import '../theme/design_system.dart';

/// Left-side drawer/sidebar that slides in from the left when the user
/// taps the hamburger icon in the top navbar. Migrated to the unified
/// design system (tokens + DS components).
class AppSidebar extends StatefulWidget {
  final VoidCallback? onClose;

  const AppSidebar({super.key, this.onClose});

  @override
  State<AppSidebar> createState() => _AppSidebarState();
}

class _AppSidebarState extends State<AppSidebar> {
  String? _hoveredKey;

  // Accent colors for each menu item — semantic, not random.
  static const _accentBilling = AppColors.brand;        // red
  static const _accentOperations = AppColors.info;    // blue
  static const _accentLiveView = AppColors.success;       // green
  static const _accentHold = AppColors.warning;          // orange
  static const _accentReports = AppColors.warning;       // amber
  static const _accentHistory = AppColors.purple;        // purple
  static const _accentCaptain = AppColors.teal;          // teal

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 280,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: AppColors.darkGradient,
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        boxShadow: AppShadows.colored(Colors.black, blur: 24, dy: 0, alpha: 0.5),
      ),
      child: Consumer<OrderProvider>(
        builder: (context, orderProvider, _) {
          final holdCount = orderProvider.holdOrders.length;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),
              const SizedBox(height: AppSpacing.xs),
              _buildSectionLabel('MAIN'),
              _buildMenuItem(
                keyId: 'billing',
                icon: Icons.receipt_long_rounded,
                label: 'Billing',
                isSelected: true,
                accentColor: _accentBilling,
                onTap: () => _handleNavigation(context, 'billing'),
              ),
              _buildMenuItem(
                keyId: 'operations',
                icon: Icons.tune_rounded,
                label: 'Operations',
                accentColor: _accentOperations,
                onTap: () => _handleNavigation(context, 'operations'),
              ),
              _buildMenuItem(
                keyId: 'live_view',
                icon: Icons.wifi_tethering_rounded,
                label: 'Live View',
                accentColor: _accentLiveView,
                onTap: () => _handleNavigation(context, 'live_view'),
              ),
              const SizedBox(height: AppSpacing.md),
              _buildSectionLabel('DATA & HISTORY'),
              _buildMenuItem(
                keyId: 'hold_orders',
                icon: Icons.pause_circle_outline_rounded,
                label: 'Hold Orders',
                accentColor: _accentHold,
                badge: holdCount > 0 ? holdCount.toString() : null,
                onTap: () => _handleNavigation(context, 'hold_orders'),
              ),
              _buildMenuItem(
                keyId: 'reports',
                icon: Icons.bar_chart_rounded,
                label: 'Reports',
                accentColor: _accentReports,
                onTap: () => _handleNavigation(context, 'reports'),
              ),
              _buildMenuItem(
                keyId: 'history',
                icon: Icons.history_rounded,
                label: 'History',
                accentColor: _accentHistory,
                onTap: () => _handleNavigation(context, 'history'),
              ),
              _buildMenuItem(
                keyId: 'captain',
                icon: Icons.phone_android_rounded,
                label: 'Captain App',
                accentColor: _accentCaptain,
                onTap: () => _handleNavigation(context, 'captain'),
              ),
              const Spacer(),
              _buildFooter(),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.lg, AppSpacing.md, AppSpacing.lg),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: AppColors.brandGradientVertical,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: AppShadows.colored(AppColors.brand, blur: 14, dy: 4, alpha: 0.35),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.xs + 3),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: Colors.white.withValues(alpha: 0.4), width: 1.5),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.xs),
              child: Image.asset('assets/images/renzo_logo.png', width: 22, height: 22, fit: BoxFit.contain),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Renzo POS', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900, height: 1.1, letterSpacing: 0.2)),
                SizedBox(height: 2),
                Text('v2.0  ·  Restaurant Suite', style: TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w600, letterSpacing: 0.3)),
              ],
            ),
          ),
          _IconTapButton(icon: Icons.close_rounded, onTap: widget.onClose),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    return Container(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.md),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.darkBorder))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _buildFooterItem(
                  icon: Icons.settings_rounded,
                  label: 'Settings',
                  onTap: () => _handleNavigation(context, 'settings'),
                ),
              ),
              const SizedBox(width: AppSpacing.xs + 2),
              Expanded(
                child: _buildFooterItem(
                  icon: Icons.logout_rounded,
                  label: 'Logout',
                  color: const Color(0xFFE57373),
                  onTap: () => _handleNavigation(context, 'logout'),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm + 2),
          Row(
            children: [
              Container(
                width: 6, height: 6,
                decoration: const BoxDecoration(color: AppColors.success, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x8866BB6A), blurRadius: 4)]),
              ),
              const SizedBox(width: AppSpacing.xs + 2),
              const Text('Ref: A336197R · v122.0.1', style: TextStyle(color: AppColors.textTertiary, fontSize: 10, fontWeight: FontWeight.w600, letterSpacing: 0.3)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFooterItem({required IconData icon, required String label, required VoidCallback onTap, Color? color}) {
    final c = color ?? AppColors.textTertiary;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md - 2, vertical: AppSpacing.sm + 1),
          decoration: BoxDecoration(
            color: AppColors.darkBg,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.darkSurfaceAlt),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: c),
              const SizedBox(width: AppSpacing.xs + 3),
              Text(label, style: TextStyle(color: c, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.2)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionLabel(String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.md, AppSpacing.xl, AppSpacing.xs + 2),
      child: Text(label, style: AppTypography.overline.copyWith(color: const Color(0xFF6E7079))),
    );
  }

  Widget _buildMenuItem({
    required String keyId,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool isSelected = false,
    required Color accentColor,
    String? badge,
  }) {
    final hovered = _hoveredKey == keyId;
    return MouseRegion(
      onEnter: (_) => setState(() => _hoveredKey = keyId),
      onExit: (_) => setState(() => _hoveredKey = null),
      cursor: SystemMouseCursors.click,
      child: AnimatedContainer(
        duration: AppMotion.normal,
        curve: AppMotion.easeOut,
        margin: const EdgeInsets.symmetric(horizontal: AppSpacing.md - 2, vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md - 2, vertical: AppSpacing.sm + 1),
        decoration: BoxDecoration(
          gradient: isSelected
              ? LinearGradient(
                  colors: [accentColor.withValues(alpha: 0.25), accentColor.withValues(alpha: 0.12)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                )
              : (hovered
                  ? LinearGradient(
                      colors: [Colors.white.withValues(alpha: 0.06), Colors.white.withValues(alpha: 0.02)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : null),
          borderRadius: BorderRadius.circular(AppRadius.md + 2),
          border: isSelected
              ? Border.all(color: accentColor.withValues(alpha: 0.5), width: 1)
              : (hovered
                  ? Border.all(color: Colors.white.withValues(alpha: 0.1), width: 1)
                  : Border.all(color: Colors.transparent, width: 1)),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppRadius.md + 2),
            child: Row(
              children: [
                // Icon container — gradient when selected
                AnimatedContainer(
                  duration: AppMotion.fast,
                  width: 32, height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: isSelected
                        ? LinearGradient(
                            colors: [accentColor, accentColor.withValues(alpha: 0.85)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          )
                        : null,
                    color: isSelected ? null : (hovered ? accentColor.withValues(alpha: 0.15) : AppColors.darkSurfaceAlt),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    boxShadow: isSelected ? AppShadows.colored(accentColor, blur: 6, dy: 2, alpha: 0.4) : null,
                  ),
                  child: Icon(
                    icon,
                    size: 17,
                    color: isSelected
                        ? Colors.white
                        : (hovered ? accentColor : AppColors.textTertiary),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: isSelected
                          ? Colors.white
                          : (hovered ? AppColors.divider : AppColors.textTertiary),
                      fontSize: 13.5,
                      fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                      letterSpacing: 0.1,
                    ),
                  ),
                ),
                if (badge != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [accentColor, accentColor.withValues(alpha: 0.8)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(AppRadius.md + 2),
                      boxShadow: AppShadows.colored(accentColor, blur: 4, dy: 0, alpha: 0.5),
                    ),
                    child: Text(badge, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900, height: 1.1)),
                  ),
                  const SizedBox(width: AppSpacing.xs + 2),
                ],
                if (isSelected)
                  Container(
                    width: 4, height: 16,
                    decoration: BoxDecoration(color: accentColor, borderRadius: BorderRadius.circular(2), boxShadow: AppShadows.colored(accentColor, blur: 3, dy: 0, alpha: 0.6)),
                  )
                else if (hovered)
                  Icon(Icons.chevron_right_rounded, size: 16, color: Colors.white.withValues(alpha: 0.4)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _handleNavigation(BuildContext context, String route) {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    if (widget.onClose != null) widget.onClose!();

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
      case 'hold_orders':
        navigator.push(MaterialPageRoute(builder: (_) => const HoldOrdersScreen()));
        break;
      case 'history':
        navigator.push(MaterialPageRoute(builder: (_) => const HistoryScreen()));
        break;
      case 'settings':
        navigator.push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
        break;
      case 'logout':
        _showLogoutDialogWithNavigator(navigator, messenger);
        break;
    }
  }

  void _showCaptainInfo(NavigatorState navigator) {
    showDialog(
      context: navigator.context,
      builder: (ctx) {
        // StatefulBuilder so the in-place "Rescan" button can
        // re-trigger the network scan and re-render the IP list
        // without closing the dialog.
        return StatefulBuilder(
          builder: (ctx, setDState) {
        // Read live server status inside the builder so the dialog
        // always reflects the current IP / port / running state.
        final running = posServer.isRunning;
        final ip = posServer.ipAddress ?? '127.0.0.1';
        final port = posServer.port;
        final ips = posServer.availableIps;
        final isLoopback = ip == '127.0.0.1';
        final url = 'http://$ip:$port';
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.huge)),
          backgroundColor: AppColors.surface,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xxl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48, height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.teal.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          border: Border.all(color: AppColors.teal.withValues(alpha: 0.2)),
                        ),
                        child: const Icon(Icons.phone_android_rounded, color: AppColors.teal, size: AppIconSize.xxl),
                      ),
                      const SizedBox(width: AppSpacing.lg),
                      const Expanded(child: Text('Captain App', style: AppTypography.h3)),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  const Text("Connect your waiter's phone to take orders:", style: AppTypography.bodySecondary),
                  const SizedBox(height: AppSpacing.lg),
                  DSCard(
                    variant: DSCardVariant.filled,
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Status row
                        Row(
                          children: [
                            Icon(
                              running ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                              color: running ? AppColors.success : AppColors.brandDark,
                              size: AppIconSize.xl,
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            const Text('Server Status: ', style: AppTypography.body),
                            Text(
                              running ? 'Online' : 'Offline',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: running ? AppColors.success : AppColors.brandDark,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        // IP / URL row
                        Row(
                          children: [
                            const Icon(Icons.link_rounded, color: AppColors.info, size: AppIconSize.xl),
                            const SizedBox(width: AppSpacing.sm),
                            const Text('IP: ', style: AppTypography.body),
                            Expanded(
                              child: Text(
                                running ? url : '—',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textPrimary,
                                  fontFamily: 'Consolas',
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (running) _copyUrlButton(ctx, url),
                          ],
                        ),
                        if (isLoopback && running) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              const Icon(Icons.warning_amber_rounded, color: AppColors.warningDark, size: 16),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Loopback only — captain app on a phone cannot reach this. Go to Settings → Network to switch interface.',
                                  style: TextStyle(fontSize: 11, color: AppColors.warningDark.withValues(alpha: 0.9), fontWeight: FontWeight.w600, height: 1.3),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (ips.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Row(children: [
                            const Expanded(child: Text('Detected IPs', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.textTertiary, letterSpacing: 0.6))),
                            // "Find" button — re-scans the network
                            // for active IPs and re-renders the list.
                            StatefulBuilder(builder: (ctx, setInner) {
                              bool isRescanning = false;
                              return StatefulBuilder(builder: (ctx, setRescanState) {
                                return InkWell(
                                  borderRadius: BorderRadius.circular(6),
                                  onTap: isRescanning ? null : () async {
                                    setRescanState(() => isRescanning = true);
                                    try {
                                      // posServer.start() rescans the
                                      // network every time it's called;
                                      // the HTTP listener is a no-op if
                                      // already running.
                                      await posServer.start();
                                    } catch (_) {}
                                    if (ctx.mounted) setRescanState(() => isRescanning = false);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: AppColors.brand.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                                      if (isRescanning)
                                        const SizedBox(width: 11, height: 11, child: CircularProgressIndicator(strokeWidth: 1.5, color: AppColors.brandDark))
                                      else
                                        const Icon(Icons.search_rounded, size: 12, color: AppColors.brandDark),
                                      const SizedBox(width: 4),
                                      Text(isRescanning ? 'Finding…' : 'Find', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.brandDark)),
                                    ]),
                                  ),
                                );
                              });
                            }),
                          ]),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: ips.map((p) => Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: p == ip ? AppColors.successLight : AppColors.surface,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: p == ip ? AppColors.success : AppColors.border),
                              ),
                              child: Text(p, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p == ip ? AppColors.successDark : AppColors.textPrimary, fontFamily: 'Consolas')),
                            )).toList(),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'In the Captain app, type the IP above (or use auto-discover). Both devices must be on the same WiFi.',
                    style: AppTypography.bodySecondary.copyWith(fontSize: 11.5, height: 1.4),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      DSButton(
                        label: 'Open Settings',
                        variant: DSButtonVariant.secondary,
                        onPressed: () {
                          Navigator.pop(ctx);
                          navigator.push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
                        },
                        icon: Icons.settings_rounded,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      DSButton(label: 'Close', variant: DSButtonVariant.primary, onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
          },
        );
      },
    );
  }

  Widget _copyUrlButton(BuildContext ctx, String url) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () {
          ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
            content: Text('URL: $url'),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
          ));
        },
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: AppColors.info.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(6),
          ),
          child: const Icon(Icons.copy_rounded, size: 12, color: AppColors.info),
        ),
      ),
    );
  }

  void _showLogoutDialogWithNavigator(NavigatorState navigator, ScaffoldMessengerState messenger) async {
    final confirmed = await DSConfirmDialog.show(
      navigator.context,
      title: 'Logout',
      message: 'Are you sure you want to logout?',
      confirmLabel: 'Logout',
      cancelLabel: 'Cancel',
      confirmVariant: DSButtonVariant.danger,
      icon: Icons.logout_rounded,
    );
    if (confirmed) {
      navigator.popUntil((route) => route.isFirst);
      DSToast.show(navigator.context, message: 'Logged out. Returned to Billing.', type: DSToastType.success);
    }
  }
}

/// Internal helper: simple icon tap button used in the dark sidebar header.
class _IconTapButton extends StatefulWidget {
  final IconData icon;
  final VoidCallback? onTap;
  const _IconTapButton({required this.icon, this.onTap});
  @override
  State<_IconTapButton> createState() => _IconTapButtonState();
}

class _IconTapButtonState extends State<_IconTapButton> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: AnimatedContainer(
            duration: AppMotion.fast,
            padding: const EdgeInsets.all(AppSpacing.xs + 3),
            decoration: BoxDecoration(
              color: _hover ? Colors.white.withValues(alpha: 0.28) : Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Icon(widget.icon, color: Colors.white, size: 16),
          ),
        ),
      ),
    );
  }
}
