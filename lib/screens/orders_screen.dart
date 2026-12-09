import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../data/database_helper.dart';
import '../models/order_model.dart';
import '../providers/order_provider.dart';
import '../providers/table_provider.dart';
import '../utils/print_service.dart';
import '../theme/design_system.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    // User preference: default to Pick Up (index 2). Matches the
    // home-screen Orders / Recent panels so all 3 places show the
    // same first tab when the cashier opens them.
    _tabController = TabController(length: 4, vsync: this, initialIndex: 2);
    Future.microtask(() => context.read<OrderProvider>().loadOrders());
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          _buildHeader(),
          Expanded(
            child: Consumer<OrderProvider>(
              builder: (context, provider, _) {
                return TabBarView(
                  controller: _tabController,
                  children: [
                    _buildOrderList(provider, OrderType.dineIn),
                    _buildOrderList(provider, OrderType.delivery),
                    _buildOrderList(provider, OrderType.pickUp),
                    _buildKOTList(),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: AppShadows.sm,
      ),
      child: Column(children: [
        // Top bar
        Container(
          height: 60,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(children: [
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: InkWell(
                onTap: () => Navigator.pop(context),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.arrow_back, size: 18, color: AppColors.textPrimary),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.tune, size: 20, color: AppColors.primary),
            ),
            const SizedBox(width: 12),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('Operations', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                Text('Active orders, completed orders, and KOTs', style: TextStyle(fontSize: 11, color: AppColors.textTertiary)),
              ],
            ),
            const Spacer(),
            // Refresh
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: InkWell(
                onTap: () => context.read<OrderProvider>().loadOrders(),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.refresh, size: 16, color: AppColors.textSecondary),
                    SizedBox(width: 6),
                    Text('Refresh', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
                  ]),
                ),
              ),
            ),
          ]),
        ),
        // Tabs
        Container(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.borderLight)),
          ),
          child: TabBar(
            controller: _tabController,
            indicatorColor: AppColors.primary,
            indicatorWeight: 2.5,
            indicatorSize: TabBarIndicatorSize.label,
            labelColor: AppColors.primary,
            unselectedLabelColor: AppColors.textTertiary,
            labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            unselectedLabelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            dividerColor: Colors.transparent,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            tabs: const [
              Tab(height: 46, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.restaurant_menu, size: 16), SizedBox(width: 8), Text('Dine In')])),
              Tab(height: 46, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.delivery_dining, size: 16), SizedBox(width: 8), Text('Delivery')])),
              Tab(height: 46, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.shopping_bag_outlined, size: 16), SizedBox(width: 8), Text('Pick Up')])),
              Tab(height: 46, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.receipt_outlined, size: 16), SizedBox(width: 8), Text('KOTs')])),
            ],
          ),
        ),
      ]),
    );
  }

  ({Color color, Color bg, IconData icon, String label}) _typeData(OrderType type) {
    switch (type) {
      case OrderType.dineIn:
        return (color: AppColors.primary, bg: AppColors.primaryLight, icon: Icons.restaurant_menu, label: 'Dine In');
      case OrderType.delivery:
        return (color: AppColors.info, bg: AppColors.infoLight, icon: Icons.delivery_dining, label: 'Delivery');
      case OrderType.pickUp:
        return (color: AppColors.warning, bg: AppColors.warningLight, icon: Icons.shopping_bag_outlined, label: 'Pick Up');
    }
  }

  Widget _buildOrderList(OrderProvider provider, OrderType type) {
    final active = provider.activeOrders.where((o) => o.type == type).toList();
    final completed = provider.completedOrders.where((o) => o.type == type).toList();
    final allOrders = [...active, ...completed];
    final totalRevenue = allOrders.fold<double>(0, (s, o) => s + o.total);
    final typeData = _typeData(type);

    if (allOrders.isEmpty) {
      return _emptyState('No ${typeData.label} Orders', 'Orders will appear here once placed', typeData.icon);
    }

    return FutureBuilder<Map<String, int>>(
      future: _loadKotNumbers(allOrders.map((o) => o.id).toList()),
      builder: (context, snapshot) {
        final kotMap = snapshot.data ?? {};
        return Column(
          children: [
            // Summary card
            Container(
              margin: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
                boxShadow: AppShadows.sm,
              ),
              child: Row(children: [
                _summaryTile('${active.length}', 'Active', AppColors.warning, Icons.local_fire_department_outlined),
                _vDivider(),
                _summaryTile('${completed.length}', 'Completed', AppColors.success, Icons.check_circle_outline),
                _vDivider(),
                _summaryTile('${allOrders.length}', 'Total', AppColors.info, Icons.receipt_long_outlined),
                _vDivider(),
                _summaryTile('\u20B9${totalRevenue.toStringAsFixed(0)}', 'Revenue', AppColors.primary, Icons.currency_rupee),
              ]),
            ),
            // Orders list
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(20),
                itemCount: allOrders.length,
                itemBuilder: (context, index) {
                  final order = allOrders[index];
                  final isActive = active.contains(order);
                  final kotNumber = kotMap[order.id];
                  return _buildOrderCard(order, index + 1, isActive, typeData, kotNumber: kotNumber);
                },
              ),
            ),
          ],
        );
      },
    );
  }

  /// Returns a map of orderId → latest KOT number for those orders.
  Future<Map<String, int>> _loadKotNumbers(List<String> orderIds) async {
    if (orderIds.isEmpty) return {};
    final db = await DatabaseHelper.database;
    final placeholders = orderIds.map((_) => '?').join(',');
    final rows = await db.rawQuery(
      'SELECT order_id, MAX(kot_number) as kot_number FROM kots WHERE order_id IN ($placeholders) GROUP BY order_id',
      orderIds,
    );
    return {for (final r in rows) r['order_id'] as String: (r['kot_number'] as int? ?? 0)};
  }

  Widget _summaryTile(String value, String label, Color color, IconData icon) {
    return Expanded(
      child: Row(children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
          child: Icon(icon, size: 16, color: color),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // BUGFIX: detect rupee prefix and use Material icon
            // (RupeeAmount) so it doesn't render as `?` on Windows.
            value.contains('\u20B9')
                ? RupeeAmount(
                    amount: value.replaceAll('\u20B9', '').trim(),
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  )
                : Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary), maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(label, style: const TextStyle(fontSize: 10, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
          ]),
        ),
      ]),
    );
  }

  Widget _vDivider() {
    return Container(width: 1, height: 32, color: AppColors.borderLight, margin: const EdgeInsets.symmetric(horizontal: 14));
  }

  Widget _buildOrderCard(Order order, int sno, bool isActive, ({Color color, Color bg, IconData icon, String label}) typeData, {int? kotNumber}) {
    final dateStr = DateFormat('dd MMM, hh:mm a').format(order.createdAt);
    final statusColor = isActive ? AppColors.warning : AppColors.success;
    final statusBg = isActive ? AppColors.warningLight : AppColors.successLight;
    final statusLabel = isActive ? 'ACTIVE' : 'COMPLETED';
    final tableOrCustomer = order.tableLabel ?? (order.customer?.name.isNotEmpty == true ? order.customer!.name : 'Walk-in');

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: InkWell(
        onTap: () => _showOrderDetails(order),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
            boxShadow: AppShadows.sm,
          ),
          child: Row(children: [
            // Order # badge
            Container(
              width: 44, height: 44,
              decoration: BoxDecoration(
                color: typeData.bg,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(typeData.icon, size: 14, color: typeData.color),
                  const SizedBox(height: 1),
                  Text('#$sno', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: typeData.color)),
                ],
              ),
            ),
            const SizedBox(width: 14),
            // Main info
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text(tableOrCustomer, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: typeData.bg, borderRadius: BorderRadius.circular(4)),
                    child: Text(typeData.label, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: typeData.color)),
                  ),
                  if (kotNumber != null && kotNumber > 0) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.warningLight,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.receipt_outlined, size: 9, color: AppColors.warning),
                        const SizedBox(width: 3),
                        Text('KOT #$kotNumber', style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: AppColors.warning)),
                      ]),
                    ),
                  ],
                ]),
                const SizedBox(height: 4),
                Row(children: [
                  const Icon(Icons.access_time, size: 11, color: AppColors.textTertiary),
                  const SizedBox(width: 4),
                  Text(dateStr, style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                  const SizedBox(width: 12),
                  Container(width: 3, height: 3, decoration: const BoxDecoration(color: AppColors.textTertiary, shape: BoxShape.circle)),
                  const SizedBox(width: 12),
                  Text('${order.items.length} items', style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                ]),
              ]),
            ),
            // Status + amount
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              RupeeAmount(
                amount: order.total.toStringAsFixed(0),
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(color: statusBg, borderRadius: BorderRadius.circular(4)),
                child: Text(statusLabel, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: statusColor, letterSpacing: 0.5)),
              ),
            ]),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right, size: 16, color: AppColors.textTertiary),
          ]),
        ),
      ),
    );
  }

  Widget _buildKOTList() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _loadKOTs(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator(color: AppColors.primary));
        if (snapshot.data!.isEmpty) return _emptyState('No KOTs Yet', 'Kitchen Order Tickets will appear here', Icons.receipt_outlined);

        final kots = snapshot.data!;
        return ListView.builder(
          padding: const EdgeInsets.all(20),
          itemCount: kots.length,
          itemBuilder: (context, index) {
            final kot = kots[index];
            final dateStr = DateFormat('dd MMM, hh:mm a').format(DateTime.parse(kot['created_at'] as String));
            final orderType = kot['order_type'] as String? ?? 'dineIn';
            final tableLabel = kot['table_label'] as String?;

            // Order type label + colors
            String typeLabel;
            Color typeColor;
            Color typeBg;
            IconData typeIcon;
            switch (orderType) {
              case 'delivery':
                typeLabel = 'Delivery'; typeColor = AppColors.info; typeBg = AppColors.infoLight; typeIcon = Icons.delivery_dining;
              case 'pickUp':
                typeLabel = 'Pick Up'; typeColor = AppColors.warning; typeBg = AppColors.warningLight; typeIcon = Icons.shopping_bag_outlined;
              default:
                typeLabel = tableLabel != null ? 'Table $tableLabel' : 'Dine In';
                typeColor = AppColors.primary; typeBg = AppColors.primaryLight; typeIcon = Icons.restaurant_menu;
            }

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(children: [
                // KOT badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: AppColors.warningLight, borderRadius: BorderRadius.circular(8)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.restaurant_menu, size: 13, color: AppColors.warning),
                    const SizedBox(width: 6),
                    Text('KOT #${kot['kot_number']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.warning)),
                  ]),
                ),
                const SizedBox(width: 12),
                // Order type badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: typeBg, borderRadius: BorderRadius.circular(6)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(typeIcon, size: 11, color: typeColor),
                    const SizedBox(width: 4),
                    Text(typeLabel, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: typeColor)),
                  ]),
                ),
                const SizedBox(width: 10),
                // Date
                Expanded(
                  child: Text(dateStr, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w500)),
                ),
                // Item count
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(10)),
                  child: Text('${kot['item_count']} items', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.info)),
                ),
                const SizedBox(width: 8),
                // Print button
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: InkWell(
                    onTap: () => _reprintKOT(kot),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.primaryLight,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                      ),
                      child: const Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.print_outlined, size: 13, color: AppColors.primary),
                        SizedBox(width: 4),
                        Text('Print', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.primary)),
                      ]),
                    ),
                  ),
                ),
              ]),
            );
          },
        );
      },
    );
  }

  Future<void> _reprintKOT(Map<String, dynamic> kot) async {
    final kotId = kot['id'];
    final db = await DatabaseHelper.database;
    final kotItems = await db.query('kot_items', where: "kot_id = ?", whereArgs: [kotId]);
    if (kotItems.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No items found for this KOT'),
          backgroundColor: AppColors.warning,
          behavior: SnackBarBehavior.floating,
        ));
      }
      return;
    }

    final printService = PrintService();
    await printService.loadSettings();
    if (printService.kotPrinter.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No KOT printer configured'),
          backgroundColor: AppColors.warning,
          behavior: SnackBarBehavior.floating,
        ));
      }
      return;
    }

    final orderId = kot['order_id'] as String?;
    String? orderNote;
    String? customerName;
    String? customerMobile;
    String? captainName;
    if (orderId != null) {
      final orderRow = await db.query('orders', where: "id = ?", whereArgs: [orderId]);
      if (orderRow.isNotEmpty) {
        orderNote = orderRow.first['order_note'] as String?;
        customerName = orderRow.first['customer_name'] as String?;
        customerMobile = orderRow.first['customer_mobile'] as String?;
        captainName = orderRow.first['captain_name'] as String?;
      }
    }

    final items = kotItems.map<Map<String, dynamic>>((i) => {
      'name': i['item_name'] as String,
      'quantity': (i['quantity'] as num).toInt(),
      'note': (i['note'] as String?) ?? '',
    }).toList();

    final printed = await printService.printKOT(
      kotNumber: kot['kot_number'] as int,
      orderType: kot['order_type'] as String? ?? 'dineIn',
      tableLabel: kot['table_label'] as String?,
      captainName: captainName,
      customerName: customerName,
      customerMobile: customerMobile,
      items: items,
      orderNote: orderNote,
    );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(printed ? 'KOT #${kot['kot_number']} reprinted' : 'Print failed — check printer'),
        backgroundColor: printed ? AppColors.success : AppColors.primary,
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  Future<List<Map<String, dynamic>>> _loadKOTs() async {
    final db = await DatabaseHelper.database;
    return await db.rawQuery('''
      SELECT k.id, k.kot_number, k.created_at, k.order_id,
             COUNT(ki.id) as item_count,
             o.order_type, o.table_label
      FROM kots k
      LEFT JOIN kot_items ki ON ki.kot_id = k.id
      LEFT JOIN orders o ON o.id = k.order_id
      GROUP BY k.id
      ORDER BY k.created_at DESC
      LIMIT 50
    ''');
  }

  void _showOrderDetails(Order order) async {
    final db = await DatabaseHelper.database;
    final itemRows = await db.query('order_items', where: "order_id = ?", whereArgs: [order.id]);
    final items = itemRows.map((i) => OrderItem(
      id: i['item_id'] as String,
      name: i['item_name'] as String,
      price: (i['price'] as num).toDouble(),
      quantity: (i['quantity'] as num).toDouble(),
      isParcel: (i['is_parcel'] as int? ?? 0) == 1,
    )).toList();
    final total = items.fold<double>(0, (sum, item) => sum + item.total);

    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: Container(
          width: 460,
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(8)),
                  child: const Icon(Icons.receipt_long, size: 18, color: AppColors.primary),
                ),
                const SizedBox(width: 12),
                const Text('Order Details', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const Spacer(),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: InkWell(
                    onTap: () => Navigator.pop(ctx),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(color: AppColors.surfaceAlt, borderRadius: BorderRadius.circular(6)),
                      child: const Icon(Icons.close, size: 18, color: AppColors.textSecondary),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.bg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.borderLight),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _detailRow(Icons.calendar_today, 'Date', DateFormat('dd MMM yyyy, hh:mm a').format(order.createdAt)),
                  if (order.tableLabel != null) _detailRow(Icons.table_restaurant, 'Table', order.tableLabel!),
                  if (order.customer?.name.isNotEmpty == true)
                    _detailRow(Icons.person_outline, 'Customer', '${order.customer!.name}${order.customer!.mobile.isNotEmpty ? '  •  ${order.customer!.mobile}' : ''}'),
                  _detailRow(Icons.payment, 'Payment', order.paymentMethod.name.toUpperCase()),
                ]),
              ),
              const SizedBox(height: 16),
              const Text('Items', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: SingleChildScrollView(
                  child: Column(children: items.map((item) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(children: [
                      Expanded(child: Text(item.name, style: const TextStyle(fontSize: 13))),
                      if (item.isParcel) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(color: AppColors.warningLight, borderRadius: BorderRadius.circular(8)),
                          child: const Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.shopping_bag_outlined, size: 10, color: AppColors.warningDark),
                            SizedBox(width: 3),
                            Text('Parcel', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.warningDark)),
                          ]),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                        decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(8)),
                        child: Text('x${item.quantity}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.info)),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 70,
                        child: RupeeAmount(
                          amount: item.total.toStringAsFixed(0),
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          textAlign: TextAlign.right,
                        ),
                      ),
                    ]),
                  )).toList()),
                ),
              ),
              const Divider(height: 24),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(8)),
                child: Row(children: [
                  const Text('Grand Total', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.success)),
                  const Spacer(),
                  RupeeAmount(
                    amount: total.toStringAsFixed(0),
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.success,
                  ),
                ]),
              ),
              const SizedBox(height: 16),
              // ─── Actions ───
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        side: const BorderSide(color: AppColors.border),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      child: const Text('Close', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                    ),
                  ),
                  if (order.id.isNotEmpty && order.items.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: _SettleButton(order: order, onSettled: () {
                        Navigator.pop(ctx);
                        context.read<OrderProvider>().loadOrders();
                      }),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Icon(icon, size: 13, color: AppColors.textTertiary),
        const SizedBox(width: 8),
        SizedBox(
          width: 80,
          child: Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
        ),
        Expanded(
          child: Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
        ),
      ]),
    );
  }

  Widget _emptyState(String title, String subtitle, IconData icon) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: const BoxDecoration(color: AppColors.surfaceAlt, shape: BoxShape.circle),
            child: Icon(icon, size: 40, color: AppColors.textTertiary),
          ),
          const SizedBox(height: 16),
          Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          Text(subtitle, style: const TextStyle(fontSize: 12, color: AppColors.textTertiary)),
        ],
      ),
    );
  }
}

// ─── Settle button (stateful so it can show a payment method picker) ───
class _SettleButton extends StatelessWidget {
  final Order order;
  final VoidCallback onSettled;
  const _SettleButton({required this.order, required this.onSettled});

  @override
  Widget build(BuildContext context) {
    return ElevatedButton.icon(
      onPressed: () => _pickPaymentAndSettle(context),
      icon: const Icon(Icons.check_circle_outline, size: 16, color: Colors.white),
      label: const Text('Settle', style: TextStyle(fontSize: 13, color: Colors.white, fontWeight: FontWeight.w700)),
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.success,
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        elevation: 0,
      ),
    );
  }

  void _pickPaymentAndSettle(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: const Text('Settle Order', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Select payment method:', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          _payRow(ctx, context, 'Cash', Icons.payments_outlined, PaymentMethod.cash, AppColors.success),
          const SizedBox(height: 8),
          _payRow(ctx, context, 'Card', Icons.credit_card_outlined, PaymentMethod.card, AppColors.info),
          const SizedBox(height: 8),
          _payRow(ctx, context, 'Due', Icons.schedule_outlined, PaymentMethod.due, AppColors.warningDark),
          const SizedBox(height: 8),
          _payRow(ctx, context, 'Other', Icons.more_horiz, PaymentMethod.other, AppColors.textTertiary),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ],
      ),
    );
  }

  Widget _payRow(BuildContext dialogCtx, BuildContext pageCtx, String label, IconData icon, PaymentMethod method, Color color) {
    return InkWell(
      onTap: () async {
        Navigator.pop(dialogCtx);
        final orderProvider = pageCtx.read<OrderProvider>();
        final tableProvider = pageCtx.read<TableProvider>();
        if (order.tableId != null) {
          // Settle the whole table as one bill and clear it.
          await orderProvider.settleTable(order.tableId!, method.name);
          await tableProvider.loadTables();
        } else {
          await orderProvider.completeOrder(order.id, method);
        }
        onSettled();
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 12),
          Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color)),
          const Spacer(),
          Icon(Icons.chevron_right, size: 16, color: color.withValues(alpha: 0.5)),
        ]),
      ),
    );
  }
}
