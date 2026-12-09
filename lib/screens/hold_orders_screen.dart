import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/order_model.dart';
import '../models/table_model.dart';
import '../providers/order_provider.dart';
import '../providers/table_provider.dart';
import 'billing_screen.dart';
import '../theme/design_system.dart';

class HoldOrdersScreen extends StatefulWidget {
  const HoldOrdersScreen({super.key});

  @override
  State<HoldOrdersScreen> createState() => _HoldOrdersScreenState();
}

class _HoldOrdersScreenState extends State<HoldOrdersScreen> {
  String _filter = 'all'; // all | dineIn | delivery | pickUp
  String _search = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<OrderProvider>().loadOrders();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Consumer<OrderProvider>(
          builder: (context, provider, _) {
            final all = provider.holdOrders;
            // Apply filters
            final filtered = all.where((o) {
              if (_filter != 'all' && o.orderType.name != _filter) return false;
              if (_search.isNotEmpty) {
                final q = _search.toLowerCase();
                final matchesName = (o.customerName ?? '').toLowerCase().contains(q);
                final matchesTable = (o.tableLabel ?? '').toLowerCase().contains(q);
                final matchesItem = o.items.any((i) => i.name.toLowerCase().contains(q));
                if (!matchesName && !matchesTable && !matchesItem) return false;
              }
              return true;
            }).toList();
            // Counts
            final dineInCount = all.where((o) => o.orderType == OrderType.dineIn).length;
            final deliveryCount = all.where((o) => o.orderType == OrderType.delivery).length;
            final pickUpCount = all.where((o) => o.orderType == OrderType.pickUp).length;
            final totalValue = all.fold<double>(0, (s, o) => s + o.total);

            return Column(
              children: [
                _buildHeader(all.length, totalValue),
                _buildFilterBar(dineInCount, deliveryCount, pickUpCount),
                Expanded(
                  child: filtered.isEmpty
                      ? (all.isEmpty ? _emptyState() : _noMatchState())
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            final w = constraints.maxWidth;
                            // Responsive: 1 col on small, 2 on medium, 3 on large, 4 on xl
                            final cols = w >= 1400 ? 4 : w >= 1000 ? 3 : w >= 640 ? 2 : 1;
                            return GridView.builder(
                              padding: const EdgeInsets.all(20),
                              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: cols,
                                childAspectRatio: 1.35,
                                crossAxisSpacing: 14,
                                mainAxisSpacing: 14,
                              ),
                              itemCount: filtered.length,
                              itemBuilder: (context, i) => _HoldOrderCard(
                                order: filtered[i],
                                onTap: () => _resumeOrder(context, filtered[i]),
                                onDelete: () => _confirmDelete(context, filtered[i]),
                              ),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(int count, double totalValue) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [BoxShadow(color: Color(0x08000000), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.textSecondary, AppColors.ink],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(10),
              boxShadow: [BoxShadow(color: AppColors.ink.withValues(alpha: 0.3), blurRadius: 6, offset: const Offset(0, 2))],
            ),
            child: const Icon(Icons.pause_circle_filled_rounded, color: Colors.white, size: 22),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Held Orders', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.darkBg, height: 1.1)),
                SizedBox(height: 2),
                Text('Tap a card to resume, or delete to discard', style: TextStyle(fontSize: 12, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
          // Stats
          _statChip('HELD', count.toString(), AppColors.textSecondary),
          const SizedBox(width: 8),
          _statChip('VALUE', '₹${totalValue.toStringAsFixed(0)}', AppColors.brandDark),
          const SizedBox(width: 10),
          IconButton(
            onPressed: () => context.read<OrderProvider>().loadOrders(),
            icon: const Icon(Icons.refresh_rounded, color: AppColors.textSecondary),
            tooltip: 'Refresh',
          ),
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded, color: AppColors.textSecondary),
            tooltip: 'Close',
          ),
        ],
      ),
    );
  }

  Widget _statChip(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // BUGFIX: detect rupee prefix and use the Material icon
          // (RupeeAmount) so the value doesn't render as `?` on Windows.
          value.contains('₹') || value.contains('\u20B9')
              ? RupeeAmount(
                  amount: value.replaceAll('₹', '').replaceAll('\u20B9', '').trim(),
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: color,
                )
              : Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: color, height: 1.0)),
          const SizedBox(height: 1),
          Text(label, style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w900, color: color, letterSpacing: 0.6)),
        ],
      ),
    );
  }

  Widget _buildFilterBar(int dineIn, int delivery, int pickUp) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          // Search
          Expanded(
            flex: 3,
            child: Container(
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.bg,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  const Icon(Icons.search_rounded, size: 18, color: AppColors.textTertiary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      onChanged: (v) => setState(() => _search = v),
                      decoration: const InputDecoration(
                        hintText: 'Search by table, customer or item…',
                        hintStyle: TextStyle(fontSize: 13, color: AppColors.textDisabled),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(vertical: 12),
                      ),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (_search.isNotEmpty)
                    IconButton(
                      onPressed: () => setState(() => _search = ''),
                      icon: const Icon(Icons.close_rounded, size: 16, color: AppColors.textTertiary),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          _filterChip('All', 'all', AppColors.textSecondary, Icons.apps_rounded),
          const SizedBox(width: 6),
          _filterChip('Dine In', 'dineIn', AppColors.brandDark, Icons.restaurant_rounded, count: dineIn),
          const SizedBox(width: 6),
          _filterChip('Delivery', 'delivery', AppColors.info, Icons.delivery_dining_rounded, count: delivery),
          const SizedBox(width: 6),
          _filterChip('Pick Up', 'pickUp', AppColors.warning, Icons.shopping_bag_rounded, count: pickUp),
        ],
      ),
    );
  }

  Widget _filterChip(String label, String value, Color color, IconData icon, {int? count}) {
    final active = _filter == value;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _filter = value),
        borderRadius: BorderRadius.circular(9),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            gradient: active
                ? LinearGradient(
                    colors: [color, color.withValues(alpha: 0.85)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : null,
            color: active ? null : Colors.white,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: active ? color : AppColors.border, width: 1),
            boxShadow: active ? [BoxShadow(color: color.withValues(alpha: 0.3), blurRadius: 5, offset: const Offset(0, 2))] : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: active ? Colors.white : color),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: active ? Colors.white : AppColors.darkBg)),
              if (count != null && count > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: active ? Colors.white.withValues(alpha: 0.3) : color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: active ? Colors.white : color, height: 1.0),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.textSecondary, AppColors.ink],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: AppColors.ink.withValues(alpha: 0.3), blurRadius: 20, offset: const Offset(0, 6))],
              ),
              child: const Icon(Icons.pause_circle_filled_rounded, size: 64, color: Colors.white),
            ),
            const SizedBox(height: 24),
            const Text('No Held Orders', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.darkBg)),
            const SizedBox(height: 8),
            const Text(
              'Orders placed on hold from the billing screen will appear here.\nResume them any time to keep ordering.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppColors.textTertiary, fontWeight: FontWeight.w500, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _noMatchState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.search_off_rounded, size: 56, color: AppColors.textTertiary),
            const SizedBox(height: 14),
            const Text('No held orders match your filters', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
            const SizedBox(height: 8),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => setState(() {
                  _search = '';
                  _filter = 'all';
                }),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(color: AppColors.brandDark, borderRadius: BorderRadius.circular(6)),
                  child: const Text('Clear filters', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _resumeOrder(BuildContext context, HoldOrder order) async {
    final orderProvider = context.read<OrderProvider>();
    final resumed = await orderProvider.resumeHoldOrder(order.id);
    if (resumed == null || !context.mounted) return;

    TableItem? targetTable;
    if (resumed.tableId != null) {
      final tableProvider = context.read<TableProvider>();
      for (final sec in tableProvider.sections) {
        for (final t in sec.tables) {
          if (t.id == resumed.tableId) {
            targetTable = t;
            break;
          }
        }
        if (targetTable != null) break;
      }
      targetTable ??= TableItem(
        id: resumed.tableId!,
        label: resumed.tableLabel ?? 'Table',
        section: '',
      );
    }

    CustomerDetails? custDetails;
    if ((resumed.customerName?.isNotEmpty ?? false) || (resumed.customerMobile?.isNotEmpty ?? false)) {
      custDetails = CustomerDetails(
        name: resumed.customerName ?? '',
        mobile: resumed.customerMobile ?? '',
      );
    }

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => BillingScreen(
          orderType: resumed.orderType,
          table: targetTable,
          customer: custDetails,
          resumeItems: resumed.items,
        ),
      ),
    );
  }

  void _confirmDelete(BuildContext context, HoldOrder order) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(children: const [
          Icon(Icons.delete_outline_rounded, color: AppColors.brandDark, size: 26),
          SizedBox(width: 10),
          Text('Discard this held order?'),
        ]),
        content: Text(
          'This will permanently delete the held order with ${order.items.length} item${order.items.length == 1 ? '' : 's'} worth Rs. ${order.total.toStringAsFixed(0)}. This cannot be undone.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await context.read<OrderProvider>().deleteHoldOrder(order.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(children: [
              Icon(Icons.check_circle_rounded, color: Colors.white, size: 18),
              SizedBox(width: 8),
              Text('Held order discarded'),
            ]),
            backgroundColor: AppColors.ink,
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
  }
}

class _HoldOrderCard extends StatefulWidget {
  final HoldOrder order;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  const _HoldOrderCard({required this.order, required this.onTap, required this.onDelete});

  @override
  State<_HoldOrderCard> createState() => _HoldOrderCardState();
}

class _HoldOrderCardState extends State<_HoldOrderCard> {
  bool _hover = false;
  bool _hoverDelete = false;

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final dateStr = DateFormat('dd MMM, hh:mm a').format(order.createdAt);
    final timeAgo = _timeAgo(order.createdAt);
    final typeLabel = order.orderType == OrderType.dineIn
        ? 'Dine In'
        : order.orderType == OrderType.delivery
            ? 'Delivery'
            : 'Pick Up';
    final typeColor = order.orderType == OrderType.dineIn
        ? AppColors.brandDark
        : order.orderType == OrderType.delivery
            ? AppColors.info
            : AppColors.warning;
    final typeIcon = order.orderType == OrderType.dineIn
        ? Icons.restaurant_rounded
        : order.orderType == OrderType.delivery
            ? Icons.delivery_dining_rounded
            : Icons.shopping_bag_rounded;
    final itemsSummary = order.items.take(2).map((i) => i.name).join(', ');
    final hasMore = order.items.length > 2;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Colors.white, _hover ? const Color(0xFFFFFAFA) : AppColors.surfaceAlt],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _hover ? typeColor.withValues(alpha: 0.5) : AppColors.border,
              width: _hover ? 1.5 : 1,
            ),
            boxShadow: _hover
                ? [
                    BoxShadow(
                      color: typeColor.withValues(alpha: 0.18),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 4, offset: const Offset(0, 1))],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top row: type chip + delete
              Row(
                children: [
                  // Type chip
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [typeColor, typeColor.withValues(alpha: 0.85)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(typeIcon, size: 11, color: Colors.white),
                        const SizedBox(width: 4),
                        Text(
                          typeLabel,
                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 0.3),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  // Time ago
                  Text(timeAgo, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: AppColors.textTertiary, letterSpacing: 0.2)),
                  const SizedBox(width: 4),
                  // Delete button (hover-revealed)
                  MouseRegion(
                    onEnter: (_) => setState(() => _hoverDelete = true),
                    onExit: (_) => setState(() => _hoverDelete = false),
                    child: GestureDetector(
                      onTap: widget.onDelete,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        width: 26,
                        height: 26,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: _hoverDelete
                              ? const LinearGradient(colors: [AppColors.brand, AppColors.brandDarker])
                              : null,
                          color: _hoverDelete ? null : (_hover ? AppColors.errorLight : Colors.transparent),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Icon(
                          Icons.delete_outline_rounded,
                          size: 14,
                          color: _hoverDelete ? Colors.white : AppColors.textDisabled,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Table / customer
              if (order.tableLabel != null && order.tableLabel!.isNotEmpty) ...[
                Row(children: [
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: AppColors.errorLight,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Icon(Icons.table_restaurant_rounded, size: 12, color: AppColors.brandDark),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Table ${order.tableLabel}',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.darkBg),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ]),
                const SizedBox(height: 6),
              ],
              if (order.customerName != null && order.customerName!.isNotEmpty) ...[
                Row(children: [
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: AppColors.infoLight,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Icon(Icons.person_rounded, size: 12, color: AppColors.info),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      order.customerName!,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ]),
                const SizedBox(height: 6),
              ],
              // Items summary
              Expanded(
                child: Text(
                  '$itemsSummary${hasMore ? ' +${order.items.length - 2} more' : ''}',
                  style: const TextStyle(fontSize: 11, color: AppColors.textSecondary, height: 1.3, fontWeight: FontWeight.w500),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // Items count + total
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.bg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${order.items.length} item${order.items.length == 1 ? '' : 's'}',
                      style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppColors.textSecondary, letterSpacing: 0.2),
                    ),
                  ),
                  const Spacer(),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('TOTAL', style: TextStyle(fontSize: 8, fontWeight: FontWeight.w900, color: AppColors.textTertiary, letterSpacing: 0.8)),
                      RupeeAmount(
                        amount: order.total.toStringAsFixed(0),
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: AppColors.brandDark,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 4),
              // Bottom hint
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: typeColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    Icon(Icons.play_circle_outline_rounded, size: 12, color: typeColor),
                    const SizedBox(width: 5),
                    Text(
                      'Tap to resume',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: typeColor, letterSpacing: 0.2),
                    ),
                    const Spacer(),
                    Text(
                      dateStr,
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: typeColor.withValues(alpha: 0.7)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _timeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return DateFormat('dd MMM').format(dt);
  }
}
