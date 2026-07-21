import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../data/database_helper.dart';
import '../models/order_model.dart';
import '../models/table_model.dart';
import '../providers/order_provider.dart';
import '../providers/table_provider.dart';
import '../utils/print_service.dart';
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
  late final Stream _refreshTimer = Stream.periodic(const Duration(seconds: 3));
  late final StreamSubscription _refreshSub;

  @override
  void initState() {
    super.initState();
    _refreshSub = _refreshTimer.listen((_) {
      if (mounted && !_showSidebar) {
        context.read<TableProvider>().loadTables();
        context.read<OrderProvider>().loadOrders();
      }
    });
  }

  @override
  void dispose() {
    _refreshSub.cancel();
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
      Navigator.push(context, MaterialPageRoute(builder: (_) => const OrdersScreen()));
    } else if (result == 'openRecent') {
      setState(() { _showOrdersPanel = true; _showHoldPanel = false; });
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
        final shouldExit = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: const Text('Exit Renzo POS?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            content: const Text('Are you sure you want to close the application?', style: TextStyle(fontSize: 13, color: Color(0xFF555555))),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
                child: const Text('Exit', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        );
        if (shouldExit == true && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        body: Stack(
        children: [
          Column(
            children: [
              TopNavBar(
                onMenuTap: () => setState(() => _showSidebar = !_showSidebar),
                onNewOrder: () => setState(() { _showOrdersPanel = false; _showHoldPanel = false; _showSidebar = false; }),
                onOrdersTap: () => setState(() { _showOrdersPanel = !_showOrdersPanel; _showHoldPanel = false; }),
                onHoldTap: () => setState(() { _showHoldPanel = !_showHoldPanel; _showOrdersPanel = false; }),
              ),
              Expanded(child: _buildTableView()),
            ],
          ),
          // Orders right panel
          if (_showOrdersPanel || _showHoldPanel)
            Positioned.fill(
              child: GestureDetector(
                onTap: () => setState(() { _showOrdersPanel = false; _showHoldPanel = false; }),
                behavior: HitTestBehavior.translucent,
                child: Container(),
              ),
            ),
          if (_showOrdersPanel)
            Positioned(
              top: navH,
              right: 0,
              bottom: 0,
              width: 480,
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
          padding: EdgeInsets.symmetric(horizontal: 20 * scale, vertical: 10 * scale),
          color: Colors.white,
          child: Row(
            children: [
              Text(
                'Table View',
                style: TextStyle(
                  fontSize: 18 * scale,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF333333),
                ),
              ),
              const Spacer(),
              // Refresh button with rotation animation
              _AnimatedRefreshButton(
                onTap: () => context.read<TableProvider>().loadTables(),
              ),
              SizedBox(width: 10 * scale),
              // Add Table button
              _buildActionButton('Add Table', const Color(0xFFE53935), onTap: () => _showAddTableDialog(), scale: scale),
              SizedBox(width: 10 * scale),
              // Delivery button
              _buildActionButton('Delivery', const Color(0xFFE53935), onTap: () {
                _openBillingScreen(type: OrderType.delivery);
              }, scale: scale),
              SizedBox(width: 10 * scale),
              // Pick Up button
              _buildActionButton('Pick Up', const Color(0xFF1E88E5), onTap: () {
                _openBillingScreen(type: OrderType.pickUp);
              }, scale: scale),
            ],
          ),
        ),
        // Contactless + Legend bar
        Container(
          padding: EdgeInsets.symmetric(horizontal: 20 * scale, vertical: 8 * scale),
          color: Colors.white,
          child: Row(
            children: [
              // Contactless button
              Container(
                padding: EdgeInsets.symmetric(horizontal: 14 * scale, vertical: 7 * scale),
                decoration: BoxDecoration(
                  color: const Color(0xFF43A047),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add, color: Colors.white, size: 15 * scale),
                    SizedBox(width: 5 * scale),
                    Text(
                      'Contactless',
                      style: TextStyle(color: Colors.white, fontSize: 12 * scale, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              // Move KOT toggle
              Container(
                padding: EdgeInsets.symmetric(horizontal: 12 * scale, vertical: 6 * scale),
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFFD0D0D0)),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle, size: 9 * scale, color: const Color(0xFFBDBDBD)),
                    SizedBox(width: 5 * scale),
                    Text('Move KOT / Items', style: TextStyle(fontSize: 11 * scale, color: const Color(0xFF666666))),
                  ],
                ),
              ),
              SizedBox(width: 20 * scale),
              // Legend
              _buildLegend(Colors.white, 'Blank Table', scale),
              _buildLegend(const Color(0xFF64B5F6), 'Running Table', scale),
              _buildLegend(const Color(0xFF81C784), 'Printed Table', scale),
              _buildLegend(const Color(0xFFBDBDBD), 'Paid Table', scale),
              _buildLegend(const Color(0xFFFFB74D), 'Running KOT Table', scale),
            ],
          ),
        ),
        const Divider(height: 1, color: Color(0xFFE8E8E8)),
        // Table sections
        Expanded(
          child: Container(
            color: Colors.white,
            child: Consumer<TableProvider>(
              builder: (context, tableProvider, _) {
                final sections = tableProvider.sections;
                if (sections.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF3E0),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.table_restaurant_outlined, size: 56, color: Color(0xFFE65100)),
                        ),
                        const SizedBox(height: 20),
                        const Text(
                          'No Tables Added Yet',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF333333)),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Add tables to start taking dine-in orders.',
                          style: TextStyle(fontSize: 13, color: Color(0xFF888888)),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Click "Add Table" button above or go to Settings → Tables',
                          style: TextStyle(fontSize: 12, color: Color(0xFFBDBDBD)),
                        ),
                        const SizedBox(height: 24),
                        ElevatedButton.icon(
                          onPressed: () => _showAddTableDialog(),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Add Tables Now', style: TextStyle(fontWeight: FontWeight.w600)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFE53935),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'You can still use Delivery & Pick Up without tables.',
                          style: TextStyle(fontSize: 11, color: Color(0xFF999999), fontStyle: FontStyle.italic),
                        ),
                      ],
                    ),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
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
      padding: EdgeInsets.only(left: 14 * scale),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 11 * scale,
            height: 11 * scale,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFFBDBDBD), width: 0.8),
            ),
          ),
          SizedBox(width: 5 * scale),
          Text(label, style: TextStyle(fontSize: 11 * scale, color: const Color(0xFF666666))),
        ],
      ),
    );
  }

  Widget _buildTableSection(TableSection section) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            section.name,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFF333333),
            ),
          ),
          const SizedBox(height: 14),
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
    // Load fresh from DB to get ALL items
    final db = await DatabaseHelper.database;
    final orders = await db.query('orders', where: "table_id = ? AND status = 'active'", whereArgs: [table.id]);
    if (orders.isEmpty) {
      if (!mounted) return;
      _openBillingScreen(type: OrderType.dineIn, table: table);
      return;
    }
    // Grab customer + captain from first order that has them
    String? custName, custMobile, custAddress, custLocality, captainName, orderNote;
    for (final o in orders) {
      custName ??= (o['customer_name'] as String?)?.isNotEmpty == true ? o['customer_name'] as String : null;
      custMobile ??= (o['customer_mobile'] as String?)?.isNotEmpty == true ? o['customer_mobile'] as String : null;
      custAddress ??= (o['customer_address'] as String?)?.isNotEmpty == true ? o['customer_address'] as String : null;
      custLocality ??= (o['customer_locality'] as String?)?.isNotEmpty == true ? o['customer_locality'] as String : null;
      captainName ??= (o['captain_name'] as String?)?.isNotEmpty == true ? o['captain_name'] as String : null;
      orderNote ??= (o['order_note'] as String?)?.isNotEmpty == true ? o['order_note'] as String : null;
    }
    final customer = (custName != null || custMobile != null)
        ? CustomerDetails(name: custName ?? '', mobile: custMobile ?? '', address: custAddress ?? '', locality: custLocality ?? '')
        : null;

    // Get ALL items from ALL active orders for this table
    final allItems = <OrderItem>[];
    for (final order in orders) {
      final items = await db.query('order_items', where: "order_id = ?", whereArgs: [order['id']]);
      for (final i in items) {
        allItems.add(OrderItem(
          id: i['item_id'] as String,
          name: i['item_name'] as String,
          price: (i['price'] as num).toDouble(),
          quantity: (i['quantity'] as num).toDouble(),
          isParcel: (i['is_parcel'] as int? ?? 0) == 1,
          note: (i['note'] as String?) ?? '',
        ));
      }
    }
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
    await printService.loadSettings();
    final restaurantName = printService.restaurantName.isNotEmpty ? printService.restaurantName : 'Renzo Restaurant';
    final restaurantPhone = printService.restaurantPhone;
    final restaurantAddress = printService.restaurantAddress;

    // Load ALL items from ALL active+printed orders for this table (merges multi-order tables)
    final db = await DatabaseHelper.database;
    final allOrders = await db.query('orders',
      where: "table_id = ? AND (status = 'active' OR status = 'printed')",
      whereArgs: [table.id]);
    final mergedMap = <String, Map<String, dynamic>>{};
    final mergedOrder = <String>[];
    double mergedTotal = 0;
    for (final o in allOrders) {
      final rows = await db.query('order_items', where: "order_id = ?", whereArgs: [o['id']]);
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
                Center(child: Text(restaurantAddress, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: Color(0xFF666666)))),
              if (restaurantPhone.isNotEmpty)
                Center(child: Text('Mo: $restaurantPhone', style: const TextStyle(fontSize: 11, color: Color(0xFF666666)))),
              const Center(child: Text('-------------------------------', style: TextStyle(color: Color(0xFF999999)))),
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
                  final qty = item['quantity'] as double;
                  final price = item['price'] as double;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Expanded(flex: 4, child: Text(item['name'] as String, style: const TextStyle(fontSize: 12))),
                        SizedBox(width: 40, child: Text(qty % 1 == 0 ? qty.toInt().toString() : qty.toString(), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))),
                        SizedBox(width: 60, child: Text('\u20B9${(price * qty).toStringAsFixed(0)}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12))),
                      ],
                    ),
                  );
                }),
              ] else
                const Text('No items found', style: TextStyle(color: Color(0xFF999999))),
              const Divider(),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Total:', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  Text('\u20B9${mergedTotal.toStringAsFixed(2)}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                ],
              ),
              const Divider(),
              const SizedBox(height: 8),
              const Center(child: Text('Thank you! Visit Again', style: TextStyle(fontSize: 12, color: Color(0xFF666666)))),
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
              await db.update('orders', {'status': 'printed', 'updated_at': DateTime.now().toIso8601String()},
                where: "table_id = ? AND status = 'active'", whereArgs: [table.id]);
              await tableProvider.updateTableStatus(table.id, TableStatus.printed, itemCount: table.itemCount, amount: table.amount, kotTime: DateTime.now().toIso8601String());

              // Actually print the bill using all merged items
              if (allItems.isNotEmpty) {
                final printService = PrintService();
                final billNumber = await orderProvider.getBillNumberForTable(table.id);
                await printService.printBill(
                  orderType: 'dineIn',
                  tableLabel: table.label,
                  billNumber: billNumber,
                  items: allItems.map((i) => {'name': i['name'], 'quantity': (i['quantity'] as double).toInt(), 'price': i['price']}).toList(),
                  subtotal: mergedTotal,
                  grandTotal: mergedTotal,
                );
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
            child: const Text('Print', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Widget _buildOrdersPanel() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(left: BorderSide(color: Color(0xFFE0E0E0))),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 10, offset: const Offset(-2, 0))],
      ),
      child: DefaultTabController(
        initialIndex: 2,
        length: 4,
        child: Column(
          children: [
            // Panel header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEEEEE)))),
              child: Row(
                children: [
                  const Icon(Icons.receipt_long, size: 20, color: Color(0xFFD32F2F)),
                  const SizedBox(width: 8),
                  const Text('Recent Orders', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF222222))),
                  const Spacer(),
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: InkWell(
                      onTap: () => setState(() => _showOrdersPanel = false),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(color: const Color(0xFFF5F5F5), borderRadius: BorderRadius.circular(6)),
                        child: const Icon(Icons.close, size: 20, color: Color(0xFF666666)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Tabs
            const TabBar(
              labelColor: Color(0xFFD32F2F),
              unselectedLabelColor: Color(0xFF888888),
              indicatorColor: Color(0xFFD32F2F),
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
            // Column header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              color: const Color(0xFFFAFAFA),
              child: const Row(
                children: [
                  SizedBox(width: 44, child: Text('No.', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF666666)))),
                  Expanded(child: Text('Order', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF666666)))),
                  Text('Amount', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF666666))),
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
            // Footer
            Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFEEEEEE)))),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(width: 12, height: 12, decoration: BoxDecoration(color: const Color(0xFFE0E0E0), borderRadius: BorderRadius.circular(2))),
                  const SizedBox(width: 4),
                  const Text('Saved', style: TextStyle(fontSize: 10, color: Color(0xFF666666))),
                  const SizedBox(width: 14),
                  Container(width: 12, height: 12, decoration: BoxDecoration(color: const Color(0xFFA5D6A7), borderRadius: BorderRadius.circular(2))),
                  const SizedBox(width: 4),
                  const Text('Printed', style: TextStyle(fontSize: 10, color: Color(0xFF666666))),
                  const SizedBox(width: 14),
                  Container(width: 12, height: 12, decoration: BoxDecoration(color: const Color(0xFF66BB6A), borderRadius: BorderRadius.circular(2))),
                  const SizedBox(width: 4),
                  const Text('Paid', style: TextStyle(fontSize: 10, color: Color(0xFF666666))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _orderTabList(OrderProvider provider, OrderType type) {
    final active = provider.activeOrders.where((o) => o.type == type).toList();

    if (active.isEmpty) {
      return const Center(child: Text('No orders', style: TextStyle(fontSize: 14, color: Color(0xFF999999))));
    }

    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: active.length,
      itemBuilder: (context, index) {
        final order = active[index];
        const bgColor = Color(0xFFF1F8E9);
        const statusColor = Color(0xFF66BB6A);
        const statusText = 'Active';
        final label = type == OrderType.dineIn
            ? (order.tableLabel?.isNotEmpty == true ? 'Table ${order.tableLabel}' : 'Dine In')
            : type == OrderType.pickUp ? 'Pick Up' : 'Delivery';
        final itemCount = order.items.fold<int>(0, (s, i) => s + i.quantity.toInt());
        return MouseRegion(
          cursor: SystemMouseCursors.click,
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
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(
                color: bgColor,
                border: const Border(bottom: BorderSide(color: Color(0xFFF0F0F0))),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 44,
                    child: Text('${index + 1}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFFD32F2F))),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF222222))),
                        const SizedBox(height: 3),
                        Row(children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
                            child: Text(statusText, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: statusColor)),
                          ),
                          const SizedBox(width: 8),
                          Text('$itemCount item${itemCount == 1 ? '' : 's'}', style: const TextStyle(fontSize: 11, color: Color(0xFF888888))),
                        ]),
                      ],
                    ),
                  ),
                  // Amount + KOT number
                  FutureBuilder<int?>(
                    future: _latestKotForOrder(order.id),
                    builder: (ctx, snap) => Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('\u20B9${order.total.toStringAsFixed(2)}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF2E7D32))),
                        if (snap.hasData && snap.data != null && snap.data! > 0)
                          Container(
                            margin: const EdgeInsets.only(top: 3),
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(color: const Color(0xFFFFF3E0), borderRadius: BorderRadius.circular(4)),
                            child: Text('KOT #${snap.data}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFFE65100))),
                          ),
                      ],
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
          return const Center(child: Text('No KOTs', style: TextStyle(fontSize: 13, color: Color(0xFF999999))));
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
                  color: Color(0xFFFFF8E1),
                  border: Border(bottom: BorderSide(color: Color(0xFFFFF3C4))),
                ),
                child: Row(
                  children: [
                    Text('#$kotNumber', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFFE65100))),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: orderType == 'dineIn' ? const Color(0xFFFFEBEE) : orderType == 'pickUp' ? const Color(0xFFFFF3E0) : const Color(0xFFE3F2FD), borderRadius: BorderRadius.circular(6)),
                      child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: orderType == 'dineIn' ? const Color(0xFFD32F2F) : orderType == 'pickUp' ? const Color(0xFFFF8F00) : const Color(0xFF1565C0))),
                    ),
                    const Spacer(),
                    Text('${kot['item_count']} items', style: const TextStyle(fontSize: 13, color: Color(0xFF666666))),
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
                          'quantity': i['quantity'] as int,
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
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6), border: Border.all(color: const Color(0xFFE0E0E0))),
                        child: const Icon(Icons.print_outlined, size: 18, color: Color(0xFF555555)),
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
                            color: const Color(0xFFE8F5E9),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFA5D6A7)),
                          ),
                          child: const Icon(Icons.check, size: 18, color: Color(0xFF2E7D32)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.chevron_right, size: 16, color: Color(0xFFBDBDBD)),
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
    final kotRows = await db.query('kots', where: "kot_number = ?", whereArgs: [kotNumber]);
    if (kotRows.isEmpty) return;
    final kotId = kotRows.first['id'] as int;
    final items = await db.query('kot_items', where: "kot_id = ?", whereArgs: [kotId]);

    if (!mounted) return;
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Text('KOT #$kotNumber', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      content: SizedBox(width: 300, child: Column(mainAxisSize: MainAxisSize.min, children: [
        ...items.map((i) => Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
          Expanded(child: Text(i['item_name'] as String, style: const TextStyle(fontSize: 13))),
          Text('x${i['quantity']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ]))),
        if (items.isEmpty) const Text('No items', style: TextStyle(color: Color(0xFF999999))),
      ])),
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
        AND DATE(k.created_at, 'localtime') = DATE('now', 'localtime')
      GROUP BY k.id ORDER BY k.kot_number DESC LIMIT 50
    ''');
  }

  Widget _buildHoldPanel() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(left: BorderSide(color: Color(0xFFE0E0E0))),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 10, offset: const Offset(-2, 0))],
      ),
      child: Column(
        children: [
          // Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEEEEE)))),
            child: Row(
              children: [
                const Icon(Icons.pause_circle_outline, size: 20, color: Color(0xFFD32F2F)),
                const SizedBox(width: 8),
                const Text('Hold Orders', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF222222))),
                const Spacer(),
                InkWell(
                  onTap: () => setState(() => _showHoldPanel = false),
                  borderRadius: BorderRadius.circular(4),
                  child: const MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Icon(Icons.close, size: 20, color: Color(0xFF666666)),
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
                        const Text('No hold orders', style: TextStyle(fontSize: 14, color: Color(0xFF999999))),
                        const SizedBox(height: 4),
                        const Text('Orders on hold will appear here', style: TextStyle(fontSize: 12, color: Color(0xFFBDBDBD))),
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
        ? const Color(0xFFD32F2F)
        : hold.orderType == OrderType.delivery
            ? const Color(0xFF424242)
            : const Color(0xFFF9A825);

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
          color: const Color(0xFFFFF8E1),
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
                  Text('Table: ${hold.tableLabel}', style: const TextStyle(fontSize: 12, color: Color(0xFF555555))),
                ],
                const Spacer(),
                Text('#$serial', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF999999))),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text('${hold.items.length} items', style: const TextStyle(fontSize: 12, color: Color(0xFF666666))),
                const Spacer(),
                Text('\u20B9${hold.total.toStringAsFixed(2)}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF222222))),
              ],
            ),
            const SizedBox(height: 4),
            Text(dateStr, style: const TextStyle(fontSize: 11, color: Color(0xFF999999))),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF43A047),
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
                      decoration: BoxDecoration(color: const Color(0xFFE8F5E9), borderRadius: BorderRadius.circular(8)),
                      child: const Icon(Icons.check_circle_outline, color: Color(0xFF43A047), size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Settle & Save', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      Text('Table ${table.label} • \u20B9${billAmt.toStringAsFixed(2)}', style: const TextStyle(fontSize: 13, color: Color(0xFF888888))),
                    ])),
                    InkWell(onTap: () => Navigator.pop(ctx),
                      child: MouseRegion(cursor: SystemMouseCursors.click,
                        child: Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: const Color(0xFFF5F5F5), borderRadius: BorderRadius.circular(8)),
                        child: const Icon(Icons.close, size: 18, color: Color(0xFF666666))))),
                  ]),
                  const SizedBox(height: 24),

                  // Payment Type
                  const Text('Payment Type', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF333333))),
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
                          color: sel ? const Color(0xFF2E7D32) : const Color(0xFFF5F5F5),
                          borderRadius: BorderRadius.circular(20),
                          border: sel ? null : Border.all(color: const Color(0xFFE0E0E0)),
                        ),
                        child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: sel ? Colors.white : const Color(0xFF555555))),
                      ),
                    );
                  }).toList()),
                  const SizedBox(height: 24),

                  // Customer Paid
                  _settleRow('Customer Paid', TextField(
                    controller: paidController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setDState(() {}),
                    decoration: _settleInputDecor('\u20B9 0'),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  )),
                  const SizedBox(height: 14),

                  // Return
                  _settleRow('Return to Customer', Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      '\u20B9${returnAmt.toStringAsFixed(0)}',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: returnAmt > 0 ? const Color(0xFFD32F2F) : const Color(0xFF333333)),
                    ),
                  )),
                  const SizedBox(height: 14),

                  // Tip
                  _settleRow('Tip', TextField(
                    controller: tipController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setDState(() {}),
                    decoration: _settleInputDecor('\u20B9 0'),
                    style: const TextStyle(fontSize: 14),
                  )),
                  const SizedBox(height: 14),

                  // Settlement Amount
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: const Color(0xFFF8FFF8), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFE0E0E0))),
                    child: Row(children: [
                      const Text('Settlement Amount', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      const Spacer(),
                      Text('\u20B9${billAmt.toStringAsFixed(2)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF222222))),
                    ]),
                  ),
                  const SizedBox(height: 24),

                  // Buttons
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel', style: TextStyle(fontSize: 14, color: Color(0xFF888888))),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _settleTable(table, payType);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFD32F2F),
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
      SizedBox(width: 150, child: Text(label, style: const TextStyle(fontSize: 13, color: Color(0xFF555555)))),
      Expanded(child: child),
    ]);
  }

  InputDecoration _settleInputDecor(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Color(0xFFBDBDBD)),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFFE0E0E0))),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFFE0E0E0))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF2E7D32), width: 1.5)),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    );
  }

  Future<void> _settleTable(TableItem table, String paymentType) async {
    final orderProvider = context.read<OrderProvider>();
    final tableProvider = context.read<TableProvider>();

    // Complete the order
    final db = await DatabaseHelper.database;
    await db.update('orders', {'status': 'completed', 'payment_method': paymentType, 'updated_at': DateTime.now().toIso8601String()},
      where: "table_id = ? AND (status = 'active' OR status = 'printed')", whereArgs: [table.id]);

    // Clear table
    await tableProvider.updateTableStatus(table.id, TableStatus.blank);
    await orderProvider.loadOrders();
    await tableProvider.loadTables();
  }

  void _showAddTableDialog() {
    final sectionController = TextEditingController();
    final prefixController = TextEditingController();
    final countController = TextEditingController(text: '5');
    final tableProvider = context.read<TableProvider>();
    final sections = tableProvider.sections.map((s) => s.name).toList();
    String? selectedSection = sections.isNotEmpty ? sections.first : null;
    bool useNewSection = false;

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
                    onPressed: () => setDialogState(() => useNewSection = !useNewSection),
                    child: Text(useNewSection ? 'Use Existing' : '+ New Section', style: const TextStyle(fontSize: 12, color: Color(0xFFD32F2F))),
                  ),
                ]),
                if (!useNewSection && sections.isNotEmpty)
                  DropdownButtonFormField<String>(
                    value: selectedSection,
                    decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
                    items: sections.map((s) => DropdownMenuItem(value: s, child: Text(s, style: const TextStyle(fontSize: 13)))).toList(),
                    onChanged: (v) => setDialogState(() => selectedSection = v),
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
                const Text('Tables will be named: T1, T2, T3...', style: TextStyle(fontSize: 11, color: Color(0xFF999999))),
                const SizedBox(height: 16),
                // Count
                TextField(
                  controller: countController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Number of Tables', border: OutlineInputBorder(), isDense: true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final section = useNewSection || sections.isEmpty ? sectionController.text.trim() : selectedSection;
                final prefix = prefixController.text.trim();
                final count = int.tryParse(countController.text.trim()) ?? 0;
                if (section == null || section.isEmpty || prefix.isEmpty || count <= 0) return;

                for (int i = 1; i <= count; i++) {
                  await tableProvider.addTable(section, '$prefix$i');
                }
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Added $count tables to $section'), backgroundColor: const Color(0xFF43A047), behavior: SnackBarBehavior.floating),
                  );
                }
              },
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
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
            color: _hover ? const Color(0xFFFFEBEE) : Colors.transparent,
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
                color: _hover ? const Color(0xFFE53935) : const Color(0xFF555555),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
