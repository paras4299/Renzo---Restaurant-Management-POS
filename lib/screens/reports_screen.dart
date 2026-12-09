import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/order_model.dart';
import '../theme/design_system.dart';
import '../utils/db_num.dart';
import '../utils/print_service.dart';
import '../utils/report_data.dart';
import '../utils/report_export.dart';

/// Sales reports: overview, every settled bill, item-wise sales grouped by
/// category (e.g. which pizza sold how much) and category totals.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tab;
  String _period = 'today';
  DateTime _from = _dayStart(DateTime.now());
  DateTime _to = _dayStart(DateTime.now());
  ReportData? _data;
  bool _loading = true;
  String? _error;

  // Items tab
  String? _selectedCategory; // null = all
  final _itemSearch = TextEditingController();
  final Set<String> _expandedItems = {};
  // Bills tab
  final _billSearch = TextEditingController();
  String _billPayFilter = 'all';

  static final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
  static final _money2 = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
  static DateTime _dayStart(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 4, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tab.dispose();
    _itemSearch.dispose();
    _billSearch.dispose();
    super.dispose();
  }

  void _setPeriod(String p) {
    final today = _dayStart(DateTime.now());
    setState(() {
      _period = p;
      switch (p) {
        case 'today':
          _from = today; _to = today;
          break;
        case 'yesterday':
          _from = today.subtract(const Duration(days: 1)); _to = _from;
          break;
        case 'week':
          _from = today.subtract(const Duration(days: 6)); _to = today;
          break;
        case 'month':
          _from = DateTime(today.year, today.month, 1); _to = today;
          break;
        case 'lastMonth':
          final firstThis = DateTime(today.year, today.month, 1);
          _to = firstThis.subtract(const Duration(days: 1));
          _from = DateTime(_to.year, _to.month, 1);
          break;
      }
    });
    _load();
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2023),
      lastDate: _dayStart(now),
      initialDateRange: DateTimeRange(start: _from, end: _to),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(colorScheme: const ColorScheme.light(primary: AppColors.primary)),
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() {
      _period = 'custom';
      _from = _dayStart(picked.start);
      _to = _dayStart(picked.end);
    });
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final d = await ReportLoader.load(_from, _to);
      if (!mounted) return;
      setState(() {
        _data = d;
        _loading = false;
        if (_selectedCategory != null && !d.categories.any((c) => c.name == _selectedCategory)) _selectedCategory = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = '$e'; });
    }
  }

  // ───────────────────────────────────────────────────────────── build
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(children: [
        _header(),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
              : _error != null
                  ? _empty('Could not load report', _error!, Icons.error_outline)
                  : TabBarView(controller: _tab, children: [
                      _overviewTab(),
                      _billsTab(),
                      _itemsTab(),
                      _categoriesTab(),
                    ]),
        ),
      ]),
    );
  }

  Widget _header() {
    final range = _from == _to
        ? DateFormat('EEE, dd MMM yyyy').format(_from)
        : '${DateFormat('dd MMM').format(_from)} – ${DateFormat('dd MMM yyyy').format(_to)}';
    return Container(
      decoration: const BoxDecoration(color: Colors.white, boxShadow: AppShadows.sm),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
          child: Row(children: [
            _iconBtn(Icons.arrow_back, () => Navigator.pop(context)),
            const SizedBox(width: 14),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.insights_outlined, color: AppColors.primary, size: 20),
            ),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Sales Reports', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
              Text(range, style: const TextStyle(fontSize: 12, color: AppColors.textTertiary)),
            ]),
            const Spacer(),
            Wrap(spacing: 6, children: [
              _periodChip('Today', 'today'),
              _periodChip('Yesterday', 'yesterday'),
              _periodChip('Last 7 days', 'week'),
              _periodChip('This month', 'month'),
              _periodChip('Last month', 'lastMonth'),
            ]),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _pickRange,
              icon: Icon(Icons.date_range, size: 16, color: _period == 'custom' ? AppColors.primary : AppColors.textSecondary),
              label: Text('Custom', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _period == 'custom' ? AppColors.primary : AppColors.textSecondary)),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                side: BorderSide(color: _period == 'custom' ? AppColors.primary : AppColors.border),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
            const SizedBox(width: 8),
            _iconBtn(Icons.refresh, _load),
            const SizedBox(width: 8),
            ElevatedButton.icon(
              onPressed: (_data == null || _loading) ? null : _openPrintDialog,
              icon: const Icon(Icons.print_outlined, size: 17, color: Colors.white),
              label: const Text('Print / PDF', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
          ]),
        ),
        TabBar(
          controller: _tab,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          indicatorColor: AppColors.primary,
          indicatorWeight: 2.5,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textTertiary,
          labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          unselectedLabelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          dividerColor: Colors.transparent,
          tabs: const [
            Tab(height: 44, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.dashboard_outlined, size: 16), SizedBox(width: 8), Text('Overview')])),
            Tab(height: 44, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.receipt_long_outlined, size: 16), SizedBox(width: 8), Text('Bills')])),
            Tab(height: 44, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.fastfood_outlined, size: 16), SizedBox(width: 8), Text('Item-wise')])),
            Tab(height: 44, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.category_outlined, size: 16), SizedBox(width: 8), Text('Category-wise')])),
          ],
        ),
      ]),
    );
  }

  Widget _iconBtn(IconData icon, VoidCallback onTap) => Material(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(padding: const EdgeInsets.all(9), child: Icon(icon, size: 18, color: AppColors.textPrimary)),
        ),
      );

  Widget _periodChip(String label, String value) {
    final sel = _period == value;
    return Material(
      color: sel ? AppColors.primary : Colors.white,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: () => _setPeriod(value),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: sel ? AppColors.primary : AppColors.border),
          ),
          child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: sel ? Colors.white : AppColors.textSecondary)),
        ),
      ),
    );
  }

  // ───────────────────────────────────────────────────────────── overview
  Widget _overviewTab() {
    final d = _data!;
    if (d.bills.isEmpty) return _empty('No settled bills', 'Nothing was settled in this period.', Icons.receipt_long_outlined);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        LayoutBuilder(builder: (ctx, c) {
          final cols = c.maxWidth > 1100 ? 6 : c.maxWidth > 700 ? 3 : 2;
          final w = (c.maxWidth - (cols - 1) * 12) / cols;
          return Wrap(spacing: 12, runSpacing: 12, children: [
            _kpi(w, 'Net Sales', _money.format(d.netSales), Icons.currency_rupee, AppColors.success, sub: 'after discount & tax'),
            _kpi(w, 'Bills', '${d.bills.length}', Icons.receipt_long_outlined, AppColors.info, sub: '${d.kotCount} KOTs'),
            _kpi(w, 'Average Bill', _money.format(d.avgBill), Icons.trending_up, const Color(0xFF7B1FA2)),
            _kpi(w, 'Items Sold', fmtQty(d.itemsSold), Icons.fastfood_outlined, AppColors.warning),
            _kpi(w, 'Discount', _money.format(d.totalDiscount), Icons.local_offer_outlined, AppColors.primary),
            _kpi(w, 'Tax / GST', _money.format(d.totalTax), Icons.account_balance_outlined, AppColors.textSecondary),
          ]);
        }),
        if (d.billsEditedAfterPrint > 0 || d.cancelledOrders > 0) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.warningLight,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFFFE0B2)),
            ),
            child: Row(children: [
              const Icon(Icons.fact_check_outlined, color: AppColors.warning, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  [
                    if (d.billsEditedAfterPrint > 0)
                      '${d.billsEditedAfterPrint} bill(s) were changed after printing'
                          '${d.removedAfterPrintAmount > 0 ? ' (items worth ${_money.format(d.removedAfterPrintAmount)} removed)' : ''}',
                    if (d.cancelledOrders > 0) '${d.cancelledOrders} order(s) cancelled',
                  ].join('  •  '),
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF8D5A00)),
                ),
              ),
              TextButton(
                onPressed: () { setState(() => _billPayFilter = 'edited'); _tab.animateTo(1); },
                child: const Text('View bills'),
              ),
            ]),
          ),
        ],
        const SizedBox(height: 18),
        LayoutBuilder(builder: (ctx, c) {
          final wide = c.maxWidth > 950;
          final left = Column(children: [
            _card('Order Type', Icons.restaurant_outlined, _typeBreakdown(d)),
            const SizedBox(height: 16),
            _card('Payment Mode', Icons.payments_outlined, _paymentBreakdown(d)),
            const SizedBox(height: 16),
            _card('Order Taken By', Icons.badge_outlined, _takenByBreakdown(d)),
            const SizedBox(height: 16),
            if (d.byDay.length > 1) ...[
              _card('Day-wise Sales', Icons.calendar_month_outlined, _dayWise(d)),
              const SizedBox(height: 16),
            ],
            _card('Sales by Hour', Icons.schedule_outlined, _hourChart(d)),
          ]);
          final right = Column(children: [
            _card('Top Categories', Icons.category_outlined, _categoryBars(d, limit: 8),
                action: TextButton(onPressed: () => _tab.animateTo(3), child: const Text('All categories'))),
            const SizedBox(height: 16),
            _card('Top Selling Items', Icons.star_outline, _topItems(d, limit: 10),
                action: TextButton(onPressed: () => _tab.animateTo(2), child: const Text('All items'))),
          ]);
          if (!wide) return Column(children: [left, const SizedBox(height: 16), right]);
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: left),
            const SizedBox(width: 16),
            Expanded(child: right),
          ]);
        }),
      ]),
    );
  }

  Widget _kpi(double width, String label, String value, IconData icon, Color color, {String? sub}) {
    return Container(
      width: width,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary))),
        ]),
        const SizedBox(height: 12),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
        ),
        if (sub != null) ...[
          const SizedBox(height: 2),
          Text(sub, style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
        ],
      ]),
    );
  }

  Widget _card(String title, IconData icon, Widget child, {Widget? action}) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Row(children: [
            Icon(icon, size: 17, color: AppColors.textSecondary),
            const SizedBox(width: 8),
            Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
            const Spacer(),
            if (action != null) action,
          ]),
        ),
        const Divider(height: 1, color: AppColors.divider),
        Padding(padding: const EdgeInsets.all(16), child: child),
      ]),
    );
  }

  Widget _barRow(String label, String trailing, double fraction, Color color, {String? sub, VoidCallback? onTap}) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary), overflow: TextOverflow.ellipsis)),
          if (sub != null) Text(sub, style: const TextStyle(fontSize: 11.5, color: AppColors.textTertiary)),
          const SizedBox(width: 10),
          Text(trailing, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
        ]),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: fraction.isNaN ? 0.0 : fraction.clamp(0, 1).toDouble(),
            minHeight: 7,
            backgroundColor: AppColors.bgAlt,
            valueColor: AlwaysStoppedAnimation(color),
          ),
        ),
      ]),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(6), child: row);
  }

  Widget _typeBreakdown(ReportData d) {
    final total = d.netSales;
    const colors = {OrderType.dineIn: AppColors.primary, OrderType.pickUp: AppColors.warning, OrderType.delivery: AppColors.info};
    const labels = {OrderType.dineIn: 'Dine In', OrderType.pickUp: 'Pick Up', OrderType.delivery: 'Delivery'};
    return Column(children: OrderType.values.map((t) {
      final s = d.byType[t] ?? SummaryStat();
      return _barRow(labels[t]!, _money.format(s.amount), total > 0 ? s.amount / total : 0, colors[t]!, sub: '${s.count} bills');
    }).toList());
  }

  Widget _paymentBreakdown(ReportData d) {
    final total = d.netSales;
    final entries = d.byPayment.entries.toList()..sort((a, b) => b.value.amount.compareTo(a.value.amount));
    if (entries.isEmpty) return const Text('—');
    const palette = [AppColors.success, AppColors.info, AppColors.warning, Color(0xFF7B1FA2), AppColors.primary, AppColors.textSecondary];
    return Column(children: [
      for (var i = 0; i < entries.length; i++)
        _barRow(paymentLabel(entries[i].key), _money.format(entries[i].value.amount),
            total > 0 ? entries[i].value.amount / total : 0, palette[i % palette.length],
            sub: '${entries[i].value.count} bills'),
    ]);
  }

  Widget _takenByBreakdown(ReportData d) {
    final total = d.netSales;
    final entries = d.byTakenBy.entries.toList()..sort((a, b) => b.value.amount.compareTo(a.value.amount));
    if (entries.isEmpty) return const Text('—');
    return Column(children: [
      for (final e in entries)
        _barRow(e.key, _money.format(e.value.amount), total > 0 ? e.value.amount / total : 0,
            e.key.startsWith('POS') ? AppColors.info : AppColors.purple, sub: '${e.value.count} bills'),
    ]);
  }

  Widget _dayWise(ReportData d) {
    final keys = d.byDay.keys.toList()..sort();
    final maxV = d.byDay.values.fold<double>(0, (m, v) => v.amount > m ? v.amount : m);
    return Column(children: [
      for (final k in keys)
        _barRow(
          DateTime.tryParse(k) == null ? k : DateFormat('dd MMM, EEE').format(DateTime.parse(k)),
          _money.format(d.byDay[k]!.amount),
          maxV > 0 ? d.byDay[k]!.amount / maxV : 0,
          AppColors.success,
          sub: '${d.byDay[k]!.count} bills',
        ),
    ]);
  }

  // ───────────────────────────────────────────────────────────── print / pdf
  final ReportPrintOptions _printOpts = ReportPrintOptions();

  Future<void> _openPrintDialog() async {
    final d = _data;
    if (d == null) return;
    await showDialog(
      context: context,
      builder: (ctx) => _ReportPrintDialog(
        data: d,
        options: _printOpts,
        onPrint: () => _printThermal(d),
        onPdf: () => _exportPdf(d),
      ),
    );
  }

  Future<void> _printThermal(ReportData d) async {
    final ps = PrintService();
    await ps.loadSettings(force: true);
    final lines = ReportExport.thermalLines(d, _printOpts, restaurant: ps.restaurantName, dotsWide: ps.dotsWide);
    final ok = await ps.printLines(lines);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok ? 'Report sent to the bill printer' : 'Could not print: ${ps.lastError}'),
      backgroundColor: ok ? AppColors.success : AppColors.error,
      behavior: SnackBarBehavior.floating,
    ));
  }

  Future<void> _exportPdf(ReportData d) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final ps = PrintService();
      await ps.loadSettings();
      final bytes = await ReportExport.pdfBytes(d, _printOpts, restaurant: ps.restaurantName);
      final name = 'Sales_Report_${DateFormat('yyyy-MM-dd').format(d.from)}'
          '${d.from == d.to ? '' : '_to_${DateFormat('yyyy-MM-dd').format(d.to)}'}.pdf';
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Save report as PDF',
        fileName: name,
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
      );
      if (path == null) return; // cancelled
      final saved = await ReportExport.savePdf(bytes, path);
      messenger.showSnackBar(SnackBar(content: Text('PDF saved: $saved'), backgroundColor: AppColors.success, behavior: SnackBarBehavior.floating));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('PDF export failed: $e'), backgroundColor: AppColors.error, behavior: SnackBarBehavior.floating));
    }
  }

  Widget _hourChart(ReportData d) {
    final maxV = d.byHour.fold<double>(0, (m, v) => v > m ? v : m);
    var first = d.byHour.indexWhere((v) => v > 0);
    var last = d.byHour.lastIndexWhere((v) => v > 0);
    if (first < 0) return const Text('—');
    first = first > 0 ? first - 1 : 0;
    last = last < 23 ? last + 1 : 23;
    return SizedBox(
      height: 150,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var h = first; h <= last; h++)
          Expanded(
            child: Tooltip(
              message: '${_hourLabel(h)}: ${_money.format(d.byHour[h])}',
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Container(
                    height: maxV > 0 ? (d.byHour[h] / maxV) * 115 + 2 : 2,
                    decoration: BoxDecoration(
                      color: d.byHour[h] == maxV ? AppColors.primary : AppColors.primary.withValues(alpha: 0.35),
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(_hourShort(h), style: const TextStyle(fontSize: 9.5, color: AppColors.textTertiary)),
                ]),
              ),
            ),
          ),
      ]),
    );
  }

  String _hourLabel(int h) => '${_hourShort(h)}–${_hourShort((h + 1) % 24)}';
  String _hourShort(int h) => h == 0 ? '12a' : h < 12 ? '${h}a' : h == 12 ? '12p' : '${h - 12}p';

  Widget _categoryBars(ReportData d, {int? limit}) {
    final list = limit == null ? d.categories : d.categories.take(limit).toList();
    final total = d.categories.fold<double>(0, (s, c) => s + c.amount);
    if (list.isEmpty) return const Text('—');
    return Column(children: list.map((c) => _barRow(
          c.name, _money.format(c.amount), total > 0 ? c.amount / total : 0,
          c.name == MenuResolver.otherCategory ? AppColors.textTertiary : AppColors.info,
          sub: '${fmtQty(c.qty)} items',
          onTap: () { setState(() => _selectedCategory = c.name); _tab.animateTo(2); },
        )).toList());
  }

  Widget _topItems(ReportData d, {int limit = 10}) {
    final items = d.allItems.take(limit).toList();
    if (items.isEmpty) return const Text('—');
    return Column(children: [
      for (var i = 0; i < items.length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Container(
              width: 24, height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: i < 3 ? AppColors.primaryLight : AppColors.surfaceAlt, borderRadius: BorderRadius.circular(6)),
              child: Text('${i + 1}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: i < 3 ? AppColors.primary : AppColors.textSecondary)),
            ),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(items[i].name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
              Text(items[i].category, style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
            ])),
            Text('${fmtQty(items[i].qty)} sold', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            const SizedBox(width: 14),
            SizedBox(width: 80, child: Text(_money.format(items[i].amount), textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
          ]),
        ),
    ]);
  }

  // ───────────────────────────────────────────────────────────── bills
  Widget _billsTab() {
    final d = _data!;
    final q = _billSearch.text.trim().toLowerCase();
    final bills = d.bills.where((b) {
      if (_billPayFilter == 'edited' && b.editsAfterPrint == 0) return false;
      if (_billPayFilter != 'all' && _billPayFilter != 'edited' && b.payment.toLowerCase() != _billPayFilter) return false;
      if (q.isEmpty) return true;
      return '${b.billNumber}' == q ||
          b.placeLabel.toLowerCase().contains(q) ||
          b.customerName.toLowerCase().contains(q) ||
          b.customerMobile.contains(q) ||
          b.lines.any((l) => l.name.toLowerCase().contains(q));
    }).toList();
    final total = bills.fold<double>(0, (s, b) => s + b.grandTotal);
    final payments = d.byPayment.keys.toList()..sort();

    return Column(children: [
      Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Row(children: [
          SizedBox(
            width: 320,
            child: TextField(
              controller: _billSearch,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search bill no, table, customer or item',
                prefixIcon: const Icon(Icons.search, size: 18),
                suffixIcon: _billSearch.text.isEmpty
                    ? null
                    : IconButton(icon: const Icon(Icons.close, size: 16), onPressed: () => setState(_billSearch.clear)),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                _filterChip('All', 'all'),
                for (final p in payments) _filterChip(paymentLabel(p), p),
                _filterChip('Edited after print', 'edited'),
              ]),
            ),
          ),
          const SizedBox(width: 12),
          Text('${bills.length} bills  •  ', style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
          Text(_money.format(total), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        ]),
      ),
      _tableHeader(const [
        ('BILL', 70.0, TextAlign.left),
        ('TIME', 110.0, TextAlign.left),
        ('ORDER', 0.0, TextAlign.left),
        ('ITEMS', 70.0, TextAlign.right),
        ('PAYMENT', 110.0, TextAlign.left),
        ('AMOUNT', 110.0, TextAlign.right),
      ]),
      Expanded(
        child: bills.isEmpty
            ? _empty('No bills', 'No bills match this filter.', Icons.search_off)
            : ListView.builder(
                itemCount: bills.length,
                itemBuilder: (ctx, i) => _billRow(bills[i], i),
              ),
      ),
    ]);
  }

  Widget _filterChip(String label, String value) {
    final sel = _billPayFilter == value;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: sel ? Colors.white : AppColors.textSecondary)),
        selected: sel,
        selectedColor: AppColors.primary,
        backgroundColor: AppColors.surfaceAlt,
        showCheckmark: false,
        side: BorderSide(color: sel ? AppColors.primary : AppColors.border),
        onSelected: (_) => setState(() => _billPayFilter = value),
      ),
    );
  }

  /// columns: (label, width (0 = flexible), align)
  Widget _tableHeader(List<(String, double, TextAlign)> cols) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: const BoxDecoration(color: AppColors.surfaceAlt, border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Row(children: cols.map((c) {
        final t = Text(c.$1, textAlign: c.$3, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: AppColors.textTertiary));
        return c.$2 == 0 ? Expanded(child: t) : SizedBox(width: c.$2, child: t);
      }).toList()),
    );
  }

  Widget _billRow(BillRow b, int i) {
    return Material(
      color: i.isEven ? Colors.white : const Color(0xFFFCFCFE),
      child: InkWell(
        onTap: () => _showBill(b),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.borderLight))),
          child: Row(children: [
            SizedBox(width: 70, child: Text(b.billNumber > 0 ? '#${b.billNumber}' : '—', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.primary))),
            SizedBox(width: 110, child: Text(DateFormat(_from == _to ? 'hh:mm a' : 'dd MMM, hh:mm a').format(b.createdAt), style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary))),
            Expanded(
              child: Row(children: [
                Flexible(child: Text(b.placeLabel, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis)),
                if (b.customerName.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Flexible(child: Text(b.customerName, style: const TextStyle(fontSize: 12, color: AppColors.textTertiary), overflow: TextOverflow.ellipsis)),
                ],
                if (b.editsAfterPrint > 0) ...[
                  const SizedBox(width: 8),
                  _tag('Edited after print', AppColors.warning),
                ],
                if (b.discount > 0) ...[
                  const SizedBox(width: 6),
                  _tag('Disc ${_money.format(b.discount)}', AppColors.primary),
                ],
              ]),
            ),
            SizedBox(width: 70, child: Text(fmtQty(b.itemCount), textAlign: TextAlign.right, style: const TextStyle(fontSize: 13))),
            SizedBox(width: 110, child: Padding(padding: const EdgeInsets.only(left: 16), child: Text(paymentLabel(b.payment), style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)))),
            SizedBox(width: 110, child: Text(_money2.format(b.grandTotal), textAlign: TextAlign.right, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
          ]),
        ),
      ),
    );
  }

  Widget _tag(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color)),
      );

  Future<void> _showBill(BillRow b) async {
    final changes = await ReportLoader.changesFor(b.id);
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 640),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.divider))),
              child: Row(children: [
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Bill #${b.billNumber}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text('${b.placeLabel}  •  ${DateFormat('dd MMM yyyy, hh:mm a').format(b.createdAt)}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textTertiary)),
                ]),
                const Spacer(),
                IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close, size: 20)),
              ]),
            ),
            Flexible(
              child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(20), children: [
                for (final l in b.lines)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(l.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                        if (l.isParcel || l.note.isNotEmpty)
                          Text([if (l.isParcel) 'Parcel', if (l.note.isNotEmpty) l.note].join(' • '),
                              style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                      ])),
                      SizedBox(width: 70, child: Text('${fmtQty(l.qty)} × ${_money.format(l.price)}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary))),
                      SizedBox(width: 80, child: Text(_money2.format(l.amount), textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
                    ]),
                  ),
                const Divider(height: 24),
                _sumRow('Subtotal', _money2.format(b.subtotal)),
                if (b.discount > 0) _sumRow('Discount', '- ${_money2.format(b.discount)}'),
                if (b.tax > 0) _sumRow('Tax / GST', _money2.format(b.tax)),
                if (b.delivery > 0) _sumRow('Delivery', _money2.format(b.delivery)),
                _sumRow('Total', _money2.format(b.grandTotal), bold: true),
                const SizedBox(height: 8),
                _sumRow('Payment', paymentLabel(b.payment)),
                if (b.captainName.isNotEmpty) _sumRow('Captain', b.captainName),
                if (b.customerName.isNotEmpty || b.customerMobile.isNotEmpty)
                  _sumRow('Customer', [b.customerName, b.customerMobile].where((s) => s.isNotEmpty).join('  ')),
                if (b.printCount > 0) _sumRow('Bill printed', '${b.printCount}×'),
                if (changes.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text('ITEM CHANGES', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: AppColors.textTertiary)),
                  const SizedBox(height: 6),
                  for (final c in changes)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(children: [
                        Icon(c.qtyChange > 0 ? Icons.add_circle_outline : Icons.remove_circle_outline,
                            size: 15, color: c.qtyChange > 0 ? AppColors.success : AppColors.error),
                        const SizedBox(width: 8),
                        Expanded(child: Text('${c.qtyChange > 0 ? '+' : '−'}${fmtQty(c.qtyChange.abs())}  ${c.itemName}', style: const TextStyle(fontSize: 12.5))),
                        if (c.afterPrint) _tag('after print', AppColors.warning),
                        const SizedBox(width: 8),
                        Text(DateFormat('hh:mm a').format(c.at), style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                      ]),
                    ),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _sumRow(String label, String value, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Text(label, style: TextStyle(fontSize: bold ? 15 : 13, fontWeight: bold ? FontWeight.w800 : FontWeight.w500, color: bold ? AppColors.textPrimary : AppColors.textSecondary)),
          const Spacer(),
          Text(value, style: TextStyle(fontSize: bold ? 16 : 13, fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
        ]),
      );

  // ───────────────────────────────────────────────────────────── items
  Widget _itemsTab() {
    final d = _data!;
    if (d.categories.isEmpty) return _empty('No items sold', 'Nothing was sold in this period.', Icons.fastfood_outlined);
    final q = _itemSearch.text.trim().toLowerCase();
    final cats = _selectedCategory == null ? d.categories : d.categories.where((c) => c.name == _selectedCategory).toList();

    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Category list
      Container(
        width: 250,
        decoration: const BoxDecoration(color: Colors.white, border: Border(right: BorderSide(color: AppColors.border))),
        child: ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
          _catTile('All categories', d.categories.fold<double>(0, (s, c) => s + c.amount), d.itemsSold, _selectedCategory == null, () => setState(() => _selectedCategory = null)),
          const Divider(height: 8, indent: 12, endIndent: 12),
          for (final c in d.categories)
            _catTile(c.name, c.amount, c.qty, _selectedCategory == c.name, () => setState(() => _selectedCategory = c.name),
                muted: c.name == MenuResolver.otherCategory),
        ]),
      ),
      // Items
      Expanded(
        child: Column(children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: Row(children: [
              SizedBox(
                width: 320,
                child: TextField(
                  controller: _itemSearch,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search item (e.g. Margherita)',
                    prefixIcon: const Icon(Icons.search, size: 18),
                    suffixIcon: _itemSearch.text.isEmpty
                        ? null
                        : IconButton(icon: const Icon(Icons.close, size: 16), onPressed: () => setState(_itemSearch.clear)),
                  ),
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () => setState(() {
                  final all = <String>{for (final c in cats) for (final it in c.items.values) if (it.variants.length > 1) '${c.name}|${it.name}'};
                  if (_expandedItems.containsAll(all) && all.isNotEmpty) {
                    _expandedItems.removeAll(all);
                  } else {
                    _expandedItems.addAll(all);
                  }
                }),
                icon: const Icon(Icons.unfold_more, size: 16),
                label: const Text('Show / hide variants'),
              ),
            ]),
          ),
          _tableHeader(const [
            ('ITEM', 0.0, TextAlign.left),
            ('QTY SOLD', 100.0, TextAlign.right),
            ('BILLS', 80.0, TextAlign.right),
            ('AVG PRICE', 100.0, TextAlign.right),
            ('AMOUNT', 120.0, TextAlign.right),
            ('SHARE', 90.0, TextAlign.right),
          ]),
          Expanded(
            child: ListView(children: [
              for (final c in cats) ..._categoryBlock(c, q, d),
            ]),
          ),
        ]),
      ),
    ]);
  }

  Widget _catTile(String name, double amount, double qty, bool selected, VoidCallback onTap, {bool muted = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Material(
        color: selected ? AppColors.primaryLight : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, overflow: TextOverflow.ellipsis, style: TextStyle(
                  fontSize: 13, fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? AppColors.primary : (muted ? AppColors.textTertiary : AppColors.textPrimary))),
                Text('${fmtQty(qty)} items', style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
              ])),
              Text(_money.format(amount), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: selected ? AppColors.primary : AppColors.textSecondary)),
            ]),
          ),
        ),
      ),
    );
  }

  List<Widget> _categoryBlock(CategoryStat c, String q, ReportData d) {
    final items = c.sortedItems.where((it) => q.isEmpty || it.name.toLowerCase().contains(q) ||
        it.variants.values.any((v) => v.name.toLowerCase().contains(q))).toList();
    if (items.isEmpty) return const [];
    final grand = d.categories.fold<double>(0, (s, x) => s + x.amount);
    return [
      // Category header row
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        color: const Color(0xFFF7F8FB),
        child: Row(children: [
          Container(width: 4, height: 18, decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 10),
          Expanded(child: Text(c.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textPrimary))),
          SizedBox(width: 100, child: Text(fmtQty(c.qty), textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800))),
          SizedBox(width: 80, child: Text('${c.bills.length}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textSecondary))),
          const SizedBox(width: 100),
          SizedBox(width: 120, child: Text(_money.format(c.amount), textAlign: TextAlign.right, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800))),
          SizedBox(width: 90, child: Text(grand > 0 ? '${(c.amount / grand * 100).toStringAsFixed(1)}%' : '-', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary))),
        ]),
      ),
      for (final it in items) ..._itemRows(c, it),
    ];
  }

  List<Widget> _itemRows(CategoryStat c, ItemStat it) {
    final key = '${c.name}|${it.name}';
    final hasVariants = it.variants.length > 1 || (it.variants.length == 1 && it.variants.keys.first != 'regular');
    final expanded = _expandedItems.contains(key);
    final share = c.amount > 0 ? it.amount / c.amount : 0.0;
    return [
      InkWell(
        onTap: hasVariants ? () => setState(() => expanded ? _expandedItems.remove(key) : _expandedItems.add(key)) : null,
        child: Container(
          padding: const EdgeInsets.fromLTRB(34, 11, 20, 11),
          decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: AppColors.borderLight))),
          child: Row(children: [
            Expanded(
              child: Row(children: [
                if (hasVariants)
                  Icon(expanded ? Icons.expand_more : Icons.chevron_right, size: 18, color: AppColors.textTertiary)
                else
                  const SizedBox(width: 18),
                const SizedBox(width: 6),
                Flexible(child: Text(it.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis)),
                if (hasVariants) ...[
                  const SizedBox(width: 8),
                  Text('${it.variants.length} variant${it.variants.length == 1 ? '' : 's'}', style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                ],
              ]),
            ),
            SizedBox(width: 100, child: Text(fmtQty(it.qty), textAlign: TextAlign.right, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800))),
            SizedBox(width: 80, child: Text('${it.bills.length}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary))),
            SizedBox(width: 100, child: Text(it.qty > 0 ? _money.format(it.amount / it.qty) : '-', textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary))),
            SizedBox(width: 120, child: Text(_money.format(it.amount), textAlign: TextAlign.right, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700))),
            SizedBox(
              width: 90,
              child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                SizedBox(
                  width: 40,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(value: share.clamp(0, 1).toDouble(), minHeight: 5, backgroundColor: AppColors.bgAlt, valueColor: const AlwaysStoppedAnimation(AppColors.info)),
                  ),
                ),
                const SizedBox(width: 6),
                Text('${(share * 100).toStringAsFixed(0)}%', style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
              ]),
            ),
          ]),
        ),
      ),
      if (hasVariants && expanded)
        for (final v in it.sortedVariants)
          Container(
            padding: const EdgeInsets.fromLTRB(76, 8, 20, 8),
            decoration: const BoxDecoration(color: Color(0xFFFCFCFE), border: Border(bottom: BorderSide(color: AppColors.borderLight))),
            child: Row(children: [
              Expanded(child: Text(v.name, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary))),
              SizedBox(width: 100, child: Text(fmtQty(v.qty), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700))),
              const SizedBox(width: 80),
              SizedBox(width: 100, child: Text(v.qty > 0 ? _money.format(v.amount / v.qty) : '-', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, color: AppColors.textTertiary))),
              SizedBox(width: 120, child: Text(_money.format(v.amount), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5))),
              const SizedBox(width: 90),
            ]),
          ),
    ];
  }

  // ───────────────────────────────────────────────────────────── categories
  Widget _categoriesTab() {
    final d = _data!;
    if (d.categories.isEmpty) return _empty('No sales', 'Nothing was sold in this period.', Icons.category_outlined);
    final grand = d.categories.fold<double>(0, (s, c) => s + c.amount);
    return Column(children: [
      _tableHeader(const [
        ('CATEGORY', 0.0, TextAlign.left),
        ('ITEMS SOLD', 110.0, TextAlign.right),
        ('BILLS', 90.0, TextAlign.right),
        ('AMOUNT', 130.0, TextAlign.right),
        ('SHARE', 200.0, TextAlign.right),
      ]),
      Expanded(
        child: ListView.builder(
          itemCount: d.categories.length + 1,
          itemBuilder: (ctx, i) {
            if (i == d.categories.length) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                color: AppColors.surfaceAlt,
                child: Row(children: [
                  const Expanded(child: Text('TOTAL', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800))),
                  SizedBox(width: 110, child: Text(fmtQty(d.itemsSold), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w800))),
                  SizedBox(width: 90, child: Text('${d.bills.length}', textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w800))),
                  SizedBox(width: 130, child: Text(_money.format(grand), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14))),
                  const SizedBox(width: 200),
                ]),
              );
            }
            final c = d.categories[i];
            final share = grand > 0 ? c.amount / grand : 0.0;
            return InkWell(
              onTap: () { setState(() => _selectedCategory = c.name); _tab.animateTo(2); },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
                decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: AppColors.borderLight))),
                child: Row(children: [
                  Expanded(child: Row(children: [
                    Text(c.name, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.name == MenuResolver.otherCategory ? AppColors.textTertiary : AppColors.textPrimary)),
                    const SizedBox(width: 8),
                    Text('${c.items.length} items', style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right, size: 16, color: AppColors.textDisabled),
                  ])),
                  SizedBox(width: 110, child: Text(fmtQty(c.qty), textAlign: TextAlign.right, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700))),
                  SizedBox(width: 90, child: Text('${c.bills.length}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary))),
                  SizedBox(width: 130, child: Text(_money.format(c.amount), textAlign: TextAlign.right, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700))),
                  SizedBox(
                    width: 200,
                    child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      SizedBox(
                        width: 130,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(value: share.clamp(0, 1).toDouble(), minHeight: 8, backgroundColor: AppColors.bgAlt, valueColor: const AlwaysStoppedAnimation(AppColors.info)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(width: 48, child: Text('${(share * 100).toStringAsFixed(1)}%', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                    ]),
                  ),
                ]),
              ),
            );
          },
        ),
      ),
    ]);
  }

  Widget _empty(String title, String subtitle, IconData icon) {
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: const BoxDecoration(color: AppColors.surfaceAlt, shape: BoxShape.circle),
          child: Icon(icon, size: 36, color: AppColors.textTertiary),
        ),
        const SizedBox(height: 14),
        Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
        const SizedBox(height: 4),
        Text(subtitle, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
      ]),
    );
  }
}

/// "Print / PDF" dialog: choose what goes on the printout — e.g. only
/// item name + qty for selected categories — then print on the bill
/// printer or save an A4 PDF.
class _ReportPrintDialog extends StatefulWidget {
  final ReportData data;
  final ReportPrintOptions options;
  final Future<void> Function() onPrint;
  final Future<void> Function() onPdf;
  const _ReportPrintDialog({required this.data, required this.options, required this.onPrint, required this.onPdf});

  @override
  State<_ReportPrintDialog> createState() => _ReportPrintDialogState();
}

class _ReportPrintDialogState extends State<_ReportPrintDialog> {
  bool _working = false;
  ReportPrintOptions get o => widget.options;

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _working = true);
    try {
      await f();
    } finally {
      if (mounted) setState(() => _working = false);
    }
    if (mounted) Navigator.pop(context);
  }

  Widget _section(String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title.toUpperCase(), style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1, color: AppColors.textTertiary)),
          const SizedBox(height: 8),
          ...children,
        ]),
      );

  Widget _check(String label, bool value, ValueChanged<bool> onChanged, {String? hint, bool enabled = true}) => InkWell(
        onTap: enabled ? () => setState(() => onChanged(!value)) : null,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            SizedBox(
              width: 32,
              height: 28,
              child: Checkbox(
                value: value,
                onChanged: enabled ? (v) => setState(() => onChanged(v ?? false)) : null,
                activeColor: AppColors.primary,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: enabled ? AppColors.textPrimary : AppColors.textDisabled)),
                if (hint != null) Text(hint, style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
              ]),
            ),
          ]),
        ),
      );

  Widget _preset(String label, IconData icon, VoidCallback onTap) => Expanded(
        child: OutlinedButton.icon(
          onPressed: () => setState(onTap),
          icon: Icon(icon, size: 16, color: AppColors.primary),
          label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary)),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 12),
            side: const BorderSide(color: AppColors.primary),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cats = widget.data.categories;
    final nothing = !o.summary && !o.payments && !o.takenBy && !o.dayWise && !o.categories && !o.items && !o.bills;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 680),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          // Header
          Container(
            padding: const EdgeInsets.fromLTRB(22, 18, 12, 14),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.divider))),
            child: Row(children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.print_outlined, color: AppColors.primary, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Print / Export Report', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  Text(ReportExport.rangeLabel(widget.data), style: const TextStyle(fontSize: 12, color: AppColors.textTertiary)),
                ]),
              ),
              IconButton(onPressed: _working ? null : () => Navigator.pop(context), icon: const Icon(Icons.close, size: 20)),
            ]),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _section('Quick presets', [
                  Row(children: [
                    _preset('Item name + Qty only', Icons.format_list_numbered, o.presetItemQty),
                    const SizedBox(width: 10),
                    _preset('Full day-end report', Icons.summarize_outlined, o.presetFull),
                  ]),
                ]),
                LayoutBuilder(builder: (ctx, c) {
                  final left = _section('Include', [
                    _check('Summary', o.summary, (v) => o.summary = v, hint: 'Bills, net sales, discount, tax'),
                    _check('Payment mode', o.payments, (v) => o.payments = v, hint: 'Cash / UPI / Card totals'),
                    _check('Order taken by', o.takenBy, (v) => o.takenBy = v, hint: 'POS counter vs each captain'),
                    _check('Day-wise', o.dayWise, (v) => o.dayWise = v, hint: 'For multi-day reports', enabled: widget.data.byDay.length > 1),
                    _check('Category-wise', o.categories, (v) => o.categories = v),
                    _check('Item-wise', o.items, (v) => o.items = v, hint: 'Which item sold how much'),
                    _check('Bill list', o.bills, (v) => o.bills = v, hint: 'Every bill with amount'),
                  ]);
                  final right = _section('Item list columns', [
                    _check('Item name', true, (_) {}, hint: 'Always printed', enabled: false),
                    _check('Qty sold', o.itemQty, (v) => o.itemQty = v, enabled: o.items),
                    _check('Average rate', o.itemRate, (v) => o.itemRate = v, enabled: o.items),
                    _check('Amount', o.itemAmount, (v) => o.itemAmount = v, enabled: o.items),
                    const Divider(height: 18),
                    _check('Group by category', o.groupByCategory, (v) => o.groupByCategory = v, enabled: o.items),
                    _check('Show variants (Half / Full…)', o.showVariants, (v) => o.showVariants = v, enabled: o.items),
                    const SizedBox(height: 6),
                    Row(children: [
                      const Text('Sort by', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
                      const SizedBox(width: 10),
                      for (final s in const [('qty', 'Qty'), ('name', 'Name'), ('amount', 'Amount')])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(s.$2, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: o.sortItems == s.$1 ? Colors.white : AppColors.textSecondary)),
                            selected: o.sortItems == s.$1,
                            selectedColor: AppColors.primary,
                            showCheckmark: false,
                            visualDensity: VisualDensity.compact,
                            onSelected: o.items ? (_) => setState(() => o.sortItems = s.$1) : null,
                          ),
                        ),
                    ]),
                  ]);
                  if (c.maxWidth < 560) return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [left, right]);
                  return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: left),
                    const SizedBox(width: 24),
                    Expanded(child: right),
                  ]);
                }),
                if (cats.isNotEmpty)
                  _section('Categories', [
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      FilterChip(
                        label: const Text('All', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                        selected: o.onlyCategories.isEmpty,
                        selectedColor: AppColors.primaryLight,
                        checkmarkColor: AppColors.primary,
                        onSelected: (_) => setState(() => o.onlyCategories.clear()),
                      ),
                      for (final c in cats)
                        FilterChip(
                          label: Text('${c.name} (${fmtQty(c.qty)})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          selected: o.onlyCategories.contains(c.name),
                          selectedColor: AppColors.primaryLight,
                          checkmarkColor: AppColors.primary,
                          onSelected: (v) => setState(() => v ? o.onlyCategories.add(c.name) : o.onlyCategories.remove(c.name)),
                        ),
                    ]),
                    const SizedBox(height: 4),
                    const Text('Pick one or more (e.g. only Pizza) — applies to category & item lists.',
                        style: TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                  ]),
              ]),
            ),
          ),
          // Actions
          Container(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.divider))),
            child: Row(children: [
              if (nothing)
                const Expanded(child: Text('Select at least one section', style: TextStyle(fontSize: 12, color: AppColors.error)))
              else
                const Spacer(),
              OutlinedButton.icon(
                onPressed: (_working || nothing) ? null : () => _run(widget.onPdf),
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('Save PDF', style: TextStyle(fontWeight: FontWeight.w700)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton.icon(
                onPressed: (_working || nothing) ? null : () => _run(widget.onPrint),
                icon: _working
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.print, size: 18, color: Colors.white),
                label: const Text('Print on bill printer', style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
