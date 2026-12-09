import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../data/database_helper.dart';
import '../theme/design_system.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String _orderFilter = 'all'; // all, dineIn, delivery, pickUp, captain

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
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
      body: Column(children: [
        _buildHeader(),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [_ordersTab(), _kotsTab(), _customersTab(), _settlementsTab()],
          ),
        ),
      ]),
    );
  }

  Widget _buildHeader() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: AppShadows.sm,
      ),
      child: Column(children: [
        // Top row
        Container(
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(children: [
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => Navigator.pop(context),
                borderRadius: BorderRadius.circular(9),
                child: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: AppColors.bg,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Icon(Icons.arrow_back_rounded, size: 18, color: AppColors.textSecondary),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.brand, AppColors.brandDark],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(9),
                boxShadow: [BoxShadow(color: AppColors.brandDark.withValues(alpha: 0.3), blurRadius: 6, offset: const Offset(0, 2))],
              ),
              child: const Icon(Icons.history_rounded, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 12),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('History & Archives', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.darkBg, height: 1.1)),
                SizedBox(height: 2),
                Text('Search past orders, KOTs, customers and settlements', style: TextStyle(fontSize: 11, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
              ],
            ),
            const Spacer(),
            IconButton(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close_rounded, color: AppColors.textSecondary),
              tooltip: 'Close',
            ),
          ]),
        ),
        // Tabs
        Container(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: TabBar(
            controller: _tabController,
            indicatorColor: AppColors.primary,
            indicatorWeight: 3,
            indicatorSize: TabBarIndicatorSize.label,
            labelColor: AppColors.primary,
            unselectedLabelColor: AppColors.textTertiary,
            labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
            unselectedLabelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            dividerColor: Colors.transparent,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            tabs: const [
              Tab(height: 50, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.receipt_long_rounded, size: 15), SizedBox(width: 8), Text('Orders')])),
              Tab(height: 50, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.restaurant_menu_rounded, size: 15), SizedBox(width: 8), Text('KOTs')])),
              Tab(height: 50, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.people_alt_rounded, size: 15), SizedBox(width: 8), Text('Customers')])),
              Tab(height: 50, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.account_balance_wallet_rounded, size: 15), SizedBox(width: 8), Text('Settlements')])),
            ],
          ),
        ),
      ]),
    );
  }

  // ─── ORDERS TAB ───
  Widget _ordersTab() {
    return Column(children: [
      // Filter chips bar
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(bottom: BorderSide(color: AppColors.borderLight)),
        ),
        child: Row(children: [
          const Text('Filter:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
          const SizedBox(width: 12),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                _filterChip('All', 'all', Icons.dashboard_outlined),
                _filterChip('Dine In', 'dineIn', Icons.restaurant_menu),
                _filterChip('Delivery', 'delivery', Icons.delivery_dining),
                _filterChip('Pick Up', 'pickUp', Icons.shopping_bag_outlined),
                _filterChip('Captain Orders', 'captain', Icons.person_pin_outlined),
              ]),
            ),
          ),
        ]),
      ),
      Expanded(
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _loadOrders(),
          builder: (ctx, snap) {
            if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: AppColors.primary));
            final orders = snap.data!;
            if (orders.isEmpty) return _emptyState('No Orders', 'Past orders will appear here', Icons.receipt_long);
            return ListView.builder(
              padding: const EdgeInsets.all(20),
              itemCount: orders.length,
              itemBuilder: (ctx, i) {
                final o = orders[i];
                return _buildOrderCard(o, i + 1);
              },
            );
          },
        ),
      ),
    ]);
  }

  Widget _buildOrderCard(Map<String, dynamic> o, int sno) {
    final date = DateFormat('dd MMM yy, hh:mm a').format(DateTime.parse(o['created_at'] as String));
    final type = o['order_type'] as String? ?? 'dineIn';
    final typeData = _orderTypeData(type);
    final status = (o['status'] as String? ?? '').toLowerCase();
    final statusColor = status == 'completed' ? AppColors.success : status == 'printed' ? AppColors.warning : AppColors.info;
    final statusBg = status == 'completed' ? AppColors.successLight : status == 'printed' ? AppColors.warningLight : AppColors.infoLight;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: InkWell(
        onTap: () => _showOrderDetail(o['id'] as String),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
            boxShadow: AppShadows.sm,
          ),
          child: Row(children: [
            // Serial number badge
            Container(
              width: 40, height: 40,
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: Text('#$sno', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
            ),
            const SizedBox(width: 14),
            // Main info
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  // Order type pill
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: typeData.bg,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(typeData.icon, size: 11, color: typeData.color),
                      const SizedBox(width: 4),
                      Text(typeData.label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: typeData.color)),
                    ]),
                  ),
                  if (o['table_label'] != null) ...[
                    const SizedBox(width: 8),
                    Text('Table ${o['table_label']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                  ],
                  const SizedBox(width: 10),
                  Text(date, style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                ]),
                const SizedBox(height: 6),
                Row(children: [
                  if (o['captain_name'] != null) ...[
                    const Icon(Icons.person_pin_outlined, size: 12, color: AppColors.info),
                    const SizedBox(width: 4),
                    Text(o['captain_name'] as String, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.info)),
                    const SizedBox(width: 12),
                  ],
                  if (o['customer_name'] != null && (o['customer_name'] as String).isNotEmpty) ...[
                    const Icon(Icons.person_outline, size: 12, color: AppColors.success),
                    const SizedBox(width: 4),
                    Text(
                      '${o['customer_name']}${o['customer_mobile'] != null ? ' • ${o['customer_mobile']}' : ''}',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.success),
                    ),
                  ],
                ]),
              ]),
            ),
            // Right side: amount + status
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              RupeeAmount(
                amount: (o['total'] as num? ?? 0).toStringAsFixed(0),
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  status.toUpperCase(),
                  style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: statusColor, letterSpacing: 0.5),
                ),
              ),
            ]),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right, size: 16, color: AppColors.textTertiary),
          ]),
        ),
      ),
    );
  }

  Widget _filterChip(String label, String value, IconData icon) {
    final sel = _orderFilter == value;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: InkWell(
          onTap: () => setState(() => _orderFilter = value),
          borderRadius: BorderRadius.circular(6),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: sel ? AppColors.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: sel ? AppColors.primary : AppColors.border),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 13, color: sel ? Colors.white : AppColors.textSecondary),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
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

  Future<List<Map<String, dynamic>>> _loadOrders() async {
    final db = await DatabaseHelper.database;
    String where = '1=1';
    if (_orderFilter == 'dineIn') where = "order_type = 'dineIn'";
    else if (_orderFilter == 'delivery') where = "order_type = 'delivery'";
    else if (_orderFilter == 'pickUp') where = "order_type = 'pickUp'";
    else if (_orderFilter == 'captain') where = "captain_name IS NOT NULL AND captain_name != ''";
    return await db.query('orders', where: where, orderBy: 'created_at DESC', limit: 200);
  }

  void _showOrderDetail(String orderId) async {
    final db = await DatabaseHelper.database;
    final order = await db.query('orders', where: "id = ?", whereArgs: [orderId]);
    final items = await db.query('order_items', where: "order_id = ?", whereArgs: [orderId]);
    if (!mounted || order.isEmpty) return;
    final o = order.first;
    final total = items.fold<double>(0, (s, i) => s + ((i['price'] as num) * (i['quantity'] as num)));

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
              // Info card
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.bg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.borderLight),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _detailRow(Icons.calendar_today, 'Date', DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.parse(o['created_at'] as String))),
                  if (o['table_label'] != null) _detailRow(Icons.table_restaurant, 'Table', o['table_label'].toString()),
                  _detailRow(Icons.dining, 'Type', _orderTypeData(o['order_type'] as String? ?? 'dineIn').label),
                  if (o['captain_name'] != null) _detailRow(Icons.person_pin_outlined, 'Captain', o['captain_name'].toString(), color: AppColors.info),
                  if (o['customer_name'] != null && (o['customer_name'] as String).isNotEmpty)
                    _detailRow(Icons.person_outline, 'Customer', '${o['customer_name']}${o['customer_mobile'] != null ? ' • ${o['customer_mobile']}' : ''}', color: AppColors.success),
                  if (o['customer_address'] != null && (o['customer_address'] as String).isNotEmpty)
                    _detailRow(Icons.location_on_outlined, 'Address', o['customer_address'].toString()),
                  _detailRow(Icons.payment, 'Payment', (o['payment_method'] as String? ?? 'cash').toUpperCase()),
                ]),
              ),
              const SizedBox(height: 16),
              const Text('Items', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: SingleChildScrollView(
                  child: Column(children: items.map((i) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(children: [
                      Expanded(child: Text(i['item_name'] as String, style: const TextStyle(fontSize: 13))),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                        decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(8)),
                        child: Text('x${i['quantity']}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.info)),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 70,
                        child: RupeeAmount(
                          amount: ((i['price'] as num) * (i['quantity'] as num)).toStringAsFixed(0),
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
                decoration: BoxDecoration(
                  color: AppColors.successLight,
                  borderRadius: BorderRadius.circular(8),
                ),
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
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailRow(IconData icon, String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Icon(icon, size: 13, color: color ?? AppColors.textTertiary),
        const SizedBox(width: 8),
        SizedBox(
          width: 80,
          child: Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
        ),
        Expanded(
          child: Text(value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color ?? AppColors.textPrimary)),
        ),
      ]),
    );
  }

  // ─── KOTS TAB ───
  Widget _kotsTab() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _loadAllKOTs(),
      builder: (ctx, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: AppColors.primary));
        final kots = snap.data!;
        if (kots.isEmpty) return _emptyState('No KOTs Yet', 'Kitchen Order Tickets will appear here', Icons.restaurant_menu);
        return ListView.builder(
          padding: const EdgeInsets.all(20),
          itemCount: kots.length,
          itemBuilder: (ctx, i) {
            final k = kots[i];
            final date = DateFormat('dd MMM, hh:mm a').format(DateTime.parse(k['created_at'] as String));
            final isPrinted = k['status'] == 'printed';
            return MouseRegion(
              cursor: SystemMouseCursors.click,
              child: InkWell(
                onTap: () => _showKOTDetail(k['id'] as int),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.warningLight,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.restaurant_menu, size: 13, color: AppColors.warning),
                        const SizedBox(width: 6),
                        Text(
                          'KOT #${k['kot_number']}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.warning),
                        ),
                      ]),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(date, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w500)),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: isPrinted ? AppColors.successLight : AppColors.infoLight,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        isPrinted ? 'PRINTED' : 'ACTIVE',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: isPrinted ? AppColors.success : AppColors.info,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(Icons.chevron_right, size: 16, color: AppColors.textTertiary),
                  ]),
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ─── CUSTOMERS TAB ───
  Widget _customersTab() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _loadCustomers(),
      builder: (ctx, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: AppColors.primary));
        final customers = snap.data!;
        if (customers.isEmpty) return _emptyState('No Customer Data', 'Customer details from delivery/pickup will appear here', Icons.people_outline);
        return ListView.builder(
          padding: const EdgeInsets.all(20),
          itemCount: customers.length,
          itemBuilder: (ctx, i) {
            final c = customers[i];
            final initials = (c['customer_name'] as String).split(' ').map((p) => p.isNotEmpty ? p[0].toUpperCase() : '').take(2).join();
            return MouseRegion(
              cursor: SystemMouseCursors.click,
              child: InkWell(
                onTap: () => _showCustomerOrders(c['customer_name'] as String, c['customer_mobile'] as String?),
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
                    // Avatar
                    Container(
                      width: 42, height: 42,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [AppColors.primary, AppColors.primaryDark],
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Text(initials, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(c['customer_name'] as String, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                        const SizedBox(height: 2),
                        if (c['customer_mobile'] != null) Row(children: [
                          const Icon(Icons.phone, size: 11, color: AppColors.textTertiary),
                          const SizedBox(width: 4),
                          Text(c['customer_mobile'] as String, style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                        ]),
                      ]),
                    ),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(10)),
                        child: Text('${c['order_count']} orders', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.info)),
                      ),
                      const SizedBox(height: 4),
                      RupeeAmount(
                        amount: (c['total_spent'] as num? ?? 0).toStringAsFixed(0),
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.success,
                      ),
                    ]),
                    const SizedBox(width: 8),
                    const Icon(Icons.chevron_right, size: 16, color: AppColors.textTertiary),
                  ]),
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ─── SETTLEMENTS TAB ───
  Widget _settlementsTab() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _loadSettlements(),
      builder: (ctx, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: AppColors.primary));
        final orders = snap.data!;
        if (orders.isEmpty) return _emptyState('No Settlements', 'Completed payments will appear here', Icons.account_balance_wallet_outlined);
        // Calculate total
        final totalRevenue = orders.fold<double>(0, (s, o) => s + ((o['total'] as num?) ?? 0).toDouble());
        return Column(children: [
          // Summary banner
          Container(
            margin: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [AppColors.success.withValues(alpha: 0.08), AppColors.success.withValues(alpha: 0.02)],
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.success.withValues(alpha: 0.2)),
            ),
            child: Row(children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(8)),
                child: const Icon(Icons.account_balance_wallet, size: 20, color: AppColors.success),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Total Settled Revenue', style: TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
                  Text('${0} settled orders', style: TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                ]),
              ),
              RupeeAmount(
                amount: totalRevenue.toStringAsFixed(0),
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppColors.success,
              ),
            ]),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(20),
              itemCount: orders.length,
              itemBuilder: (ctx, i) {
                final o = orders[i];
                final date = DateFormat('dd MMM, hh:mm a').format(DateTime.parse(o['updated_at'] as String));
                final method = (o['payment_method'] as String? ?? 'cash');
                final methodIcon = _payIcon(method);
                final methodColor = _payColor(method);
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(color: methodColor.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
                      child: Icon(methodIcon, size: 16, color: methodColor),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(o['table_label'] ?? _orderTypeData(o['order_type'] as String? ?? 'dineIn').label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                        Text(date, style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                        if (o['captain_name'] != null) Text('Captain: ${o['captain_name']}', style: const TextStyle(fontSize: 10, color: AppColors.info, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: methodColor.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(4)),
                      child: Text(
                        method.toUpperCase(),
                        style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: methodColor, letterSpacing: 0.5),
                      ),
                    ),
                    const SizedBox(width: 12),
                    RupeeAmount(
                      amount: (o['total'] as num? ?? 0).toStringAsFixed(0),
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.success,
                    ),
                  ]),
                );
              },
            ),
          ),
        ]);
      },
    );
  }

  // ─── HELPERS ───
  _OrderTypeData _orderTypeData(String type) {
    if (type == 'dineIn') return const _OrderTypeData('Dine In', AppColors.primary, AppColors.primaryLight, Icons.restaurant_menu);
    if (type == 'pickUp') return const _OrderTypeData('Pick Up', AppColors.warning, AppColors.warningLight, Icons.shopping_bag_outlined);
    if (type == 'delivery') return const _OrderTypeData('Delivery', AppColors.info, AppColors.infoLight, Icons.delivery_dining);
    return const _OrderTypeData('Other', AppColors.textSecondary, AppColors.surfaceAlt, Icons.dining);
  }

  Color _payColor(String method) {
    switch (method.toLowerCase()) {
      case 'cash': return AppColors.success;
      case 'card': return AppColors.info;
      case 'upi': return AppColors.purple;
      case 'due': return AppColors.warning;
      default: return AppColors.textTertiary;
    }
  }

  IconData _payIcon(String method) {
    switch (method.toLowerCase()) {
      case 'cash': return Icons.payments;
      case 'card': return Icons.credit_card;
      case 'upi': return Icons.qr_code;
      case 'due': return Icons.schedule;
      default: return Icons.payment;
    }
  }

  Future<List<Map<String, dynamic>>> _loadAllKOTs() async {
    final db = await DatabaseHelper.database;
    return await db.query('kots', orderBy: 'created_at DESC', limit: 200);
  }

  Future<List<Map<String, dynamic>>> _loadCustomers() async {
    final db = await DatabaseHelper.database;
    return await db.rawQuery('''
      SELECT customer_name, customer_mobile, COUNT(*) as order_count, SUM(total) as total_spent
      FROM orders
      WHERE customer_name IS NOT NULL AND customer_name != ''
      GROUP BY customer_name, customer_mobile
      ORDER BY order_count DESC
    ''');
  }

  Future<List<Map<String, dynamic>>> _loadSettlements() async {
    final db = await DatabaseHelper.database;
    return await db.query('orders', where: "status = 'completed'", orderBy: 'updated_at DESC', limit: 200);
  }

  void _showKOTDetail(int kotId) async {
    final db = await DatabaseHelper.database;
    final kotRows = await db.query('kots', where: "id = ?", whereArgs: [kotId]);
    final items = await db.query('kot_items', where: "kot_id = ?", whereArgs: [kotId]);
    if (!mounted || kotRows.isEmpty) return;
    final kot = kotRows.first;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: AppColors.warningLight, borderRadius: BorderRadius.circular(8)),
            child: const Icon(Icons.restaurant_menu, size: 18, color: AppColors.warning),
          ),
          const SizedBox(width: 12),
          Text('KOT #${kot['kot_number']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ]),
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: items.map((i) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(i['item_name'] as String, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    if ((i['note'] ?? '').toString().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          '↪ ${i['note']}',
                          style: const TextStyle(fontSize: 11, color: AppColors.warning, fontStyle: FontStyle.italic),
                        ),
                      ),
                  ]),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: AppColors.warningLight, borderRadius: BorderRadius.circular(10)),
                  child: Text('x${i['quantity']}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.warning)),
                ),
              ]),
            )).toList(),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  void _showCustomerOrders(String name, String? mobile) async {
    final db = await DatabaseHelper.database;
    final orders = await db.query('orders', where: "customer_name = ?", whereArgs: [name], orderBy: 'created_at DESC', limit: 20);
    if (!mounted) return;

    final initials = name.split(' ').map((p) => p.isNotEmpty ? p[0].toUpperCase() : '').take(2).join();
    final totalSpent = orders.fold<double>(0, (s, o) => s + ((o['total'] as num?) ?? 0).toDouble());

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: Container(
          width: 440,
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  width: 48, height: 48,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [AppColors.primary, AppColors.primaryDark]),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: Text(initials, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    if (mobile != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(mobile, style: const TextStyle(fontSize: 12, color: AppColors.textTertiary)),
                      ),
                  ]),
                ),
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
              const SizedBox(height: 16),
              // Stats row
              Row(children: [
                Expanded(child: _customerStat('${orders.length}', 'Total Orders', AppColors.info)),
                const SizedBox(width: 10),
                Expanded(child: _customerStat('\u20B9${totalSpent.toStringAsFixed(0)}', 'Total Spent', AppColors.success)),
              ]),
              const SizedBox(height: 16),
              const Text('Recent Orders', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: SingleChildScrollView(
                  child: Column(children: orders.take(10).map((o) {
                    final date = DateFormat('dd MMM, hh:mm a').format(DateTime.parse(o['created_at'] as String));
                    final type = _orderTypeData(o['order_type'] as String? ?? 'dineIn');
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: type.bg, borderRadius: BorderRadius.circular(4)),
                          child: Text(type.label, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: type.color)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(child: Text(date, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary))),
                        RupeeAmount(
                          amount: (o['total'] as num? ?? 0).toStringAsFixed(0),
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ]),
                    );
                  }).toList()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _customerStat(String value, String label, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.15)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // BUGFIX: if value contains the rupee unicode char, render with
        // the Material icon (RupeeAmount) so it doesn't show as `?`.
        value.contains('\u20B9')
            ? RupeeAmount(
                amount: value.replaceAll('\u20B9', '').trim(),
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: color,
              )
            : Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: color)),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 10, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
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

class _OrderTypeData {
  final String label;
  final Color color;
  final Color bg;
  final IconData icon;
  const _OrderTypeData(this.label, this.color, this.bg, this.icon);
}
