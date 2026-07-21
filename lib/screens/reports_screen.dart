import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../data/database_helper.dart';
import '../theme/app_theme.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String _period = 'today';
  DateTime _startDate = DateTime.now();
  DateTime _endDate = DateTime.now();
  Map<String, dynamic> _stats = {};
  List<Map<String, dynamic>> _topItems = [];
  List<Map<String, dynamic>> _categoryWise = [];
  List<Map<String, dynamic>> _paymentWise = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadReport();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  String get _dateFilter {
    switch (_period) {
      case 'today': return DateFormat('yyyy-MM-dd').format(DateTime.now());
      case 'week': return DateFormat('yyyy-MM-dd').format(DateTime.now().subtract(const Duration(days: 7)));
      case 'month': return DateFormat('yyyy-MM-dd').format(DateTime.now().subtract(const Duration(days: 30)));
      case 'year': return DateFormat('yyyy-MM-dd').format(DateTime.now().subtract(const Duration(days: 365)));
      case 'custom': return DateFormat('yyyy-MM-dd').format(_startDate);
      default: return DateFormat('yyyy-MM-dd').format(DateTime.now());
    }
  }

  String get _endDateFilter => DateFormat('yyyy-MM-dd').format(_endDate.add(const Duration(days: 1)));

  Future<void> _loadReport() async {
    setState(() => _loading = true);
    final db = await DatabaseHelper.database;
    final from = _dateFilter;
    final to = _endDateFilter;
    final whereClause = "status='completed' AND created_at >= ? AND created_at < ?";

    final orderStats = await db.rawQuery("SELECT COUNT(*) as count, COALESCE(SUM(total),0) as total FROM orders WHERE $whereClause", [from, to]);
    final kotCount = await db.rawQuery("SELECT COUNT(*) as count FROM kots WHERE created_at >= ? AND created_at < ?", [from, to]);
    final avgOrder = await db.rawQuery("SELECT COALESCE(AVG(total),0) as avg_total FROM orders WHERE $whereClause", [from, to]);
    final dineIn = await db.rawQuery("SELECT COUNT(*) as c, COALESCE(SUM(total),0) as t FROM orders WHERE $whereClause AND order_type='dineIn'", [from, to]);
    final pickUp = await db.rawQuery("SELECT COUNT(*) as c, COALESCE(SUM(total),0) as t FROM orders WHERE $whereClause AND order_type='pickUp'", [from, to]);
    final delivery = await db.rawQuery("SELECT COUNT(*) as c, COALESCE(SUM(total),0) as t FROM orders WHERE $whereClause AND order_type='delivery'", [from, to]);

    final topItems = await db.rawQuery('''
      SELECT oi.item_name, SUM(oi.quantity) as qty, SUM(oi.price * oi.quantity) as amt
      FROM order_items oi JOIN orders o ON o.id = oi.order_id
      WHERE o.status='completed' AND o.created_at >= ? AND o.created_at < ?
      GROUP BY oi.item_name ORDER BY qty DESC LIMIT 15
    ''', [from, to]);

    final catWise = await db.rawQuery('''
      SELECT c.name as category, COUNT(DISTINCT o.id) as orders, SUM(oi.price * oi.quantity) as amt
      FROM order_items oi
      JOIN orders o ON o.id = oi.order_id
      JOIN menu_items mi ON mi.id = oi.item_id
      JOIN categories c ON c.id = mi.category_id
      WHERE o.status='completed' AND o.created_at >= ? AND o.created_at < ?
      GROUP BY c.name ORDER BY amt DESC
    ''', [from, to]);

    final payWise = await db.rawQuery("SELECT payment_method, COUNT(*) as c, COALESCE(SUM(total),0) as t FROM orders WHERE $whereClause GROUP BY payment_method", [from, to]);

    if (!mounted) return;
    setState(() {
      _stats = {
        'orders': orderStats.first['count'] ?? 0,
        'revenue': orderStats.first['total'] ?? 0,
        'kots': kotCount.first['count'] ?? 0,
        'avg': avgOrder.first['avg_total'] ?? 0,
        'dineIn': dineIn.first['c'] ?? 0,
        'dineInAmt': dineIn.first['t'] ?? 0,
        'pickUp': pickUp.first['c'] ?? 0,
        'pickUpAmt': pickUp.first['t'] ?? 0,
        'delivery': delivery.first['c'] ?? 0,
        'deliveryAmt': delivery.first['t'] ?? 0,
      };
      _topItems = topItems;
      _categoryWise = catWise;
      _paymentWise = payWise;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(children: [
        _buildHeader(),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
              : TabBarView(
                  controller: _tabController,
                  children: [_overviewTab(), _topItemsTab(), _categoriesTab()],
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
              child: const Icon(Icons.bar_chart_rounded, size: 20, color: AppColors.primary),
            ),
            const SizedBox(width: 12),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('Reports & Analytics', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                Text('Sales insights & performance metrics', style: TextStyle(fontSize: 11, color: AppColors.textTertiary)),
              ],
            ),
            const Spacer(),
            // Refresh
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: InkWell(
                onTap: _loadReport,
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
        // Period selector + Tabs
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.borderLight)),
          ),
          child: Row(children: [
            // Period chips
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  _periodChip('Today', 'today'),
                  _periodChip('This Week', 'week'),
                  _periodChip('This Month', 'month'),
                  _periodChip('This Year', 'year'),
                  _periodChip('Custom', 'custom'),
                  if (_period == 'custom') ...[
                    const SizedBox(width: 12),
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: InkWell(
                        onTap: _pickDateRange,
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          decoration: BoxDecoration(
                            color: AppColors.primaryLight,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.calendar_today, size: 13, color: AppColors.primary),
                            const SizedBox(width: 6),
                            Text(
                              '${DateFormat('dd MMM').format(_startDate)} - ${DateFormat('dd MMM').format(_endDate)}',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.primary),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  ],
                ]),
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
            dividerColor: Colors.transparent,
            labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            unselectedLabelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            tabs: const [
              Tab(height: 44, text: 'Overview'),
              Tab(height: 44, text: 'Top Items'),
              Tab(height: 44, text: 'Categories'),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _periodChip(String label, String value) {
    final sel = _period == value;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: InkWell(
          onTap: () {
            setState(() {
              _period = value;
              if (value != 'custom') _endDate = DateTime.now();
            });
            _loadReport();
          },
          borderRadius: BorderRadius.circular(6),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: sel ? AppColors.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: sel ? AppColors.primary : AppColors.border),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: sel ? Colors.white : AppColors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final startC = TextEditingController(text: DateFormat('dd/MM/yyyy').format(_startDate));
    final endC = TextEditingController(text: DateFormat('dd/MM/yyyy').format(_endDate));

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Row(children: [
          Icon(Icons.date_range, size: 20, color: AppColors.primary),
          SizedBox(width: 10),
          Text('Custom Date Range', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ]),
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: startC,
                readOnly: true,
                decoration: InputDecoration(
                  labelText: 'From Date',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  prefixIcon: const Icon(Icons.calendar_today, size: 18),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
                style: const TextStyle(fontSize: 13),
                onTap: () async {
                  final picked = await showDatePicker(context: ctx, initialDate: _startDate, firstDate: DateTime(2024), lastDate: now);
                  if (picked != null) startC.text = DateFormat('dd/MM/yyyy').format(picked);
                },
              ),
              const SizedBox(height: 14),
              TextField(
                controller: endC,
                readOnly: true,
                decoration: InputDecoration(
                  labelText: 'To Date',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  prefixIcon: const Icon(Icons.calendar_today, size: 18),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
                style: const TextStyle(fontSize: 13),
                onTap: () async {
                  final picked = await showDatePicker(context: ctx, initialDate: _endDate, firstDate: DateTime(2024), lastDate: now);
                  if (picked != null) endC.text = DateFormat('dd/MM/yyyy').format(picked);
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              try {
                final start = DateFormat('dd/MM/yyyy').parse(startC.text);
                final end = DateFormat('dd/MM/yyyy').parse(endC.text);
                setState(() {
                  _startDate = start;
                  _endDate = end;
                });
                Navigator.pop(ctx);
                _loadReport();
              } catch (_) {}
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
            child: const Text('Apply', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  // ─── OVERVIEW TAB ───
  Widget _overviewTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // KPI cards
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth > 900;
            return Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                SizedBox(
                  width: isWide ? (constraints.maxWidth - 42) / 4 : (constraints.maxWidth - 14) / 2,
                  child: _statCard(
                    '\u20B9${(_stats['revenue'] as num? ?? 0).toStringAsFixed(0)}',
                    'Total Revenue',
                    Icons.currency_rupee,
                    AppColors.success,
                    AppColors.successLight,
                  ),
                ),
                SizedBox(
                  width: isWide ? (constraints.maxWidth - 42) / 4 : (constraints.maxWidth - 14) / 2,
                  child: _statCard(
                    '${_stats['orders'] ?? 0}',
                    'Total Orders',
                    Icons.receipt_long,
                    AppColors.info,
                    AppColors.infoLight,
                  ),
                ),
                SizedBox(
                  width: isWide ? (constraints.maxWidth - 42) / 4 : (constraints.maxWidth - 14) / 2,
                  child: _statCard(
                    '${_stats['kots'] ?? 0}',
                    'KOTs Generated',
                    Icons.restaurant,
                    AppColors.warning,
                    AppColors.warningLight,
                  ),
                ),
                SizedBox(
                  width: isWide ? (constraints.maxWidth - 42) / 4 : (constraints.maxWidth - 14) / 2,
                  child: _statCard(
                    '\u20B9${(_stats['avg'] as num? ?? 0).toStringAsFixed(0)}',
                    'Avg Order Value',
                    Icons.trending_up,
                    AppColors.primary,
                    AppColors.primaryLight,
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        // Order type breakdown
        const Text('Order Type Breakdown', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _breakdownCard('Dine In', _stats['dineIn'] ?? 0, _stats['dineInAmt'] ?? 0, AppColors.primary, Icons.restaurant_menu)),
          const SizedBox(width: 14),
          Expanded(child: _breakdownCard('Pick Up', _stats['pickUp'] ?? 0, _stats['pickUpAmt'] ?? 0, AppColors.warning, Icons.shopping_bag_outlined)),
          const SizedBox(width: 14),
          Expanded(child: _breakdownCard('Delivery', _stats['delivery'] ?? 0, _stats['deliveryAmt'] ?? 0, AppColors.info, Icons.delivery_dining)),
        ]),
        const SizedBox(height: 20),
        // Payment methods
        if (_paymentWise.isNotEmpty) _buildCard(
          icon: Icons.payment,
          title: 'Payment Methods',
          subtitle: 'Distribution by payment type',
          child: Column(children: _paymentWise.map((p) {
            final method = (p['payment_method'] as String? ?? 'Unknown').toUpperCase();
            final count = p['c'] ?? 0;
            final total = (p['t'] as num? ?? 0).toDouble();
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: _payColor(method).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(_payIcon(method), size: 14, color: _payColor(method)),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(method, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text('$count orders', style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                ),
                const SizedBox(width: 16),
                Text('\u20B9${total.toStringAsFixed(0)}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
              ]),
            );
          }).toList()),
        ),
      ]),
    );
  }

  Widget _statCard(String value, String label, IconData icon, Color color, Color bg) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
        boxShadow: AppShadows.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
              child: Icon(icon, size: 18, color: color),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text('LIVE', style: TextStyle(fontSize: 8, fontWeight: FontWeight.w800, color: AppColors.textTertiary)),
            ),
          ]),
          const SizedBox(height: 14),
          Text(
            value,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 11.5, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  Widget _breakdownCard(String type, dynamic count, dynamic amount, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
        boxShadow: AppShadows.sm,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 10),
          Text(type, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
        ]),
        const SizedBox(height: 14),
        Text(
          '\u20B9${(amount as num? ?? 0).toStringAsFixed(0)}',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
        ),
        const SizedBox(height: 4),
        Text('$count orders', style: const TextStyle(fontSize: 11, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
      ]),
    );
  }

  Widget _buildCard({required IconData icon, required String title, required String subtitle, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
        boxShadow: AppShadows.sm,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(8)),
            child: Icon(icon, size: 18, color: AppColors.primary),
          ),
          const SizedBox(width: 12),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
            Text(subtitle, style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
          ]),
        ]),
        const SizedBox(height: 18),
        child,
      ]),
    );
  }

  Color _payColor(String method) {
    switch (method.toLowerCase()) {
      case 'cash': return AppColors.success;
      case 'card': return AppColors.info;
      case 'upi': return const Color(0xFF7B1FA2);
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

  // ─── TOP ITEMS TAB ───
  Widget _topItemsTab() {
    if (_topItems.isEmpty) return _emptyState('No Top Items Yet', 'Sales data will appear here', Icons.emoji_events);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: _buildCard(
        icon: Icons.emoji_events,
        title: 'Top Selling Items',
        subtitle: '${_topItems.length} bestsellers in this period',
        child: Column(children: [
          // Header row
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.borderLight)),
            ),
            child: const Row(children: [
              SizedBox(width: 32, child: Text('#', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textTertiary))),
              Expanded(flex: 4, child: Text('ITEM', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textTertiary))),
              SizedBox(width: 60, child: Text('QTY', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textTertiary))),
              SizedBox(width: 90, child: Text('REVENUE', textAlign: TextAlign.right, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textTertiary))),
            ]),
          ),
          ...List.generate(_topItems.length, (i) {
            final item = _topItems[i];
            final isTop3 = i < 3;
            final qty = (item['qty'] as num?)?.toInt() ?? 0;
            final amt = (item['amt'] as num?)?.toDouble() ?? 0;
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: i == _topItems.length - 1 ? Colors.transparent : AppColors.borderLight)),
              ),
              child: Row(children: [
                SizedBox(
                  width: 32,
                  child: Container(
                    width: 26, height: 26,
                    decoration: BoxDecoration(
                      gradient: isTop3
                          ? LinearGradient(colors: [
                              i == 0 ? const Color(0xFFFFA000) : i == 1 ? const Color(0xFF9E9E9E) : const Color(0xFFCD7F32),
                              i == 0 ? const Color(0xFFFFB300) : i == 1 ? const Color(0xFFBDBDBD) : const Color(0xFFD7B881),
                            ])
                          : null,
                      color: isTop3 ? null : AppColors.surfaceAlt,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: isTop3 ? Colors.white : AppColors.textTertiary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 4,
                  child: Text(
                    item['item_name'] as String? ?? '',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                  ),
                ),
                SizedBox(
                  width: 60,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.infoLight,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$qty',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.info),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    '\u20B9${amt.toStringAsFixed(0)}',
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.success),
                  ),
                ),
              ]),
            );
          }),
        ]),
      ),
    );
  }

  // ─── CATEGORIES TAB ───
  Widget _categoriesTab() {
    if (_categoryWise.isEmpty) return _emptyState('No Category Data', 'Category-wise sales will show here', Icons.pie_chart_outline);
    final totalAmt = _categoryWise.fold<double>(0, (s, c) => s + ((c['amt'] as num?) ?? 0).toDouble());
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: _buildCard(
        icon: Icons.pie_chart_outline,
        title: 'Category Sales',
        subtitle: 'Revenue distribution across categories',
        child: Column(children: [
          // Total summary bar
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [AppColors.primary.withValues(alpha: 0.05), AppColors.primary.withValues(alpha: 0.02)],
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.primary.withValues(alpha: 0.15)),
            ),
            child: Row(children: [
              const Icon(Icons.account_balance_wallet_outlined, size: 18, color: AppColors.primary),
              const SizedBox(width: 10),
              const Expanded(child: Text('Total Category Revenue', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
              Text(
                '\u20B9${totalAmt.toStringAsFixed(0)}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.primary),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          // Categories
          ...List.generate(_categoryWise.length, (i) {
            final cat = _categoryWise[i];
            final amt = (cat['amt'] as num? ?? 0).toDouble();
            final pct = totalAmt > 0 ? (amt / totalAmt * 100) : 0.0;
            const colors = [AppColors.primary, AppColors.info, AppColors.success, AppColors.warning, Color(0xFF7B1FA2), Color(0xFF00897B)];
            final color = colors[i % colors.length];
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.borderLight),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(
                    width: 36, height: 36,
                    decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
                    alignment: Alignment.center,
                    child: Text('${i + 1}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(cat['category'] as String? ?? '', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                      const SizedBox(height: 2),
                      Text('${cat['orders'] ?? 0} orders', style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                    ]),
                  ),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text('\u20B9${amt.toStringAsFixed(0)}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(4)),
                      child: Text(
                        '${pct.toStringAsFixed(1)}%',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: color),
                      ),
                    ),
                  ]),
                ]),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: pct / 100,
                    minHeight: 5,
                    backgroundColor: AppColors.borderLight,
                    valueColor: AlwaysStoppedAnimation(color),
                  ),
                ),
              ]),
            );
          }),
        ]),
      ),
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
