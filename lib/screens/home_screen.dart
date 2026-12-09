import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../components/ds_components.dart';
import '../components/error_boundary.dart';
import '../data/database_helper.dart';
import '../models/order_model.dart';
import '../models/table_model.dart';
import '../providers/order_provider.dart';
import '../providers/table_provider.dart';
import '../theme/design_system.dart';
import '../utils/error_reporter.dart';
import '../utils/print_service.dart';
import '../utils/structured_log.dart';
import '../widgets/sidebar.dart';
import '../widgets/table_card.dart';
import '../widgets/top_navbar.dart';
import 'billing_screen.dart';
import 'orders_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _showSidebar = false;
  bool _showOrdersPanel = false;
  bool _showHoldPanel = false;
  bool _showRecentPanel = false;
  // Debounced auto-refresh: every 5s we re-pull tables + orders so the cashier
  // sees the captain's new orders without a manual refresh. We also cancel the
  // previous reload if one is already in flight, so the DB never gets slammed
  // by stacked loadOrders() calls (which used to cause "database is locked").
  Timer? _refreshTimer;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _refreshTimer = Timer.periodic(const Duration(seconds: 5), (_) => _autoRefresh());
  }

  Future<void> _autoRefresh() async {
    if (!mounted) return;
    if (_showSidebar) return;        // don't fight the sidebar overlay
    if (_refreshing) return;         // skip if a previous refresh is still running
    _refreshing = true;
    try {
      final tableProvider = context.read<TableProvider>();
      final orderProvider = context.read<OrderProvider>();
      // Run in parallel — saves wall-clock time and one extra context.read
      await Future.wait([
        tableProvider.loadTables(),
        orderProvider.loadOrders(),
      ]);
    } catch (e) {
      debugPrint('Home auto-refresh failed: $e');
    } finally {
      _refreshing = false;
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    super.dispose();
  }

  void _openBillingScreen({OrderType type = OrderType.dineIn, TableItem? table}) {
    final tableProvider = context.read<TableProvider>();
    final orderProvider = context.read<OrderProvider>();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BillingScreen(
          orderType: type,
          table: table,
        ),
      ),
    ).then((result) {
      if (mounted) {
        tableProvider.loadTables();
        orderProvider.loadOrders();
        _handleBillingResult(result);
      }
    });
  }

  void _handleBillingResult(dynamic result) {
    if (result == 'openOrders') {
      setState(() { _showOrdersPanel = true; _showHoldPanel = false; _showRecentPanel = false; });
    } else if (result == 'openRecent') {
      setState(() { _showRecentPanel = true; _showOrdersPanel = false; _showHoldPanel = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    final double navScale = w >= 1900 ? 1.30 : w >= 1600 ? 1.18 : w >= 1366 ? 1.08 : 1.0;
    final double navH = 56 * navScale;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final shouldExit = await DSConfirmDialog.show(
          context,
          title: 'Exit Renzo POS?',
          message: 'Are you sure you want to close the application?',
          confirmLabel: 'Exit',
          cancelLabel: 'Cancel',
          confirmVariant: DSButtonVariant.danger,
          icon: Icons.power_settings_new_rounded,
        );
        if (shouldExit && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        body: Stack(
        children: [
          Column(
            children: [
              TopNavBar(
                activePanel: _showSidebar
                    ? 'sidebar'
                    : (_showOrdersPanel
                        ? 'orders'
                        : (_showRecentPanel
                            ? 'recent'
                            : (_showHoldPanel ? 'hold' : null))),
                holdCount: context.watch<OrderProvider>().holdOrders.length,
                onMenuTap: () => setState(() => _showSidebar = !_showSidebar),
                onNewOrder: () => setState(() {
                  _showOrdersPanel = false;
                  _showHoldPanel = false;
                  _showRecentPanel = false;
                  _showSidebar = false;
                }),
                onOrdersTap: () => setState(() {
                  _showOrdersPanel = !_showOrdersPanel;
                  _showHoldPanel = false;
                  _showRecentPanel = false;
                }),
                onRecentTap: () => setState(() {
                  _showRecentPanel = !_showRecentPanel;
                  _showOrdersPanel = false;
                  _showHoldPanel = false;
                }),
                onHoldTap: () => setState(() {
                  _showHoldPanel = !_showHoldPanel;
                  _showOrdersPanel = false;
                  _showRecentPanel = false;
                }),
              ),
              Expanded(child: ErrorBoundary(label: 'Table View', child: _buildTableView())),
            ],
          ),
          // Orders right panel
          // BUGFIX: was `Positioned.fill` which covers the ENTIRE screen
          // — including the top navbar. The full-screen overlay caught
          // taps on the Orders/Recent/Hold navbar buttons BEFORE they
          // could reach the InkWell below, so clicking the same button
          // twice in a row (e.g. Recent open → click Orders) would
          // close Recent on the first click (overlay fires) and then
          // the InkWell would re-toggle Orders, but in some frames the
          // order was inconsistent and the cashier saw the panel flicker
          // and had to click Orders twice. Now the overlay starts BELOW
          // the navbar so navbar buttons always fire cleanly, and
          // tapping anywhere else in the main view closes the panel.
          if (_showOrdersPanel || _showHoldPanel || _showRecentPanel)
            Positioned(
              top: navH,
              left: 0,
              right: 0,
              bottom: 0,
              child: GestureDetector(
                onTap: () => setState(() {
                  _showOrdersPanel = false;
                  _showHoldPanel = false;
                  _showRecentPanel = false;
                }),
                behavior: HitTestBehavior.translucent,
                child: Container(),
              ),
            ),
          if (_showOrdersPanel)
            Positioned(
              top: navH,
              right: 0,
              bottom: 0,
              width: 560,
              child: _buildOrdersPanel(),
            ),
          // Hold orders right panel
          if (_showHoldPanel)
            Positioned(
              top: navH,
              right: 0,
              bottom: 0,
              width: 480,
              child: _buildHoldPanel(),
            ),
          // Recent orders right panel
          if (_showRecentPanel)
            Positioned(
              top: navH,
              right: 0,
              bottom: 0,
              width: 560,
              child: _buildRecentPanel(),
            ),
          // Sidebar overlay
          if (_showSidebar) ...[
            GestureDetector(
              onTap: () => setState(() => _showSidebar = false),
              child: Container(color: Colors.black38),
            ),
            AppSidebar(onClose: () => setState(() => _showSidebar = false)),
          ],
        ],
      ),
    ),
    );
  }

  Widget _buildTableView() {
    final w = MediaQuery.of(context).size.width;
    final double scale = w >= 1900 ? 1.30 : w >= 1600 ? 1.18 : w >= 1366 ? 1.08 : 1.0;
    return Column(
      children: [
        // Table View header
        Container(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.xl * scale, vertical: 10 * scale),
          color: AppColors.surface,
          child: Row(
            children: [
              Text('Table View', style: TextStyle(fontSize: 18 * scale, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
              const Spacer(),
              _AnimatedRefreshButton(onTap: () => context.read<TableProvider>().loadTables()),
              SizedBox(width: 10 * scale),
              _buildActionButton('Add Table', AppColors.brand, onTap: () => _showAddTableDialog(), scale: scale),
              SizedBox(width: 10 * scale),
              _buildActionButton('Delivery', AppColors.brand, onTap: () => _openBillingScreen(type: OrderType.delivery), scale: scale),
              SizedBox(width: 10 * scale),
              _buildActionButton('Pick Up', AppColors.info, onTap: () => _openBillingScreen(type: OrderType.pickUp), scale: scale),
            ],
          ),
        ),
        // Contactless + Legend bar
        Container(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.xl * scale, vertical: 8 * scale),
          color: AppColors.surface,
          child: Row(
            children: [
              // Contactless button
              Container(
                padding: EdgeInsets.symmetric(horizontal: 14 * scale, vertical: 7 * scale),
                decoration: BoxDecoration(
                  color: AppColors.success,
                  borderRadius: BorderRadius.circular(AppRadius.full),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add, color: Colors.white, size: 15 * scale),
                    SizedBox(width: 5 * scale),
                    Text('Contactless', style: TextStyle(color: Colors.white, fontSize: 12 * scale, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              const Spacer(),
              Container(
                padding: EdgeInsets.symmetric(horizontal: AppSpacing.md * scale, vertical: 6 * scale),
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.border),
                  borderRadius: BorderRadius.circular(AppRadius.full),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle, size: 9 * scale, color: AppColors.textDisabled),
                    SizedBox(width: 5 * scale),
                    Text('Move KOT / Items', style: TextStyle(fontSize: 11 * scale, color: AppColors.textSecondary)),
                  ],
                ),
              ),
              SizedBox(width: 20 * scale),
              // Legend — color-coded chips
              _buildLegend(Colors.white, 'Blank Table', scale),
              _buildLegend(AppColors.info, 'Running Table', scale),
              _buildLegend(AppColors.successLight, 'Printed Table', scale),
              _buildLegend(AppColors.textDisabled, 'Paid Table', scale),
              _buildLegend(AppColors.warning, 'Running KOT Table', scale),
            ],
          ),
        ),
        const Divider(height: 1, color: AppColors.divider),
        // Table sections
        Expanded(
          child: Container(
            color: AppColors.surface,
            child: Consumer<TableProvider>(
              builder: (context, tableProvider, _) {
                final sections = tableProvider.sections;
                if (sections.isEmpty) {
                  return DSEmptyState(
                    icon: Icons.table_restaurant_outlined,
                    title: 'No Tables Added Yet',
                    message: 'Add tables to start taking dine-in orders.\nYou can still use Delivery & Pick Up without tables.',
                    actionLabel: 'Add Tables Now',
                    actionIcon: Icons.add_rounded,
                    onAction: _showAddTableDialog,
                    color: AppColors.warning,
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  itemCount: sections.length,
                  itemBuilder: (context, index) {
                    return _buildTableSection(sections[index]);
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActionButton(String label, Color color, {VoidCallback? onTap, double scale = 1.0}) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(5),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 18 * scale, vertical: 9 * scale),
          child: Text(
            label,
            style: TextStyle(
              color: Colors.white,
              fontSize: 13 * scale,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLegend(Color color, String label, [double scale = 1.0]) {
    return Padding(
      padding: EdgeInsets.only(left: AppSpacing.md + 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 11 * scale,
            height: 11 * scale,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: AppColors.textDisabled, width: 0.8)),
          ),
          SizedBox(width: 5 * scale),
          Text(label, style: TextStyle(fontSize: 11 * scale, color: AppColors.textSecondary, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  Widget _buildTableSection(TableSection section) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(section.name, style: AppTypography.h4),
          const SizedBox(height: AppSpacing.md + 2),
          LayoutBuilder(
            builder: (context, constraints) {
              const spacing = 14.0;
              final width = constraints.maxWidth;
              // Aim for ~130px cards, then expand each to fill the row evenly.
              const target = 132.0;
              final cols = ((width + spacing) / (target + spacing)).floor().clamp(1, 12);
              final size = ((width - spacing * (cols - 1)) / cols).clamp(110.0, 165.0);
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: section.tables.map((table) {
                  return TableCard(
                    table: table,
                    size: size,
                    onTap: () => _openBillingScreen(
                      type: OrderType.dineIn,
                      table: table,
                    ),
                    onViewOrder: () => _viewTableOrder(table),
                    onPrintBill: () => _printBill(table),
                    onSettle: () => _showSettleDialog(table),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  void _viewTableOrder(TableItem table) async {
    final orderProvider = context.read<OrderProvider>();
    final tableProvider = context.read<TableProvider>();
    // BUGFIX: was N+1 — fetched items one order at a time. For a table with
    // 5 KOTs that was 6 queries. Now: 1 query for orders, 1 query for items
    // via JOIN.
    final db = await DatabaseHelper.database;
    final rows = await db.rawQuery('''
      SELECT o.id as order_id, o.customer_name, o.customer_mobile, o.customer_address,
             o.customer_locality, o.captain_name, o.order_note,
             oi.id as item_row_id, oi.item_id, oi.item_name, oi.price, oi.quantity,
             oi.is_parcel, oi.note as item_note
      FROM orders o
      LEFT JOIN order_items oi ON oi.order_id = o.id
      WHERE o.table_id = ? AND o.status = 'active'
      ORDER BY o.created_at ASC
    ''', [table.id]);

    if (rows.isEmpty || rows.first['order_id'] == null) {
      if (!mounted) return;
      _openBillingScreen(type: OrderType.dineIn, table: table);
      return;
    }

    // Group items by order_id
    final orderMap = <String, List<OrderItem>>{};
    String? custName, custMobile, custAddress, custLocality, captainName, orderNote;
    for (final row in rows) {
      final oid = row['order_id'] as String;
      custName ??= ((row['customer_name'] as String?)?.isNotEmpty == true) ? row['customer_name'] as String : null;
      custMobile ??= ((row['customer_mobile'] as String?)?.isNotEmpty == true) ? row['customer_mobile'] as String : null;
      custAddress ??= ((row['customer_address'] as String?)?.isNotEmpty == true) ? row['customer_address'] as String : null;
      custLocality ??= ((row['customer_locality'] as String?)?.isNotEmpty == true) ? row['customer_locality'] as String : null;
      captainName ??= ((row['captain_name'] as String?)?.isNotEmpty == true) ? row['captain_name'] as String : null;
      orderNote ??= ((row['order_note'] as String?)?.isNotEmpty == true) ? row['order_note'] as String : null;
      if (row['item_row_id'] != null) {
        orderMap.putIfAbsent(oid, () => []).add(OrderItem(
          id: row['item_id'] as String,
          name: row['item_name'] as String,
          price: (row['price'] as num).toDouble(),
          quantity: (row['quantity'] as num).toDouble(),
          isParcel: (row['is_parcel'] as int? ?? 0) == 1,
          note: (row['item_note'] as String?) ?? '',
        ));
      }
    }
    final allItems = orderMap.values.expand((i) => i).toList();

    final customer = (custName != null || custMobile != null)
        ? CustomerDetails(name: custName ?? '', mobile: custMobile ?? '', address: custAddress ?? '', locality: custLocality ?? '')
        : null;

    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BillingScreen(
          orderType: OrderType.dineIn,
          table: table,
          resumeItems: allItems,
          customer: customer,
          captainName: captainName,
          orderNote: orderNote,
        ),
      ),
    ).then((result) {
      if (mounted) {
        tableProvider.loadTables();
        orderProvider.loadOrders();
        _handleBillingResult(result);
      }
    });
  }

  void _printBill(TableItem table) async {
    final orderProvider = context.read<OrderProvider>();

    // Load restaurant name from settings
    final printService = PrintService();
    await printService.loadSettings(force: true);
    final restaurantName = printService.restaurantName.isNotEmpty ? printService.restaurantName : 'Renzo Restaurant';
    final restaurantPhone = printService.restaurantPhone;
    final restaurantAddress = printService.restaurantAddress;

    // BUGFIX: was N+1 — fetched order_items once per order. Now one JOIN.
    final db = await DatabaseHelper.database;
    final rows = await db.rawQuery('''
      SELECT oi.item_name, oi.price, oi.quantity
      FROM order_items oi
      JOIN orders o ON o.id = oi.order_id
      WHERE o.table_id = ? AND o.status IN ('active', 'printed')
    ''', [table.id]);

    final mergedMap = <String, Map<String, dynamic>>{};
    final mergedOrder = <String>[];
    double mergedTotal = 0;
    for (final i in rows) {
      final name = i['item_name'] as String;
      final price = (i['price'] as num).toDouble();
      final qty = (i['quantity'] as num).toDouble();
      final key = '$name|$price';
      if (mergedMap.containsKey(key)) {
        mergedMap[key]!['quantity'] = (mergedMap[key]!['quantity'] as double) + qty;
      } else {
        mergedMap[key] = {'name': name, 'quantity': qty, 'price': price};
        mergedOrder.add(key);
      }
      mergedTotal += price * qty;
    }
    final allItems = mergedOrder.map((k) => mergedMap[k]!).toList();

    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Print Bill', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        content: SizedBox(
          width: 350,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Text(restaurantName.toUpperCase(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
              if (restaurantAddress.isNotEmpty)
                Center(child: Text(restaurantAddress, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary))),
              if (restaurantPhone.isNotEmpty)
                Center(child: Text('Mo: $restaurantPhone', style: const TextStyle(fontSize: 11, color: AppColors.textSecondary))),
              const Center(child: Text('-------------------------------', style: TextStyle(color: AppColors.textTertiary))),
              const SizedBox(height: 8),
              Text('Table: ${table.label} (${table.section})', style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 8),
              const Divider(),
              // Items list — merged from all orders
              if (allItems.isNotEmpty) ...[
                const Row(
                  children: [
                    Expanded(flex: 4, child: Text('Item', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
                    SizedBox(width: 40, child: Text('Qty', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
                    SizedBox(width: 60, child: Text('Amt', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
                  ],
                ),
                const SizedBox(height: 4),
                ...allItems.map((item) {
                  final qty = (item['quantity'] as num).toDouble();
                  final price = (item['price'] as num).toDouble();
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Expanded(flex: 4, child: Text(item['name'] as String, style: const TextStyle(fontSize: 12))),
                        SizedBox(width: 40, child: Text(qty % 1 == 0 ? qty.toInt().toString() : qty.toString(), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))),
                        SizedBox(width: 60, child: RupeeAmount(amount: (price * qty).toStringAsFixed(0), fontSize: 12, fontWeight: FontWeight.w600, textAlign: TextAlign.right)),
                      ],
                    ),
                  );
                }),
              ] else
                const Text('No items found', style: TextStyle(color: AppColors.textTertiary)),
              const Divider(),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Total:', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  RupeeAmount(amount: mergedTotal.toStringAsFixed(2), fontSize: 15, fontWeight: FontWeight.w700),
                ],
              ),
              const Divider(),
              const SizedBox(height: 8),
              const Center(child: Text('Thank you! Visit Again', style: TextStyle(fontSize: 12, color: AppColors.textSecondary))),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              // Mark table as printed
              final tableProvider = context.read<TableProvider>();
              final db = await DatabaseHelper.database;
              // Merge captain + POS orders into one bill (one bill number)
              // and store the printed total so reports show this sale.
              final primaryId = await orderProvider.consolidateTable(table.id);
              await db.update('orders', {'status': 'printed', 'updated_at': DateTime.now().toIso8601String()},
                where: "table_id = ? AND status = 'active'", whereArgs: [table.id]);
              if (primaryId != null) {
                await orderProvider.saveBillTotals(primaryId, grandTotal: mergedTotal, countPrint: true);
              }
              // Bill printed — mark table as 'printed' (awaiting payment) and
              // restart the seat timer to count from now until settled.
              await tableProvider.updateTableStatus(table.id, TableStatus.printed, itemCount: table.itemCount, amount: table.amount);
              await tableProvider.setKotTime(table.id, DateTime.now().toIso8601String());

              // Actually print the bill using all merged items
              if (allItems.isNotEmpty) {
                final printService = PrintService();
                final billNumber = await orderProvider.getBillNumberForTable(table.id);
                await printService.printBill(
                  orderType: 'dineIn',
                  tableLabel: table.label,
                  billNumber: billNumber,
                  items: allItems.map((i) => {'name': i['name'], 'quantity': (i['quantity'] as num).toDouble(), 'price': i['price']}).toList(),
                  subtotal: mergedTotal,
                  grandTotal: mergedTotal,
                );
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark),
            child: const Text('Print', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Widget _buildOrdersPanel() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: const Border(left: BorderSide(color: AppColors.border)),
        boxShadow: AppShadows.colored(Colors.black, blur: 12, dy: 0, alpha: 0.08).map((s) => BoxShadow(color: s.color, blurRadius: s.blurRadius, offset: const Offset(-2, 0))).toList(),
      ),
      child: DefaultTabController(
        // User preference: default the panel to Pick Up (index 2).
        // Many of this cashier's orders are pickup/delivery, so opening
        // on Pick Up is what they want when they tap the Orders /
        // Recent button in the navbar.
        initialIndex: 2,
        length: 4,
        child: Column(
          children: [
            // Panel header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md + 3),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.divider))),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.xs + 2),
                    decoration: BoxDecoration(color: AppColors.brandLight, borderRadius: BorderRadius.circular(AppRadius.md)),
                    child: const Icon(Icons.receipt_long, size: 20, color: AppColors.brand),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  const Text('Recent Orders', style: AppTypography.h2),
                  const Spacer(),
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => setState(() => _showOrdersPanel = false),
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        child: Container(
                          padding: const EdgeInsets.all(AppSpacing.xs + 2),
                          decoration: BoxDecoration(color: AppColors.bgAlt, borderRadius: BorderRadius.circular(AppRadius.md)),
                          child: const Icon(Icons.close, size: 20, color: AppColors.textSecondary),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Tabs
            const TabBar(
              labelColor: AppColors.brand,
              unselectedLabelColor: AppColors.textTertiary,
              indicatorColor: AppColors.brand,
              indicatorWeight: 3,
              labelStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              unselectedLabelStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
              tabs: [
                Tab(text: 'Dine In'),
                Tab(text: 'Delivery'),
                Tab(text: 'Pick Up'),
                Tab(text: 'KOT'),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md - 2),
              color: AppColors.surfaceAlt,
              child: Row(
                children: [
                  SizedBox(width: 44, child: Text('No.', style: AppTypography.labelXs.copyWith(color: AppColors.textSecondary))),
                  const Expanded(child: Text('Order', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary))),
                  const Text('Amount', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                ],
              ),
            ),
            Expanded(
              child: Consumer<OrderProvider>(
                builder: (context, provider, _) {
                  return TabBarView(
                    children: [
                      _orderTabList(provider, OrderType.dineIn),
                      _orderTabList(provider, OrderType.delivery),
                      _orderTabList(provider, OrderType.pickUp),
                      _kotTabList(),
                    ],
                  );
                },
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md - 2),
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.divider))),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _legendSwatch(AppColors.textDisabled, 'Saved'),
                  const SizedBox(width: AppSpacing.md + 2),
                  _legendSwatch(AppColors.successLight, 'Printed'),
                  const SizedBox(width: AppSpacing.md + 2),
                  _legendSwatch(AppColors.success, 'Paid'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _legendSwatch(Color color, String label) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 12, height: 12, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(AppRadius.xs))),
      const SizedBox(width: AppSpacing.xs),
      Text(label, style: TextStyle(fontSize: 10, color: AppColors.textSecondary, fontWeight: FontWeight.w500)),
    ]);
  }

  /// Recent Orders sidebar — opened by the "Recent" button in the top navbar.
  /// Wider (560px) than the regular Orders panel so all 4 tabs are fully
  /// visible. Shows the same active orders grouped by type, plus a quick
  /// stats summary and a "View all" link to the full Orders screen.
  Widget _buildRecentPanel() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: const Border(left: BorderSide(color: AppColors.border)),
        boxShadow: AppShadows.colored(Colors.black, blur: 12, dy: 0, alpha: 0.08).map((s) => BoxShadow(color: s.color, blurRadius: s.blurRadius, offset: const Offset(-2, 0))).toList(),
      ),
      child: DefaultTabController(
        // User preference: default the Recent panel to Pick Up (index 2)
        // — same as the Orders panel so the cashier's flow is consistent
        // no matter which panel they open.
        initialIndex: 2,
        length: 4,
        child: Column(
          children: [
            // Panel header — gradient + stats
            Container(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.md, AppSpacing.md + 2),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [AppColors.brandLight, AppColors.surface],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                border: Border(bottom: BorderSide(color: AppColors.brandLighter, width: 1)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.xs + 3),
                        decoration: BoxDecoration(
                          color: AppColors.brand,
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          boxShadow: AppShadows.colored(AppColors.brand, blur: 6, dy: 2, alpha: 0.3),
                        ),
                        child: const Icon(Icons.history_rounded, size: 18, color: Colors.white),
                      ),
                      const SizedBox(width: AppSpacing.md - 2),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Recent Orders', style: AppTypography.h3),
                            SizedBox(height: 2),
                            Text("Today's running & saved orders", style: AppTypography.bodySmSecondary),
                          ],
                        ),
                      ),
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => setState(() => _showRecentPanel = false),
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          child: Container(
                            padding: const EdgeInsets.all(AppSpacing.xs + 3),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(AppRadius.md),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: const Icon(Icons.close_rounded, size: 18, color: AppColors.textSecondary),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  // Stats row
                  Consumer<OrderProvider>(
                    builder: (context, provider, _) {
                      final dineIn = provider.activeOrders.where((o) => o.type == OrderType.dineIn).length;
                      final delivery = provider.activeOrders.where((o) => o.type == OrderType.delivery).length;
                      final pickUp = provider.activeOrders.where((o) => o.type == OrderType.pickUp).length;
                      return Row(
                        children: [
                          _statChip('Dine In', dineIn, AppColors.brand),
                          const SizedBox(width: AppSpacing.xs + 2),
                          _statChip('Delivery', delivery, AppColors.info),
                          const SizedBox(width: AppSpacing.xs + 2),
                          _statChip('Pick Up', pickUp, AppColors.warning),
                          const SizedBox(width: AppSpacing.xs + 2),
                          _statChip('KOT', provider.activeOrders.isEmpty ? 0 : provider.activeOrders.length, AppColors.warning),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
            Container(
              decoration: const BoxDecoration(
                color: AppColors.surfaceAlt,
                border: Border(bottom: BorderSide(color: AppColors.divider, width: 1)),
              ),
              child: TabBar(
                labelColor: AppColors.brand,
                unselectedLabelColor: AppColors.textSecondary,
                indicatorColor: AppColors.brandDark,
                indicatorWeight: 3,
                indicatorSize: TabBarIndicatorSize.label,
                labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                unselectedLabelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                dividerColor: Colors.transparent,
                isScrollable: false,
                tabs: const [
                  Tab(height: 48, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.restaurant_menu, size: 14), SizedBox(width: 5), Text('Dine In', overflow: TextOverflow.ellipsis)])),
                  Tab(height: 48, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.delivery_dining, size: 14), SizedBox(width: 5), Text('Delivery', overflow: TextOverflow.ellipsis)])),
                  Tab(height: 48, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.shopping_bag_outlined, size: 14), SizedBox(width: 5), Text('Pick Up', overflow: TextOverflow.ellipsis)])),
                  Tab(height: 48, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.receipt_outlined, size: 14), SizedBox(width: 5), Text('KOT', overflow: TextOverflow.ellipsis)])),
                ],
              ),
            ),
            // Tab content
            Expanded(
              child: Consumer<OrderProvider>(
                builder: (context, provider, _) {
                  return TabBarView(
                    children: [
                      _orderTabList(provider, OrderType.dineIn),
                      _orderTabList(provider, OrderType.delivery),
                      _orderTabList(provider, OrderType.pickUp),
                      _kotTabList(),
                    ],
                  );
                },
              ),
            ),
            // Footer with "View all" link
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: const BoxDecoration(
                color: AppColors.surfaceAlt,
                border: Border(top: BorderSide(color: AppColors.divider, width: 1)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.lightbulb_outline, size: 13, color: AppColors.textTertiary),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Tap an order to resume / settle',
                      style: TextStyle(fontSize: 11, color: AppColors.textTertiary, fontWeight: FontWeight.w500),
                    ),
                  ),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () {
                        setState(() => _showRecentPanel = false);
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const OrdersScreen()));
                      },
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.brandDark,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Full View', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: 0.2)),
                            SizedBox(width: 4),
                            Icon(Icons.arrow_forward_rounded, size: 12, color: Colors.white),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statChip(String label, int count, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$count', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: color, height: 1.0)),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: AppColors.textSecondary, letterSpacing: 0.2), overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  Widget _orderTabList(OrderProvider provider, OrderType type) {
    final active = provider.activeOrders.where((o) => o.type == type).toList();

    if (active.isEmpty) {
      return Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(type == OrderType.pickUp ? Icons.shopping_bag_outlined : type == OrderType.delivery ? Icons.delivery_dining : Icons.restaurant_menu,
          size: 40, color: AppColors.border),
        const SizedBox(height: 10),
        const Text('No active orders', style: TextStyle(fontSize: 14, color: AppColors.textTertiary)),
      ]));
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: active.length,
      itemBuilder: (context, index) {
        final order = active[index];
        final label = type == OrderType.dineIn
            ? (order.tableLabel?.isNotEmpty == true ? 'Table ${order.tableLabel}' : 'Dine In')
            : type == OrderType.pickUp ? 'Pick Up' : 'Delivery';
        // BUGFIX: keep fractional qty in the order summary too — was int
        final itemCount = order.items.fold<double>(0, (s, i) => s + i.quantity.toDouble());
        final customerName = order.customer?.name ?? '';

        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.successLight),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 4, offset: const Offset(0, 1))],
          ),
          child: InkWell(
            onTap: () {
              final tableProvider = context.read<TableProvider>();
              setState(() => _showOrdersPanel = false);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => BillingScreen(
                    orderType: order.type,
                    table: order.tableId != null
                        ? TableItem(id: order.tableId!, label: order.tableLabel ?? '', section: '')
                        : null,
                    resumeItems: order.items,
                    customer: order.customer,
                    orderNote: order.orderNote,
                    orderId: order.id,
                  ),
                ),
              ).then((result) { if (mounted) { tableProvider.loadTables(); context.read<OrderProvider>().loadOrders(); _handleBillingResult(result); } });
            },
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  // KOT number badge (left)
                  FutureBuilder<int?>(
                    future: _latestKotForOrder(order.id),
                    builder: (ctx, snap) => Container(
                      width: 48, height: 48,
                      decoration: BoxDecoration(
                        color: snap.hasData && snap.data != null && snap.data! > 0
                            ? AppColors.warningLight : AppColors.bgAlt,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: snap.hasData && snap.data != null && snap.data! > 0
                        ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            const Text('KOT', style: TextStyle(fontSize: 8, fontWeight: FontWeight.w700, color: AppColors.warningDark)),
                            Text('${snap.data}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.warningDark)),
                          ])
                        : Text('${index + 1}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textDisabled)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  // Order info (middle)
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(4)),
                            child: const Text('Active', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: AppColors.success)),
                          ),
                        ]),
                        const SizedBox(height: 4),
                        Row(children: [
                          Text('$itemCount item${itemCount == 1 ? '' : 's'}', style: const TextStyle(fontSize: 12, color: AppColors.textTertiary)),
                          if (customerName.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            const Icon(Icons.person_outline, size: 12, color: AppColors.textTertiary),
                            const SizedBox(width: 2),
                            Text(customerName, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary), overflow: TextOverflow.ellipsis),
                          ],
                        ]),
                      ],
                    ),
                  ),
                  // Amount
                  RupeeAmount(amount: order.total.toStringAsFixed(0), fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.success),
                  const SizedBox(width: 10),
                  // Mark complete button (checkmark)
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () async {
                        final orderProvider = context.read<OrderProvider>();
                        final tableProvider = context.read<TableProvider>();
                        // Settle through the shared logic so the bill gets a
                        // number and its amount is counted in reports.
                        if (order.tableId != null) {
                          await orderProvider.settleTable(order.tableId!, 'cash');
                        } else {
                          await orderProvider.completeOrderWith(order.id, 'cash');
                        }
                        if (mounted) {
                          await tableProvider.loadTables();
                        }
                      },
                      child: Container(
                        width: 36, height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.successLight,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.successLight),
                        ),
                        child: const Icon(Icons.check_rounded, size: 20, color: AppColors.success),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<int?> _latestKotForOrder(String orderId) async {
    final db = await DatabaseHelper.database;
    final rows = await db.rawQuery(
      'SELECT MAX(kot_number) as k FROM kots WHERE order_id = ?', [orderId],
    );
    if (rows.isEmpty) return null;
    return rows.first['k'] as int?;
  }

  Widget _kotTabList() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _loadKOTsForPanel(),
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.data!.isEmpty) {
          return const Center(child: Text('No KOTs', style: TextStyle(fontSize: 13, color: AppColors.textTertiary)));
        }
        final kots = snapshot.data!;
        return ListView.builder(
          padding: EdgeInsets.zero,
          itemCount: kots.length,
          itemBuilder: (context, index) {
            final kot = kots[index];
            final orderType = kot['order_type'] as String? ?? 'dineIn';
            final tableLabel = kot['table_label'] as String?;
            final kotNumber = kot['kot_number'] as int;
            final orderNote = kot['order_note'] as String?;
            final captainName = kot['captain_name'] as String?;
            final label = orderType == 'dineIn' ? (tableLabel ?? 'Dine In') : orderType == 'pickUp' ? 'Pickup' : 'Delivery';
            return MouseRegion(
              cursor: SystemMouseCursors.click,
              child: InkWell(
              onTap: () => _showKOTItems(kotNumber),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                decoration: const BoxDecoration(
                  color: AppColors.warningLighter,
                  border: Border(bottom: BorderSide(color: Color(0xFFFFF3C4))),
                ),
                child: Row(
                  children: [
                    Text('#$kotNumber', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.warningDark)),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: orderType == 'dineIn' ? AppColors.brandLight : orderType == 'pickUp' ? AppColors.warningLight : AppColors.infoLight, borderRadius: BorderRadius.circular(6)),
                      child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: orderType == 'dineIn' ? AppColors.brandDark : orderType == 'pickUp' ? AppColors.warningDark : AppColors.info)),
                    ),
                    const Spacer(),
                    Text('${kot['item_count']} items', style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                    const SizedBox(width: 12),
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: InkWell(
                      onTap: () async {
                        // Use unique k.id from query result, not kot_number (reused daily)
                        final kotDbId = kot['id'] as int;
                        final db = await DatabaseHelper.database;
                        final itemRows = await db.query('kot_items', where: "kot_id = ?", whereArgs: [kotDbId]);
                        final printItems = itemRows.map<Map<String, dynamic>>((i) => {
                          'name': i['item_name'] as String,
                          'quantity': (i['quantity'] as num).toDouble(),
                          'note': (i['note'] as String?) ?? '',
                        }).toList();
                        final printService = PrintService();
                        final printed = await printService.printKOT(
                          kotNumber: kotNumber,
                          orderType: orderType,
                          tableLabel: tableLabel,
                          captainName: captainName,
                          items: printItems,
                          orderNote: (orderNote?.isNotEmpty == true) ? orderNote : null,
                        );
                        if (printed) {
                          await db.update('kots', {'status': 'printed'}, where: "id = ?", whereArgs: [kotDbId]);
                        }
                        if (mounted) {
                          setState(() {});
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(printed ? 'KOT #$kotNumber printed' : 'Printer not configured'),
                            duration: const Duration(seconds: 2),
                            behavior: SnackBarBehavior.floating,
                          ));
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6), border: Border.all(color: AppColors.border)),
                        child: const Icon(Icons.print_outlined, size: 18, color: AppColors.textSecondary),
                      ),
                    ),
                    ),
                    const SizedBox(width: 6),
                    // Save without printing — marks as printed, removes from list
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: InkWell(
                        onTap: () async {
                          final kotDbId = kot['id'] as int;
                          final db = await DatabaseHelper.database;
                          await db.update('kots', {'status': 'printed'}, where: "id = ?", whereArgs: [kotDbId]);
                          if (mounted) {
                            setState(() {});
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: AppColors.successLight,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: AppColors.successLight),
                          ),
                          child: const Icon(Icons.check, size: 18, color: AppColors.success),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.chevron_right, size: 16, color: AppColors.textDisabled),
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

  Future<void> _showKOTItems(int kotNumber) async {
    final db = await DatabaseHelper.database;
    // Get all KOT records with this number from today (kot_number resets daily)
    final kotRows = await db.rawQuery(
      "SELECT id FROM kots WHERE kot_number = ? AND DATE(created_at) = DATE('now', 'localtime')",
      [kotNumber],
    );
    if (kotRows.isEmpty) return;

    // Merge items from all matching KOT records (handles parcel/dine-in split KOTs)
    final allItems = <Map<String, dynamic>>[];
    for (final row in kotRows) {
      final kotId = row['id'] as int;
      final items = await db.query('kot_items', where: "kot_id = ?", whereArgs: [kotId]);
      allItems.addAll(items);
    }

    if (!mounted) return;
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Text('KOT #$kotNumber', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      content: SizedBox(
        width: 300,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 400),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ...allItems.map((i) => Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
                Expanded(child: Text(i['item_name'] as String, style: const TextStyle(fontSize: 13))),
                if ((i['note'] as String? ?? '').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(i['note'] as String, style: const TextStyle(fontSize: 11, color: AppColors.warningDark)),
                  ),
                Text('x${i['quantity']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ]))),
              if (allItems.isEmpty) const Text('No items', style: TextStyle(color: AppColors.textTertiary)),
            ]),
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
    ));
  }

  Future<List<Map<String, dynamic>>> _loadKOTsForPanel() async {
    final db = await DatabaseHelper.database;
    // Only show TODAY's unprinted KOTs so the number doesn't get stuck
    return await db.rawQuery('''
      SELECT k.id, k.kot_number, k.created_at, k.order_id, COUNT(ki.id) as item_count, o.order_type, o.table_label, o.order_note, o.captain_name
      FROM kots k 
      LEFT JOIN kot_items ki ON ki.kot_id = k.id
      LEFT JOIN orders o ON o.id = k.order_id
      WHERE (k.status IS NULL OR k.status != 'printed')
        AND DATE(k.created_at) = DATE('now', 'localtime')
      GROUP BY k.id ORDER BY k.kot_number DESC LIMIT 50
    ''');
  }

  Widget _buildHoldPanel() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(left: BorderSide(color: AppColors.border)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 10, offset: const Offset(-2, 0))],
      ),
      child: Column(
        children: [
          // Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.divider))),
            child: Row(
              children: [
                const Icon(Icons.pause_circle_outline, size: 20, color: AppColors.brandDark),
                const SizedBox(width: 8),
                const Text('Hold Orders', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                const Spacer(),
                InkWell(
                  onTap: () => setState(() => _showHoldPanel = false),
                  borderRadius: BorderRadius.circular(4),
                  child: const MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Icon(Icons.close, size: 20, color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
          ),
          // Hold orders list
          Expanded(
            child: Consumer<OrderProvider>(
              builder: (context, provider, _) {
                final holds = provider.holdOrders;
                if (holds.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.pause_circle_outline, size: 48, color: Colors.grey.shade300),
                        const SizedBox(height: 12),
                        const Text('No hold orders', style: TextStyle(fontSize: 14, color: AppColors.textTertiary)),
                        const SizedBox(height: 4),
                        const Text('Orders on hold will appear here', style: TextStyle(fontSize: 12, color: AppColors.textDisabled)),
                      ],
                    ),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: holds.length,
                  itemBuilder: (context, index) {
                    final hold = holds[index];
                    return _buildHoldItem(hold, index + 1);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHoldItem(HoldOrder hold, int serial) {
    final dateStr = DateFormat('dd MMM, hh:mm a').format(hold.createdAt);
    final typeLabel = hold.orderType == OrderType.dineIn
        ? 'Dine In'
        : hold.orderType == OrderType.delivery
            ? 'Delivery'
            : 'Pick Up';
    final typeColor = hold.orderType == OrderType.dineIn
        ? AppColors.brandDark
        : hold.orderType == OrderType.delivery
            ? const Color(0xFF424242)
            : AppColors.warning;

    return InkWell(
      onTap: () async {
        final orderProvider = context.read<OrderProvider>();
        final resumed = await orderProvider.resumeHoldOrder(hold.id);
        if (resumed == null || !mounted) return;
        final tableProvider = context.read<TableProvider>();
        setState(() => _showHoldPanel = false);
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => BillingScreen(
              orderType: resumed.orderType,
              table: resumed.tableId != null
                  ? TableItem(id: resumed.tableId!, label: resumed.tableLabel ?? '', section: '')
                  : null,
              resumeItems: resumed.items,
            ),
          ),
        ).then((result) { if (mounted) { tableProvider.loadTables(); _handleBillingResult(result); } });
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.warningLighter,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFFFE082)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: typeColor, borderRadius: BorderRadius.circular(4)),
                  child: Text(typeLabel, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600)),
                ),
                if (hold.tableLabel != null) ...[
                  const SizedBox(width: 8),
                  Text('Table: ${hold.tableLabel}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                ],
                const Spacer(),
                Text('#$serial', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textTertiary)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text('${hold.items.length} items', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                const Spacer(),
                Text('${hold.items.length} items', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                const Spacer(),
                RupeeAmount(amount: hold.total.toStringAsFixed(2), fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
              ],
            ),
            const SizedBox(height: 4),
            Text(dateStr, style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.success,
                borderRadius: BorderRadius.circular(5),
              ),
              child: const Center(
                child: Text('Resume Order', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showSettleDialog(TableItem table) {
    String payType = 'cash';
    final paidController = TextEditingController();
    final tipController = TextEditingController(text: '0');

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) {
          final billAmt = table.amount;
          final paid = double.tryParse(paidController.text) ?? 0;
          final tip = double.tryParse(tipController.text) ?? 0;
          final returnAmt = paid > (billAmt + tip) ? paid - billAmt - tip : 0.0;

          return Dialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Container(
              width: 460,
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header
                  Row(children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(8)),
                      child: const Icon(Icons.check_circle_outline, color: AppColors.success, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Settle & Save', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Text('Table ${table.label} • ', style: const TextStyle(fontSize: 13, color: AppColors.textTertiary)),
                        RupeeAmount(amount: billAmt.toStringAsFixed(2), fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textTertiary),
                      ]),
                    ])),
                    InkWell(onTap: () => Navigator.pop(ctx),
                      child: MouseRegion(cursor: SystemMouseCursors.click,
                        child: Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: AppColors.bgAlt, borderRadius: BorderRadius.circular(8)),
                        child: const Icon(Icons.close, size: 18, color: AppColors.textSecondary)))),
                  ]),
                  const SizedBox(height: 24),

                  // Payment Type
                  const Text('Payment Type', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: ['Not Paid', 'Cash', 'Card', 'Due', 'Other', 'UPI', 'Part'].map((t) {
                    final val = t.toLowerCase().replaceAll(' ', '_');
                    final sel = payType == val;
                    return InkWell(
                      onTap: () => setDState(() => payType = val),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                          color: sel ? AppColors.success : AppColors.bgAlt,
                          borderRadius: BorderRadius.circular(20),
                          border: sel ? null : Border.all(color: AppColors.border),
                        ),
                        child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: sel ? Colors.white : AppColors.textSecondary)),
                      ),
                    );
                  }).toList()),
                  const SizedBox(height: 24),

                  // Customer Paid
                  _settleRow('Customer Paid', TextField(
                    controller: paidController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setDState(() {}),
                    decoration: _settleInputDecor('0', showRupee: true),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  )),
                  const SizedBox(height: 14),

                  // Return
                  _settleRow('Return to Customer', Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: RupeeAmount(
                      amount: returnAmt.toStringAsFixed(0),
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: returnAmt > 0 ? AppColors.brandDark : AppColors.textPrimary,
                    ),
                  )),
                  const SizedBox(height: 14),

                  // Tip
                  _settleRow('Tip', TextField(
                    controller: tipController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setDState(() {}),
                    decoration: _settleInputDecor('0', showRupee: true),
                    style: const TextStyle(fontSize: 14),
                  )),
                  const SizedBox(height: 14),

                  // Settlement Amount
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: const Color(0xFFF8FFF8), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.border)),
                    child: Row(children: [
                      const Text('Settlement Amount', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      const Spacer(),
                      RupeeAmount(amount: billAmt.toStringAsFixed(2), fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                    ]),
                  ),
                  const SizedBox(height: 24),

                  // Buttons
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel', style: TextStyle(fontSize: 14, color: AppColors.textTertiary)),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _settleTable(table, payType);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.brandDark,
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        elevation: 0,
                      ),
                      child: const Text('Settle & Save', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
                    ),
                  ]),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _settleRow(String label, Widget child) {
    return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      SizedBox(width: 150, child: Text(label, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary))),
      Expanded(child: child),
    ]);
  }

  InputDecoration _settleInputDecor(String hint, {bool showRupee = false}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: AppColors.textDisabled),
      prefixIcon: showRupee ? const Padding(padding: EdgeInsets.only(left: 10, right: 4), child: RupeeIcon(size: 12, color: AppColors.textTertiary)) : null,
      prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.success, width: 1.5)),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    );
  }

  Future<void> _settleTable(TableItem table, String paymentType) async {
    final orderProvider = context.read<OrderProvider>();
    final tableProvider = context.read<TableProvider>();
    try {
      final db = await DatabaseHelper.database;
      final existing = await db.query('orders',
          columns: ['id'],
          where: "table_id = ? AND (status = 'active' OR status = 'printed')",
          whereArgs: [table.id]);
      if (existing.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No active order on this table to settle'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        // Still clear the table in case the status is stuck
        await tableProvider.updateTableStatus(table.id, TableStatus.blank);
        await tableProvider.loadTables();
        return;
      }
      // One transaction: merge all orders on the table into one bill,
      // assign a bill number, store the settled amount, then blank the
      // table (or remove the duplicate temporary table).
      // BUGFIX: the old code read `rowid` without selecting it, which
      // crashed every settle with "Null is not a subtype of int" after the
      // orders were already marked completed — leaving the table stuck.
      final deletedDuplicate = await orderProvider.settleTable(table.id, paymentType);
      await tableProvider.loadTables();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(deletedDuplicate
                ? 'Table ${table.label} settled. Duplicate table removed.'
                : 'Table ${table.label} settled (${paymentType.toUpperCase()})'),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e, st) {
      ErrorReporter.instance.report('Settle failed for ${table.label}', error: e, stack: st, source: 'home.settle');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Settle failed: $e'), backgroundColor: AppColors.error, behavior: SnackBarBehavior.floating),
        );
      }
    }
  }

  void _showAddTableDialog() {
    final sectionController = TextEditingController();
    final prefixController = TextEditingController();
    final countController = TextEditingController(text: '5');
    final tableProvider = context.read<TableProvider>();
    final sections = tableProvider.sections.map((s) => s.name).toList();
    String? selectedSection = sections.isNotEmpty ? sections.first : null;
    bool useNewSection = false;
    String? errorText;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('Add Tables', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Section selection
                Row(children: [
                  const Text('Section:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  TextButton(
                    onPressed: () => setDialogState(() { useNewSection = !useNewSection; errorText = null; }),
                    child: Text(useNewSection ? 'Use Existing' : '+ New Section', style: const TextStyle(fontSize: 12, color: AppColors.brandDark)),
                  ),
                ]),
                if (!useNewSection && sections.isNotEmpty)
                  DropdownButtonFormField<String>(
                    value: selectedSection,
                    decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
                    items: sections.map((s) => DropdownMenuItem(value: s, child: Text(s, style: const TextStyle(fontSize: 13)))).toList(),
                    onChanged: (v) => setDialogState(() { selectedSection = v; errorText = null; }),
                  ),
                if (useNewSection || sections.isEmpty)
                  TextField(
                    controller: sectionController,
                    decoration: const InputDecoration(labelText: 'New Section Name', hintText: 'e.g. Terrace, VIP, AC', border: OutlineInputBorder(), isDense: true),
                  ),
                const SizedBox(height: 16),
                // Prefix
                TextField(
                  controller: prefixController,
                  decoration: const InputDecoration(labelText: 'Table Prefix', hintText: 'e.g. T, VIP, AC', border: OutlineInputBorder(), isDense: true),
                ),
                const SizedBox(height: 8),
                const Text('Tables will be named: T1, T2, T3...', style: TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                const SizedBox(height: 16),
                // Count
                TextField(
                  controller: countController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Number of Tables', border: OutlineInputBorder(), isDense: true),
                ),
                if (errorText != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.brandLight,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.brand.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline, size: 16, color: AppColors.brandDark),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(errorText!, style: const TextStyle(fontSize: 12, color: AppColors.brandDark, fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final section = useNewSection || sections.isEmpty
                    ? sectionController.text.trim()
                    : selectedSection;
                final prefix = prefixController.text.trim();
                final count = int.tryParse(countController.text.trim()) ?? 0;

                // BUGFIX: previous version silently returned on validation
                // failure, making the user think "Add Table" was broken.
                // Now we show the specific problem in the dialog.
                if (section == null || section.isEmpty) {
                  setDialogState(() => errorText = useNewSection
                      ? 'Please enter a section name'
                      : 'Please pick a section');
                  return;
                }
                if (prefix.isEmpty) {
                  setDialogState(() => errorText = 'Please enter a table prefix (e.g. T)');
                  return;
                }
                if (count <= 0 || count > 500) {
                  setDialogState(() => errorText = 'Number of tables must be 1–500');
                  return;
                }

                // BUGFIX: was calling addTable in a loop = 1 section lookup +
                // 1 table insert + 1 full table reload PER TABLE. For 10 tables
                // that was 30+ DB roundtrips. addTableRange wraps everything in
                // a single transaction + single reload.
                final added = await tableProvider.addTableRange(section, prefix, 1, count);
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(added == 0
                          ? 'All $count tables already existed in $section'
                          : 'Added $added tables to $section'),
                      backgroundColor: added == 0
                          ? AppColors.border
                          : AppColors.success,
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
              child: const Text('Add Tables', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }
}

class _AnimatedRefreshButton extends StatefulWidget {
  final VoidCallback onTap;
  const _AnimatedRefreshButton({required this.onTap});

  @override
  State<_AnimatedRefreshButton> createState() => _AnimatedRefreshButtonState();
}

class _AnimatedRefreshButtonState extends State<_AnimatedRefreshButton> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleTap() {
    _controller.forward(from: 0);
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: InkWell(
        onTap: _handleTap,
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 38, height: 38,
          decoration: BoxDecoration(
            color: _hover ? AppColors.brandLight : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (_, child) {
                return Transform.rotate(
                  angle: _controller.value * 2 * 3.14159265,
                  child: child,
                );
              },
              child: Icon(
                Icons.refresh,
                size: 22,
                color: _hover ? AppColors.brand : AppColors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
