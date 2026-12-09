import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/order_model.dart';
import '../providers/order_provider.dart';
import '../theme/design_system.dart';

class LiveViewScreen extends StatefulWidget {
  const LiveViewScreen({super.key});

  @override
  State<LiveViewScreen> createState() => _LiveViewScreenState();
}

class _LiveViewScreenState extends State<LiveViewScreen> {
  Timer? _refreshTimer;
  String _filter = 'all'; // all, dineIn, delivery, pickUp
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    // Load on open, then auto-refresh every 5 seconds
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _doRefresh();
    });
    _refreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) _doRefresh();
    });
  }

  Future<void> _doRefresh() async {
    if (!mounted) return;
    setState(() => _refreshing = true);
    await context.read<OrderProvider>().loadOrders();
    if (mounted) setState(() => _refreshing = false);
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(children: [
        _buildHeader(context),
        Expanded(
          child: Consumer<OrderProvider>(
            builder: (context, provider, _) {
              // Only show truly active orders (exclude printed/completed)
              final allActive = provider.activeOrders
                  .where((o) => true) // activeOrders already filtered in provider
                  .toList();
              final filtered = _filter == 'all'
                  ? allActive
                  : allActive.where((o) => o.type.name == _filter).toList();

              if (allActive.isEmpty) return _emptyState();

              return Column(children: [
                _buildStatsBar(allActive),
                Expanded(
                  child: filtered.isEmpty
                      ? const Center(
                          child: Text('No orders for this filter',
                              style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
                        )
                      : SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: Wrap(
                            spacing: 18,
                            runSpacing: 18,
                            children: filtered.map((order) => _buildOrderCard(order)).toList(),
                          ),
                        ),
                ),
              ]);
            },
          ),
        ),
      ]),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: AppShadows.sm,
      ),
      child: Column(children: [
        // Top row
        Container(
          height: 72,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(children: [
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: InkWell(
                onTap: () => Navigator.pop(context),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.arrow_back, size: 22, color: AppColors.textPrimary),
                ),
              ),
            ),
            const SizedBox(width: 18),
            Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.wifi_tethering, size: 24, color: AppColors.primary),
                ),
                Positioned(
                  top: 5, right: 5,
                  child: Container(
                    width: 9, height: 9,
                    decoration: const BoxDecoration(
                      color: AppColors.success,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 14),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(children: [
                  Text('Live View', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                  SizedBox(width: 10),
                  _LivePulseBadge(),
                ]),
                SizedBox(height: 2),
                Text('Real-time orders updating every 5 seconds', style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
              ],
            ),
            const Spacer(),
            // Refresh button
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: InkWell(
                onTap: _refreshing ? null : _doRefresh,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    _refreshing
                        ? const SizedBox(width: 19, height: 19, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.textSecondary))
                        : const Icon(Icons.refresh, size: 19, color: AppColors.textSecondary),
                    const SizedBox(width: 8),
                    Text('Refresh', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _refreshing ? AppColors.textTertiary : AppColors.textSecondary)),
                  ]),
                ),
              ),
            ),
          ]),
        ),
        // Filter chips
        Container(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.borderLight)),
          ),
          child: Row(children: [
            const SizedBox(width: 0),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Filter:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
            ),
            const SizedBox(width: 12),
            _filterChip('All', 'all', Icons.dashboard_outlined, AppColors.textPrimary),
            _filterChip('Dine In', 'dineIn', Icons.restaurant_menu, AppColors.primary),
            _filterChip('Delivery', 'delivery', Icons.delivery_dining, AppColors.info),
            _filterChip('Pick Up', 'pickUp', Icons.shopping_bag_outlined, AppColors.warning),
          ]),
        ),
      ]),
    );
  }

  Widget _filterChip(String label, String value, IconData icon, Color color) {
    final sel = _filter == value;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: InkWell(
          onTap: () => setState(() => _filter = value),
          borderRadius: BorderRadius.circular(8),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: sel ? color : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: sel ? color : AppColors.border),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 16, color: sel ? Colors.white : AppColors.textSecondary),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: sel ? Colors.white : AppColors.textSecondary,
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _buildStatsBar(List<Order> orders) {
    final dineIn = orders.where((o) => o.type == OrderType.dineIn).length;
    final delivery = orders.where((o) => o.type == OrderType.delivery).length;
    final pickUp = orders.where((o) => o.type == OrderType.pickUp).length;
    final totalRevenue = orders.fold<double>(0, (s, o) => s + o.total);

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
        boxShadow: AppShadows.sm,
      ),
      child: Row(children: [
        _statTile('${orders.length}', 'Active Now', Icons.local_fire_department, AppColors.primary),
        _verticalDivider(),
        _statTile('$dineIn', 'Dine In', Icons.restaurant_menu, AppColors.primary),
        _verticalDivider(),
        _statTile('$delivery', 'Delivery', Icons.delivery_dining, AppColors.info),
        _verticalDivider(),
        _statTile('$pickUp', 'Pick Up', Icons.shopping_bag_outlined, AppColors.warning),
        _verticalDivider(),
        _statTile('\u20B9${totalRevenue.toStringAsFixed(0)}', 'Live Revenue', Icons.currency_rupee, AppColors.success),
      ]),
    );
  }

  Widget _verticalDivider() {
    return Container(width: 1, height: 32, color: AppColors.borderLight, margin: const EdgeInsets.symmetric(horizontal: 16));
  }

  Widget _statTile(String value, String label, IconData icon, Color color) {
    return Expanded(
      child: Row(children: [
        Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
          child: Icon(icon, size: 22, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // BUGFIX: detect rupee prefix and use the Material icon
            // (RupeeAmount) so the value doesn't render as `?` on Windows.
            value.contains('\u20B9')
                ? RupeeAmount(
                    amount: value.replaceAll('\u20B9', '').trim(),
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  )
                : Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.textPrimary), maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
          ]),
        ),
      ]),
    );
  }

  Widget _buildOrderCard(Order order) {
    final typeLabel = order.type == OrderType.dineIn ? 'Dine In' : order.type == OrderType.delivery ? 'Delivery' : 'Pick Up';
    final typeColor = order.type == OrderType.dineIn
        ? AppColors.primary
        : order.type == OrderType.delivery
            ? AppColors.info
            : AppColors.warning;
    final typeIcon = order.type == OrderType.dineIn
        ? Icons.restaurant_menu_rounded
        : order.type == OrderType.delivery
            ? Icons.delivery_dining_rounded
            : Icons.shopping_bag_rounded;
    final timeStr = DateFormat('hh:mm a').format(order.createdAt);
    final mins = DateTime.now().difference(order.createdAt).inMinutes;
    final isLate = mins > 30;

    return Container(
      width: 340,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isLate ? AppColors.errorLight : AppColors.border),
        boxShadow: [
          BoxShadow(
            color: isLate ? AppColors.brand.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header strip with gradient
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [typeColor.withValues(alpha: 0.18), typeColor.withValues(alpha: 0.06)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
              border: Border(bottom: BorderSide(color: typeColor.withValues(alpha: 0.2))),
            ),
            child: Row(children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [typeColor, typeColor.withValues(alpha: 0.85)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(typeIcon, size: 14, color: Colors.white),
              ),
              const SizedBox(width: 8),
              Text(
                typeLabel.toUpperCase(),
                style: TextStyle(color: typeColor, fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: 0.5),
              ),
              const Spacer(),
              if (isLate) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [AppColors.brand, AppColors.brandDarker]),
                    borderRadius: BorderRadius.circular(5),
                    boxShadow: [BoxShadow(color: AppColors.brand.withValues(alpha: 0.4), blurRadius: 4, offset: const Offset(0, 1))],
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: const [
                    Icon(Icons.warning_amber_rounded, size: 10, color: Colors.white),
                    SizedBox(width: 3),
                    Text('LATE', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 0.3)),
                  ]),
                ),
                const SizedBox(width: 7),
              ],
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: typeColor.withValues(alpha: 0.3)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.access_time_rounded, size: 12, color: isLate ? AppColors.brand : typeColor),
                  const SizedBox(width: 4),
                  Text(
                    '${mins}m',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: isLate ? AppColors.brand : typeColor, letterSpacing: 0.2),
                  ),
                ]),
              ),
            ]),
          ),
          // Body
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // Table or order info
              if (order.tableLabel != null)
                Row(children: [
                  const Icon(Icons.table_restaurant_rounded, size: 17, color: AppColors.textSecondary),
                  const SizedBox(width: 7),
                  Text('Table: ${order.tableLabel}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                  const Spacer(),
                  Text(timeStr, style: const TextStyle(fontSize: 12, color: AppColors.textTertiary, fontWeight: FontWeight.w600)),
                ])
              else
                Row(children: [
                  Icon(typeIcon, size: 17, color: AppColors.textSecondary),
                  const SizedBox(width: 7),
                  Text(order.customer?.name.isNotEmpty == true ? order.customer!.name : typeLabel, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                  const Spacer(),
                  Text(timeStr, style: const TextStyle(fontSize: 12, color: AppColors.textTertiary, fontWeight: FontWeight.w600)),
                ]),
              const SizedBox(height: 12),
              // Items count badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${order.items.length} items',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                ),
              ),
              const SizedBox(height: 12),
              // Items list
              ...order.items.take(5).map((item) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  Container(
                    width: 5, height: 5,
                    decoration: const BoxDecoration(color: AppColors.textTertiary, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      item.name,
                      style: const TextStyle(fontSize: 14, color: AppColors.textPrimary),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    'x${item.quantity}',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textSecondary),
                  ),
                ]),
              )),
              if (order.items.length > 5)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '+${order.items.length - 5} more items...',
                    style: const TextStyle(fontSize: 12, color: AppColors.textTertiary, fontStyle: FontStyle.italic, fontWeight: FontWeight.w500),
                  ),
                ),
              const SizedBox(height: 14),
              const Divider(height: 1, color: AppColors.borderLight),
              const SizedBox(height: 14),
              // Total
              Row(children: [
                const Text('Total', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                const Spacer(),
                RupeeAmount(
                  amount: order.total.toStringAsFixed(0),
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.success,
                ),
              ]),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: const BoxDecoration(color: AppColors.surfaceAlt, shape: BoxShape.circle),
            child: const Icon(Icons.wifi_tethering, size: 40, color: AppColors.textTertiary),
          ),
          const SizedBox(height: 16),
          const Text('No Active Orders', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          const Text('Orders will appear here in real-time', style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
          const SizedBox(height: 4),
          const Text('Auto-refreshing every 5 seconds', style: TextStyle(fontSize: 11, color: AppColors.textTertiary, fontStyle: FontStyle.italic)),
        ],
      ),
    );
  }
}

/// Pulsing "LIVE" badge indicator.
class _LivePulseBadge extends StatefulWidget {
  const _LivePulseBadge();

  @override
  State<_LivePulseBadge> createState() => _LivePulseBadgeState();
}

class _LivePulseBadgeState extends State<_LivePulseBadge> with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, __) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: AppColors.success.withValues(alpha: 0.15 + 0.15 * _controller.value),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 6, height: 6, decoration: const BoxDecoration(color: AppColors.success, shape: BoxShape.circle)),
          const SizedBox(width: 4),
          const Text('LIVE', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: AppColors.success, letterSpacing: 0.5)),
        ]),
      ),
    );
  }
}
