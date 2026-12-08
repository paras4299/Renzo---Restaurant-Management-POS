import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as spdf;
import 'package:uuid/uuid.dart';
import '../data/database_helper.dart';
import '../models/menu_model.dart';
import '../models/table_model.dart';
import '../providers/menu_provider.dart';
import '../providers/table_provider.dart';
import '../providers/order_provider.dart';
import '../theme/app_theme.dart';
import '../utils/print_service.dart';
import '../widgets/settings_ui.dart';
import '../utils/db_num.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int _index = 0;

  static const _pages = [
    (icon: Icons.restaurant_menu_rounded, title: 'Menu', desc: 'Categories, items, variants & prices'),
    (icon: Icons.table_restaurant_rounded, title: 'Tables', desc: 'Sections and table layout'),
    (icon: Icons.badge_outlined, title: 'Captains', desc: 'Waiter logins for the captain app'),
    (icon: Icons.print_rounded, title: 'Printers', desc: 'Bill & KOT printers, paper, copies'),
    (icon: Icons.storefront_rounded, title: 'Business & Tax', desc: 'Restaurant details, GST, language'),
  ];

  @override
  Widget build(BuildContext context) {
    final page = _pages[_index];
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Row(
        children: [
          // ── Left navigation ──
          Container(
            width: 264,
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(right: BorderSide(color: AppColors.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                  child: Row(children: [
                    Material(
                      color: AppColors.surfaceAlt,
                      borderRadius: BorderRadius.circular(9),
                      child: InkWell(
                        onTap: () => Navigator.pop(context),
                        borderRadius: BorderRadius.circular(9),
                        child: const Padding(
                          padding: EdgeInsets.all(9),
                          child: Icon(Icons.arrow_back, size: 18, color: AppColors.textPrimary),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Settings', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                      Text('Renzo POS', style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary)),
                    ]),
                  ]),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: Text('CONFIGURATION', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: AppColors.textTertiary)),
                ),
                for (var i = 0; i < _pages.length; i++) _navItem(i),
                const Spacer(),
                Container(
                  margin: const EdgeInsets.all(14),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: AppColors.surfaceAlt, borderRadius: BorderRadius.circular(10)),
                  child: const Row(children: [
                    Icon(Icons.verified_user_outlined, size: 18, color: AppColors.success),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text('Data is stored on this PC (renzo_pos.db). Back up the file regularly.',
                          style: TextStyle(fontSize: 11, color: AppColors.textSecondary, height: 1.35)),
                    ),
                  ]),
                ),
              ],
            ),
          ),
          // ── Content ──
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(28, 20, 28, 18),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(bottom: BorderSide(color: AppColors.border)),
                  ),
                  child: Row(children: [
                    Icon(page.icon, size: 22, color: AppColors.primary),
                    const SizedBox(width: 12),
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(page.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                      const SizedBox(height: 2),
                      Text(page.desc, style: const TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
                    ]),
                  ]),
                ),
                Expanded(
                  child: IndexedStack(
                    index: _index,
                    children: const [
                      _MenuManagementTab(),
                      _TableManagementTab(),
                      _CaptainManagementTab(),
                      _PrinterSettingsTab(),
                      _GeneralSettingsTab(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _navItem(int i) {
    final p = _pages[i];
    final sel = i == _index;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Material(
        color: sel ? AppColors.primaryLight : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: () => setState(() => _index = i),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(children: [
              Container(
                width: 34, height: 34,
                decoration: BoxDecoration(
                  color: sel ? AppColors.primary : AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(p.icon, size: 18, color: sel ? Colors.white : AppColors.textSecondary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.title, style: TextStyle(fontSize: 13.5, fontWeight: sel ? FontWeight.w800 : FontWeight.w600, color: sel ? AppColors.primary : AppColors.textPrimary)),
                  Text(p.desc, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ─── MENU MANAGEMENT TAB ───
class _MenuManagementTab extends StatefulWidget {
  const _MenuManagementTab();

  @override
  State<_MenuManagementTab> createState() => _MenuManagementTabState();
}

class _MenuManagementTabState extends State<_MenuManagementTab> {
  final TextEditingController _searchCtl = TextEditingController();
  String _q = '';
  final Set<String> _collapsed = {};

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<MenuProvider>(
      builder: (context, menuProvider, _) {
        final categories = menuProvider.allCategories;
        if (categories.isEmpty) {
          return SetEmpty(
            icon: Icons.restaurant_menu_outlined,
            title: 'No menu items yet',
            subtitle: 'Add items one by one, or import your full menu from a CSV or PDF file.',
            actions: [
              SetButton(label: 'Add Item', icon: Icons.add, onTap: () => _showAddItemDialog(context, categories)),
              SetButton.secondary(label: 'Add Category', icon: Icons.create_new_folder_outlined, onTap: () => _showAddCategoryDialog(context)),
              SetButton.secondary(label: 'Import CSV', icon: Icons.upload_file, onTap: () => _showCSVImportDialog(context)),
              SetButton.secondary(label: 'Import PDF', icon: Icons.picture_as_pdf_outlined, onTap: () => _showPDFImportDialog(context)),
            ],
          );
        }
        final q = _q.trim().toLowerCase();
        final totalItems = categories.fold<int>(0, (sum, c) => sum + c.items.length);
        final offItems = categories.fold<int>(0, (sum, c) => sum + c.items.where((i) => !i.isAvailable).length);
        final visible = <(MenuCategory, List<MenuItem>)>[];
        for (final c in categories) {
          final catMatch = q.isNotEmpty && c.name.toLowerCase().contains(q);
          final items = q.isEmpty || catMatch
              ? c.items
              : c.items.where((i) => i.name.toLowerCase().contains(q) || i.displayName.toLowerCase().contains(q)).toList();
          if (q.isEmpty || items.isNotEmpty) visible.add((c, items));
        }
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SetToolbar(
                  title: 'Menu Items',
                  count: '$totalItems items · ${categories.length} categories${offItems > 0 ? ' · $offItems off' : ''}',
                  search: TextField(
                    controller: _searchCtl,
                    onChanged: (v) => setState(() => _q = v),
                    decoration: InputDecoration(
                      hintText: 'Search items or categories',
                      prefixIcon: const Icon(Icons.search, size: 18),
                      suffixIcon: _q.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close, size: 16),
                              onPressed: () => setState(() { _searchCtl.clear(); _q = ''; }),
                            ),
                    ),
                  ),
                  actions: [
                    PopupMenuButton<String>(
                      tooltip: 'More actions',
                      offset: const Offset(0, 44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      onSelected: (v) {
                        switch (v) {
                          case 'csv': _showCSVImportDialog(context); break;
                          case 'pdf': _showPDFImportDialog(context); break;
                          case 'reorder': _showReorderCategoriesDialog(context, categories); break;
                          case 'sync': _syncAndCleanDb(context); break;
                          case 'delete': _showDeleteAllMenuDialog(context); break;
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'csv', child: ListTile(dense: true, leading: Icon(Icons.upload_file, size: 20), title: Text('Import from CSV'))),
                        PopupMenuItem(value: 'pdf', child: ListTile(dense: true, leading: Icon(Icons.picture_as_pdf_outlined, size: 20), title: Text('Import from PDF'))),
                        PopupMenuItem(value: 'reorder', child: ListTile(dense: true, leading: Icon(Icons.swap_vert, size: 20), title: Text('Reorder categories'))),
                        PopupMenuItem(value: 'sync', child: ListTile(dense: true, leading: Icon(Icons.cleaning_services_outlined, size: 20), title: Text('Merge duplicates & clean'))),
                        PopupMenuDivider(),
                        PopupMenuItem(value: 'delete', child: ListTile(dense: true, leading: Icon(Icons.delete_forever_outlined, size: 20, color: AppColors.error), title: Text('Delete entire menu', style: TextStyle(color: AppColors.error)))),
                      ],
                      child: const SetButton.secondary(label: 'More', icon: Icons.more_horiz),
                    ),
                    SetButton.secondary(label: 'Add Category', icon: Icons.create_new_folder_outlined, onTap: () => _showAddCategoryDialog(context)),
                    SetButton(label: 'Add Item', icon: Icons.add, onTap: () => _showAddItemDialog(context, categories)),
                  ],
                ),
                Expanded(
                  child: visible.isEmpty
                      ? SetEmpty(icon: Icons.search_off, title: 'No matching items', subtitle: 'Nothing matches "$_q".')
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                          itemCount: visible.length,
                          itemBuilder: (context, i) => _buildCategorySection(context, visible[i].$1, visible[i].$2),
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCategorySection(BuildContext context, MenuCategory cat, List<MenuItem> items) {
    final collapsed = _collapsed.contains(cat.name) && _q.isEmpty;
    final off = cat.items.where((i) => !i.isAvailable).length;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            color: const Color(0xFFF8F9FC),
            child: InkWell(
              onTap: () => setState(() => collapsed ? _collapsed.remove(cat.name) : _collapsed.add(cat.name)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Icon(collapsed ? Icons.chevron_right : Icons.expand_more, size: 20, color: AppColors.textTertiary),
                    const SizedBox(width: 6),
                    Container(
                      width: 30, height: 30,
                      decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(8)),
                      child: const Icon(Icons.folder_outlined, size: 16, color: AppColors.primary),
                    ),
                    const SizedBox(width: 10),
                    Text(cat.name, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                    if (cat.displayName.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(cat.displayName, style: const TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
                    ],
                    const SizedBox(width: 10),
                    SetPill('${cat.items.length} items'),
                    if (off > 0) ...[
                      const SizedBox(width: 6),
                      SetPill('$off off', color: AppColors.warning),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (!collapsed) ...items.map((item) => _buildItemTile(context, item)),
        ],
      ),
    );
  }

  Widget _buildItemTile(BuildContext context, MenuItem item) {
    final vegColor = item.isVeg ? const Color(0xFF43A047) : const Color(0xFFE53935);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 10, 12, 10),
      decoration: BoxDecoration(
        color: item.isAvailable ? Colors.white : const Color(0xFFFAFAFB),
        border: const Border(top: BorderSide(color: AppColors.borderLight)),
      ),
      child: Row(
        children: [
          Container(
            width: 16, height: 16,
            decoration: BoxDecoration(border: Border.all(color: vegColor, width: 1.5), borderRadius: BorderRadius.circular(3)),
            child: Center(child: Container(width: 7, height: 7, decoration: BoxDecoration(color: vegColor, shape: BoxShape.circle))),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(
                    child: Text(item.name, overflow: TextOverflow.ellipsis, style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: item.isAvailable ? AppColors.textPrimary : AppColors.textTertiary,
                      decoration: item.isAvailable ? null : TextDecoration.lineThrough,
                    )),
                  ),
                  if (item.displayName.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Flexible(child: Text(item.displayName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppColors.textTertiary))),
                  ],
                ]),
                if (item.hasVariants)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: item.variants.map((v) => Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(6)),
                        child: Text('${v.name} · \u20B9${v.price.toStringAsFixed(0)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.info)),
                      )).toList(),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            width: 80,
            child: Text(
              item.hasVariants ? 'from \u20B9${item.variants.map((v) => v.price).reduce((a, b) => a < b ? a : b).toStringAsFixed(0)}' : '\u20B9${item.price.toStringAsFixed(0)}',
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            ),
          ),
          const SizedBox(width: 18),
          Tooltip(
            message: item.isAvailable ? 'Available — tap to mark out of stock' : 'Out of stock — tap to make available',
            child: Switch(
              value: item.isAvailable,
              onChanged: (val) => context.read<MenuProvider>().toggleItemAvailability(item.id, val),
              activeColor: AppColors.success,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Edit',
            onPressed: () => _showEditItemDialog(context, item),
            icon: const Icon(Icons.edit_outlined, size: 18, color: AppColors.textSecondary),
          ),
          IconButton(
            tooltip: 'Delete',
            onPressed: () => _showDeleteConfirmation(context, item),
            icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.error),
          ),
        ],
      ),
    );
  }

  /// Merges duplicate categories (same name), removes empty categories,
  /// then reloads all POS providers so every screen reflects the latest DB.
  Future<void> _syncAndCleanDb(BuildContext context) async {
    final db = await DatabaseHelper.database;
    int mergedCats = 0;
    int removedEmpty = 0;
    int mergedItems = 0;

    // 1) Merge duplicate categories by normalized name (keep the lowest sort_order)
    final cats = await db.query('categories', orderBy: 'sort_order');
    final Map<String, String> keep = {}; // normalized name -> kept category id
    for (final c in cats) {
      final key = (c['name'] as String).trim().toLowerCase();
      final id = c['id'] as String;
      if (keep.containsKey(key)) {
        // Duplicate -> move its items to the kept category, then delete it
        final keptId = keep[key]!;
        await db.update('menu_items', {'category_id': keptId}, where: "category_id = ?", whereArgs: [id]);
        await db.delete('categories', where: "id = ?", whereArgs: [id]);
        mergedCats++;
      } else {
        keep[key] = id;
      }
    }

    // 2) Remove exact-duplicate items within a category (same name+price), keep one
    for (final keptId in keep.values) {
      final items = await db.query('menu_items', where: "category_id = ?", whereArgs: [keptId], orderBy: 'name');
      final seen = <String>{};
      for (final it in items) {
        final sig = '${(it['name'] as String).trim().toLowerCase()}|${it['price']}';
        if (seen.contains(sig)) {
          final itemId = it['id'] as String;
          await db.delete('item_variants', where: "item_id = ?", whereArgs: [itemId]);
          await db.delete('menu_items', where: "id = ?", whereArgs: [itemId]);
          mergedItems++;
        } else {
          seen.add(sig);
        }
      }
    }

    // 3) Remove empty categories
    final allCats = await db.query('categories');
    for (final c in allCats) {
      final cntRows = await db.rawQuery('SELECT COUNT(*) as n FROM menu_items WHERE category_id = ?', [c['id']]);
      final cnt = cntRows.isNotEmpty ? asInt(cntRows.first['n']) : 0;
      if (cnt == 0) {
        await db.delete('categories', where: "id = ?", whereArgs: [c['id']]);
        removedEmpty++;
      }
    }

    // 4) Reload everything
    if (!context.mounted) return;
    await context.read<MenuProvider>().loadMenu();
    await context.read<TableProvider>().loadTables();
    await context.read<OrderProvider>().loadOrders();

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Synced. Merged $mergedCats dup categories, removed $mergedItems dup items, $removedEmpty empty categories.'),
      backgroundColor: const Color(0xFF00897B),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 4),
    ));
  }

  void _showCSVImportDialog(BuildContext context) {
    final csvController = TextEditingController();
    bool importing = false;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          title: const Text('Import Menu from CSV', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 500,
            child: importing
                ? const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(height: 30),
                      CircularProgressIndicator(color: Color(0xFFD32F2F)),
                      SizedBox(height: 16),
                      Text('Importing menu items...', style: TextStyle(fontSize: 14, color: Color(0xFF666666))),
                      SizedBox(height: 6),
                      Text('Please wait, this may take a moment', style: TextStyle(fontSize: 12, color: Color(0xFF999999))),
                      SizedBox(height: 30),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Paste CSV data or pick a CSV file. Supported formats:', style: TextStyle(fontSize: 12, color: Color(0xFF666666))),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: const Color(0xFFF5F5F5), borderRadius: BorderRadius.circular(4)),
                        child: const Text('Simple: Category,Item Name,Price,Veg(1/0),Variants\nAdvanced (PetPooja): Name,Category,Price,Attributes,Variation columns\n\nVariants format: Name:Price|Name:Price', style: TextStyle(fontSize: 11, fontFamily: 'monospace', color: Color(0xFF555555))),
                      ),
                      const SizedBox(height: 8),
                      Material(
                        color: const Color(0xFF1565C0),
                        borderRadius: BorderRadius.circular(6),
                        child: InkWell(
                          onTap: () async {
                            final result = await FilePicker.platform.pickFiles(
                              type: FileType.custom,
                              allowedExtensions: ['csv'],
                            );
                            if (result != null && result.files.isNotEmpty && result.files.first.path != null) {
                              final file = File(result.files.first.path!);
                              final content = await file.readAsString();
                              csvController.text = content;
                            }
                          },
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.file_open, color: Colors.white, size: 16),
                                SizedBox(width: 6),
                                Text('Pick CSV File', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: csvController,
                        maxLines: 10,
                        decoration: const InputDecoration(
                          hintText: 'Paste CSV here or use Pick CSV File button above...',
                          border: OutlineInputBorder(),
                          isDense: true,
                          contentPadding: EdgeInsets.all(12),
                        ),
                        style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                      ),
                    ],
                  ),
          ),
          actions: importing
              ? []
              : [
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                  ElevatedButton(
                    onPressed: () async {
                      final csv = csvController.text.trim();
                      if (csv.isEmpty) return;
                      setDState(() => importing = true);
                      await _importCSV(context, csv);
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
                    child: const Text('Import', style: TextStyle(color: Colors.white)),
                  ),
                ],
        ),
      ),
    );
  }

  Future<void> _importCSV(BuildContext context, String csv) async {
    final db = await DatabaseHelper.database;
    // Normalize line endings (Windows \r\n → \n)
    final normalizedCsv = csv.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalizedCsv.split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) return;
    int imported = 0;
    int failed = 0;

    // Clear existing menu before import to avoid duplicates
    await db.delete('item_variants');
    await db.delete('menu_items');
    await db.delete('categories');

    // Auto-detect format: check if first line is a header with "Name" and "Category"
    final firstLine = lines.first.toLowerCase();
    final isPetPoojaFormat = firstLine.contains('name') && firstLine.contains('category') && firstLine.contains('price');

    if (isPetPoojaFormat) {
      // PetPooja/Advanced CSV format
      final headers = _parseCSVLine(lines.first);
      final nameIdx = headers.indexWhere((h) => h.toLowerCase().trim() == 'name');
      final catIdx = headers.indexWhere((h) => h.toLowerCase().trim() == 'category');
      final priceIdx = headers.indexWhere((h) => h.toLowerCase().trim() == 'price');
      final attrIdx = headers.indexWhere((h) => h.toLowerCase().trim() == 'attributes');

      // Find ALL variation column pairs
      List<int> varNameIndices = [];
      List<int> varPriceIndices = [];
      for (int i = 0; i < headers.length; i++) {
        final h = headers[i].toLowerCase().trim();
        if (h == 'variation') varNameIndices.add(i);
        if (h == 'variation_price') varPriceIndices.add(i);
      }

      // Track categories by normalized name. Pre-load existing categories from
      // the DB so re-importing/editing reuses them instead of creating duplicates.
      final Map<String, String> categoryMap = {};
      final existingCats = await db.query('categories');
      int catSortOrder = existingCats.length;
      for (final c in existingCats) {
        categoryMap[(c['name'] as String).trim().toLowerCase()] = c['id'] as String;
      }

      for (int i = 1; i < lines.length; i++) {
        try {
          final parts = _parseCSVLine(lines[i]);
          if (parts.length <= nameIdx || parts.length <= catIdx) continue;

          final itemName = parts[nameIdx].replaceAll('"', '').trim();
          final categoryName = parts[catIdx].replaceAll('"', '').trim();
          if (itemName.isEmpty || categoryName.isEmpty) continue;

          final price = priceIdx >= 0 && priceIdx < parts.length ? (double.tryParse(parts[priceIdx].replaceAll('"', '').trim()) ?? 0) : 0.0;
          final isVeg = attrIdx >= 0 && attrIdx < parts.length ? (parts[attrIdx].toLowerCase().contains('veg') && !parts[attrIdx].toLowerCase().contains('non') ? 1 : 0) : 1;

          // Reuse existing category (case-insensitive) or create a new one
          final catKey = categoryName.toLowerCase();
          String catId;
          if (categoryMap.containsKey(catKey)) {
            catId = categoryMap[catKey]!;
          } else {
            catId = const Uuid().v4();
            categoryMap[catKey] = catId;
            await db.insert('categories', {'id': catId, 'name': categoryName, 'display_name': '', 'sort_order': catSortOrder++});
          }

          // Skip if this item already exists in this category (avoid duplicates)
          final dup = await db.query('menu_items', where: "name = ? AND category_id = ?", whereArgs: [itemName, catId]);
          if (dup.isNotEmpty) { continue; }

          // Collect all variants
          List<MapEntry<String, double>> variants = [];
          for (int v = 0; v < varNameIndices.length && v < varPriceIndices.length; v++) {
            final vnIdx = varNameIndices[v];
            final vpIdx = varPriceIndices[v];
            if (vnIdx < parts.length && vpIdx < parts.length) {
              final vName = parts[vnIdx].replaceAll('"', '').trim();
              final vPrice = double.tryParse(parts[vpIdx].replaceAll('"', '').trim()) ?? 0;
              if (vName.isNotEmpty && vPrice > 0) {
                variants.add(MapEntry(vName, vPrice));
              }
            }
          }

          final basePrice = price > 0 ? price : (variants.isNotEmpty ? variants.first.value : 0);

          // Insert item with UUID
          final itemId = const Uuid().v4();
          await db.insert('menu_items', {'id': itemId, 'name': itemName, 'display_name': '', 'price': basePrice, 'category_id': catId, 'is_veg': isVeg, 'is_available': 1});

          // Insert variants
          for (final variant in variants) {
            await db.insert('item_variants', {'item_id': itemId, 'variant_name': variant.key, 'price': variant.value});
          }

          imported++;
        } catch (e) {
          failed++;
          debugPrint('CSV import error line $i: $e');
        }
      }
    } else {
      // Simple format: Category,Item,Price,Veg,Variants
      final Map<String, String> categoryMap = {};
      final existingCats = await db.query('categories');
      int catSortOrder = existingCats.length;
      for (final c in existingCats) {
        categoryMap[(c['name'] as String).trim().toLowerCase()] = c['id'] as String;
      }

      for (int i = 0; i < lines.length; i++) {
        try {
          final parts = _parseCSVLine(lines[i]);
          if (parts.length < 3) continue;

          final categoryName = parts[0].replaceAll('"', '').trim();
          final itemName = parts[1].replaceAll('"', '').trim();
          if (categoryName.isEmpty || itemName.isEmpty) continue;
          final price = double.tryParse(parts[2].replaceAll('"', '').trim()) ?? 0;
          final isVeg = parts.length > 3 ? (parts[3].trim() == '1' ? 1 : 0) : 1;
          final variantsStr = parts.length > 4 ? parts[4].trim() : '';

          final catKey = categoryName.toLowerCase();
          String catId;
          if (categoryMap.containsKey(catKey)) {
            catId = categoryMap[catKey]!;
          } else {
            catId = const Uuid().v4();
            categoryMap[catKey] = catId;
            await db.insert('categories', {'id': catId, 'name': categoryName, 'display_name': '', 'sort_order': catSortOrder++});
          }

          // Skip if this item already exists in this category (avoid duplicates)
          final dup = await db.query('menu_items', where: "name = ? AND category_id = ?", whereArgs: [itemName, catId]);
          if (dup.isNotEmpty) { continue; }

          final itemId = const Uuid().v4();
          await db.insert('menu_items', {'id': itemId, 'name': itemName, 'display_name': '', 'price': price, 'category_id': catId, 'is_veg': isVeg, 'is_available': 1});

          if (variantsStr.isNotEmpty) {
            final variantParts = variantsStr.split('|');
            for (final vp in variantParts) {
              final vSplit = vp.split(':');
              if (vSplit.length == 2) {
                await db.insert('item_variants', {'item_id': itemId, 'variant_name': vSplit[0].trim(), 'price': double.tryParse(vSplit[1].trim()) ?? price});
              }
            }
          }
          imported++;
        } catch (e) {
          failed++;
          debugPrint('CSV import error line $i: $e');
        }
      }
    }

    if (context.mounted) {
      context.read<MenuProvider>().loadMenu();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Imported $imported items${failed > 0 ? ' ($failed failed)' : ''} successfully'),
          backgroundColor: failed > 0 ? const Color(0xFFFF8F00) : const Color(0xFF43A047),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  List<String> _parseCSVLine(String line) {
    final result = <String>[];
    bool inQuotes = false;
    StringBuffer current = StringBuffer();

    for (int i = 0; i < line.length; i++) {
      final char = line[i];
      if (char == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          current.write('"');
          i++; // skip escaped quote
        } else {
          inQuotes = !inQuotes;
        }
      } else if (char == ',' && !inQuotes) {
        result.add(current.toString().trim());
        current = StringBuffer();
      } else {
        current.write(char);
      }
    }
    result.add(current.toString().trim());
    return result;
  }

  void _showDeleteAllMenuDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFD32F2F), size: 24),
            SizedBox(width: 10),
            Text('Delete Entire Menu', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ],
        ),
        content: const Text(
          'This will permanently delete ALL categories, menu items, and variants.\n\nThis action cannot be undone. Are you sure?',
          style: TextStyle(fontSize: 13, color: Color(0xFF555555)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final db = await DatabaseHelper.database;
              await db.delete('item_variants');
              await db.delete('menu_items');
              await db.delete('categories');
              if (context.mounted) {
                context.read<MenuProvider>().loadMenu();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('All menu items deleted'), backgroundColor: Color(0xFFD32F2F), behavior: SnackBarBehavior.floating),
                );
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
            child: const Text('Delete All', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  void _showPDFImportDialog(BuildContext context) async {
    // Pick PDF file
    final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
    if (result == null || result.files.isEmpty) return;
    final filePath = result.files.first.path;
    if (filePath == null) return;

    // Extract text from PDF
    String extractedText = '';
    try {
      final bytes = File(filePath).readAsBytesSync();
      final document = spdf.PdfDocument(inputBytes: bytes);
      final textExtractor = spdf.PdfTextExtractor(document);
      for (int i = 0; i < document.pages.count; i++) {
        extractedText += textExtractor.extractText(startPageIndex: i);
        extractedText += '\n';
      }
      document.dispose();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error reading PDF: $e'), backgroundColor: const Color(0xFFD32F2F), behavior: SnackBarBehavior.floating));
      }
      return;
    }

    if (extractedText.trim().isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No text found in PDF. Try copy-pasting text manually via CSV import.'), behavior: SnackBarBehavior.floating));
      }
      return;
    }

    // Parse items from text
    final parsedItems = _parseMenuFromText(extractedText);

    if (!context.mounted) return;

    // Show preview dialog
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Row(children: [
        const Icon(Icons.picture_as_pdf, color: Color(0xFF8E24AA), size: 20),
        const SizedBox(width: 10),
        Text('PDF Import - ${parsedItems.length} items detected', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
      ]),
      content: SizedBox(width: 500, height: 400, child: Column(children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0xFFF5F5F5), borderRadius: BorderRadius.circular(8)),
          child: Text('Detected ${parsedItems.length} menu items from PDF. Review below and click Import.', style: const TextStyle(fontSize: 12, color: Color(0xFF666666))),
        ),
        const SizedBox(height: 10),
        Expanded(child: ListView.builder(
          itemCount: parsedItems.length,
          itemBuilder: (ctx, i) {
            final item = parsedItems[i];
            return Container(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFF0F0F0)))),
              child: Row(children: [
                SizedBox(width: 30, child: Text('${i + 1}', style: const TextStyle(fontSize: 11, color: Color(0xFF999999)))),
                Expanded(child: Text(item['name'] ?? '', style: const TextStyle(fontSize: 12))),
                Text('\u20B9${item['price'] ?? 0}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF2E7D32))),
                const SizedBox(width: 10),
                Text(item['category'] ?? 'General', style: const TextStyle(fontSize: 10, color: Color(0xFF888888))),
              ]),
            );
          },
        )),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () async {
            Navigator.pop(ctx);
            await _importParsedItems(context, parsedItems);
          },
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF8E24AA)),
          child: const Text('Import All', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        ),
      ],
    ));
  }

  List<Map<String, String>> _parseMenuFromText(String text) {
    final items = <Map<String, String>>[];
    final lines = text.split('\n').where((l) => l.trim().isNotEmpty).toList();
    String currentCategory = 'General';

    for (final line in lines) {
      final trimmed = line.trim();

      // Try to detect price pattern (number at end of line)
      final priceMatch = RegExp(r'[\u20B9₹]?\s*(\d+\.?\d*)\s*$').firstMatch(trimmed);
      if (priceMatch != null) {
        final price = priceMatch.group(1) ?? '0';
        final name = trimmed.substring(0, priceMatch.start).trim().replaceAll(RegExp(r'[\.]{2,}'), '').trim();
        if (name.isNotEmpty && name.length > 2) {
          items.add({'name': name, 'price': price, 'category': currentCategory});
        }
      } else if (trimmed.length < 30 && !trimmed.contains(RegExp(r'\d')) && trimmed == trimmed.toUpperCase()) {
        // Likely a category header (short, no numbers, uppercase)
        currentCategory = trimmed[0] + trimmed.substring(1).toLowerCase();
      } else if (trimmed.length < 25 && !trimmed.contains(RegExp(r'\d'))) {
        // Could be a category
        currentCategory = trimmed;
      }
    }
    return items;
  }

  Future<void> _importParsedItems(BuildContext context, List<Map<String, String>> items) async {
    final db = await DatabaseHelper.database;
    int imported = 0;
    for (final item in items) {
      final categoryName = item['category'] ?? 'General';
      final catId = 'cat_${categoryName.toLowerCase().replaceAll(' ', '_').replaceAll('&', 'and')}';
      final existing = await db.query('categories', where: "id = ?", whereArgs: [catId]);
      if (existing.isEmpty) {
        final maxSort = await db.rawQuery('SELECT MAX(sort_order) as m FROM categories');
        final nextSort = asInt(maxSort.first['m']) + 1;
        await db.insert('categories', {'id': catId, 'name': categoryName, 'display_name': '', 'sort_order': nextSort});
      }
      final itemId = '${catId}_${(item['name'] ?? '').toLowerCase().replaceAll(' ', '_')}_${DateTime.now().millisecondsSinceEpoch}';
      await db.insert('menu_items', {
        'id': itemId, 'name': item['name'], 'display_name': '', 'price': double.tryParse(item['price'] ?? '0') ?? 0,
        'category_id': catId, 'is_veg': 1, 'is_available': 1,
      });
      imported++;
    }
    if (context.mounted) {
      context.read<MenuProvider>().loadMenu();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Imported $imported items from PDF'), backgroundColor: const Color(0xFF43A047), behavior: SnackBarBehavior.floating));
    }
  }

  void _showAddCategoryDialog(BuildContext context) {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Category', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Category Name',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty) {
                context.read<MenuProvider>().addCategory(controller.text.trim());
                Navigator.pop(ctx);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
            child: const Text('Add', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showReorderCategoriesDialog(BuildContext context, List<MenuCategory> categories) {
    final menuProvider = context.read<MenuProvider>();
    final orderedNames = categories.map((c) => c.name).toList();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: Container(
            width: 480,
            constraints: const BoxConstraints(maxHeight: 600),
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: const Color(0xFFF3E5F5), borderRadius: BorderRadius.circular(8)),
                    child: const Icon(Icons.swap_vert, size: 18, color: Color(0xFF7B1FA2)),
                  ),
                  const SizedBox(width: 12),
                  const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Reorder Categories', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    Text('Drag to reorder. This affects POS & Captain App', style: TextStyle(fontSize: 11, color: Color(0xFF888888))),
                  ]),
                  const Spacer(),
                  InkWell(
                    onTap: () => Navigator.pop(ctx),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(color: const Color(0xFFF5F5F5), borderRadius: BorderRadius.circular(6)),
                      child: const Icon(Icons.close, size: 18, color: Color(0xFF666666)),
                    ),
                  ),
                ]),
                const SizedBox(height: 16),
                Flexible(
                  child: ReorderableListView.builder(
                    shrinkWrap: true,
                    itemCount: orderedNames.length,
                    onReorder: (oldIdx, newIdx) {
                      setDState(() {
                        if (newIdx > oldIdx) newIdx -= 1;
                        final item = orderedNames.removeAt(oldIdx);
                        orderedNames.insert(newIdx, item);
                      });
                    },
                    itemBuilder: (ctx, i) {
                      final name = orderedNames[i];
                      return Container(
                        key: ValueKey(name),
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE0E0E0)),
                        ),
                        child: Row(children: [
                          Container(
                            width: 28, height: 28,
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFEBEE),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            alignment: Alignment.center,
                            child: Text('${i + 1}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFFD32F2F))),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF222222))),
                          ),
                          const Icon(Icons.drag_handle, size: 20, color: Color(0xFF999999)),
                        ]),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                  const SizedBox(width: 10),
                  ElevatedButton(
                    onPressed: () async {
                      // Save new sort order to DB
                      final db = await DatabaseHelper.database;
                      for (int i = 0; i < orderedNames.length; i++) {
                        await db.update('categories', {'sort_order': i}, where: "name = ?", whereArgs: [orderedNames[i]]);
                      }
                      await menuProvider.loadMenu();
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Category order saved'), backgroundColor: Color(0xFF43A047), behavior: SnackBarBehavior.floating),
                        );
                      }
                    },
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF7B1FA2)),
                    child: const Text('Save Order', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showAddItemDialog(BuildContext context, List<MenuCategory> categories) {
    final nameController = TextEditingController();
    final priceController = TextEditingController();
    String selectedCategory = categories.isNotEmpty ? categories.first.name : '';
    bool isVeg = true;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add Menu Item', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: 'Item Name', border: OutlineInputBorder(), isDense: true),
                  autofocus: true,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: priceController,
                  decoration: const InputDecoration(labelText: 'Price (₹)', border: OutlineInputBorder(), isDense: true),
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: selectedCategory.isNotEmpty ? selectedCategory : null,
                  decoration: const InputDecoration(labelText: 'Category', border: OutlineInputBorder(), isDense: true),
                  items: categories.map((c) => DropdownMenuItem(value: c.name, child: Text(c.name))).toList(),
                  onChanged: (val) => setDialogState(() => selectedCategory = val ?? ''),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Text('Type: ', style: TextStyle(fontSize: 13)),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('Veg'),
                      selected: isVeg,
                      onSelected: (v) => setDialogState(() => isVeg = true),
                      selectedColor: Colors.green.shade100,
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('Non-Veg'),
                      selected: !isVeg,
                      onSelected: (v) => setDialogState(() => isVeg = false),
                      selectedColor: Colors.red.shade100,
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                if (nameController.text.trim().isEmpty || priceController.text.trim().isEmpty) return;
                final price = double.tryParse(priceController.text.trim());
                if (price == null) return;
                final catId = await context.read<MenuProvider>().getCategoryId(selectedCategory);
                if (catId != null) {
                  await context.read<MenuProvider>().addMenuItem(nameController.text.trim(), price, catId, isVeg);
                }
                if (ctx.mounted) Navigator.pop(ctx);
              },
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
              child: const Text('Add', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  void _showEditItemDialog(BuildContext context, MenuItem item) {
    final nameController = TextEditingController(text: item.name);
    final displayNameController = TextEditingController(text: item.displayName);
    final priceController = TextEditingController(text: item.price.toStringAsFixed(0));
    bool isVeg = item.isVeg;
    List<Map<String, dynamic>> variants = item.variants.map((v) => {'name': v.name, 'price': v.price}).toList();
    final varNameController = TextEditingController();
    final varPriceController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Edit Menu Item', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameController,
                    decoration: const InputDecoration(labelText: 'Item Name (English)', border: OutlineInputBorder(), isDense: true),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: displayNameController,
                    decoration: const InputDecoration(labelText: 'Display Name (ગુજરાતી / Local)', hintText: 'e.g. અમેરિકન પિઝા', border: OutlineInputBorder(), isDense: true),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: priceController,
                    decoration: const InputDecoration(labelText: 'Base Price (\u20B9)', border: OutlineInputBorder(), isDense: true),
                    keyboardType: TextInputType.number,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text('Type: ', style: TextStyle(fontSize: 13)),
                      const SizedBox(width: 8),
                      ChoiceChip(label: const Text('Veg'), selected: isVeg, onSelected: (v) => setDialogState(() => isVeg = true), selectedColor: Colors.green.shade100),
                      const SizedBox(width: 8),
                      ChoiceChip(label: const Text('Non-Veg'), selected: !isVeg, onSelected: (v) => setDialogState(() => isVeg = false), selectedColor: Colors.red.shade100),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Divider(),
                  const SizedBox(height: 8),
                  const Text('Variants (e.g. Half/Full, Regular/Cheese Burst)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  // Existing variants
                  ...variants.asMap().entries.map((entry) => Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(color: const Color(0xFFF5F5F5), borderRadius: BorderRadius.circular(6)),
                    child: Row(
                      children: [
                        Expanded(child: Text(entry.value['name'] as String, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500))),
                        Text('\u20B9${(entry.value['price'] as double).toStringAsFixed(0)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF2E7D32))),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () => setDialogState(() => variants.removeAt(entry.key)),
                          child: const Icon(Icons.close, size: 16, color: Color(0xFFD32F2F)),
                        ),
                      ],
                    ),
                  )),
                  // Add new variant
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: varNameController,
                          decoration: const InputDecoration(hintText: 'Variant name', border: OutlineInputBorder(), isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10)),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: varPriceController,
                          decoration: const InputDecoration(hintText: 'Price', border: OutlineInputBorder(), isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10)),
                          keyboardType: TextInputType.number,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: () {
                          final vName = varNameController.text.trim();
                          final vPrice = double.tryParse(varPriceController.text.trim());
                          if (vName.isEmpty || vPrice == null) return;
                          setDialogState(() {
                            variants.add({'name': vName, 'price': vPrice});
                            varNameController.clear();
                            varPriceController.clear();
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(color: const Color(0xFF43A047), borderRadius: BorderRadius.circular(6)),
                          child: const Icon(Icons.add, color: Colors.white, size: 18),
                        ),
                      ),
                    ],
                  ),
                  if (variants.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('No variants = single price item', style: TextStyle(fontSize: 11, color: Color(0xFF999999))),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                if (nameController.text.trim().isEmpty || priceController.text.trim().isEmpty) return;
                final price = double.tryParse(priceController.text.trim());
                if (price == null) return;
                final menuProvider = context.read<MenuProvider>();
                menuProvider.updateMenuItem(item.id, nameController.text.trim(), price, isVeg);
                menuProvider.updateDisplayName(item.id, displayNameController.text.trim());
                // Save variants
                menuProvider.setVariants(item.id, variants.map((v) => ItemVariant(name: v['name'] as String, price: v['price'] as double)).toList());
                Navigator.pop(ctx);
              },
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
              child: const Text('Save', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  void _showDeleteConfirmation(BuildContext context, MenuItem item) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Item', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        content: Text('Are you sure you want to delete "${item.name}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              context.read<MenuProvider>().deleteMenuItem(item.id);
              Navigator.pop(ctx);
            },
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}

// ─── TABLE MANAGEMENT TAB ───
class _TableManagementTab extends StatelessWidget {
  const _TableManagementTab();

  static Color _statusColor(TableStatus s) => switch (s) {
        TableStatus.blank => AppColors.textTertiary,
        TableStatus.running => AppColors.info,
        TableStatus.runningKOT => AppColors.warning,
        TableStatus.printed => AppColors.success,
        TableStatus.paid => AppColors.success,
      };

  @override
  Widget build(BuildContext context) {
    return Consumer<TableProvider>(
      builder: (context, tableProvider, _) {
        final sections = tableProvider.sections;
        if (sections.isEmpty) {
          return SetEmpty(
            icon: Icons.table_restaurant_outlined,
            title: 'No tables yet',
            subtitle: 'Create a section (e.g. Family, Garden, AC Hall) and add tables to it.',
            actions: [SetButton(label: 'Add Section', icon: Icons.add, onTap: () => _showAddSectionDialog(context))],
          );
        }
        final total = sections.fold<int>(0, (sum, s) => sum + s.tables.length);
        final occupied = sections.fold<int>(0, (sum, s) => sum + s.tables.where((t) => t.status != TableStatus.blank).length);
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Container(
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SetToolbar(
                  title: 'Table Sections',
                  count: '$total tables · $occupied occupied',
                  actions: [SetButton(label: 'Add Section', icon: Icons.add, onTap: () => _showAddSectionDialog(context))],
                ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: sections.length,
                    itemBuilder: (context, index) {
                      final section = sections[index];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(12)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                              decoration: const BoxDecoration(
                                color: Color(0xFFF8F9FC),
                                borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.chair_alt_outlined, size: 18, color: AppColors.primary),
                                  const SizedBox(width: 10),
                                  Text(section.name, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                                  const SizedBox(width: 10),
                                  SetPill('${section.tables.length} tables'),
                                  const Spacer(),
                                  SetButton.secondary(label: 'Add Tables', icon: Icons.add, dense: true, color: AppColors.info, onTap: () => _showAddTableDialog(context, section.name)),
                                  const SizedBox(width: 6),
                                  IconButton(
                                    tooltip: 'Delete section',
                                    onPressed: () => _confirmDeleteSection(context, section.name),
                                    icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.error),
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(14),
                              child: section.tables.isEmpty
                                  ? const Text('No tables in this section yet', style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary))
                                  : Wrap(
                                      spacing: 10,
                                      runSpacing: 10,
                                      children: section.tables.map((table) {
                                        final c = _statusColor(table.status);
                                        final busy = table.status != TableStatus.blank;
                                        return Container(
                                          width: 92,
                                          padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
                                          decoration: BoxDecoration(
                                            color: busy ? c.withValues(alpha: 0.06) : Colors.white,
                                            border: Border.all(color: busy ? c.withValues(alpha: 0.5) : AppColors.border),
                                            borderRadius: BorderRadius.circular(9),
                                          ),
                                          child: Row(children: [
                                            Expanded(
                                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                                Text(table.label, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                                                Text(busy ? 'In use' : 'Free', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: c)),
                                              ]),
                                            ),
                                            InkWell(
                                              onTap: () => _confirmDeleteTable(context, table.id, table.label),
                                              borderRadius: BorderRadius.circular(6),
                                              child: const Padding(
                                                padding: EdgeInsets.all(4),
                                                child: Icon(Icons.close, size: 15, color: AppColors.textTertiary),
                                              ),
                                            ),
                                          ]),
                                        );
                                      }).toList(),
                                    ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showAddSectionDialog(BuildContext context) {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Section', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Section Name',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty) {
                context.read<TableProvider>().addSection(controller.text.trim());
                Navigator.pop(ctx);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
            child: const Text('Add', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showAddTableDialog(BuildContext context, String sectionName) {
    final prefixController = TextEditingController();
    final fromController = TextEditingController();
    final toController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final prefix = prefixController.text.trim();
          final from = int.tryParse(fromController.text.trim());
          final toRaw = toController.text.trim();
          final to = toRaw.isEmpty ? from : int.tryParse(toRaw);
          String preview = '';
          if (from != null && to != null) {
            final a = from <= to ? from : to;
            final b = from <= to ? to : from;
            if (b - a >= 1) {
              preview = 'Will add: $prefix$a, $prefix${a + 1}${b - a > 1 ? ', …, ' : ', '}$prefix$b';
            } else {
              preview = 'Will add: $prefix$a';
            }
          }
          return AlertDialog(
            title: Text('Add Tables to $sectionName', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: prefixController,
                    onChanged: (_) => setLocal(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Prefix (optional)',
                      hintText: 'e.g. T  (leave blank for numbers only)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: fromController,
                          autofocus: true,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setLocal(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Number',
                            hintText: 'e.g. 1',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: toController,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setLocal(() {}),
                          decoration: const InputDecoration(
                            labelText: 'To (optional)',
                            hintText: 'e.g. 10',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (preview.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(preview, style: const TextStyle(fontSize: 12, color: Color(0xFF1565C0), fontWeight: FontWeight.w600)),
                  ],
                  const SizedBox(height: 6),
                  const Text('Enter a single number, or a range using "Number" and "To".',
                      style: TextStyle(fontSize: 11, color: Color(0xFF999999))),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: () async {
                  final p = prefixController.text.trim();
                  final f = int.tryParse(fromController.text.trim());
                  final tRaw = toController.text.trim();
                  final t = tRaw.isEmpty ? f : int.tryParse(tRaw);
                  if (f == null || t == null) return;
                  final added = await ctx.read<TableProvider>().addTableRange(sectionName, p, f, t);
                  if (ctx.mounted) {
                    Navigator.pop(ctx);
                    if (added == 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('No tables added (already exist)'), backgroundColor: Color(0xFFD32F2F)),
                      );
                    }
                  }
                },
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
                child: const Text('Add', style: TextStyle(color: Colors.white)),
              ),
            ],
          );
        },
      ),
    );
  }

  void _confirmDeleteTable(BuildContext context, String tableId, String label) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Table', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        content: Text('Delete table "$label"? This cannot be undone.', style: const TextStyle(fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final ok = await ctx.read<TableProvider>().deleteTable(tableId);
              if (ctx.mounted) Navigator.pop(ctx);
              if (!ok && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Cannot delete "$label" — it has a running order'), backgroundColor: const Color(0xFFD32F2F)),
                );
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteSection(BuildContext context, String sectionName) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Section', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        content: Text('Delete section "$sectionName" and all its tables? This cannot be undone.', style: const TextStyle(fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final ok = await ctx.read<TableProvider>().deleteSection(sectionName);
              if (ctx.mounted) Navigator.pop(ctx);
              if (!ok && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Cannot delete "$sectionName" — some tables have running orders'), backgroundColor: const Color(0xFFD32F2F)),
                );
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}

// ─── CAPTAIN MANAGEMENT TAB ───
class _CaptainManagementTab extends StatefulWidget {
  const _CaptainManagementTab();

  @override
  State<_CaptainManagementTab> createState() => _CaptainManagementTabState();
}

class _CaptainManagementTabState extends State<_CaptainManagementTab> {
  List<Map<String, dynamic>> _captains = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadCaptains();
  }

  Future<void> _loadCaptains() async {
    final db = await DatabaseHelper.database;
    final rows = await db.query('captain_users', orderBy: 'name');
    if (!mounted) return;
    setState(() { _captains = rows.map((r) => Map<String, dynamic>.from(r)).toList(); _loading = false; });
  }

  Future<void> _toggleCaptain(Map<String, dynamic> c, bool active) async {
    final db = await DatabaseHelper.database;
    await db.update('captain_users', {'is_active': active ? 1 : 0}, where: 'id = ?', whereArgs: [c['id']]);
    _loadCaptains();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator(color: AppColors.primary));
    if (_captains.isEmpty) {
      return SetEmpty(
        icon: Icons.badge_outlined,
        title: 'No captains yet',
        subtitle: 'Add a captain so waiters can take orders from their phone using the Renzo Captain app.',
        actions: [SetButton(label: 'Add Captain', icon: Icons.person_add_alt_1_outlined, onTap: _showAddCaptainDialog)],
      );
    }
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
        child: Column(
          children: [
            SetToolbar(
              title: 'Captain / Waiter Logins',
              count: '${_captains.length}',
              actions: [SetButton(label: 'Add Captain', icon: Icons.person_add_alt_1_outlined, onTap: _showAddCaptainDialog)],
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 6),
                itemCount: _captains.length,
                separatorBuilder: (_, __) => const Divider(height: 1, indent: 76, color: AppColors.borderLight),
                itemBuilder: (context, index) {
                  final captain = _captains[index];
                  final name = asStr(captain['name']);
                  final active = asInt(captain['is_active'], 1) == 1;
                  final initials = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).map((p) => p[0].toUpperCase()).take(2).join();
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: active ? AppColors.primaryLight : AppColors.surfaceAlt,
                          child: Text(initials.isEmpty ? '?' : initials, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: active ? AppColors.primary : AppColors.textTertiary)),
                        ),
                        const SizedBox(width: 16),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text('Username: ${asStr(captain['username'])}', style: const TextStyle(fontSize: 12, color: AppColors.textTertiary)),
                        ])),
                        SetPill(active ? 'Active' : 'Disabled', color: active ? AppColors.success : AppColors.error),
                        const SizedBox(width: 12),
                        Tooltip(
                          message: active ? 'Disable login' : 'Enable login',
                          child: Switch(value: active, activeColor: AppColors.success, onChanged: (v) => _toggleCaptain(captain, v)),
                        ),
                        IconButton(
                          tooltip: 'Delete captain',
                          onPressed: () => _confirmDeleteCaptain(asStr(captain['id']), name),
                          icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.error),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDeleteCaptain(String id, String name) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete $name?', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        content: const Text('This captain will no longer be able to log in. Past orders are kept.', style: TextStyle(fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () { Navigator.pop(ctx); _deleteCaptain(id); },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showAddCaptainDialog() {
    final nameC = TextEditingController();
    final usernameC = TextEditingController();
    final passwordC = TextEditingController();
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: const Text('Add Captain', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      content: SizedBox(width: 320, child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: nameC, decoration: const InputDecoration(labelText: 'Full Name', border: OutlineInputBorder(), isDense: true)),
        const SizedBox(height: 12),
        TextField(controller: usernameC, decoration: const InputDecoration(labelText: 'Username', border: OutlineInputBorder(), isDense: true)),
        const SizedBox(height: 12),
        TextField(controller: passwordC, decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder(), isDense: true)),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () async {
            if (nameC.text.trim().isEmpty || usernameC.text.trim().isEmpty || passwordC.text.trim().isEmpty) return;
            final db = await DatabaseHelper.database;
            final dup = await db.query('captain_users', where: 'LOWER(username) = ?', whereArgs: [usernameC.text.trim().toLowerCase()]);
            if (dup.isNotEmpty) {
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('This username already exists'), behavior: SnackBarBehavior.floating));
              }
              return;
            }
            final id = DateTime.now().millisecondsSinceEpoch.toString();
            await db.insert('captain_users', {'id': id, 'username': usernameC.text.trim(), 'password': passwordC.text.trim(), 'name': nameC.text.trim(), 'is_active': 1});
            if (ctx.mounted) Navigator.pop(ctx);
            _loadCaptains();
          },
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
          child: const Text('Add', style: TextStyle(color: Colors.white)),
        ),
      ],
    ));
  }

  Future<void> _deleteCaptain(String id) async {
    final db = await DatabaseHelper.database;
    await db.delete('captain_users', where: "id = ?", whereArgs: [id]);
    _loadCaptains();
  }
}

// ─── PRINTER SETTINGS TAB ───
class _PrinterSettingsTab extends StatefulWidget {
  const _PrinterSettingsTab();
  @override
  State<_PrinterSettingsTab> createState() => _PrinterSettingsTabState();
}

class _PrinterSettingsTabState extends State<_PrinterSettingsTab> {
  String _billPrinter = '';
  String _kotPrinter = '';
  bool _autoPrintKOT = true;
  bool _autoPrintBill = false;
  String _printSize = 'normal'; // compact, normal, large
  String _paperWidth = '80'; // 58 or 80 (mm)
  int _kotCopies = 1;
  bool _isLoading = true;

  @override
  void initState() { super.initState(); _loadSettings(); }

  Future<void> _loadSettings() async {
    final db = await DatabaseHelper.database;
    try {
      final rows = await db.query('settings');
      for (final row in rows) {
        final key = row['key'] as String;
        final value = row['value'] as String? ?? '';
        if (key == 'bill_printer') _billPrinter = value;
        if (key == 'kot_printer') _kotPrinter = value;
        if (key == 'auto_print_kot') _autoPrintKOT = value == '1';
        if (key == 'auto_print_bill') _autoPrintBill = value == '1';
        if (key == 'print_size' && value.isNotEmpty) _printSize = value;
        if (key == 'paper_width' && value.isNotEmpty) _paperWidth = value;
        if (key == 'kot_copies' && value.isNotEmpty) _kotCopies = int.tryParse(value) ?? 1;
      }
    } catch (_) {}
    setState(() => _isLoading = false);
  }

  Future<void> _save(String key, String value) async {
    final db = await DatabaseHelper.database;
    await db.insert('settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> _testPrint(String printer, String type) async {
    final messenger = ScaffoldMessenger.of(context);
    if (printer.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text('No ${type == 'bill' ? 'bill' : 'KOT'} printer configured'), backgroundColor: AppColors.warning, behavior: SnackBarBehavior.floating));
      return;
    }
    final success = await PrintService().testPrint(printer, type);
    if (!mounted) return;
    messenger.showSnackBar(SnackBar(
      content: Text(success ? 'Test ${type == 'bill' ? 'bill' : 'KOT'} printed successfully' : 'Could not print. Check that the printer is on and connected.'),
      backgroundColor: success ? AppColors.success : AppColors.error,
      behavior: SnackBarBehavior.floating,
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator(color: AppColors.primary));
    return LayoutBuilder(builder: (context, c) {
      final twoCol = c.maxWidth > 1050;
      final printers = [
        _printerCard(
          icon: Icons.receipt_long_outlined,
          title: 'Bill Printer',
          subtitle: 'Prints customer bills',
          printerName: _billPrinter,
          onSetup: () => _showPrinterSetup('bill'),
          onTest: () => _testPrint(_billPrinter, 'bill'),
        ),
        _printerCard(
          icon: Icons.soup_kitchen_outlined,
          title: 'KOT Printer',
          subtitle: 'Prints kitchen order tickets',
          printerName: _kotPrinter,
          onSetup: () => _showPrinterSetup('kot'),
          onTest: () => _testPrint(_kotPrinter, 'kot'),
        ),
      ];
      final behaviour = SetCard(
        icon: Icons.auto_mode,
        accent: const Color(0xFF7B1FA2),
        title: 'Printing Behaviour',
        subtitle: 'What prints automatically',
        children: [
          SetRow(
            title: 'Auto print KOT',
            subtitle: 'Print the KOT as soon as a captain sends an order',
            trailing: Switch(value: _autoPrintKOT, activeColor: AppColors.success, onChanged: (v) {
              setState(() => _autoPrintKOT = v);
              _save('auto_print_kot', v ? '1' : '0');
            }),
          ),
          const Divider(height: 20, color: AppColors.borderLight),
          SetRow(
            title: 'Auto print bill (parcel)',
            subtitle: 'Print the bill automatically for all-parcel captain orders',
            trailing: Switch(value: _autoPrintBill, activeColor: AppColors.success, onChanged: (v) {
              setState(() => _autoPrintBill = v);
              _save('auto_print_bill', v ? '1' : '0');
            }),
          ),
          const Divider(height: 20, color: AppColors.borderLight),
          SetRow(
            title: 'KOT copies',
            subtitle: 'How many copies of each KOT to print',
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              _kotCopyOption('1', 1),
              const SizedBox(width: 8),
              _kotCopyOption('2', 2),
              const SizedBox(width: 8),
              _kotCopyOption('3', 3),
            ]),
          ),
        ],
      );
      final layout = SetCard(
        icon: Icons.format_size,
        accent: AppColors.info,
        title: 'Paper & Text Size',
        subtitle: 'Match your thermal printer roll',
        children: [
          const Text('Paper width', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
          const SizedBox(height: 8),
          Row(children: [
            _paperWidthOption('80 mm', '80', '3 inch roll'),
            const SizedBox(width: 10),
            _paperWidthOption('58 mm', '58', '2 inch roll'),
          ]),
          const SizedBox(height: 18),
          const Text('Header text size', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
          const SizedBox(height: 8),
          Row(children: [
            _printSizeOption('Compact', 'compact', 'Small text'),
            const SizedBox(width: 10),
            _printSizeOption('Normal', 'normal', 'Standard'),
            const SizedBox(width: 10),
            _printSizeOption('Large', 'large', 'Big & bold'),
          ]),
        ],
      );
      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: twoCol
                ? Column(children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: printers[0]),
                      const SizedBox(width: 16),
                      Expanded(child: printers[1]),
                    ]),
                    const SizedBox(height: 16),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: behaviour),
                      const SizedBox(width: 16),
                      Expanded(child: layout),
                    ]),
                  ])
                : Column(children: [
                    printers[0],
                    const SizedBox(height: 16),
                    printers[1],
                    const SizedBox(height: 16),
                    behaviour,
                    const SizedBox(height: 16),
                    layout,
                  ]),
          ),
        ),
      );
    });
  }

  Widget _printerCard({required IconData icon, required String title, required String subtitle, required String printerName, required VoidCallback onSetup, required VoidCallback onTest}) {
    final isConnected = printerName.isNotEmpty;
    return SetCard(
      icon: icon,
      accent: isConnected ? AppColors.success : AppColors.warning,
      title: title,
      subtitle: subtitle,
      trailing: SetPill(isConnected ? 'Configured' : 'Not set', color: isConnected ? AppColors.success : AppColors.warning),
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: const Color(0xFFF9FAFC), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.border)),
          child: Row(children: [
            Icon(isConnected ? Icons.print : Icons.print_disabled_outlined, size: 18, color: isConnected ? AppColors.textSecondary : AppColors.textTertiary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(isConnected ? printerName : 'No printer selected',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: isConnected ? AppColors.textPrimary : AppColors.textTertiary)),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        Row(children: [
          SetButton(label: isConnected ? 'Change Printer' : 'Set Up Printer', icon: Icons.settings_outlined, onTap: onSetup),
          const SizedBox(width: 10),
          SetButton.secondary(label: 'Test Print', icon: Icons.print_outlined, onTap: isConnected ? onTest : null),
        ]),
      ],
    );
  }

  Widget _kotCopyOption(String label, int value) {
    final selected = _kotCopies == value;
    return Material(
      color: selected ? AppColors.primaryLight : Colors.white,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: () {
          setState(() => _kotCopies = value);
          _save('kot_copies', value.toString());
        },
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 42,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: selected ? AppColors.primary : AppColors.border, width: selected ? 1.5 : 1),
          ),
          child: Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: selected ? AppColors.primary : AppColors.textSecondary)),
        ),
      ),
    );
  }

  Widget _printSizeOption(String label, String value, String hint) => Expanded(
        child: SetOption(
          label: label,
          hint: hint,
          selected: _printSize == value,
          leading: Icon(Icons.text_fields, size: value == 'compact' ? 14 : value == 'normal' ? 18 : 22,
              color: _printSize == value ? AppColors.primary : AppColors.textTertiary),
          onTap: () {
            setState(() => _printSize = value);
            _save('print_size', value);
          },
        ),
      );

  Widget _paperWidthOption(String label, String value, String hint) => Expanded(
        child: SetOption(
          label: label,
          hint: hint,
          selected: _paperWidth == value,
          leading: Icon(Icons.receipt_outlined, size: value == '58' ? 16 : 22,
              color: _paperWidth == value ? AppColors.primary : AppColors.textTertiary),
          onTap: () {
            setState(() => _paperWidth = value);
            _save('paper_width', value);
          },
        ),
      );

  void _showPrinterSetup(String type) {
    final controller = TextEditingController(text: type == 'bill' ? _billPrinter : _kotPrinter);
    List<String> detectedPrinters = [];
    bool scanning = true;

    // Detect printers
    _detectPrinters().then((printers) {
      detectedPrinters = printers;
      scanning = false;
    });

    showDialog(context: context, builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDState) {
        // Trigger rebuild after scan
        if (scanning) {
          Future.delayed(const Duration(seconds: 2), () {
            if (ctx.mounted) setDState(() => scanning = false);
          });
        }
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Row(children: [
            const Icon(Icons.print, size: 20, color: Color(0xFF1565C0)),
            const SizedBox(width: 10),
            Text('Setup ${type == 'bill' ? 'Bill' : 'KOT'} Printer', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ]),
          content: SizedBox(width: 400, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            // Detected printers
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFF5F5F5), borderRadius: BorderRadius.circular(8)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Text('Detected Printers', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  if (scanning) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  else InkWell(onTap: () async { setDState(() => scanning = true); detectedPrinters = await _detectPrinters(); setDState(() => scanning = false); },
                    child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.refresh, size: 14, color: Color(0xFF1565C0)), SizedBox(width: 4), Text('Scan', style: TextStyle(fontSize: 11, color: Color(0xFF1565C0)))])),
                ]),
                const SizedBox(height: 8),
                if (scanning)
                  const Text('Scanning for printers...', style: TextStyle(fontSize: 11, color: Color(0xFF999999)))
                else if (detectedPrinters.isEmpty)
                  const Text('No printers detected. Enter manually below.', style: TextStyle(fontSize: 11, color: Color(0xFF999999)))
                else
                  ...detectedPrinters.map((p) => InkWell(
                    onTap: () => setDState(() => controller.text = p),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: controller.text == p ? const Color(0xFFE8F5E9) : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: controller.text == p ? const Color(0xFF43A047) : const Color(0xFFE0E0E0)),
                      ),
                      child: Row(children: [
                        Icon(Icons.print, size: 16, color: controller.text == p ? const Color(0xFF43A047) : const Color(0xFF888888)),
                        const SizedBox(width: 10),
                        Expanded(child: Text(p, style: TextStyle(fontSize: 12, fontWeight: controller.text == p ? FontWeight.w600 : FontWeight.w400))),
                        if (controller.text == p) const Icon(Icons.check_circle, size: 16, color: Color(0xFF43A047)),
                      ]),
                    ),
                  )),
              ]),
            ),
            const SizedBox(height: 14),
            const Text('Or enter manually:', style: TextStyle(fontSize: 12, color: Color(0xFF888888))),
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              decoration: InputDecoration(
                hintText: 'Printer name, IP:port, or COM port',
                hintStyle: const TextStyle(fontSize: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                prefixIcon: const Icon(Icons.edit, size: 18),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 8),
            const Text('Examples: EPSON TM-T82, 192.168.1.50:9100, COM3', style: TextStyle(fontSize: 10, color: Color(0xFFBDBDBD))),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final name = controller.text.trim();
                setState(() { if (type == 'bill') _billPrinter = name; else _kotPrinter = name; });
                _save('${type}_printer', name);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${type == 'bill' ? 'Bill' : 'KOT'} printer saved'), backgroundColor: const Color(0xFF43A047), behavior: SnackBarBehavior.floating));
              },
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE53935), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
              child: const Text('Save', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
            ),
          ],
        );
      },
    ));
  }

  Future<List<String>> _detectPrinters() async {
    final printers = <String>{};
    try {
      // Get all local IPv4 interfaces (some PCs have multiple networks)
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      final subnets = <String>{};
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (addr.isLoopback) continue;
          final parts = addr.address.split('.');
          if (parts.length == 4) {
            subnets.add('${parts[0]}.${parts[1]}.${parts[2]}');
          }
        }
      }

      // Scan each subnet in parallel (port 9100 = ESC/POS thermal printers)
      for (final subnet in subnets) {
        final futures = <Future<String?>>[];
        for (int i = 1; i <= 254; i++) {
          futures.add(_tryConnect('$subnet.$i', 9100));
        }
        final results = await Future.wait(futures);
        for (final result in results) {
          if (result != null) printers.add(result);
        }
      }
    } catch (e) {
      debugPrint('Printer detection error: $e');
    }

    // Add COM ports as fallback options
    for (int i = 1; i <= 4; i++) {
      printers.add('COM$i');
    }

    return printers.toList();
  }

  /// Try to connect to a printer at the given IP:port.
  /// Returns the address if successful, null otherwise.
  Future<String?> _tryConnect(String ip, int port) async {
    try {
      final socket = await Socket.connect(ip, port, timeout: const Duration(milliseconds: 350));
      socket.destroy();
      return '$ip:$port';
    } catch (_) {
      return null;
    }
  }

  Future<String?> _getLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback) return addr.address;
        }
      }
    } catch (_) {}
    return null;
  }
}

// ─── GENERAL SETTINGS TAB ───
class _GeneralSettingsTab extends StatefulWidget {
  const _GeneralSettingsTab();

  @override
  State<_GeneralSettingsTab> createState() => _GeneralSettingsTabState();
}

class _GeneralSettingsTabState extends State<_GeneralSettingsTab> {
  final _restaurantNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _gstController = TextEditingController();
  final _gstPercentController = TextEditingController(text: '5');
  String _displayLanguage = 'english';
  bool _dirty = false;
  bool _isLoading = true;
  bool _gstEnabled = false;
  String _gstPercent = '5';
  bool _gstInclusive = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _restaurantNameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _gstController.dispose();
    _gstPercentController.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final db = await DatabaseHelper.database;
    try {
      final rows = await db.query('settings');
      for (final row in rows) {
        final key = row['key'] as String;
        final value = row['value'] as String? ?? '';
        if (key == 'restaurant_name') _restaurantNameController.text = value;
        if (key == 'phone_number') _phoneController.text = value;
        if (key == 'address') _addressController.text = value;
        if (key == 'gst_number') _gstController.text = value;
        if (key == 'display_language') _displayLanguage = value;
        if (key == 'gst_enabled') _gstEnabled = value == '1';
        if (key == 'gst_percent') { _gstPercent = value.isNotEmpty ? value : '5'; _gstPercentController.text = _gstPercent; }
        if (key == 'gst_inclusive') _gstInclusive = value == '1';
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() => _isLoading = false);
  }

  Future<void> _saveSettings() async {
    final pct = double.tryParse(_gstPercentController.text.trim());
    if (_gstEnabled && (pct == null || pct < 0 || pct > 28)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid GST % (0 – 28)'), backgroundColor: AppColors.error, behavior: SnackBarBehavior.floating));
      return;
    }
    _gstPercent = pct == null ? _gstPercent : (pct % 1 == 0 ? pct.toInt().toString() : pct.toString());
    final db = await DatabaseHelper.database;
    final settings = {
      'restaurant_name': _restaurantNameController.text.trim(),
      'phone_number': _phoneController.text.trim(),
      'address': _addressController.text.trim(),
      'gst_number': _gstController.text.trim(),
      'display_language': _displayLanguage,
      'gst_enabled': _gstEnabled ? '1' : '0',
      'gst_percent': _gstPercent,
      'gst_inclusive': _gstInclusive ? '1' : '0',
    };
    for (final entry in settings.entries) {
      await db.insert('settings', {'key': entry.key, 'value': entry.value}, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await PrintService().loadSettings();
    if (mounted) {
      setState(() => _dirty = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Settings saved successfully'), backgroundColor: Color(0xFF43A047), behavior: SnackBarBehavior.floating),
      );
    }
  }

  void _showClearOrdersDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Row(children: [
          Icon(Icons.cleaning_services_outlined, color: Color(0xFFE65100), size: 24),
          SizedBox(width: 10),
          Text('Clear Order Data?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ]),
        content: const Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('This will permanently delete:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF333333))),
          SizedBox(height: 8),
          Text('• All orders & order items', style: TextStyle(fontSize: 12, color: Color(0xFF555555))),
          Text('• All KOTs & KOT items', style: TextStyle(fontSize: 12, color: Color(0xFF555555))),
          Text('• All hold orders', style: TextStyle(fontSize: 12, color: Color(0xFF555555))),
          Text('• Table statuses (reset to blank)', style: TextStyle(fontSize: 12, color: Color(0xFF555555))),
          SizedBox(height: 12),
          Text('Menu, tables, captains, and settings will be kept.', style: TextStyle(fontSize: 12, color: Color(0xFF2E7D32), fontWeight: FontWeight.w600)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await _clearOrderData();
            },
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE65100)),
            child: const Text('Clear Orders', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Future<void> _clearOrderData() async {
    try {
      final db = await DatabaseHelper.database;
      // Delete all transaction data
      await db.delete('kot_items');
      await db.delete('kots');
      await db.delete('order_items');
      await db.delete('order_item_changes');
      await db.delete('orders');
      await db.delete('hold_orders');
      // Reset all table statuses to blank
      await db.update('tables', {'status': 'blank', 'item_count': 0, 'amount': 0, 'kot_time': null});
      if (mounted) {
        context.read<MenuProvider>().loadMenu();
        context.read<TableProvider>().loadTables();
        context.read<OrderProvider>().loadOrders();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('All order data cleared. Menu & settings preserved.'), backgroundColor: Color(0xFFE65100), behavior: SnackBarBehavior.floating),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: const Color(0xFFD32F2F), behavior: SnackBarBehavior.floating),
        );
      }
    }
  }

  void _showResetDBDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Row(children: [
          Icon(Icons.warning_amber_rounded, color: Color(0xFFD32F2F), size: 24),
          SizedBox(width: 10),
          Text('Reset Database?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ]),
        content: const Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('This will permanently delete:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          SizedBox(height: 8),
          Text('• All menu items & categories', style: TextStyle(fontSize: 12, color: Color(0xFF555555))),
          Text('• All tables & sections', style: TextStyle(fontSize: 12, color: Color(0xFF555555))),
          Text('• All orders & KOTs', style: TextStyle(fontSize: 12, color: Color(0xFF555555))),
          Text('• All captain accounts', style: TextStyle(fontSize: 12, color: Color(0xFF555555))),
          Text('• All settings & printer config', style: TextStyle(fontSize: 12, color: Color(0xFF555555))),
          SizedBox(height: 12),
          Text('The app will restart fresh. You will need to re-import your menu and add tables again.', style: TextStyle(fontSize: 12, color: Color(0xFF888888))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await _resetDatabase();
            },
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
            child: const Text('Delete Everything', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Future<void> _resetDatabase() async {
    try {
      final db = await DatabaseHelper.database;
      // Delete all data from all tables
      await db.delete('item_variants');
      await db.delete('kot_items');
      await db.delete('kots');
      await db.delete('order_items');
      await db.delete('order_item_changes');
      await db.delete('orders');
      await db.delete('hold_orders');
      await db.delete('menu_items');
      await db.delete('categories');
      await db.delete('tables');
      await db.delete('table_sections');
      await db.delete('captain_users');
      await db.delete('settings');

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Database reset complete. Restart the app to start fresh.'), backgroundColor: Color(0xFFD32F2F), behavior: SnackBarBehavior.floating, duration: Duration(seconds: 5)),
        );
        // Reload providers
        context.read<MenuProvider>().loadMenu();
        context.read<TableProvider>().loadTables();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: const Color(0xFFD32F2F), behavior: SnackBarBehavior.floating),
        );
      }
    }
  }

  void _markDirty() { if (!_dirty) setState(() => _dirty = true); }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator(color: AppColors.primary));

    final business = SetCard(
      icon: Icons.storefront_outlined,
      title: 'Restaurant Details',
      subtitle: 'Printed on the top of every bill',
      children: [
        SetField(label: 'Restaurant name', controller: _restaurantNameController, icon: Icons.restaurant, hint: 'e.g. Ram Restaurant', onChanged: (_) => _markDirty()),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: SetField(label: 'Phone number', controller: _phoneController, icon: Icons.phone_outlined, hint: 'Shown on bill', keyboardType: TextInputType.phone, onChanged: (_) => _markDirty())),
          const SizedBox(width: 14),
          Expanded(child: SetField(label: 'GSTIN (optional)', controller: _gstController, icon: Icons.badge_outlined, hint: '15-digit GST number', onChanged: (_) => _markDirty())),
        ]),
        const SizedBox(height: 14),
        SetField(label: 'Address', controller: _addressController, icon: Icons.location_on_outlined, hint: 'Full address', maxLines: 2, onChanged: (_) => _markDirty()),
      ],
    );

    final tax = SetCard(
      icon: Icons.percent,
      accent: AppColors.success,
      title: 'GST / Tax',
      subtitle: 'Applied on bills from the billing screen',
      trailing: Switch(value: _gstEnabled, activeColor: AppColors.success, onChanged: (v) { setState(() => _gstEnabled = v); _markDirty(); }),
      children: [
        if (!_gstEnabled)
          const Text('GST is off. Bills are printed without tax.', style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary))
        else ...[
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            SizedBox(
              width: 140,
              child: SetField(label: 'GST rate', controller: _gstPercentController, suffixText: '%', keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => _markDirty()),
            ),
            const SizedBox(width: 10),
            for (final p in const ['5', '12', '18'])
              Padding(
                padding: const EdgeInsets.only(right: 6, bottom: 4),
                child: ActionChip(
                  label: Text('$p%'),
                  onPressed: () { setState(() => _gstPercentController.text = p); _markDirty(); },
                ),
              ),
          ]),
          const SizedBox(height: 12),
          SetRow(
            title: 'Prices include GST',
            subtitle: _gstInclusive ? 'Menu prices already include GST — bill shows the breakup only' : 'GST is added on top of menu prices',
            trailing: Switch(value: _gstInclusive, activeColor: AppColors.success, onChanged: (v) { setState(() => _gstInclusive = v); _markDirty(); }),
          ),
        ],
      ],
    );

    final language = SetCard(
      icon: Icons.translate,
      accent: AppColors.info,
      title: 'Menu Display Language',
      subtitle: 'Language of item names on the POS screen (KOT & bills stay English)',
      children: [
        Row(children: [
          Expanded(child: SetOption(
            label: 'English',
            hint: 'Paneer Tikka',
            selected: _displayLanguage == 'english',
            leading: const Text('A', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            onTap: () { setState(() => _displayLanguage = 'english'); _markDirty(); },
          )),
          const SizedBox(width: 12),
          Expanded(child: SetOption(
            label: 'ગુજરાતી',
            hint: 'Uses display names',
            selected: _displayLanguage == 'gujarati',
            leading: const Text('ગુ', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            onTap: () { setState(() => _displayLanguage = 'gujarati'); _markDirty(); },
          )),
        ]),
      ],
    );

    final app = SetCard(
      icon: Icons.info_outline,
      accent: AppColors.textSecondary,
      title: 'Application',
      subtitle: 'Version and system information',
      children: [
        _infoRow('App version', '2.1.0'),
        _infoRow('Database', 'SQLite (local, renzo_pos.db)'),
        _infoRow('Platform', 'Windows desktop'),
        _infoRow('Captain server', 'Port 8080'),
      ],
    );

    final danger = SetCard(
      icon: Icons.warning_amber_rounded,
      accent: AppColors.error,
      borderColor: const Color(0xFFFFCDD2),
      title: 'Danger Zone',
      subtitle: 'These actions cannot be undone — take a backup of renzo_pos.db first',
      children: [
        SetRow(
          title: 'Clear all order data',
          subtitle: 'Deletes orders, KOTs and reports. Menu, tables, captains and settings are kept.',
          trailing: SetButton.secondary(label: 'Clear Orders', icon: Icons.cleaning_services_outlined, color: const Color(0xFFE65100), onTap: _showClearOrdersDialog),
        ),
        const Divider(height: 22, color: AppColors.borderLight),
        SetRow(
          title: 'Reset entire database',
          subtitle: 'Wipes everything — menu, tables, settings and orders.',
          trailing: SetButton(label: 'Reset Database', icon: Icons.delete_forever_outlined, color: AppColors.error, onTap: _showResetDBDialog),
        ),
      ],
    );

    return Column(children: [
      Expanded(
        child: LayoutBuilder(builder: (context, c) {
          final twoCol = c.maxWidth > 1050;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1100),
                child: twoCol
                    ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(child: Column(children: [business, const SizedBox(height: 16), language])),
                        const SizedBox(width: 16),
                        Expanded(child: Column(children: [tax, const SizedBox(height: 16), app, const SizedBox(height: 16), danger])),
                      ])
                    : Column(children: [
                        business, const SizedBox(height: 16),
                        tax, const SizedBox(height: 16),
                        language, const SizedBox(height: 16),
                        app, const SizedBox(height: 16),
                        danger,
                      ]),
              ),
            ),
          );
        }),
      ),
      // Sticky save bar
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: AppColors.border))),
        child: Row(children: [
          Icon(_dirty ? Icons.edit_note : Icons.check_circle_outline, size: 18, color: _dirty ? AppColors.warning : AppColors.success),
          const SizedBox(width: 8),
          Text(_dirty ? 'You have unsaved changes' : 'All changes saved',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _dirty ? AppColors.warning : AppColors.textSecondary)),
          const Spacer(),
          if (_dirty) ...[
            SetButton.secondary(label: 'Discard', onTap: () { setState(() { _isLoading = true; _dirty = false; }); _loadSettings(); }),
            const SizedBox(width: 10),
          ],
          SetButton(label: 'Save Changes', icon: Icons.save_outlined, onTap: _saveSettings),
        ]),
      ),
    ]);
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Text(label, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
          const Spacer(),
          Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
        ],
      ),
    );
  }
}
