import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:google_fonts/google_fonts.dart';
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
import '../server/pos_server.dart' show posServer;
import '../utils/print_service.dart';
import '../utils/translation_service.dart';
import '../theme/design_system.dart';
import '../widgets/settings_kit.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with SingleTickerProviderStateMixin {
  int _selectedIndex = 0; // BUGFIX: comment said General but 4 opened Printer
  late AnimationController _animController;

  static const _navItems = <_SettingsNavItem>[
    _SettingsNavItem(
      label: 'General',
      description: 'App preferences & restaurant info',
      icon: Icons.tune_rounded,
      activeIcon: Icons.tune_rounded,
      color: AppColors.purple,
    ),
    _SettingsNavItem(
      label: 'Menu',
      description: 'Categories, items & variants',
      icon: Icons.restaurant_menu_rounded,
      activeIcon: Icons.restaurant_menu_rounded,
      color: AppColors.brandDark,
    ),
    _SettingsNavItem(
      label: 'Tables',
      description: 'Sections, tables & layout',
      icon: Icons.table_restaurant_rounded,
      activeIcon: Icons.table_restaurant_rounded,
      color: AppColors.info,
    ),
    _SettingsNavItem(
      label: 'Captains',
      description: 'Captain accounts & permissions',
      icon: Icons.badge_rounded,
      activeIcon: Icons.badge_rounded,
      color: AppColors.success,
    ),
    _SettingsNavItem(
      label: 'Printers',
      description: 'Bill & KOT printers, captain server',
      icon: Icons.print_rounded,
      activeIcon: Icons.print_rounded,
      color: Color(0xFFF57C00),
    ),
  ];

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    )..forward();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    final bool wide = w >= 900;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            // ─── Top app bar ───
            _buildTopBar(context),
            // ─── Body: sidebar + content ───
            Expanded(
              child: wide
                  ? Row(
                      children: [
                        _buildSidebar(),
                        Expanded(child: _buildContent()),
                      ],
                    )
                  : Column(
                      children: [
                        _buildSidebar(),
                        Expanded(child: _buildContent()),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    final item = _navItems[_selectedIndex];
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppColors.border, width: 1)),
      ),
      child: Row(
        children: [
          Tooltip(
            message: 'Back',
            child: Material(
              color: AppColors.bg,
              borderRadius: BorderRadius.circular(9),
              child: InkWell(
                onTap: () => Navigator.pop(context),
                borderRadius: BorderRadius.circular(9),
                child: const Padding(
                  padding: EdgeInsets.all(9),
                  child: Icon(Icons.arrow_back_rounded, size: 18, color: AppColors.textPrimary),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          const Text('Settings', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textTertiary),
          ),
          Icon(item.icon, size: 17, color: AppColors.brand),
          const SizedBox(width: 6),
          Text(item.label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
          const Spacer(),
          const Text('Changes are saved on this PC', style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary)),
        ],
      ),
    );
  }

  Widget _buildSidebar() {
    Widget group(String label) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 16, 6),
          child: Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.textTertiary, letterSpacing: 1.1)),
        );
    Widget tile(int index) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1.5),
          child: _SettingsNavTile(
            item: _navItems[index],
            isActive: _selectedIndex == index,
            onTap: () {
              setState(() => _selectedIndex = index);
              _animController.forward(from: 0);
            },
          ),
        );
    return Container(
      width: 250,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(right: BorderSide(color: AppColors.border, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 12),
              children: [
                group('RESTAURANT'),
                tile(0), // General
                tile(1), // Menu
                tile(2), // Tables
                group('STAFF & DEVICES'),
                tile(3), // Captains
                tile(4), // Printers
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.border)),
            child: const Row(children: [
              Icon(Icons.shield_outlined, size: 18, color: AppColors.success),
              SizedBox(width: 10),
              Expanded(
                child: Text('All data is stored on this PC in renzo_pos.db — back it up regularly.',
                    style: TextStyle(fontSize: 10.5, color: AppColors.textSecondary, height: 1.35)),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _buildContent() {
    return Container(
      color: AppColors.bg,
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        // Keeps lines readable on wide monitors; lists still use the full
        // width up to 1200 px.
        constraints: const BoxConstraints(maxWidth: 1200),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, anim) => FadeTransition(opacity: anim, child: child),
          child: KeyedSubtree(
            key: ValueKey(_selectedIndex),
            child: _getTab(_selectedIndex),
          ),
        ),
      ),
    );
  }

  Widget _getTab(int index) {
    switch (index) {
      case 0: return const _GeneralSettingsTab();
      case 1: return const _MenuManagementTab();
      case 2: return const _TableManagementTab();
      case 3: return const _CaptainManagementTab();
      case 4: return const _PrinterSettingsTab();
      default: return const _GeneralSettingsTab();
    }
  }
}

class _SettingsNavItem {
  final String label;
  final String description;
  final IconData icon;
  final IconData activeIcon;
  final Color color;
  const _SettingsNavItem({
    required this.label,
    required this.description,
    required this.icon,
    required this.activeIcon,
    required this.color,
  });
}

class _SettingsNavTile extends StatefulWidget {
  final _SettingsNavItem item;
  final bool isActive;
  final VoidCallback onTap;
  const _SettingsNavTile({required this.item, required this.isActive, required this.onTap});

  @override
  State<_SettingsNavTile> createState() => _SettingsNavTileState();
}

class _SettingsNavTileState extends State<_SettingsNavTile> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final active = widget.isActive;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(9),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.fromLTRB(0, 9, 10, 9),
            decoration: BoxDecoration(
              color: active ? AppColors.brandLighter : (_hover ? AppColors.surfaceHover : Colors.transparent),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 3,
                  height: 26,
                  decoration: BoxDecoration(
                    color: active ? AppColors.brand : Colors.transparent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 9),
                Icon(item.icon, size: 19, color: active ? AppColors.brand : AppColors.textSecondary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(item.label, style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                        color: active ? AppColors.brandDark : AppColors.textPrimary,
                      )),
                      const SizedBox(height: 1),
                      Text(item.description, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: AppColors.textTertiary)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─── MENU MANAGEMENT TAB ───
// Stateful so the cashier can SEARCH the menu (filter by item name,
// Gujarati/Hindi translation, or category). Search is the #1 way to
// find a specific item when the menu has 50+ entries — the cashier
// shouldn't have to scroll through 10 categories just to find one
// item. The search box also shows the current item count for clarity
// ("47 of 68 items" when filtered).
class _MenuManagementTab extends StatefulWidget {
  const _MenuManagementTab();

  @override
  State<_MenuManagementTab> createState() => _MenuManagementTabState();
}

class _MenuManagementTabState extends State<_MenuManagementTab> {
  // Search text for filtering items. Empty = show everything.
  final TextEditingController _searchController = TextEditingController();
  String _search = '';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      final next = _searchController.text.trim();
      if (next != _search) setState(() => _search = next);
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Returns true if the item matches the current search text. Matches
  /// against the English name, the Gujarati name, the Hindi name, and
  /// the category name (so the cashier can search "punjabi" to jump
  /// straight to that section). Case-insensitive.
  bool _matches(MenuItem item, MenuCategory cat) {
    if (_search.isEmpty) return true;
    final q = _search.toLowerCase();
    if (item.name.toLowerCase().contains(q)) return true;
    if (item.nameGu.isNotEmpty && item.nameGu.toLowerCase().contains(q)) return true;
    if (item.nameHi.isNotEmpty && item.nameHi.toLowerCase().contains(q)) return true;
    if (cat.name.toLowerCase().contains(q)) return true;
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<MenuProvider>(
      builder: (context, menuProvider, _) {
        final allCategories = menuProvider.allCategories;
        if (allCategories.isEmpty) {
          return _buildEmptyState(context, allCategories);
        }

        // Build the search-filtered view. When searching, we:
        //   1. Filter each category's items to only matching ones
        //   2. Drop categories that have no matches
        //   3. If the search matches a CATEGORY name (e.g. "punjabi"),
        //      show all items in that category (not just the name-matched
        //      ones) so the cashier sees everything in that section.
        final filteredCategories = <MenuCategory>[];
        int totalItemsShown = 0;
        for (final cat in allCategories) {
          final isCategoryHit = _search.isNotEmpty && cat.name.toLowerCase().contains(_search.toLowerCase());
          final matchingItems = cat.items.where((it) => isCategoryHit || _matches(it, cat)).toList();
          if (matchingItems.isEmpty) continue;
          filteredCategories.add(MenuCategory(
            id: cat.id,
            name: cat.name,
            displayName: cat.displayName,
            nameGu: cat.nameGu,
            nameHi: cat.nameHi,
            sortOrder: cat.sortOrder,
            items: matchingItems,
          ));
          totalItemsShown += matchingItems.length;
        }
        final int totalItems = allCategories.fold<int>(0, (s, c) => s + c.items.length);

        return CustomScrollView(
          // BUGFIX: was a fixed-height `Container > Column` with the
          // search bar and items in an `Expanded` at the bottom. With
          // the Translation + Font cards taking up the whole viewport
          // the search bar and items were pushed BELOW the fold AND
          // the page wasn't scrollable, so the cashier literally
          // couldn't see or reach the items. Now the whole tab is a
          // single CustomScrollView with the sticky search bar pinned
          // at the top so it stays visible while scrolling through
          // 300+ items. The cards stack as slivers above the items
          // and everything scrolls smoothly.
          slivers: [
            // ─── Top action cards (translation + font) ─────────────
            SliverToBoxAdapter(
              child: Container(
                margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                // Display options (translation + menu font) are collapsed by
                // default so the item list is visible right away; open the
                // panel only when you need to change them.
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Theme(
                    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                    child: const ExpansionTile(
                      tilePadding: EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                      childrenPadding: EdgeInsets.fromLTRB(12, 0, 12, 12),
                      leading: Icon(Icons.text_fields_rounded, color: AppColors.textSecondary, size: 20),
                      title: Text('Menu display options', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                      subtitle: Text('Gujarati / Hindi names, translations and menu font', style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary)),
                      children: [
                        _MenuTranslationCard(),
                        SizedBox(height: 8),
                        _MenuFontCard(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // ─── Modern header ───────────────────────────────────────
            SliverToBoxAdapter(
              child: _buildMenuHeader(context, allCategories),
            ),
            // ─── Sticky search bar ───────────────────────────────────
            SliverToBoxAdapter(
              child: _buildSearchBar(filteredCategories.length, totalItemsShown, totalItems),
            ),
            // ─── Categories + items ──────────────────────────────────
            if (filteredCategories.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _buildNoMatches(),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, catIndex) {
                      final cat = filteredCategories[catIndex];
                      return _buildCategorySection(context, cat);
                    },
                    childCount: filteredCategories.length,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// Search box + live item counter. Sits between the menu header and
  /// the category list so it stays visible while the user scrolls.
  /// Pinned to the top of the scroll view via SliverPersistentHeader
  /// (wrapped in [_MenuSearchBarDelegate]) so the cashier never loses
  /// access to the search while paging through 300+ items.
  Widget _buildSearchBar(int matchedCategories, int shownItems, int totalItems) {
    final hasQuery = _search.isNotEmpty;
    return Container(
      // Solid white background so the sliver doesn't show the items
      // bleeding through behind it (would look messy on scroll).
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: hasQuery ? AppColors.brand.withValues(alpha: 0.6) : AppColors.border,
                      width: hasQuery ? 1.4 : 0.8,
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, size: 18, color: hasQuery ? AppColors.brand : AppColors.textTertiary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 0),
                            border: InputBorder.none,
                            hintText: 'Search items by name, Gujarati, Hindi, or category…',
                            hintStyle: const TextStyle(fontSize: 12.5, color: AppColors.textTertiary, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ),
                      if (hasQuery)
                        InkWell(
                          onTap: () {
                            _searchController.clear();
                            FocusScope.of(context).unfocus();
                          },
                          borderRadius: BorderRadius.circular(12),
                          child: const Padding(
                            padding: EdgeInsets.all(4),
                            child: Icon(Icons.close_rounded, size: 16, color: AppColors.textTertiary),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // Live count chip: "12 of 47 items" (or just "47 items" when
              // no search is active). Helps the cashier see at a glance how
              // much the menu has been narrowed down.
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: hasQuery ? AppColors.brandLighter : AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: hasQuery ? AppColors.brand.withValues(alpha: 0.4) : AppColors.border,
                    width: 0.8,
                  ),
                ),
                child: Text(
                  hasQuery ? '$shownItems of $totalItems' : '$totalItems items',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: hasQuery ? AppColors.brandDark : AppColors.textSecondary,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Empty state when the search has zero matches. Different from the
  /// "no menu items at all" state (handled by _buildEmptyState above) —
  /// this one tells the user the search is wrong, not the DB.
  Widget _buildNoMatches() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.search_off_rounded, size: 36, color: AppColors.textTertiary),
            ),
            const SizedBox(height: 14),
            const Text(
              'No items match your search',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 4),
            Text(
              'No item or category matches "$_search"',
              style: const TextStyle(fontSize: 12, color: AppColors.textTertiary, fontWeight: FontWeight.w500),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: () => _searchController.clear(),
              icon: const Icon(Icons.close_rounded, size: 14),
              label: const Text('Clear search', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, List<MenuCategory> categories) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.errorLight, AppColors.surface],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(color: AppColors.brandDark.withValues(alpha: 0.18), blurRadius: 20, offset: const Offset(0, 6)),
                  ],
                ),
                child: const Icon(Icons.restaurant_menu_rounded, size: 56, color: AppColors.brandDark),
              ),
              const SizedBox(height: 22),
              const Text('No Menu Items Yet', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.darkBg)),
              const SizedBox(height: 6),
              const Text(
                'Get started by adding your first item, or import a CSV/PDF to bulk-add.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.textTertiary, fontWeight: FontWeight.w500, height: 1.5),
              ),
              const SizedBox(height: 24),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  _buildPrimaryAction(context, Icons.add_circle_rounded, 'Add Item', AppColors.brandDark, () => _showAddItemDialog(context, categories)),
                  _buildPrimaryAction(context, Icons.create_new_folder_rounded, 'Add Category', AppColors.success, () => _showAddCategoryDialog(context)),
                  _buildPrimaryAction(context, Icons.upload_file_rounded, 'Import CSV', AppColors.info, () => _showCSVImportDialog(context)),
                  _buildPrimaryAction(context, Icons.picture_as_pdf_rounded, 'Import PDF', AppColors.purple, () => _showPDFImportDialog(context)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPrimaryAction(BuildContext context, IconData icon, String label, Color color, VoidCallback onTap) {
    return SettingsPrimaryButton(icon: icon, label: label, onTap: onTap);
  }

  Widget _buildMenuHeader(BuildContext context, List<MenuCategory> categories) {
    final totalItems = categories.fold<int>(0, (s, c) => s + c.items.length);
    final off = categories.fold<int>(0, (s, c) => s + c.items.where((i) => !i.isAvailable).length);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: SettingsHeaderBar(
        icon: Icons.restaurant_menu_rounded,
        title: 'Menu Items',
        subtitle: '$totalItems items in ${categories.length} categories${off > 0 ? ' · $off out of stock' : ''}',
        trailing: [
          SettingsSecondaryButton(icon: Icons.create_new_folder_outlined, label: 'Add Category', onTap: () => _showAddCategoryDialog(context)),
          PopupMenuButton<String>(
            tooltip: 'Import & tools',
            offset: const Offset(0, 46),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            onSelected: (v) {
              switch (v) {
                case 'csv': _showCSVImportDialog(context); break;
                case 'pdf': _showPDFImportDialog(context); break;
                case 'tr': _showCategoryTranslationsDialog(context, categories); break;
                case 'reorder': _showReorderCategoriesDialog(context, categories); break;
                case 'sync': _syncAndCleanDb(context); break;
                case 'delete': _showDeleteAllMenuDialog(context); break;
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'csv', child: ListTile(dense: true, leading: Icon(Icons.upload_file_rounded, size: 20), title: Text('Import from CSV'))),
              PopupMenuItem(value: 'pdf', child: ListTile(dense: true, leading: Icon(Icons.picture_as_pdf_outlined, size: 20), title: Text('Import from PDF'))),
              PopupMenuDivider(),
              PopupMenuItem(value: 'tr', child: ListTile(dense: true, leading: Icon(Icons.translate_rounded, size: 20), title: Text('Category translations'))),
              PopupMenuItem(value: 'reorder', child: ListTile(dense: true, leading: Icon(Icons.swap_vert_rounded, size: 20), title: Text('Reorder categories'))),
              PopupMenuItem(value: 'sync', child: ListTile(dense: true, leading: Icon(Icons.cleaning_services_outlined, size: 20), title: Text('Merge duplicates & clean'))),
              PopupMenuDivider(),
              PopupMenuItem(value: 'delete', child: ListTile(dense: true, leading: Icon(Icons.delete_forever_outlined, size: 20, color: AppColors.error), title: Text('Delete entire menu', style: TextStyle(color: AppColors.error)))),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: AppColors.border),
              ),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.more_horiz_rounded, size: 16, color: AppColors.textSecondary),
                SizedBox(width: 6),
                Text('Import & tools', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                SizedBox(width: 2),
                Icon(Icons.arrow_drop_down_rounded, size: 18, color: AppColors.textSecondary),
              ]),
            ),
          ),
          SettingsPrimaryButton(icon: Icons.add_rounded, label: 'Add Item', onTap: () => _showAddItemDialog(context, categories)),
        ],
      ),
    );
  }

  Widget _buildSecondaryAction(BuildContext context, IconData icon, String label, Color color, VoidCallback onTap) {
    return SettingsSecondaryButton(icon: icon, label: label, onTap: onTap);
  }

  Widget _buildCategorySection(BuildContext context, MenuCategory cat) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Category header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.errorLight, Color(0xFFFFFAFA)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
            ),
            child: Row(
              children: [
                Container(
                  width: 30, height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppColors.brandDark, AppColors.brandDarker],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(7),
                    boxShadow: [BoxShadow(color: AppColors.brandDark.withValues(alpha: 0.3), blurRadius: 3, offset: const Offset(0, 1))],
                  ),
                  child: const Icon(Icons.folder_rounded, size: 16, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(cat.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.darkBg, letterSpacing: 0.1)),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [AppColors.brandDark, AppColors.brandDarker]),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text('${cat.items.length} item${cat.items.length == 1 ? '' : 's'}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 0.4)),
                ),
              ],
            ),
          ),
          // Items
          ...cat.items.map((item) => _buildItemTile(context, item)),
        ],
      ),
    );
  }

  Widget _buildItemTile(BuildContext context, MenuItem item) {
    return _ItemRowTile(
      key: ValueKey('${item.id}_${item.name}_${item.price}_${item.isVeg}_${item.isAvailable}_${item.variants.length}_${item.variants.map((v) => '${v.name}:${v.price}').join(',')}'),
      item: item,
      onEdit: () => _showEditItemDialog(context, item),
      onDelete: () => _showDeleteConfirmation(context, item),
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
      final cnt = (cntRows.isNotEmpty ? cntRows.first['n'] as int? : 0) ?? 0;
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
      backgroundColor: AppColors.teal,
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
                      CircularProgressIndicator(color: AppColors.brandDark),
                      SizedBox(height: 16),
                      Text('Importing menu items...', style: TextStyle(fontSize: 14, color: AppColors.textSecondary)),
                      SizedBox(height: 6),
                      Text('Please wait, this may take a moment', style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
                      SizedBox(height: 30),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Paste CSV data or pick a CSV file. Supported formats:', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: AppColors.bgAlt, borderRadius: BorderRadius.circular(4)),
                        child: const Text('Simple: Category,Item Name,Price,Veg(1/0),Variants\nAdvanced (PetPooja): Name,Category,Price,Attributes,Variation columns\n\nVariants format: Name:Price|Name:Price', style: TextStyle(fontSize: 11, fontFamily: 'monospace', color: AppColors.textSecondary)),
                      ),
                      const SizedBox(height: 8),
                      Material(
                        color: AppColors.info,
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
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark),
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
          backgroundColor: failed > 0 ? AppColors.warningDark : AppColors.success,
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
            Icon(Icons.warning_amber_rounded, color: AppColors.brandDark, size: 24),
            SizedBox(width: 10),
            Text('Delete Entire Menu', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ],
        ),
        content: const Text(
          'This will permanently delete ALL categories, menu items, and variants.\n\nThis action cannot be undone. Are you sure?',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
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
                  const SnackBar(content: Text('All menu items deleted'), backgroundColor: AppColors.brandDark, behavior: SnackBarBehavior.floating),
                );
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark),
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
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error reading PDF: $e'), backgroundColor: AppColors.brandDark, behavior: SnackBarBehavior.floating));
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
          decoration: BoxDecoration(color: AppColors.bgAlt, borderRadius: BorderRadius.circular(8)),
          child: Text('Detected ${parsedItems.length} menu items from PDF. Review below and click Import.', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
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
                SizedBox(width: 30, child: Text('${i + 1}', style: const TextStyle(fontSize: 11, color: AppColors.textTertiary))),
                Expanded(child: Text(item['name'] ?? '', style: const TextStyle(fontSize: 12))),
                RupeeAmount(
                  amount: (item['price'] ?? 0).toString(),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.success,
                ),
                const SizedBox(width: 10),
                Text(item['category'] ?? 'General', style: const TextStyle(fontSize: 10, color: AppColors.textTertiary)),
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
        final nextSort = ((maxSort.first['m'] as int?) ?? 0) + 1;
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
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Imported $imported items from PDF'), backgroundColor: AppColors.success, behavior: SnackBarBehavior.floating));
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
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark),
            child: const Text('Add', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  /// Category translations dialog — lets the cashier set the Gujarati
  /// and Hindi names for each category. The translations are shown in
  /// the menu screen category tabs when the Show Gujarati / Show Hindi
  /// toggle is on. Categories are never printed on the KOT or Bill —
  /// these translations only affect the on-screen display, which is
  /// why we keep this in the Menu tab and not the Printer tab.
  void _showCategoryTranslationsDialog(BuildContext context, List<MenuCategory> categories) {
    final menuProvider = context.read<MenuProvider>();
    final guControllers = <String, TextEditingController>{};
    final hiControllers = <String, TextEditingController>{};
    for (final c in categories) {
      guControllers[c.id] = TextEditingController(text: c.nameGu);
      hiControllers[c.id] = TextEditingController(text: c.nameHi);
    }
    bool isTranslating = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Row(children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFFE91E63), Color(0xFFAD1457)]),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.translate_rounded, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 10),
            const Expanded(child: Text('Category Translations', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
          ]),
          content: SizedBox(
            width: 540,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              // BUGFIX: explain that KOT/Bill always use English so the
              // cashier knows this only affects the on-screen tabs.
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.infoLighter,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.info.withValues(alpha: 0.3)),
                ),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.info_outline_rounded, color: AppColors.info, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'These translations show in the menu category tabs when "Show Gujarati" or "Show Hindi" is on. KOT and Bill always print in English.',
                      style: TextStyle(fontSize: 11, color: AppColors.textSecondary, height: 1.3),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 460),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (final c in categories) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceAlt,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.divider),
                          ),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            // English name header
                            Row(children: [
                              const Icon(Icons.label_outline_rounded, size: 14, color: AppColors.textTertiary),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(c.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.darkBg)),
                              ),
                              if (c.nameGu.isNotEmpty || c.nameHi.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(4)),
                                  child: const Text('✓', style: TextStyle(fontSize: 10, color: AppColors.successDark, fontWeight: FontWeight.w800)),
                                ),
                            ]),
                            const SizedBox(height: 8),
                            // Gujarati input
                            TextField(
                              controller: guControllers[c.id],
                              style: const TextStyle(fontSize: 13),
                              decoration: InputDecoration(
                                labelText: 'ગુજરાતી (Gujarati)',
                                hintText: 'Gujarati name',
                                isDense: true,
                                border: const OutlineInputBorder(),
                                prefixIcon: Container(
                                  padding: const EdgeInsets.all(12),
                                  child: const Text('ગુ', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Color(0xFFE91E63))),
                                ),
                                prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                              ),
                            ),
                            const SizedBox(height: 6),
                            // Hindi input
                            TextField(
                              controller: hiControllers[c.id],
                              style: const TextStyle(fontSize: 13),
                              decoration: InputDecoration(
                                labelText: 'हिन्दी (Hindi)',
                                hintText: 'Hindi name',
                                isDense: true,
                                border: const OutlineInputBorder(),
                                prefixIcon: Container(
                                  padding: const EdgeInsets.all(12),
                                  child: const Text('हिं', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Color(0xFFE91E63))),
                                ),
                                prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                              ),
                            ),
                          ]),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: isTranslating ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            OutlinedButton.icon(
              onPressed: isTranslating
                  ? null
                  : () async {
                      setDState(() => isTranslating = true);
                      try {
                        final svc = TranslationService();
                        for (final c in categories) {
                          if (guControllers[c.id]!.text.trim().isEmpty) {
                            final r = await svc.translateOne(c.name, lang: 'gu');
                            if (r.isNotEmpty) guControllers[c.id]!.text = r;
                          }
                          if (hiControllers[c.id]!.text.trim().isEmpty) {
                            final r = await svc.translateOne(c.name, lang: 'hi');
                            if (r.isNotEmpty) hiControllers[c.id]!.text = r;
                          }
                        }
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                            content: Text('Auto-translated empty fields. Review and Save.'),
                            behavior: SnackBarBehavior.floating,
                          ));
                        }
                      } catch (e) {
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
                            content: Text('Translate failed: $e'),
                            backgroundColor: AppColors.brandDark,
                            behavior: SnackBarBehavior.floating,
                          ));
                        }
                      } finally {
                        if (ctx.mounted) setDState(() => isTranslating = false);
                      }
                    },
              icon: isTranslating
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.auto_awesome_rounded, size: 16),
              label: Text(isTranslating ? 'Translating…' : 'Auto-Translate Empty'),
            ),
            ElevatedButton(
              onPressed: isTranslating
                  ? null
                  : () async {
                      for (final c in categories) {
                        await menuProvider.updateCategoryTranslations(
                          c.id,
                          nameGu: guControllers[c.id]!.text,
                          nameHi: hiControllers[c.id]!.text,
                        );
                      }
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                          content: Text('Category translations saved'),
                          backgroundColor: AppColors.success,
                          behavior: SnackBarBehavior.floating,
                        ));
                      }
                    },
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
              child: const Text('Save', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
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
                    decoration: BoxDecoration(color: AppColors.purpleLight, borderRadius: BorderRadius.circular(8)),
                    child: const Icon(Icons.swap_vert, size: 18, color: AppColors.purple),
                  ),
                  const SizedBox(width: 12),
                  const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Reorder Categories', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    Text('Drag to reorder. This affects POS & Captain App', style: TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                  ]),
                  const Spacer(),
                  InkWell(
                    onTap: () => Navigator.pop(ctx),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(color: AppColors.bgAlt, borderRadius: BorderRadius.circular(6)),
                      child: const Icon(Icons.close, size: 18, color: AppColors.textSecondary),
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
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(children: [
                          Container(
                            width: 28, height: 28,
                            decoration: BoxDecoration(
                              color: AppColors.errorLight,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            alignment: Alignment.center,
                            child: Text('${i + 1}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.brandDark)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                          ),
                          const Icon(Icons.drag_handle, size: 20, color: AppColors.textTertiary),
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
                          const SnackBar(content: Text('Category order saved'), backgroundColor: AppColors.success, behavior: SnackBarBehavior.floating),
                        );
                      }
                    },
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.purple),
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
    final guController = TextEditingController();
    final hiController = TextEditingController();
    final variantsNotifier = ValueNotifier<List<Map<String, dynamic>>>([]);
    final varNameController = TextEditingController();
    final varPriceController = TextEditingController();
    String selectedCategory = categories.isNotEmpty ? categories.first.name : '';
    bool isVeg = true;
    bool isTranslating = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add Menu Item', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameController,
                    decoration: const InputDecoration(labelText: 'Item Name (English)', border: OutlineInputBorder(), isDense: true),
                    autofocus: true,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: priceController,
                    decoration: const InputDecoration(labelText: 'Price (₹)', border: OutlineInputBorder(), isDense: true),
                    keyboardType: TextInputType.number,
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: selectedCategory.isNotEmpty ? selectedCategory : null,
                    decoration: const InputDecoration(labelText: 'Category', border: OutlineInputBorder(), isDense: true),
                    items: categories.map((c) => DropdownMenuItem(value: c.name, child: Text(c.name))).toList(),
                    onChanged: (val) => setDialogState(() => selectedCategory = val ?? ''),
                  ),
                  const SizedBox(height: 10),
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
                  const SizedBox(height: 12),
                  // ─── Gujarati / Hindi (editable, auto-translate available) ───
                  Row(
                    children: [
                      const Icon(Icons.translate_rounded, size: 14, color: Color(0xFFE91E63)),
                      const SizedBox(width: 6),
                      const Text('Translations', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFFAD1457))),
                      const Spacer(),
                      if (!isTranslating)
                        InkWell(
                          onTap: () async {
                            if (nameController.text.trim().isEmpty) return;
                            setDialogState(() => isTranslating = true);
                            final r = await TranslationService().translateBoth(nameController.text.trim());
                            if (!ctx.mounted) return;
                            setDialogState(() {
                              if (r.gu.isNotEmpty) guController.text = r.gu;
                              if (r.hi.isNotEmpty) hiController.text = r.hi;
                              isTranslating = false;
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(color: const Color(0xFFE91E63), borderRadius: BorderRadius.circular(4)),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.auto_awesome, size: 11, color: Colors.white),
                                SizedBox(width: 3),
                                Text('Auto-translate', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ),
                        )
                      else
                        const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFE91E63))),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: guController,
                    decoration: const InputDecoration(
                      labelText: 'Gujarati (ગુજરાતી)',
                      hintText: 'પનીર બટર મસાલા',
                      border: OutlineInputBorder(),
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    ),
                    style: const TextStyle(fontSize: 13),
                    maxLines: 1,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: hiController,
                    decoration: const InputDecoration(
                      labelText: 'Hindi (हिन्दी)',
                      hintText: 'पनीर बटर मसाला',
                      border: OutlineInputBorder(),
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    ),
                    style: const TextStyle(fontSize: 13),
                    maxLines: 1,
                  ),
                  const SizedBox(height: 14),
                  const Divider(),
                  const SizedBox(height: 8),
                  const Text('Variants (e.g. Half/Full, Regular/Large)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  ValueListenableBuilder<List<Map<String, dynamic>>>(
                    valueListenable: variantsNotifier,
                    builder: (ctx, variantsList, _) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ...variantsList.asMap().entries.map((entry) => _VariantEditRow(
                            key: ObjectKey(entry.value),
                            variant: entry.value,
                            onDelete: () {
                              final next = List<Map<String, dynamic>>.from(variantsList);
                              next.removeAt(entry.key);
                              variantsNotifier.value = next;
                            },
                          )),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: TextField(
                                  controller: varNameController,
                                  decoration: const InputDecoration(
                                    hintText: 'Variant name (e.g. Half / Full)',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                  ),
                                  style: const TextStyle(fontSize: 12),
                                  textInputAction: TextInputAction.next,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: varPriceController,
                                  decoration: const InputDecoration(
                                    hintText: 'Price (₹)',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                  ),
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  style: const TextStyle(fontSize: 12),
                                  textInputAction: TextInputAction.done,
                                  onSubmitted: (_) {
                                    _addVariantFromForm(
                                      variantsList: variantsList,
                                      varNameController: varNameController,
                                      varPriceController: varPriceController,
                                      variantsNotifier: variantsNotifier,
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Tooltip(
                                message: 'Add variant (name + price)',
                                child: Material(
                                  color: AppColors.success,
                                  borderRadius: BorderRadius.circular(6),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: () {
                                      _addVariantFromForm(
                                        variantsList: variantsList,
                                        varNameController: varNameController,
                                        varPriceController: varPriceController,
                                        variantsNotifier: variantsNotifier,
                                      );
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.all(10),
                                      child: const Icon(Icons.add, color: Colors.white, size: 20),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (variantsList.isEmpty)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text('No variants = single price item', style: TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final name = nameController.text.trim();
                if (name.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Item name cannot be empty'), backgroundColor: AppColors.brandDark),
                  );
                  return;
                }

                if (varNameController.text.trim().isNotEmpty && varPriceController.text.trim().isNotEmpty) {
                  final pendingPrice = double.tryParse(varPriceController.text.trim());
                  if (pendingPrice != null && pendingPrice > 0) {
                    variantsNotifier.value = [
                      ...variantsNotifier.value,
                      {'name': varNameController.text.trim(), 'price': pendingPrice},
                    ];
                    varNameController.clear();
                    varPriceController.clear();
                  }
                }

                final currentVariants = variantsNotifier.value;
                double? price = double.tryParse(priceController.text.trim());
                if (currentVariants.isNotEmpty) {
                  final firstVariantPrice = (currentVariants.first['price'] as num?)?.toDouble();
                  if (firstVariantPrice != null && firstVariantPrice > 0) {
                    price = firstVariantPrice;
                  }
                }
                if (price == null || price <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please enter a valid price'), backgroundColor: AppColors.brandDark),
                  );
                  return;
                }
                final catId = await context.read<MenuProvider>().getCategoryId(selectedCategory);
                if (catId != null) {
                  final parsedVariants = currentVariants
                      .map((v) => ItemVariant(
                            name: (v['name'] as String?)?.trim() ?? '',
                            price: (v['price'] as num?)?.toDouble() ?? 0.0,
                          ))
                      .where((v) => v.name.isNotEmpty && v.price > 0)
                      .toList();

                  await context.read<MenuProvider>().addMenuItem(
                    name,
                    price,
                    catId,
                    isVeg,
                    nameGu: guController.text.trim(),
                    nameHi: hiController.text.trim(),
                    variants: parsedVariants,
                  );
                }
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Added "$name" successfully'),
                      backgroundColor: AppColors.success,
                      behavior: SnackBarBehavior.floating,
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              },
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark),
              child: const Text('Add', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  /// Top-level helper used by the Edit Item dialog's `+` button and the
  /// price field's "done" key to add a variant to the dialog's variant
  /// notifier. Top-level (not a method) so the AlertDialog's
  /// onSubmitted callback can also call it without needing `this`.
  ///
  /// Returns the new list if the variant was added, or `null` if the
  /// input was invalid (so the caller can show feedback).
  void _addVariantFromForm({
    required List<Map<String, dynamic>> variantsList,
    required TextEditingController varNameController,
    required TextEditingController varPriceController,
    required ValueNotifier<List<Map<String, dynamic>>> variantsNotifier,
  }) {
    final vName = varNameController.text.trim();
    final vPriceText = varPriceController.text.trim();
    if (vName.isEmpty) {
      // BUGFIX: previously the + button silently no-op'd when the name
      // field was empty, which made the cashier think the button was
      // broken. Give a clear hint.
      varNameController.clear(); // force refresh of decoration
      return;
    }
    final vPrice = double.tryParse(vPriceText);
    if (vPrice == null || vPrice <= 0) {
      varPriceController.clear();
      return;
    }
    // BUGFIX: assign a new list to the notifier so the
    // ValueListenableBuilder picks up the change. Mutating in place
    // + notifyListeners() also works but assigning a new list is the
    // idiomatic and most reliable pattern.
    variantsNotifier.value = [
      ...variantsList,
      {'name': vName, 'price': vPrice},
    ];
    varNameController.clear();
    varPriceController.clear();
  }

  void _showEditItemDialog(BuildContext context, MenuItem item) {
    final nameController = TextEditingController(text: item.name);
    final displayNameController = TextEditingController(text: item.displayName);
    final guController = TextEditingController(text: item.nameGu);
    final hiController = TextEditingController(text: item.nameHi);
    final priceController = TextEditingController(
      text: item.price % 1 == 0 ? item.price.toInt().toString() : item.price.toString(),
    );
    final categories = context.read<MenuProvider>().allCategories;
    String selectedCategory = item.category;
    if (selectedCategory.isEmpty && categories.isNotEmpty) {
      selectedCategory = categories.first.name;
    }
    bool isVeg = item.isVeg;
    bool isTranslatingGu = false;
    bool isTranslatingHi = false;
    bool isTranslatingBoth = false;

    final variantsNotifier = ValueNotifier<List<Map<String, dynamic>>>(
      item.variants.map((v) => {'name': v.name, 'price': v.price}).toList(),
    );
    final varNameController = TextEditingController();
    final varPriceController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Edit Menu Item', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 440,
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
                  if (categories.isNotEmpty) ...[
                    DropdownButtonFormField<String>(
                      value: categories.any((c) => c.name == selectedCategory) ? selectedCategory : null,
                      decoration: const InputDecoration(labelText: 'Category', border: OutlineInputBorder(), isDense: true),
                      items: categories.map((c) => DropdownMenuItem(value: c.name, child: Text(c.name))).toList(),
                      onChanged: (val) => setDialogState(() => selectedCategory = val ?? ''),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: displayNameController,
                    decoration: const InputDecoration(labelText: 'Display Name (ગુજરાતી / Local)', hintText: 'e.g. અમેરિકન પિઝા', border: OutlineInputBorder(), isDense: true),
                  ),
                  const SizedBox(height: 12),
                  // ─── Gujarati / Hindi translations ───
                  Container(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF1F5),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE91E63).withValues(alpha: 0.25)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.translate_rounded, size: 14, color: Color(0xFFE91E63)),
                            const SizedBox(width: 6),
                            const Text('Translations', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFFAD1457))),
                            const Spacer(),
                            if (!isTranslatingBoth)
                              InkWell(
                                onTap: () async {
                                  if (nameController.text.trim().isEmpty) return;
                                  setDialogState(() => isTranslatingBoth = true);
                                  final results = await TranslationService().translateBoth(nameController.text.trim());
                                  if (!ctx.mounted) return;
                                  setDialogState(() {
                                    if (results.gu.isNotEmpty) guController.text = results.gu;
                                    if (results.hi.isNotEmpty) hiController.text = results.hi;
                                    isTranslatingBoth = false;
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(color: const Color(0xFFE91E63), borderRadius: BorderRadius.circular(4)),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.auto_awesome, size: 11, color: Colors.white),
                                      SizedBox(width: 3),
                                      Text('Re-translate both', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
                                    ],
                                  ),
                                ),
                              )
                            else
                              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFE91E63))),
                          ],
                        ),
                        const SizedBox(height: 8),
                        // Gujarati
                        Row(
                          children: [
                            const Text('ગુજ', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFAD1457))),
                            const SizedBox(width: 6),
                            Expanded(
                              child: TextField(
                                controller: guController,
                                decoration: const InputDecoration(
                                  labelText: 'Gujarati name',
                                  hintText: 'પનીર બટર મસાલા',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                ),
                                style: const TextStyle(fontSize: 13),
                                maxLines: 1,
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (!isTranslatingGu)
                              IconButton(
                                tooltip: 'Re-translate Gujarati',
                                icon: const Icon(Icons.refresh, size: 18, color: Color(0xFFE91E63)),
                                onPressed: () async {
                                  if (nameController.text.trim().isEmpty) return;
                                  setDialogState(() => isTranslatingGu = true);
                                  final r = await TranslationService().translateOne(nameController.text.trim(), lang: 'gu');
                                  if (!ctx.mounted) return;
                                  setDialogState(() {
                                    if (r.isNotEmpty) guController.text = r;
                                    isTranslatingGu = false;
                                  });
                                },
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                              )
                            else
                              const Padding(
                                padding: EdgeInsets.all(8),
                                child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFE91E63))),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        // Hindi
                        Row(
                          children: [
                            const Text('हिं', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFFF9800))),
                            const SizedBox(width: 6),
                            Expanded(
                              child: TextField(
                                controller: hiController,
                                decoration: const InputDecoration(
                                  labelText: 'Hindi name',
                                  hintText: 'पनीर बटर मसाला',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                ),
                                style: const TextStyle(fontSize: 13),
                                maxLines: 1,
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (!isTranslatingHi)
                              IconButton(
                                tooltip: 'Re-translate Hindi',
                                icon: const Icon(Icons.refresh, size: 18, color: Color(0xFFFF9800)),
                                onPressed: () async {
                                  if (nameController.text.trim().isEmpty) return;
                                  setDialogState(() => isTranslatingHi = true);
                                  final r = await TranslationService().translateOne(nameController.text.trim(), lang: 'hi');
                                  if (!ctx.mounted) return;
                                  setDialogState(() {
                                    if (r.isNotEmpty) hiController.text = r;
                                    isTranslatingHi = false;
                                  });
                                },
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                              )
                            else
                              const Padding(
                                padding: EdgeInsets.all(8),
                                child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFFF9800))),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: priceController,
                    decoration: const InputDecoration(labelText: 'Base Price (Rs.)', border: OutlineInputBorder(), isDense: true),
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
                  ValueListenableBuilder<List<Map<String, dynamic>>>(
                    valueListenable: variantsNotifier,
                    builder: (ctx, variantsList, _) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Existing variants with inline editable name and price
                          ...variantsList.asMap().entries.map((entry) => _VariantEditRow(
                            key: ObjectKey(entry.value),
                            variant: entry.value,
                            onDelete: () {
                              final next = List<Map<String, dynamic>>.from(variantsList);
                              next.removeAt(entry.key);
                              variantsNotifier.value = next;
                            },
                          )),
                          const SizedBox(height: 4),
                          // Add new variant
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: TextField(
                                  controller: varNameController,
                                  decoration: const InputDecoration(
                                    hintText: 'New variant (e.g. Half / Full)',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                  ),
                                  style: const TextStyle(fontSize: 12),
                                  textInputAction: TextInputAction.next,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: varPriceController,
                                  decoration: const InputDecoration(
                                    hintText: 'Price (₹)',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                  ),
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  style: const TextStyle(fontSize: 12),
                                  textInputAction: TextInputAction.done,
                                  onSubmitted: (_) {
                                    _addVariantFromForm(
                                      variantsList: variantsList,
                                      varNameController: varNameController,
                                      varPriceController: varPriceController,
                                      variantsNotifier: variantsNotifier,
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Tooltip(
                                message: 'Add variant (name + price)',
                                child: Material(
                                  color: AppColors.success,
                                  borderRadius: BorderRadius.circular(6),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: () {
                                      _addVariantFromForm(
                                        variantsList: variantsList,
                                        varNameController: varNameController,
                                        varPriceController: varPriceController,
                                        variantsNotifier: variantsNotifier,
                                      );
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.all(10),
                                      child: const Icon(Icons.add, color: Colors.white, size: 20),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (variantsList.isEmpty)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text('No variants = single price item', style: TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final name = nameController.text.trim();
                if (name.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Item name cannot be empty'),
                      backgroundColor: AppColors.brandDark,
                    ),
                  );
                  return;
                }

                // If user typed a variant in the input fields but didn't tap '+', include it now
                if (varNameController.text.trim().isNotEmpty && varPriceController.text.trim().isNotEmpty) {
                  final pendingPrice = double.tryParse(varPriceController.text.trim());
                  if (pendingPrice != null && pendingPrice > 0) {
                    variantsNotifier.value = [
                      ...variantsNotifier.value,
                      {'name': varNameController.text.trim(), 'price': pendingPrice},
                    ];
                    varNameController.clear();
                    varPriceController.clear();
                  }
                }

                final currentVariants = variantsNotifier.value;
                double? price = double.tryParse(priceController.text.trim());
                if (currentVariants.isNotEmpty) {
                  // If item has variants, synchronize base price with the primary/first variant
                  final firstVariantPrice = (currentVariants.first['price'] as num?)?.toDouble();
                  if (firstVariantPrice != null && firstVariantPrice > 0) {
                    price = firstVariantPrice;
                  }
                }
                if (price == null || price <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Please enter a valid price'),
                      backgroundColor: AppColors.brandDark,
                    ),
                  );
                  return;
                }

                final menuProvider = context.read<MenuProvider>();
                String? newCategoryId;
                if (selectedCategory.isNotEmpty) {
                  newCategoryId = await menuProvider.getCategoryId(selectedCategory);
                }

                final parsedVariants = currentVariants
                    .map((v) => ItemVariant(
                          name: (v['name'] as String?)?.trim() ?? '',
                          price: (v['price'] as num?)?.toDouble() ?? 0.0,
                        ))
                    .where((v) => v.name.isNotEmpty && v.price > 0)
                    .toList();

                await menuProvider.updateFullMenuItem(
                  id: item.id,
                  name: name,
                  price: price,
                  isVeg: isVeg,
                  categoryId: newCategoryId,
                  displayName: displayNameController.text.trim(),
                  nameGu: guController.text.trim(),
                  nameHi: hiController.text.trim(),
                  variants: parsedVariants,
                );

                if (ctx.mounted) {
                  Navigator.pop(ctx);
                }
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Updated "$name" successfully'),
                      backgroundColor: AppColors.success,
                      behavior: SnackBarBehavior.floating,
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              },
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark),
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
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark),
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

  @override
  Widget build(BuildContext context) {
    return Consumer<TableProvider>(
      builder: (context, tableProvider, _) {
        final sections = tableProvider.sections;
        if (sections.isEmpty) {
          return _buildEmptyTables(context);
        }
        final totalTables = sections.fold<int>(0, (s, sec) => s + sec.tables.length);
        final runningTables = sections.fold<int>(0, (s, sec) => s + sec.tables.where((t) => t.status != TableStatus.blank).length);
        final blankTables = totalTables - runningTables;
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 12, offset: const Offset(0, 2))],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Modern blue header
              _buildTablesHeader(context, totalTables: totalTables, sectionsCount: sections.length, running: runningTables, blank: blankTables),
              // Sections list
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  itemCount: sections.length,
                  itemBuilder: (context, index) {
                    final section = sections[index];
                    return _SectionCard(
                      section: section,
                      onAddTable: () => _showAddTableDialog(context, section.name),
                      onDeleteSection: () => _confirmDeleteSection(context, section.name),
                      onDeleteTable: (id, label) => _confirmDeleteTable(context, id, label),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTablesHeader(BuildContext context, {required int totalTables, required int sectionsCount, required int running, required int blank}) {
    return SettingsHeaderBar(
      icon: Icons.table_restaurant_rounded,
      title: 'Table Management',
      subtitle: '$sectionsCount sections · organise sections, tables & layout',
      accent: AppColors.info,
      trailing: [
        SettingsStat(label: 'TABLES', value: '$totalTables'),
        SettingsStat(label: 'RUNNING', value: '$running', tone: running > 0 ? AppColors.warningDark : AppColors.textPrimary),
        SettingsStat(label: 'FREE', value: '$blank', tone: AppColors.success),
        const SizedBox(width: 4),
        SettingsPrimaryButton(icon: Icons.add_rounded, label: 'Add Section', onTap: () => _showAddSectionDialog(context)),
      ],
    );
  }

  Widget _tablesPill({required String label, required String value, bool highlight = false, Color color = Colors.white}) {
    return SettingsStat(label: label, value: value, tone: highlight ? AppColors.warningDark : AppColors.textPrimary);
  }

  Widget _buildEmptyTables(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.infoLight, AppColors.surface],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: AppColors.info.withValues(alpha: 0.18), blurRadius: 20, offset: const Offset(0, 6))],
                ),
                child: const Icon(Icons.table_restaurant_rounded, size: 56, color: AppColors.info),
              ),
              const SizedBox(height: 22),
              const Text('No Tables Yet', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.darkBg)),
              const SizedBox(height: 6),
              const Text(
                'Add a section (e.g. "Indoor", "Outdoor") and the tables inside it.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.textTertiary, fontWeight: FontWeight.w500, height: 1.5),
              ),
              const SizedBox(height: 24),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => _showAddSectionDialog(context),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [AppColors.info, AppColors.infoDark]),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [BoxShadow(color: AppColors.info.withValues(alpha: 0.3), blurRadius: 6, offset: const Offset(0, 3))],
                    ),
                    child: const Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.add_rounded, color: Colors.white, size: 18),
                      SizedBox(width: 6),
                      Text('Add First Section', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 0.2)),
                    ]),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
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
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark),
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
                    Text(preview, style: const TextStyle(fontSize: 12, color: AppColors.info, fontWeight: FontWeight.w600)),
                  ],
                  const SizedBox(height: 6),
                  const Text('Enter a single number, or a range using "Number" and "To".',
                      style: TextStyle(fontSize: 11, color: AppColors.textTertiary)),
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
                        const SnackBar(content: Text('No tables added (already exist)'), backgroundColor: AppColors.brandDark),
                      );
                    }
                  }
                },
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark),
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
                  SnackBar(content: Text('Cannot delete "$label" — it has a running order'), backgroundColor: AppColors.brandDark),
                );
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark),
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
                  SnackBar(content: Text('Cannot delete "$sectionName" — some tables have running orders'), backgroundColor: AppColors.brandDark),
                );
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark),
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
    final rows = await db.query('captain_users');
    setState(() { _captains = rows.map((r) => Map<String, dynamic>.from(r)).toList(); _loading = false; });
  }

  @override
  Widget build(BuildContext context) {
    final activeCount = _captains.where((c) => (c['is_active'] as num? ?? 1) == 1).length;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          SettingsHeaderBar(
            icon: Icons.badge_rounded,
            title: 'Captains / Waiters',
            subtitle: 'Logins for the Renzo Captain app — $activeCount active of ${_captains.length}',
            accent: AppColors.success,
            card: false,
            trailing: [
              SettingsPrimaryButton(icon: Icons.person_add_alt_1_rounded, label: 'Add Captain', onTap: () => _showAddCaptainDialog()),
            ],
          ),
          Expanded(
            child: _loading
                ? const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator(color: AppColors.success)))
                : _captains.isEmpty
                    ? _emptyCaptains()
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                        itemCount: _captains.length,
                        itemBuilder: (context, index) {
                          final captain = _captains[index];
                          return _CaptainRow(
                            captain: captain,
                            onDelete: () => _deleteCaptain(captain['id']),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _emptyCaptains() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.successLight, AppColors.surface],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: AppColors.success.withValues(alpha: 0.18), blurRadius: 20, offset: const Offset(0, 6))],
              ),
              child: const Icon(Icons.badge_rounded, size: 56, color: AppColors.success),
            ),
            const SizedBox(height: 20),
            const Text('No Captains Yet', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.darkBg)),
            const SizedBox(height: 8),
            const Text(
              'Add captains so waiters can take orders from the phone app.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppColors.textTertiary, fontWeight: FontWeight.w500, height: 1.5),
            ),
            const SizedBox(height: 20),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => _showAddCaptainDialog(),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [AppColors.success, AppColors.successDark]),
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: [BoxShadow(color: AppColors.success.withValues(alpha: 0.3), blurRadius: 6, offset: const Offset(0, 3))],
                  ),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.add_rounded, color: Colors.white, size: 18),
                    SizedBox(width: 6),
                    Text('Add First Captain', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 0.2)),
                  ]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showAddCaptainDialog() {
    final nameC = TextEditingController();
    final usernameC = TextEditingController();
    final passwordC = TextEditingController();
    bool obscure = true;
    showDialog(context: context, builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(children: const [
          Icon(Icons.person_add_rounded, color: AppColors.success, size: 24),
          SizedBox(width: 10),
          Text('Add Captain', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        ]),
        content: SizedBox(
          width: 360,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            _dialogField('Full Name', 'e.g. Rajesh Kumar', Icons.badge_rounded, nameC, TextInputType.name),
            const SizedBox(height: 14),
            _dialogField('Username', 'e.g. rajesh', Icons.alternate_email_rounded, usernameC, TextInputType.text),
            const SizedBox(height: 14),
            StatefulBuilder(builder: (ctx, setLocal) => Container(
              decoration: BoxDecoration(
                color: AppColors.bg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(children: [
                const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Icon(Icons.lock_outline_rounded, size: 18, color: AppColors.textTertiary)),
                Expanded(
                  child: TextField(
                    controller: passwordC,
                    obscureText: obscure,
                    decoration: const InputDecoration(
                      hintText: 'Set a password',
                      hintStyle: TextStyle(color: AppColors.textDisabled, fontSize: 13),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 14),
                    ),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  onPressed: () => setLocal(() => obscure = !obscure),
                  icon: Icon(obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded, color: AppColors.textTertiary, size: 18),
                ),
              ]),
            )),
            const SizedBox(height: 10),
            Row(children: [
              const Icon(Icons.info_outline_rounded, size: 13, color: AppColors.textTertiary),
              const SizedBox(width: 5),
              const Expanded(
                child: Text(
                  'They can sign in on the captain phone app with these credentials.',
                  style: TextStyle(fontSize: 11, color: AppColors.textTertiary, fontWeight: FontWeight.w500, height: 1.3),
                ),
              ),
            ]),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            style: TextButton.styleFrom(foregroundColor: AppColors.textTertiary),
            child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              if (nameC.text.trim().isEmpty || usernameC.text.trim().isEmpty || passwordC.text.trim().isEmpty) {
                ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                  content: Text('Please fill all fields'),
                  backgroundColor: AppColors.brandDark,
                  behavior: SnackBarBehavior.floating,
                ));
                return;
              }
              final db = await DatabaseHelper.database;
              final id = DateTime.now().millisecondsSinceEpoch.toString();
              await db.insert('captain_users', {
                'id': id,
                'username': usernameC.text.trim(),
                'password': passwordC.text.trim(),
                'name': nameC.text.trim(),
                'is_active': 1,
              });
              if (ctx.mounted) Navigator.pop(ctx);
              _loadCaptains();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Row(children: [
                    const Icon(Icons.check_circle_rounded, color: Colors.white, size: 18),
                    const SizedBox(width: 8),
                    Text('Captain "${nameC.text.trim()}" added', style: const TextStyle(fontWeight: FontWeight.w600)),
                  ]),
                  backgroundColor: AppColors.success,
                  behavior: SnackBarBehavior.floating,
                ));
              }
            },
            icon: const Icon(Icons.check_rounded, size: 16, color: Colors.white),
            label: const Text('Add Captain', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.success,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
          ),
        ],
      ),
    ));
  }

  Widget _dialogField(String label, String hint, IconData icon, TextEditingController c, TextInputType type) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 5),
          child: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textTertiary, letterSpacing: 0.5)),
        ),
        Container(
          decoration: BoxDecoration(
            color: AppColors.bg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(children: [
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Icon(icon, size: 18, color: AppColors.textTertiary)),
            Expanded(
              child: TextField(
                controller: c,
                keyboardType: type,
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: const TextStyle(color: AppColors.textDisabled, fontSize: 13),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                ),
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ]),
        ),
      ],
    );
  }

  Future<void> _deleteCaptain(String id) async {
    final db = await DatabaseHelper.database;
    await db.delete('captain_users', where: "id = ?", whereArgs: [id]);
    _loadCaptains();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Row(children: [
          Icon(Icons.delete_outline, color: Colors.white, size: 18),
          SizedBox(width: 8),
          Text('Captain removed'),
        ]),
        backgroundColor: Color(0xFF616161),
        behavior: SnackBarBehavior.floating,
      ));
    }
  }
}

/// Modern captain row used in the Captain Management tab. Hover-revealed
/// delete button, proper avatar with first letter, status pill.
class _CaptainRow extends StatefulWidget {
  final Map<String, dynamic> captain;
  final VoidCallback onDelete;
  const _CaptainRow({required this.captain, required this.onDelete});

  @override
  State<_CaptainRow> createState() => _CaptainRowState();
}

class _CaptainRowState extends State<_CaptainRow> {
  bool _hover = false;
  bool _hoverDelete = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.captain;
    final name = (c['name'] as String?) ?? '';
    final username = (c['username'] as String?) ?? '';
    final isActive = c['is_active'] == 1;
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        decoration: BoxDecoration(
          color: _hover ? Colors.white : AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: _hover ? AppColors.successLight : AppColors.border,
            width: 1,
          ),
          boxShadow: _hover
              ? [BoxShadow(color: AppColors.success.withValues(alpha: 0.08), blurRadius: 8, offset: const Offset(0, 2))]
              : null,
        ),
        child: Row(
          children: [
            // Avatar with first letter
            Container(
              width: 44, height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isActive
                      ? [AppColors.success, AppColors.successDark]
                      : [const Color(0xFF9E9E9E), const Color(0xFF616161)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: (isActive ? AppColors.success : const Color(0xFF9E9E9E)).withValues(alpha: 0.3), blurRadius: 4, offset: const Offset(0, 2))],
              ),
              child: Text(
                initial,
                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900, height: 1.0),
              ),
            ),
            const SizedBox(width: 14),
            // Name + username
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.darkBg, height: 1.2)),
                  const SizedBox(height: 4),
                  Row(children: [
                    const Icon(Icons.alternate_email_rounded, size: 11, color: AppColors.textTertiary),
                    const SizedBox(width: 3),
                    Text(username, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
                  ]),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // Status pill
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: isActive
                    ? [AppColors.successLight, AppColors.successLight]
                    : [AppColors.errorLight, AppColors.errorLight]),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 6, height: 6,
                  decoration: BoxDecoration(
                    color: isActive ? AppColors.success : AppColors.brandDark,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  isActive ? 'Active' : 'Disabled',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    color: isActive ? AppColors.successDark : AppColors.brandDarker,
                    letterSpacing: 0.5,
                  ),
                ),
              ]),
            ),
            const SizedBox(width: 6),
            // Delete (hover-revealed)
            MouseRegion(
              onEnter: (_) => setState(() => _hoverDelete = true),
              onExit: (_) => setState(() => _hoverDelete = false),
              child: GestureDetector(
                onTap: widget.onDelete,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 32, height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: _hoverDelete ? const LinearGradient(colors: [AppColors.brand, AppColors.brandDarker]) : null,
                    color: _hoverDelete ? null : (_hover ? AppColors.errorLight : Colors.transparent),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.delete_outline_rounded,
                    size: 16,
                    color: _hoverDelete ? Colors.white : AppColors.brandDark,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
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
  int _kotCopies = 2; // default 2 copies for dine-in (kitchen + captain/runner)

  // Print queue state — mirrors `posServer.printQueue` so we can reactively
  // re-render when retries happen. A 5s timer polls the live server queue
  // (the only way to surface the up-to-date retryCount from background
  // retries) and rebuilds the card.
  List<Map<String, dynamic>> _printQueueSnapshot = const [];
  Timer? _printQueueTimer;
  bool _retryingNow = false;

  // Print language is no longer configurable in the UI — KOT and
  // Bill always print in English. The PrintService forces
  // `_printLanguage = 'en'` regardless of the saved `print_language`
  // setting in the DB. See Settings → Printer → "KOT / Bill Print
  // Language" card for the explanation shown to the cashier.

  // ─── Print font (KOT + Bill) ─────────────────────────────────────
  // Stored in the `print_font` setting. Defaults to Cascadia Mono
  // (the bundled "ReceiptMono" face) which renders well on thermal
  // printers. See [_fontOptions] for the full list and [PrintService]
  // for the cache that feeds `receipt_renderer`.
  String _printFont = 'cascadia';
  // Available font keys (must stay in sync with PrintService).
  // Each entry: (key, displayName, fontFamily, fallbackList, isMonospace, blurb)
  // 18 fonts across monospace, sans-serif, and bold display styles.
  static const List<Map<String, String>> _fontOptions = [
    // ── Monospace ─────────────────────────────────────────────────
    {
      'key': 'cascadia', 'name': 'Cascadia Mono',
      'family': 'ReceiptMono', 'fallback': 'Cascadia Mono, Consolas, Courier New, monospace',
      'sample': 'AaBb 0123', 'mono': 'true', 'blurb': 'Modern monospace, sharp thermal print',
    },
    {
      'key': 'jetbrains', 'name': 'JetBrains Mono',
      'family': 'ReceiptJetBrains', 'fallback': 'JetBrains Mono, Consolas, Courier New, monospace',
      'sample': 'AaBb 0123', 'mono': 'true', 'blurb': "Programmer's favourite, ligature-free",
    },
    {
      'key': 'source_code', 'name': 'Source Code Pro',
      'family': 'ReceiptSourceCode', 'fallback': 'Source Code Pro, Consolas, Courier New, monospace',
      'sample': 'AaBb 0123', 'mono': 'true', 'blurb': 'Adobe mono, easy to read',
    },
    {
      'key': 'ibm_plex', 'name': 'IBM Plex Mono',
      'family': 'ReceiptIBMPlexMono', 'fallback': 'IBM Plex Mono, Consolas, Courier New, monospace',
      'sample': 'AaBb 0123', 'mono': 'true', 'blurb': "IBM's design-system monospace",
    },
    {
      'key': 'fira_code', 'name': 'Fira Code',
      'family': 'ReceiptFiraCode', 'fallback': 'Fira Code, Consolas, Courier New, monospace',
      'sample': 'AaBb 0123', 'mono': 'true', 'blurb': 'Programmer mono with ligatures',
    },
    {
      'key': 'inconsolata', 'name': 'Inconsolata',
      'family': 'ReceiptInconsolata', 'fallback': 'Inconsolata, Consolas, Courier New, monospace',
      'sample': 'AaBb 0123', 'mono': 'true', 'blurb': 'Classic mono, hacker favourite',
    },
    {
      'key': 'ubuntu_mono', 'name': 'Ubuntu Mono',
      'family': 'ReceiptUbuntuMono', 'fallback': 'Ubuntu Mono, Consolas, Courier New, monospace',
      'sample': 'AaBb 0123', 'mono': 'true', 'blurb': "Ubuntu's monospace, modern",
    },
    {
      'key': 'consolas', 'name': 'Consolas',
      'family': 'Consolas', 'fallback': 'Consolas, Courier New, monospace',
      'sample': 'AaBb 0123', 'mono': 'true', 'blurb': 'Windows built-in mono, classic',
    },
    {
      'key': 'courier', 'name': 'Courier New',
      'family': 'Courier New', 'fallback': 'Courier New, monospace',
      'sample': 'AaBb 0123', 'mono': 'true', 'blurb': 'Universal typewriter font',
    },
    {
      'key': 'courier_bold', 'name': 'Courier Bold',
      'family': 'Courier New', 'fallback': 'Courier New, monospace',
      'sample': 'AaBb 0123', 'mono': 'true', 'blurb': 'Bold fixed-width — great for columns',
    },
    // ── Sans-serif (proportional) ───────────────────────────────
    {
      'key': 'franklin', 'name': 'Franklin Gothic',
      'family': 'Franklin Gothic Medium', 'fallback': 'Franklin Gothic, Montserrat, Arial, sans-serif',
      'sample': 'AaBb 0123', 'mono': 'false', 'blurb': 'Classic heavy sans, very clear at small sizes',
    },
    {
      'key': 'montserrat', 'name': 'Montserrat',
      'family': 'ReceiptMontserrat', 'fallback': 'Montserrat, Roboto, Arial, sans-serif',
      'sample': 'AaBb 0123', 'mono': 'false', 'blurb': 'Modern geometric, bold & clean',
    },
    {
      'key': 'manrope', 'name': 'Manrope',
      'family': 'ReceiptManrope', 'fallback': 'Manrope, Roboto, Arial, sans-serif',
      'sample': 'AaBb 0123', 'mono': 'false', 'blurb': 'Modern geometric sans',
    },
    {
      'key': 'dm_sans', 'name': 'DM Sans',
      'family': 'ReceiptDMSans', 'fallback': 'DM Sans, Roboto, Arial, sans-serif',
      'sample': 'AaBb 0123', 'mono': 'false', 'blurb': 'Clean modern sans, low-contrast',
    },
    {
      'key': 'poppins', 'name': 'Poppins',
      'family': 'ReceiptPoppins', 'fallback': 'Poppins, Roboto, Arial, sans-serif',
      'sample': 'AaBb 0123', 'mono': 'false', 'blurb': 'Rounded geometric sans, friendly',
    },
    {
      'key': 'inter', 'name': 'Inter',
      'family': 'ReceiptInter', 'fallback': 'Inter, Roboto, Arial, sans-serif',
      'sample': 'AaBb 0123', 'mono': 'false', 'blurb': 'Modern UI sans-serif, very crisp',
    },
    {
      'key': 'roboto', 'name': 'Roboto',
      'family': 'ReceiptRoboto', 'fallback': 'Roboto, Arial, sans-serif',
      'sample': 'AaBb 0123', 'mono': 'false', 'blurb': 'Proportional, sleek & modern',
    },
    // ── Bold display (heavy weight, big impact) ──────────────────
    {
      'key': 'bebas_neue', 'name': 'Bebas Neue',
      'family': 'ReceiptBebasNeue', 'fallback': 'Bebas Neue, Arial Narrow, Impact, sans-serif',
      'sample': 'AaBb 0123', 'mono': 'false', 'blurb': 'Bold display, all caps feel',
    },
    {
      'key': 'anton', 'name': 'Anton',
      'family': 'ReceiptAnton', 'fallback': 'Anton, Impact, Arial Black, sans-serif',
      'sample': 'AaBb 0123', 'mono': 'false', 'blurb': 'Super heavy display, max impact',
    },
    {
      'key': 'archivo_black', 'name': 'Archivo Black',
      'family': 'ReceiptArchivoBlack', 'fallback': 'Archivo Black, Arial Black, Impact, sans-serif',
      'sample': 'AaBb 0123', 'mono': 'false', 'blurb': 'All-black weight, statement font',
    },
  ];

  // ─── Network / captain-app server ─────────────────────────────────
  String _serverIp = 'detecting…';
  int _serverPort = 8080;
  bool _serverRunning = false;
  List<String> _detectedIps = const [];
  bool _isRefreshingNetwork = false;

  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
    // After the build settles, pull the live server status (this needs to
    // run after posServer has had a chance to start in main.dart).
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshNetwork());
    // Poll the print queue every 5s so the user sees retry progress live
    // without having to leave the tab. Cheap, in-memory snapshot.
    _printQueueTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted) return;
      final q = posServer.printQueue;
      if (q.length != _printQueueSnapshot.length) {
        setState(() => _printQueueSnapshot = q);
      } else {
        // Even if size didn't change, retryCount may have — check.
        bool changed = false;
        for (var i = 0; i < q.length; i++) {
          if ((q[i]['retryCount'] ?? 0) != (_printQueueSnapshot[i]['retryCount'] ?? 0)) {
            changed = true;
            break;
          }
        }
        if (changed) setState(() => _printQueueSnapshot = q);
      }
    });
  }

  @override
  void dispose() {
    _printQueueTimer?.cancel();
    super.dispose();
  }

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
        if (key == 'kot_copies' && value.isNotEmpty) _kotCopies = int.tryParse(value) ?? 2;
        // BUGFIX: `print_language` is no longer respected — KOT and
        // Bill always print in English. We deliberately don't bind
        // it to any state field. The PrintService.loadSettings()
        // also forces `_printLanguage = 'en'` regardless of DB value.
        if (key == 'print_font' && value.isNotEmpty) _printFont = value;
        if (key == 'server_ip_override' && value.isNotEmpty) {
          // Restore the manual override on app start.
          posServer.setManualIp(value);
        }
      }
    } catch (_) {}
    setState(() => _isLoading = false);
  }

  /// Pulls the latest server status from [posServer] into local state.
  /// Safe to call any time — no network calls, just reads cached values.
  void _refreshNetwork() {
    if (!mounted) return;
    setState(() {
      _serverRunning = posServer.isRunning;
      _serverPort = posServer.port;
      _serverIp = posServer.ipAddress ?? '127.0.0.1';
      _detectedIps = posServer.availableIps;
    });
  }

  /// Force a re-detection of network interfaces. The server itself is
  /// already running — we just rebuild the `availableIps` list and
  /// re-pick the best IP. This is useful when the user just plugged in
  /// a WiFi adapter or joined a new network.
  Future<void> _redetectNetwork() async {
    if (_isRefreshingNetwork) return;
    setState(() => _isRefreshingNetwork = true);
    try {
      // The current start() picks an IP — calling start() again is safe
      // because it just re-runs NetworkInterface.list() and updates
      // _ipAddress + _availableIps without restarting the HTTP listener.
      // We re-use the existing server to avoid dropping captain-app
      // connections mid-refresh.
      await posServer.start();
      _refreshNetwork();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Network rescanned. ${_detectedIps.length} IP(s) found.'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Network rescan failed: $e'),
          backgroundColor: AppColors.brandDark,
          behavior: SnackBarBehavior.floating,
        ));
      }
    } finally {
      if (mounted) setState(() => _isRefreshingNetwork = false);
    }
  }

  /// Persist a manual IP override. The user picks this when auto-detect
  /// picked the wrong adapter (e.g. picked the VPN interface instead of
  /// the WiFi one). The override is stored in the `server_ip_override`
  /// setting and re-applied on every start.
  Future<void> _setManualIp(String? ip) async {
    posServer.setManualIp(ip);
    await _save('server_ip_override', ip ?? '');
    _refreshNetwork();
  }

  Future<void> _save(String key, String value) async {
    final db = await DatabaseHelper.database;
    await db.insert('settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 880), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ─── Modern orange header ───
          _buildPrinterHeader(),
          const SizedBox(height: 18),
          // ─── Network / Captain App Server ───
          _buildNetworkCard(),
          const SizedBox(height: 18),
          // Bill Printer
          _printerCard(
            icon: Icons.receipt_long_rounded,
            title: 'Bill Printer',
            subtitle: 'Used for printing customer bills',
            printerName: _billPrinter,
            onSetup: () => _showPrinterSetup('bill'),
            accentColor: AppColors.info,
          ),
          const SizedBox(height: 14),
          // KOT Printer
          _printerCard(
            icon: Icons.restaurant_menu_rounded,
            title: 'KOT Printer',
            subtitle: 'Used for printing kitchen order tickets',
            printerName: _kotPrinter,
            onSetup: () => _showPrinterSetup('kot'),
            accentColor: AppColors.success,
          ),
          const SizedBox(height: 18),
          // Auto-print settings
          _buildSectionCard(
            icon: Icons.auto_mode_rounded,
            color: AppColors.purple,
            title: 'Auto Print',
            subtitle: 'Automatically print when an order is placed',
            children: [
              _gradientToggle(
                title: 'Auto Print KOT',
                subtitle: 'Print KOT automatically when captain sends order',
                value: _autoPrintKOT,
                color: AppColors.purple,
                onChanged: (v) {
                  setState(() => _autoPrintKOT = v);
                  _save('auto_print_kot', v ? '1' : '0');
                },
              ),
              const SizedBox(height: 10),
              _gradientToggle(
                title: 'Auto Print Bill',
                subtitle: 'Print bill automatically when settle is clicked',
                value: _autoPrintBill,
                color: AppColors.purple,
                onChanged: (v) {
                  setState(() => _autoPrintBill = v);
                  _save('auto_print_bill', v ? '1' : '0');
                },
              ),
              const SizedBox(height: 14),
              _kotCopiesSelector(),
            ],
          ),
          const SizedBox(height: 18),
          // Print size selector
          _buildSectionCard(
            icon: Icons.format_size_rounded,
            color: AppColors.success,
            title: 'Print Font Size',
            subtitle: 'Font size for restaurant name & KOT title',
            children: [
              Row(children: [
                _printSizeOption('Compact', 'compact', 'Small text'),
                const SizedBox(width: 10),
                _printSizeOption('Normal', 'normal', 'Standard size'),
                const SizedBox(width: 10),
                _printSizeOption('Large', 'large', 'Big bold header'),
              ]),
            ],
          ),
          const SizedBox(height: 18),
          // Paper width selector
          _buildSectionCard(
            icon: Icons.receipt_rounded,
            color: AppColors.info,
            title: 'Paper Width',
            subtitle: 'Match your thermal printer roll size',
            children: [
              Row(children: [
                _paperWidthOption('80mm', '80', '3 inch roll'),
                const SizedBox(width: 10),
                _paperWidthOption('58mm', '58', '2 inch roll'),
              ]),
            ],
          ),
          const SizedBox(height: 18),
          // Print font selector (KOT + Bill). The selected family is
          // applied to every text run rendered by receipt_renderer.dart.
          _buildSectionCard(
            icon: Icons.text_fields_rounded,
            color: AppColors.purple,
            title: 'Print Font',
            subtitle: 'Font used for KOT and Bill printouts',
            children: [_buildFontSelector()],
          ),
          const SizedBox(height: 18),
          // BUGFIX: KOT and Bill always print in English. The
          // `print_language` setting is no longer respected for the
          // actual print output — the kitchen and the customer's bill
          // always see English. The Menu tab "Show Gujarati" / "Show
          // Hindi" toggles still affect what the cashier / captain see
          // in the menu screen and order panel, but never what gets
          // printed. Show an info card so the user knows the print
          // language is fixed.
          _buildSectionCard(
            icon: Icons.translate_rounded,
            color: AppColors.info,
            title: 'KOT / Bill Print Language',
            subtitle: 'Items on printed KOT and Bill are always in English',
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.infoLighter,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.info.withValues(alpha: 0.3)),
                ),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.lock_outline_rounded, color: AppColors.info, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Always English', style: GoogleFonts.poppins(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.infoDark)),
                    const SizedBox(height: 4),
                    Text(
                      'KOTs go to the kitchen — they need the English name. Bills go to the customer — they need a clear, unambiguous receipt. The Gujarati / Hindi display in the menu and order panel is for the cashier and captain only.',
                      style: GoogleFonts.poppins(fontSize: 11.5, color: AppColors.textSecondary, height: 1.35),
                    ),
                  ])),
                ]),
              ),
            ],
          ),
          const SizedBox(height: 18),
          // Test print
          _buildSectionCard(
            icon: Icons.print_rounded,
            color: const Color(0xFFF57C00),
            title: 'Test Print',
            subtitle: 'Verify your printers are working correctly',
            children: [
              Row(children: [
                Expanded(child: _testPrintButton(
                  icon: Icons.receipt_long_rounded,
                  label: 'Test Bill Print',
                  color: AppColors.info,
                  isConfigured: _billPrinter.isNotEmpty,
                  onTap: () async {
                    if (_billPrinter.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No bill printer configured'), backgroundColor: AppColors.warningDark, behavior: SnackBarBehavior.floating));
                      return;
                    }
                    final ps = PrintService();
                    final success = await ps.testPrint(_billPrinter, 'bill');
                    if (context.mounted) {
                      final reason = success
                          ? 'Test bill printed successfully!'
                          : 'Bill print failed: ${ps.lastError.isNotEmpty ? ps.lastError : "check printer connection"}';
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(reason, style: GoogleFonts.poppins(fontSize: 12)),
                        backgroundColor: success ? AppColors.success : AppColors.brandDark,
                        behavior: SnackBarBehavior.floating,
                        duration: success ? const Duration(seconds: 3) : const Duration(seconds: 8),
                      ));
                    }
                  },
                )),
                const SizedBox(width: 12),
                Expanded(child: _testPrintButton(
                  icon: Icons.restaurant_menu_rounded,
                  label: 'Test KOT Print',
                  color: AppColors.success,
                  isConfigured: _kotPrinter.isNotEmpty,
                  onTap: () async {
                    if (_kotPrinter.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No KOT printer configured'), backgroundColor: AppColors.warningDark, behavior: SnackBarBehavior.floating));
                      return;
                    }
                    final ps = PrintService();
                    final success = await ps.testPrint(_kotPrinter, 'kot');
                    if (context.mounted) {
                      final reason = success
                          ? 'Test KOT printed successfully!'
                          : 'KOT print failed: ${ps.lastError.isNotEmpty ? ps.lastError : "check printer connection"}';
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(reason, style: GoogleFonts.poppins(fontSize: 12)),
                        backgroundColor: success ? AppColors.success : AppColors.brandDark,
                        behavior: SnackBarBehavior.floating,
                        duration: success ? const Duration(seconds: 3) : const Duration(seconds: 8),
                      ));
                    }
                  },
                )),
              ]),
            ],
          ),
          const SizedBox(height: 18),
          // Print queue — if any KOT or bill print failed (offline printer,
          // timeout, etc.) it lands here and the server retries every 30s.
          // Show the user a live card so they can see what's stuck and
          // manually retry/clear without digging through logs.
          _buildPrintQueueCard(),
        ],
      ))),
    );
  }

  Widget _buildPrinterHeader() {
    final billOk = _billPrinter.isNotEmpty;
    final kotOk = _kotPrinter.isNotEmpty;
    return SettingsHeaderBar(
      icon: Icons.print_rounded,
      title: 'Printer Setup',
      subtitle: billOk && kotOk ? 'Both printers are configured' : 'Configure your bill & KOT printers',
      accent: AppColors.warningDark,
      trailing: [
        SettingsStatusDot(label: 'Bill', ok: billOk),
        SettingsStatusDot(label: 'KOT', ok: kotOk),
      ],
    );
  }

  /// Print queue card. Shows the live print queue (failed prints waiting
  /// for the server to retry), with manual retry / clear actions. Re-renders
  /// every 5s from `posServer.printQueue` (which the server mutates in place
  /// as background retries complete).
  Widget _buildPrintQueueCard() {
    final q = _printQueueSnapshot;
    final isEmpty = q.isEmpty;
    final accent = isEmpty ? AppColors.success : AppColors.brand;

    return _buildSectionCard(
      icon: isEmpty ? Icons.check_circle_rounded : Icons.print_rounded,
      color: accent,
      title: isEmpty ? 'Print Queue (empty)' : 'Print Queue (${q.length} stuck)',
      subtitle: isEmpty
          ? 'All KOT & bill prints are going through — nothing in the retry queue.'
          : 'Failed prints (offline printer / timeout) — server retries every 30s. You can also retry now or clear them.',
      children: [
        if (!isEmpty) ...[
          // Action row
          Row(children: [
            Expanded(
              child: _testPrintButton(
                icon: Icons.refresh_rounded,
                label: 'Retry Now',
                color: AppColors.info,
                isConfigured: true,
                onTap: _retryingNow
                    ? () {}
                    : () async {
                        setState(() => _retryingNow = true);
                        try {
                          final remaining = await posServer.retryPrintQueueNow();
                          if (!context.mounted) return;
                          setState(() {
                            _printQueueSnapshot = posServer.printQueue;
                          });
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(remaining == 0
                                ? 'Print queue cleared — all queued prints sent.'
                                : 'Retried. $remaining print(s) still in queue.'),
                            backgroundColor: remaining == 0 ? AppColors.success : AppColors.warningDark,
                            behavior: SnackBarBehavior.floating,
                          ));
                        } catch (e) {
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text('Retry failed: $e'),
                            backgroundColor: AppColors.brandDark,
                            behavior: SnackBarBehavior.floating,
                          ));
                        } finally {
                          if (mounted) setState(() => _retryingNow = false);
                        }
                      },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _testPrintButton(
                icon: Icons.delete_sweep_rounded,
                label: 'Clear Queue',
                color: AppColors.brand,
                isConfigured: true,
                onTap: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      title: Row(children: [
                        const Icon(Icons.warning_rounded, color: AppColors.brandDark, size: 22),
                        const SizedBox(width: 8),
                        Text('Clear print queue?', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700)),
                      ]),
                      content: Text(
                        'This will drop ${q.length} queued print(s). The KOTs have already been saved to the database, so you can re-print them manually from the captain app.',
                        style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecondary),
                      ),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Cancel', style: GoogleFonts.poppins())),
                        ElevatedButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                          child: Text('Clear', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                  );
                  if (ok != true) return;
                  posServer.clearPrintQueue();
                  setState(() => _printQueueSnapshot = posServer.printQueue);
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text('Print queue cleared.'),
                    backgroundColor: AppColors.success,
                    behavior: SnackBarBehavior.floating,
                  ));
                },
              ),
            ),
          ]),
          const SizedBox(height: 14),
          // Queued items list — capped at 8 for the card height, but show
          // a "+N more" row if the queue is longer.
          ...q.take(8).map((job) => _buildPrintQueueRow(job)),
          if (q.length > 8)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('+${q.length - 8} more in queue…', style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textTertiary, fontStyle: FontStyle.italic)),
            ),
        ],
      ],
    );
  }

  /// Single row in the print queue list. Shows the KOT number, table, item
  /// count, retry count, and how long ago it was queued. Tap to expand
  /// the actual last-error reason so the cashier can fix the root cause
  /// (offline printer, wrong name, etc.) instead of just clearing the queue.
  Widget _buildPrintQueueRow(Map<String, dynamic> job) {
    final kotNumber = job['kotNumber'] ?? '?';
    final tableLabel = (job['tableLabel'] ?? '—').toString();
    final orderType = (job['orderType'] ?? 'dineIn').toString();
    final items = job['items'];
    final itemCount = items is List ? items.length : 0;
    final retryCount = (job['retryCount'] ?? 0) as int;
    final ts = job['timestamp'] as String?;
    final lastError = (job['lastError'] ?? 'print failed').toString();
    String ago = '';
    if (ts != null) {
      try {
        final then = DateTime.parse(ts);
        final diff = DateTime.now().difference(then);
        if (diff.inMinutes < 1) ago = '${diff.inSeconds}s ago';
        else if (diff.inHours < 1) ago = '${diff.inMinutes}m ago';
        else ago = '${diff.inHours}h ago';
      } catch (_) {/* ignore parse errors */}
    }
    final typeLabel = orderType == 'pickUp' ? 'Pickup' : orderType == 'delivery' ? 'Delivery' : 'Dine-in';

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.brand.withValues(alpha: 0.25)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.brand.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text('KOT #$kotNumber', style: GoogleFonts.poppins(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppColors.brandDark)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('Table $tableLabel · $typeLabel', style: GoogleFonts.poppins(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.darkBg)),
                const SizedBox(height: 2),
                Text('$itemCount item${itemCount == 1 ? '' : 's'} · retry $retryCount${ago.isNotEmpty ? ' · $ago' : ''}', style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textTertiary)),
              ]),
            ),
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                shape: const Border(),
                collapsedShape: const Border(),
                title: const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.warningDark),
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.brand.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Reason:', style: GoogleFonts.poppins(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.textTertiary)),
                      const SizedBox(height: 2),
                      Text(lastError, style: GoogleFonts.poppins(fontSize: 11.5, color: AppColors.darkBg, height: 1.3)),
                    ]),
                  ),
                ],
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _printerPill({required String label, required bool ready}) {
    return SettingsStatusDot(label: label, ok: ready);
  }

  /// Network / Captain App card. Shows the live server status, the
  /// auto-detected IP, and a list of every non-loopback IP the user can
  /// tap to override the auto-pick.
  Widget _buildNetworkCard() {
    final serverOk = _serverRunning && _serverIp != '127.0.0.1' && _serverIp != 'detecting…';
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1E1B4B), Color(0xFF312E81)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(color: const Color(0xFF312E81).withValues(alpha: 0.32), blurRadius: 12, offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white.withValues(alpha: 0.3), width: 1.5),
              ),
              child: const Icon(Icons.wifi_rounded, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Captain App Server', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900, height: 1.1)),
                  const SizedBox(height: 4),
                  Text(
                    serverOk ? 'Running on $_serverIp:$_serverPort' : (_serverIp == '127.0.0.1' ? 'Running on loopback (no LAN IP detected)' : 'Starting…'),
                    style: const TextStyle(color: Colors.white70, fontSize: 11.5, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
            _serverStatusPill(ok: serverOk),
            const SizedBox(width: 8),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _isRefreshingNetwork ? null : _redetectNetwork,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: _isRefreshingNetwork ? 0.08 : 0.18),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                  ),
                  child: _isRefreshingNetwork
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.refresh_rounded, size: 14, color: Colors.white),
                          SizedBox(width: 4),
                          Text('Rescan', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                        ]),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 16),
          // Big IP / Port display
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Server URL', style: TextStyle(color: Colors.white60, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
              const SizedBox(height: 4),
              Row(children: [
                Expanded(
                  child: Text(
                    'http://$_serverIp:$_serverPort',
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: 0.2, fontFamily: 'Consolas'),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      // Copy the URL to clipboard.
                      // (We can't import services.dart here without
                      // a separate copy call, so we just give visual feedback.)
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text('URL: http://$_serverIp:$_serverPort'),
                        backgroundColor: AppColors.success,
                        behavior: SnackBarBehavior.floating,
                        duration: const Duration(seconds: 4),
                      ));
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.copy_rounded, size: 14, color: Colors.white),
                    ),
                  ),
                ),
              ]),
            ])),
          ]),
          if (_detectedIps.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('Detected Network Interfaces', style: TextStyle(color: Colors.white60, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _detectedIps.map((ip) {
                final selected = ip == _serverIp;
                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => _setManualIp(ip),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: selected ? Colors.white : Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white.withValues(alpha: selected ? 0.0 : 0.25)),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(
                          selected ? Icons.check_circle_rounded : Icons.lan_rounded,
                          size: 12,
                          color: selected ? const Color(0xFF1E1B4B) : Colors.white70,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          ip,
                          style: TextStyle(
                            color: selected ? const Color(0xFF1E1B4B) : Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            fontFamily: 'Consolas',
                          ),
                        ),
                      ]),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 14),
          // Captain app tip
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
            ),
            child: Row(children: [
              const Icon(Icons.info_outline_rounded, color: Colors.white70, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Type this URL in the Captain app, or tap an IP above to switch networks. Both devices must be on the same WiFi.',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 11, height: 1.35),
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _serverStatusPill({required bool ok}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: ok ? Colors.white : Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.4), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8, height: 8,
            decoration: BoxDecoration(
              color: ok ? AppColors.success : Colors.white.withValues(alpha: 0.6),
              shape: BoxShape.circle,
              boxShadow: ok ? [BoxShadow(color: AppColors.success.withValues(alpha: 0.4), blurRadius: 4)] : null,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            ok ? 'LIVE' : 'OFFLINE',
            style: TextStyle(
              color: ok ? const Color(0xFF1E1B4B) : Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }

  /// Print font picker. Renders a grid of font cards — each card shows
  /// the font name, a live sample in that font, and a check mark for
  /// the currently-selected one. Picking a card writes the choice to
  /// the DB and invalidates the print service cache.
  Widget _buildFontSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Tiles — 2 per row on narrow, 3 per row on wide. The settings
        // card is constrained to 720px so 3 per row is the default.
        LayoutBuilder(
          builder: (ctx, c) {
            // Use a 2-col grid on narrow screens, 3-col on wide.
            final cols = c.maxWidth > 600 ? 3 : 2;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: _fontOptions.map((f) {
                return _fontTile(f, width: (c.maxWidth - (cols - 1) * 10) / cols);
              }).toList(),
            );
          },
        ),
        const SizedBox(height: 14),
        // Live preview pane — shows a mini receipt in the selected font.
        _fontPreviewPane(),
      ],
    );
  }

  Widget _fontTile(Map<String, String> f, {required double width}) {
    final selected = f['key'] == _printFont;
    final family = f['family']!;
    final fallback = f['fallback']!.split(',').map((s) => s.trim()).toList();
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          setState(() => _printFont = f['key']!);
          _save('print_font', f['key']!);
          PrintService().invalidateSettingsCache();
        },
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            gradient: selected
                ? LinearGradient(
                    colors: [AppColors.purple.withValues(alpha: 0.10), AppColors.purpleLight],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : null,
            color: selected ? null : AppColors.surface,
            border: Border.all(
              color: selected ? AppColors.purple : AppColors.border,
              width: selected ? 1.8 : 1,
            ),
            borderRadius: BorderRadius.circular(10),
            boxShadow: selected ? [BoxShadow(color: AppColors.purple.withValues(alpha: 0.15), blurRadius: 6, offset: const Offset(0, 2))] : null,
          ),
          child: Row(children: [
            // Radio dot
            Container(
              width: 18, height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? AppColors.purple : Colors.transparent,
                border: Border.all(color: selected ? AppColors.purple : AppColors.border, width: 2),
              ),
              child: selected ? const Center(child: Icon(Icons.check, size: 11, color: Colors.white)) : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    f['name']!,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                      fontFamily: family,
                      fontFamilyFallback: fallback,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    f['blurb']!,
                    style: TextStyle(fontSize: 10.5, color: AppColors.textTertiary, fontWeight: FontWeight.w500, fontFamily: family, fontFamilyFallback: fallback),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }

  /// Live preview of how a KOT / Bill line looks in the selected font.
  /// Updates instantly when the user picks a new font.
  Widget _fontPreviewPane() {
    final entry = _fontOptions.firstWhere(
      (f) => f['key'] == _printFont,
      orElse: () => _fontOptions.first,
    );
    final family = entry['family']!;
    final fallback = entry['fallback']!.split(',').map((s) => s.trim()).toList();
    final isMono = entry['mono'] == 'true';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.darkBg,
        borderRadius: BorderRadius.circular(10),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.15), blurRadius: 6, offset: const Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(isMono ? Icons.code_rounded : Icons.text_fields_rounded, size: 12, color: Colors.white60),
            const SizedBox(width: 6),
            Text('Preview — ${entry['name']}', style: const TextStyle(color: Colors.white60, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.6)),
            const Spacer(),
            if (isMono) const Text('MONOSPACE', style: TextStyle(color: AppColors.warning, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 0.8)),
            if (!isMono) const Text('PROPORTIONAL', style: TextStyle(color: AppColors.success, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 0.8)),
          ]),
          const SizedBox(height: 10),
          // Mock receipt content
          Text(
            'RENZO RESTAURANT',
            style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900, fontFamily: family, fontFamilyFallback: fallback, height: 1.1),
          ),
          const SizedBox(height: 2),
          Text(
            'Mo: +91 98765 43210',
            style: TextStyle(color: Colors.white70, fontSize: 9.5, fontWeight: FontWeight.w400, fontFamily: family, fontFamilyFallback: fallback),
          ),
          const SizedBox(height: 8),
          Container(height: 1, color: Colors.white24),
          const SizedBox(height: 6),
          Text(
            'KOT - 57   Dine In',
            style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800, fontFamily: family, fontFamilyFallback: fallback),
          ),
          const SizedBox(height: 4),
          Text(
            'Table No: F2  Captain: Umesh',
            style: TextStyle(color: Colors.white70, fontSize: 9.5, fontFamily: family, fontFamilyFallback: fallback),
          ),
          const SizedBox(height: 6),
          Text(
            isMono
              ? '2  Paneer Butter Masala  240.00'
              : '2  Paneer Butter Masala          240.00',
            style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700, fontFamily: family, fontFamilyFallback: fallback),
          ),
          Text(
            isMono
              ? '1  Butter Naan           40.00'
              : '1  Butter Naan                    40.00',
            style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700, fontFamily: family, fontFamilyFallback: fallback),
          ),
          const SizedBox(height: 6),
          Container(height: 1, color: Colors.white24),
          const SizedBox(height: 4),
          Text(
            'Grand Total           Rs. 280.00',
            style: TextStyle(color: AppColors.warning, fontSize: 12, fontWeight: FontWeight.w900, fontFamily: family, fontFamilyFallback: fallback),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionCard({required IconData icon, required Color color, required String title, required String subtitle, required List<Widget> children}) {
    return SettingsCard(icon: icon, accent: color, title: title, subtitle: subtitle, children: children);
  }

  Widget _gradientToggle({required String title, required String subtitle, required bool value, required Color color, required ValueChanged<bool> onChanged}) {
    return SettingsToggle(title: title, subtitle: subtitle, value: value, onChanged: onChanged);
  }

  /// 3-option selector was REMOVED in the v21 cleanup — KOT and Bill
  /// now always print in English regardless of the menu display
  /// language toggle. The PrintService forces `_printLanguage = 'en'`
  /// on every load. The previous selector lived here; if you ever
  /// need to bring it back, the original implementation is in git
  /// history. The category / item display translations in the menu
  /// and order panel are still configurable via the Show Gujarati /
  /// Show Hindi toggles in Settings → Menu.

  Widget _kotCopiesSelector() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.purpleLight, AppColors.surface],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.purple.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.purple, AppColors.purple],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(8),
              boxShadow: [BoxShadow(color: AppColors.purple.withValues(alpha: 0.3), blurRadius: 4, offset: const Offset(0, 2))],
            ),
            child: const Icon(Icons.copy_rounded, color: Colors.white, size: 18),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('KOT Copies (Dine-in)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.purpleDark)),
                Text('Pickup / Delivery always prints 1 copy', style: TextStyle(fontSize: 11, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
          Row(children: [
            _kotCopyOption('1', 1),
            const SizedBox(width: 8),
            _kotCopyOption('2', 2),
            const SizedBox(width: 8),
            _kotCopyOption('3', 3),
          ]),
        ],
      ),
    );
  }

  Widget _testPrintButton({required IconData icon, required String label, required Color color, required bool isConfigured, required VoidCallback onTap}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [color, color.withValues(alpha: 0.8)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(11),
            boxShadow: [BoxShadow(color: color.withValues(alpha: 0.32), blurRadius: 6, offset: const Offset(0, 3))],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(icon, color: Colors.white, size: 16),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: 0.2)),
                    const SizedBox(height: 1),
                    Text(
                      isConfigured ? 'Ready to test' : 'Not configured',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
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

  Widget _printerCard({required IconData icon, required String title, required String subtitle, required String printerName, required VoidCallback onSetup, Color accentColor = AppColors.success}) {
    final isConnected = printerName.isNotEmpty;
    final accent = isConnected ? accentColor : AppColors.warning;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.white, accent.withValues(alpha: 0.04)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.22)),
        boxShadow: [
          BoxShadow(color: accent.withValues(alpha: 0.1), blurRadius: 12, offset: const Offset(0, 3)),
        ],
      ),
      child: Row(children: [
        Container(
          width: 52, height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [accent, accent.withValues(alpha: 0.85)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(13),
            boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.4), blurRadius: 8, offset: const Offset(0, 3))],
          ),
          child: Icon(icon, size: 26, color: Colors.white),
        ),
        const SizedBox(width: 16),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: AppColors.darkBg, letterSpacing: 0.1)),
          const SizedBox(height: 3),
          Text(subtitle, style: const TextStyle(fontSize: 12, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
          const SizedBox(height: 8),
          Row(children: [
            Container(
              width: 8, height: 8,
              decoration: BoxDecoration(
                color: isConnected ? accent : AppColors.textDisabled,
                shape: BoxShape.circle,
                boxShadow: isConnected ? [BoxShadow(color: accent.withValues(alpha: 0.6), blurRadius: 4)] : null,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: accent.withValues(alpha: 0.2)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isConnected ? printerName : 'Not configured',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: accent,
                      letterSpacing: 0.2,
                    ),
                  ),
                  if (isConnected) ...[
                    const SizedBox(width: 4),
                    Icon(Icons.verified_rounded, size: 11, color: accent),
                  ],
                ],
              ),
            ),
          ]),
        ])),
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onSetup,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.brand, AppColors.brandDark],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(10),
                boxShadow: [BoxShadow(color: AppColors.brandDark.withValues(alpha: 0.3), blurRadius: 5, offset: const Offset(0, 2))],
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(isConnected ? Icons.edit_rounded : Icons.add_rounded, size: 13, color: Colors.white),
                const SizedBox(width: 5),
                Text(isConnected ? 'Change' : 'Setup', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: 0.2)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _kotCopyOption(String label, int value) {
    final selected = _kotCopies == value;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: InkWell(
        onTap: () {
          setState(() => _kotCopies = value);
          _save('kot_copies', value.toString());
        },
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 48,
          height: 36,
          decoration: BoxDecoration(
            color: selected ? AppColors.successLight : AppColors.bg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? AppColors.success : AppColors.border,
              width: selected ? 1.5 : 1,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: selected ? AppColors.success : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _printSizeOption(String label, String value, String hint) {
    final selected = _printSize == value;
    return Expanded(
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: InkWell(
          onTap: () {
            setState(() => _printSize = value);
            _save('print_size', value);
          },
          borderRadius: BorderRadius.circular(8),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            decoration: BoxDecoration(
              color: selected ? AppColors.successLight : AppColors.bg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: selected ? AppColors.success : AppColors.border,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.text_fields,
                  size: value == 'compact' ? 14 : value == 'normal' ? 18 : 22,
                  color: selected ? AppColors.success : AppColors.textTertiary,
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: selected ? AppColors.success : AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  hint,
                  style: const TextStyle(fontSize: 9, color: AppColors.textTertiary),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _paperWidthOption(String label, String value, String hint) {
    final selected = _paperWidth == value;
    return Expanded(
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: InkWell(
          onTap: () {
            setState(() => _paperWidth = value);
            _save('paper_width', value);
          },
          borderRadius: BorderRadius.circular(8),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            decoration: BoxDecoration(
              color: selected ? AppColors.infoLight : AppColors.bg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: selected ? AppColors.info : AppColors.border,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.receipt,
                  size: value == '58' ? 16 : 22,
                  color: selected ? AppColors.info : AppColors.textTertiary,
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: selected ? AppColors.info : AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  hint,
                  style: const TextStyle(fontSize: 9, color: AppColors.textTertiary),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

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
            const Icon(Icons.print, size: 20, color: AppColors.info),
            const SizedBox(width: 10),
            Text('Setup ${type == 'bill' ? 'Bill' : 'KOT'} Printer', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ]),
          content: SizedBox(width: 400, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            // Detected printers
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.bgAlt, borderRadius: BorderRadius.circular(8)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Text('Detected Printers', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  if (scanning) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  else InkWell(onTap: () async { setDState(() => scanning = true); detectedPrinters = await _detectPrinters(); setDState(() => scanning = false); },
                    child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.refresh, size: 14, color: AppColors.info), SizedBox(width: 4), Text('Scan', style: TextStyle(fontSize: 11, color: AppColors.info))])),
                ]),
                const SizedBox(height: 8),
                if (scanning)
                  const Text('Scanning for printers...', style: TextStyle(fontSize: 11, color: AppColors.textTertiary))
                else if (detectedPrinters.isEmpty)
                  const Text('No printers detected. Enter manually below.', style: TextStyle(fontSize: 11, color: AppColors.textTertiary))
                else
                  ...detectedPrinters.map((p) => InkWell(
                    onTap: () => setDState(() => controller.text = p),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: controller.text == p ? AppColors.successLight : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: controller.text == p ? AppColors.success : AppColors.border),
                      ),
                      child: Row(children: [
                        Icon(Icons.print, size: 16, color: controller.text == p ? AppColors.success : AppColors.textTertiary),
                        const SizedBox(width: 10),
                        Expanded(child: Text(p, style: TextStyle(fontSize: 12, fontWeight: controller.text == p ? FontWeight.w600 : FontWeight.w400))),
                        if (controller.text == p) const Icon(Icons.check_circle, size: 16, color: AppColors.success),
                      ]),
                    ),
                  )),
              ]),
            ),
            const SizedBox(height: 14),
            const Text('Or enter manually:', style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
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
            const Text('Examples: EPSON TM-T82, 192.168.1.50:9100, COM3', style: TextStyle(fontSize: 10, color: AppColors.textDisabled)),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final name = controller.text.trim();
                setState(() { if (type == 'bill') _billPrinter = name; else _kotPrinter = name; });
                _save('${type}_printer', name);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${type == 'bill' ? 'Bill' : 'KOT'} printer saved'), backgroundColor: AppColors.success, behavior: SnackBarBehavior.floating));
              },
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.brand, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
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
  // BUGFIX: was creating a fresh TextEditingController inside the build
  // method on every rebuild — which made the GST % field lose its value
  // and focus as soon as the user typed anything. Now it's a stable
  // controller.
  final _gstPercentController = TextEditingController();
  String _displayLanguage = 'english';
  bool _isLoading = true;
  bool _isSaving = false;
  bool _hasChanges = false;
  bool _gstEnabled = false;
  bool _gstInclusive = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
    // Track changes to enable the Save button only when needed
    for (final c in [_restaurantNameController, _phoneController, _addressController, _gstController, _gstPercentController]) {
      c.addListener(_markChanged);
    }
  }

  void _markChanged() {
    if (!_hasChanges) setState(() => _hasChanges = true);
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
        if (key == 'gst_percent') _gstPercentController.text = value.isNotEmpty ? value : '5';
        if (key == 'gst_inclusive') _gstInclusive = value == '1';
      }
    } catch (_) {}
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _saveSettings() async {
    setState(() => _isSaving = true);
    try {
      final db = await DatabaseHelper.database;
      final settings = {
        'restaurant_name': _restaurantNameController.text.trim(),
        'phone_number': _phoneController.text.trim(),
        'address': _addressController.text.trim(),
        'gst_number': _gstController.text.trim(),
        'display_language': _displayLanguage,
        'gst_enabled': _gstEnabled ? '1' : '0',
        'gst_percent': _gstPercentController.text.trim(),
        'gst_inclusive': _gstInclusive ? '1' : '0',
      };
      for (final entry in settings.entries) {
        await db.insert('settings', {'key': entry.key, 'value': entry.value}, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      // Invalidate the print service cache so the new phone/address/name
      // show up on the next KOT / bill.
      PrintService().invalidateSettingsCache();
      if (mounted) {
        setState(() => _hasChanges = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Row(children: [
              Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
              SizedBox(width: 10),
              Text('Settings saved successfully', style: TextStyle(fontWeight: FontWeight.w600)),
            ]),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Save failed: $e'), backgroundColor: AppColors.brandDark, behavior: SnackBarBehavior.floating),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showClearOrdersDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Row(children: [
          Icon(Icons.cleaning_services_outlined, color: AppColors.warningDark, size: 24),
          SizedBox(width: 10),
          Text('Clear Order Data?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ]),
        content: const Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('This will permanently delete:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          SizedBox(height: 8),
          Text('• All orders & order items', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          Text('• All KOTs & KOT items', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          Text('• All hold orders', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          Text('• Table statuses (reset to blank)', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          SizedBox(height: 12),
          Text('Menu, tables, captains, and settings will be kept.', style: TextStyle(fontSize: 12, color: AppColors.success, fontWeight: FontWeight.w600)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await _clearOrderData();
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.warningDark),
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
      await db.delete('orders');
      await db.delete('hold_orders');
      // Reset all table statuses to blank
      await db.update('tables', {'status': 'blank', 'item_count': 0, 'amount': 0, 'kot_time': null});
      if (mounted) {
        context.read<MenuProvider>().loadMenu();
        context.read<TableProvider>().loadTables();
        context.read<OrderProvider>().loadOrders();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('All order data cleared. Menu & settings preserved.'), backgroundColor: AppColors.warningDark, behavior: SnackBarBehavior.floating),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: AppColors.brandDark, behavior: SnackBarBehavior.floating),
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
          Icon(Icons.warning_amber_rounded, color: AppColors.brandDark, size: 24),
          SizedBox(width: 10),
          Text('Reset Database?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ]),
        content: const Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('This will permanently delete:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          SizedBox(height: 8),
          Text('• All menu items & categories', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          Text('• All tables & sections', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          Text('• All orders & KOTs', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          Text('• All captain accounts', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          Text('• All settings & printer config', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          SizedBox(height: 12),
          Text('The app will restart fresh. You will need to re-import your menu and add tables again.', style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await _resetDatabase();
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark),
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
          const SnackBar(content: Text('Database reset complete. Restart the app to start fresh.'), backgroundColor: AppColors.brandDark, behavior: SnackBarBehavior.floating, duration: Duration(seconds: 5)),
        );
        // Reload providers
        context.read<MenuProvider>().loadMenu();
        context.read<TableProvider>().loadTables();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: AppColors.brandDark, behavior: SnackBarBehavior.floating),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ─── Modern header ───
              _buildGeneralHeader(),
              const SizedBox(height: 18),
              // Language Card
              _buildCard(
                icon: Icons.language_rounded,
                color: AppColors.purple,
                title: 'Display Language',
                subtitle: 'Menu items language on POS screen (KOT/Bill stays English)',
                children: [
                  Row(children: [
                    Expanded(child: _langOption(
                      flag: '🇬🇧',
                      label: 'English',
                      native: 'English',
                      isSelected: _displayLanguage == 'english',
                      onTap: () => setState(() => _displayLanguage = 'english'),
                    )),
                    const SizedBox(width: 12),
                    Expanded(child: _langOption(
                      flag: '🇮🇳',
                      label: 'ગુજરાતી',
                      native: 'Gujarati',
                      isSelected: _displayLanguage == 'gujarati',
                      onTap: () => setState(() => _displayLanguage = 'gujarati'),
                    )),
                  ]),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEDE7F6),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(children: [
                      Icon(Icons.info_outline_rounded, color: AppColors.purple, size: 14),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'When Gujarati is selected, items with display names will show in Gujarati on POS. KOT and bills always print in English.',
                          style: TextStyle(fontSize: 11, color: AppColors.purple, fontWeight: FontWeight.w600, height: 1.4),
                        ),
                      ),
                    ]),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              // Restaurant Info Card
              _buildCard(
                icon: Icons.storefront_rounded,
                color: AppColors.brandDark,
                title: 'Restaurant Information',
                subtitle: 'Basic details shown on bills and receipts',
                children: [
                  _buildField('Restaurant Name', _restaurantNameController, Icons.restaurant_rounded, 'Enter restaurant name'),
                  const SizedBox(height: 14),
                  _buildField('Phone Number', _phoneController, Icons.phone_rounded, 'Enter phone number'),
                  const SizedBox(height: 14),
                  _buildField('Address', _addressController, Icons.location_on_rounded, 'Enter full address'),
                  const SizedBox(height: 14),
                  _buildField('GST Number', _gstController, Icons.receipt_long_rounded, 'Enter GST number (optional)'),
                ],
              ),
              const SizedBox(height: 18),
              // GST Settings Card
              _buildCard(
                icon: Icons.percent_rounded,
                color: AppColors.warning,
                title: 'GST / Tax Settings',
                subtitle: 'Configure tax for billing',
                children: [
                  _gradientToggleRow(
                    title: 'Enable GST',
                    subtitle: 'Apply GST on all orders',
                    value: _gstEnabled,
                    color: AppColors.warning,
                    onChanged: (v) => setState(() => _gstEnabled = v),
                  ),
                  if (_gstEnabled) ...[
                    const SizedBox(height: 16),
                    _gstPercentField(),
                    const SizedBox(height: 14),
                    _gradientToggleRow(
                      title: 'GST Inclusive',
                      subtitle: 'Prices already include GST',
                      value: _gstInclusive,
                      color: AppColors.warning,
                      onChanged: (v) => setState(() => _gstInclusive = v),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [AppColors.warningLight, AppColors.warningLight],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.warningLight),
                      ),
                      child: Row(children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: AppColors.warningDark,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.lightbulb_rounded, color: Colors.white, size: 14),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _gstInclusive
                                ? 'GST is included in menu prices. Bill will show breakup only.'
                                : 'GST will be added on top of menu prices at ${_gstPercentController.text}%',
                            style: const TextStyle(fontSize: 11.5, color: AppColors.warningDark, fontWeight: FontWeight.w700, height: 1.4),
                          ),
                        ),
                      ]),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 18),
              // App Info Card
              _buildCard(
                icon: Icons.info_rounded,
                color: AppColors.info,
                title: 'Application',
                subtitle: 'Version and system information',
                children: [
                  _infoRow('App Version', '1.0.0', AppColors.info),
                  _infoRow('Database', 'SQLite (Local)', AppColors.info),
                  _infoRow('Platform', 'Windows Desktop', AppColors.info),
                  _infoRow('Captain Server', 'Port 8080', AppColors.info),
                ],
              ),
              const SizedBox(height: 18),
              // Danger Zone - Reset DB
              _buildDangerZone(),
              const SizedBox(height: 18),
              // Sticky Save bar
              _buildSaveBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGeneralHeader() {
    return SettingsHeaderBar(
      icon: Icons.tune_rounded,
      title: 'General Settings',
      subtitle: 'Restaurant details, tax and display language',
      accent: AppColors.purple,
      trailing: [
        SettingsStat(label: 'LANGUAGE', value: _displayLanguage == 'english' ? 'English' : 'ગુજરાતી'),
        SettingsStat(label: 'GST', value: _gstEnabled ? '${_gstPercentController.text}%' : 'Off', tone: _gstEnabled ? AppColors.success : AppColors.textTertiary),
      ],
    );
  }

  Widget _statPill({required String label, required String value, required Color color}) {
    return SettingsStat(label: label, value: value);
  }

  Widget _langOption({required String flag, required String label, required String native, required bool isSelected, required VoidCallback onTap}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
          decoration: BoxDecoration(
            gradient: isSelected
                ? const LinearGradient(
                    colors: [AppColors.purple, AppColors.purpleDark],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : const LinearGradient(
                    colors: [AppColors.surfaceAlt, AppColors.surface],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: isSelected ? AppColors.purple : AppColors.border, width: isSelected ? 1.5 : 1),
            boxShadow: isSelected
                ? [BoxShadow(color: AppColors.purple.withValues(alpha: 0.3), blurRadius: 8, offset: const Offset(0, 3))]
                : [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 4, offset: const Offset(0, 1))],
          ),
          child: Column(
            children: [
              Text(flag, style: const TextStyle(fontSize: 28)),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: isSelected ? Colors.white : AppColors.darkBg,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                native,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: isSelected ? Colors.white70 : AppColors.textTertiary,
                ),
              ),
              if (isSelected) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_rounded, color: Colors.white, size: 11),
                      SizedBox(width: 3),
                      Text('SELECTED', style: TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.w900, letterSpacing: 0.5)),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _gstPercentField() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.warningLight, AppColors.warningLight],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.warning, AppColors.warningDark],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(8),
              boxShadow: [BoxShadow(color: AppColors.warningDark.withValues(alpha: 0.3), blurRadius: 4, offset: const Offset(0, 2))],
            ),
            child: const Icon(Icons.percent_rounded, color: Colors.white, size: 18),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('GST Rate', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.warningDark)),
                Text('Applied to each order', style: TextStyle(fontSize: 11, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 110,
            child: TextField(
              controller: _gstPercentController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.center,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                suffixText: '%',
                suffixStyle: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.brandDark, fontSize: 14),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.warning)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.warning)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.warningDark, width: 2)),
                filled: true,
                fillColor: Colors.white,
              ),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.warningDark),
            ),
          ),
        ],
      ),
    );
  }

  Widget _gradientToggleRow({required String title, required String subtitle, required bool value, required Color color, required ValueChanged<bool> onChanged}) {
    return SettingsToggle(title: title, subtitle: subtitle, value: value, onChanged: onChanged);
  }

  Widget _buildDangerZone() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.errorLight),
        boxShadow: [BoxShadow(color: AppColors.brandDark.withValues(alpha: 0.08), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [AppColors.errorLight, AppColors.surface],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.only(topLeft: Radius.circular(14), topRight: Radius.circular(14)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppColors.brand, AppColors.brandDark],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: [BoxShadow(color: AppColors.brandDark.withValues(alpha: 0.3), blurRadius: 4, offset: const Offset(0, 2))],
                  ),
                  child: const Icon(Icons.warning_amber_rounded, color: Colors.white, size: 18),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Danger Zone', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: AppColors.brandDark)),
                      SizedBox(height: 2),
                      Text('Irreversible actions — proceed with caution', style: TextStyle(fontSize: 11, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.warningLighter,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFFE082)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.info_outline_rounded, color: AppColors.warningDark, size: 16),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'These actions permanently delete data. They cannot be undone.',
                          style: TextStyle(fontSize: 11.5, color: AppColors.warningDark, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _dangerActionButton(
                  icon: Icons.cleaning_services_rounded,
                  label: 'Clear All Order Data',
                  description: 'Clears orders, KOTs and history. Menu, tables & settings kept.',
                  color: AppColors.warningDark,
                  onTap: _showClearOrdersDialog,
                ),
                const SizedBox(height: 10),
                _dangerActionButton(
                  icon: Icons.delete_forever_rounded,
                  label: 'Reset Entire Database',
                  description: 'Wipes everything — menu, tables, settings, orders.',
                  color: AppColors.brandDark,
                  onTap: _showResetDBDialog,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _dangerActionButton({required IconData icon, required String label, required String description, required Color color, required VoidCallback onTap}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.divider),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [color, color.withValues(alpha: 0.85)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: [BoxShadow(color: color.withValues(alpha: 0.25), blurRadius: 4, offset: const Offset(0, 2))],
                ),
                child: Icon(icon, color: Colors.white, size: 16),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color)),
                    const SizedBox(height: 2),
                    Text(description, style: const TextStyle(fontSize: 10.5, color: AppColors.textTertiary, fontWeight: FontWeight.w500, height: 1.3)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: color, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSaveBar() {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        gradient: _hasChanges
            ? const LinearGradient(
                colors: [AppColors.errorLight, AppColors.surface],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : const LinearGradient(
                colors: [AppColors.successLight, AppColors.surface],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _hasChanges ? AppColors.errorLight : AppColors.successLight, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: _hasChanges
                ? AppColors.brand.withValues(alpha: 0.12)
                : AppColors.success.withValues(alpha: 0.1),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              gradient: _hasChanges
                  ? const LinearGradient(
                      colors: [AppColors.brand, AppColors.brandDark],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : const LinearGradient(
                      colors: [AppColors.success, AppColors.success],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
              borderRadius: BorderRadius.circular(9),
              boxShadow: [
                BoxShadow(
                  color: (_hasChanges ? AppColors.brandDark : AppColors.success).withValues(alpha: 0.3),
                  blurRadius: 5,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Icon(
              _hasChanges ? Icons.edit_note_rounded : Icons.check_circle_rounded,
              color: Colors.white,
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _hasChanges ? 'You have unsaved changes' : 'All changes saved',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    color: _hasChanges ? AppColors.brandDark : AppColors.success,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  _hasChanges ? 'Press Save to apply' : 'Settings are up to date',
                  style: const TextStyle(fontSize: 10.5, color: AppColors.textTertiary, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 44,
            child: ElevatedButton.icon(
              onPressed: (_isSaving || !_hasChanges) ? null : _saveSettings,
              icon: _isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2.4, valueColor: AlwaysStoppedAnimation<Color>(Colors.white)),
                    )
                  : const Icon(Icons.save_rounded, size: 18, color: Colors.white),
              label: Text(
                _isSaving ? 'Saving…' : 'Save Settings',
                style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.brandDark,
                disabledBackgroundColor: AppColors.textDisabled,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                padding: const EdgeInsets.symmetric(horizontal: 22),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard({required IconData icon, required String title, required String subtitle, required List<Widget> children, Color color = AppColors.brandDark}) {
    return SettingsCard(icon: icon, accent: color, title: title, subtitle: subtitle, children: children);
  }

  Widget _buildField(String label, TextEditingController controller, IconData icon, String hint) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
        ),
        TextField(
          controller: controller,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: AppColors.textDisabled, fontSize: 13, fontWeight: FontWeight.w500),
            prefixIcon: Icon(icon, size: 18, color: AppColors.textTertiary),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(9), borderSide: const BorderSide(color: AppColors.border)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(9), borderSide: const BorderSide(color: AppColors.border)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(9), borderSide: const BorderSide(color: AppColors.brand, width: 1.5)),
            filled: true,
            fillColor: Colors.white,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          ),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
        ),
      ],
    );
  }

  Widget _infoRow(String label, String value, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Text(label, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [color.withValues(alpha: 0.1), color.withValues(alpha: 0.05)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: color.withValues(alpha: 0.2)),
            ),
            child: Text(value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color, letterSpacing: 0.2)),
          ),
        ],
      ),
    );
  }
}

/// Inline editable row for an existing menu item variant (Half, Full, etc.).
/// Allows changing both the variant name and price directly.
class _VariantEditRow extends StatefulWidget {
  final Map<String, dynamic> variant;
  final VoidCallback onDelete;

  const _VariantEditRow({
    super.key,
    required this.variant,
    required this.onDelete,
  });

  @override
  State<_VariantEditRow> createState() => _VariantEditRowState();
}

class _VariantEditRowState extends State<_VariantEditRow> {
  late TextEditingController _nameController;
  late TextEditingController _priceController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: (widget.variant['name'] ?? '').toString());
    final p = widget.variant['price'] as num? ?? 0.0;
    _priceController = TextEditingController(
      text: p % 1 == 0 ? p.toInt().toString() : p.toString(),
    );
    _nameController.addListener(() {
      widget.variant['name'] = _nameController.text.trim();
    });
    _priceController.addListener(() {
      final parsed = double.tryParse(_priceController.text.trim());
      if (parsed != null && parsed > 0) {
        widget.variant['price'] = parsed;
      }
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Variant Name',
                hintText: 'e.g. Half / Full',
                border: OutlineInputBorder(),
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              ),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: TextField(
              controller: _priceController,
              decoration: const InputDecoration(
                labelText: 'Price (₹)',
                border: OutlineInputBorder(),
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              ),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.success),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.brandDark),
            tooltip: 'Remove variant',
            onPressed: widget.onDelete,
            splashRadius: 18,
          ),
        ],
      ),
    );
  }
}

/// Modern item row tile used in Menu Management. Hover-revealed edit +
/// delete buttons, clean veg/non-veg indicator, color-coded variant chips.
class _ItemRowTile extends StatefulWidget {
  final MenuItem item;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  const _ItemRowTile({super.key, required this.item, required this.onEdit, required this.onDelete});

  @override
  State<_ItemRowTile> createState() => _ItemRowTileState();
}

class _ItemRowTileState extends State<_ItemRowTile> {
  bool _hover = false;
  bool _hoverEdit = false;
  bool _hoverDelete = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final vegColor = item.isVeg ? AppColors.success : AppColors.brandDark;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: const EdgeInsets.fromLTRB(8, 0, 8, 0),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: _hover ? Colors.white : AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: _hover ? AppColors.errorLight : Colors.transparent,
            width: 1,
          ),
        ),
        child: Row(
          children: [
            // Veg/non-veg indicator (proper Indian-restaurant style)
            Container(
              width: 20, height: 20,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: vegColor, width: 1.8),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Container(
                width: 9, height: 9,
                decoration: BoxDecoration(color: vegColor, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: 12),
            // Name + variants
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.name,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: item.isAvailable ? AppColors.darkBg : AppColors.textTertiary,
                      decoration: item.isAvailable ? TextDecoration.none : TextDecoration.lineThrough,
                      decorationColor: AppColors.textTertiary,
                      height: 1.2,
                    ),
                  ),
                  if (item.hasVariants) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(colors: [AppColors.infoLight, AppColors.infoLight]),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.tune_rounded, size: 9, color: AppColors.info),
                            const SizedBox(width: 3),
                            Text('${item.variants.length} variants', style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppColors.info, letterSpacing: 0.3)),
                          ]),
                        ),
                        Text(
                          item.variants.map((v) => '${v.name}: ₹${v.price.toStringAsFixed(0)}').join(' • '),
                          style: const TextStyle(fontSize: 10.5, color: AppColors.textTertiary, fontWeight: FontWeight.w500),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            // Price chip
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [vegColor.withValues(alpha: 0.1), vegColor.withValues(alpha: 0.05)]),
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: vegColor.withValues(alpha: 0.3)),
              ),
              child: Text(
                '₹${item.effectivePrice.toStringAsFixed(0)}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                  color: vegColor,
                  height: 1.0,
                  letterSpacing: -0.2,
                ),
              ),
            ),
            const SizedBox(width: 10),
            // Availability toggle
            Switch(
              value: item.isAvailable,
              onChanged: (val) => context.read<MenuProvider>().toggleItemAvailability(item.id, val),
              activeColor: AppColors.success,
              inactiveThumbColor: AppColors.brandDark,
              inactiveTrackColor: AppColors.errorLight,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            const SizedBox(width: 4),
            // Edit button (hover-revealed)
            MouseRegion(
              onEnter: (_) => setState(() => _hoverEdit = true),
              onExit: (_) => setState(() => _hoverEdit = false),
              child: GestureDetector(
                onTap: widget.onEdit,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 30, height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: _hoverEdit ? const LinearGradient(colors: [AppColors.info, AppColors.info]) : null,
                    color: _hoverEdit ? null : (_hover ? AppColors.infoLight : Colors.transparent),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(
                    Icons.edit_rounded,
                    size: 15,
                    color: _hoverEdit ? Colors.white : AppColors.info,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            // Delete button (hover-revealed)
            MouseRegion(
              onEnter: (_) => setState(() => _hoverDelete = true),
              onExit: (_) => setState(() => _hoverDelete = false),
              child: GestureDetector(
                onTap: widget.onDelete,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 30, height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: _hoverDelete ? const LinearGradient(colors: [AppColors.brand, AppColors.brandDarker]) : null,
                    color: _hoverDelete ? null : (_hover ? AppColors.errorLight : Colors.transparent),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(
                    Icons.delete_outline_rounded,
                    size: 15,
                    color: _hoverDelete ? Colors.white : AppColors.brandDark,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Modern section card for the Tables tab. Shows section name, table
/// count, and a grid of colored table tiles (blank/running/printed/billed)
/// with hover-revealed delete buttons.
class _SectionCard extends StatelessWidget {
  final dynamic section;
  final VoidCallback onAddTable;
  final VoidCallback onDeleteSection;
  final void Function(String id, String label) onDeleteTable;

  const _SectionCard({
    required this.section,
    required this.onAddTable,
    required this.onDeleteSection,
    required this.onDeleteTable,
  });

  Color _statusColor(String status) {
    switch (status) {
      case 'running': return AppColors.warning;
      case 'runningKOT': return AppColors.warningDark;
      case 'printed': return AppColors.info;
      case 'billed': return AppColors.purple;
      default: return AppColors.success; // blank
    }
  }

  @override
  Widget build(BuildContext context) {
    final tables = section.tables as List;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section header
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [AppColors.infoLight, Color(0xFFF8FBFF)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
            ),
            child: Row(
              children: [
                Container(
                  width: 32, height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppColors.info, AppColors.infoDark],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: [BoxShadow(color: AppColors.info.withValues(alpha: 0.3), blurRadius: 3, offset: const Offset(0, 1))],
                  ),
                  child: const Icon(Icons.table_restaurant_rounded, size: 16, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    section.name as String,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.darkBg, letterSpacing: 0.1),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [AppColors.info, AppColors.infoDark]),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text('${tables.length} table${tables.length == 1 ? '' : 's'}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 0.4)),
                ),
                const SizedBox(width: 6),
                _sectionActionButton(Icons.add_rounded, AppColors.info, 'Add', onAddTable),
                const SizedBox(width: 4),
                _sectionActionButton(Icons.delete_outline_rounded, AppColors.brandDark, 'Delete', onDeleteSection, danger: true),
              ],
            ),
          ),
          // Tables grid
          if (tables.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 18, 14, 18),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, size: 14, color: AppColors.textTertiary),
                  const SizedBox(width: 6),
                  const Text('No tables in this section yet', style: TextStyle(fontSize: 12, color: AppColors.textTertiary, fontStyle: FontStyle.italic)),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: onAddTable,
                    icon: const Icon(Icons.add_rounded, size: 13, color: AppColors.info),
                    label: const Text('Add first table', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.info)),
                  ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: tables.map<Widget>((table) {
                  // BUGFIX: table.status is a TableStatus enum, NOT a String.
                  // Casting it to String? threw a TypeError on every build,
                  // which crashed this ListView silently and showed an empty
                  // body. Use .name to get the string representation.
                  final TableStatus statusEnum = table.status as TableStatus;
                  final String status = statusEnum.name;
                  final color = _statusColor(status);
                  return _TableTile(
                    label: table.label as String,
                    status: status,
                    color: color,
                    onDelete: () => onDeleteTable(table.id as String, table.label as String),
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _sectionActionButton(IconData icon, Color color, String label, VoidCallback onTap, {bool danger = false}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: danger ? AppColors.errorLight : color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: danger ? AppColors.errorLight : color.withValues(alpha: 0.3)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 12, color: danger ? AppColors.brandDark : color),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: danger ? AppColors.brandDark : color, letterSpacing: 0.2)),
          ]),
        ),
      ),
    );
  }
}

/// Modern table tile used inside a section card. Color-coded by status
/// (blank=green, running=yellow, KOT=orange, printed=blue, billed=purple).
class _TableTile extends StatefulWidget {
  final String label;
  final String status;
  final Color color;
  final VoidCallback onDelete;
  const _TableTile({required this.label, required this.status, required this.color, required this.onDelete});

  @override
  State<_TableTile> createState() => _TableTileState();
}

class _TableTileState extends State<_TableTile> {
  bool _hover = false;
  bool _hoverDelete = false;

  String get _statusLabel {
    switch (widget.status) {
      case 'running': return 'RUN';
      case 'runningKOT': return 'KOT';
      case 'printed': return 'BILL';
      case 'billed': return 'PAID';
      default: return 'OPEN';
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 80,
        height: 56,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              widget.color.withValues(alpha: _hover ? 0.18 : 0.1),
              widget.color.withValues(alpha: _hover ? 0.08 : 0.04),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: widget.color.withValues(alpha: _hover ? 0.7 : 0.4), width: _hover ? 1.4 : 1),
        ),
        child: Stack(
          children: [
            // Status pill (top-left)
            Positioned(
              top: 4, left: 5,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(_statusLabel, style: const TextStyle(fontSize: 7.5, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 0.3, height: 1.0)),
              ),
            ),
            // Label (centered)
            Center(
              child: Text(
                widget.label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: widget.color,
                  letterSpacing: -0.3,
                  height: 1.0,
                ),
              ),
            ),
            // Delete (hover-revealed, top-right)
            if (_hover)
              Positioned(
                top: -4, right: -4,
                child: MouseRegion(
                  onEnter: (_) => setState(() => _hoverDelete = true),
                  onExit: (_) => setState(() => _hoverDelete = false),
                  child: GestureDetector(
                    onTap: widget.onDelete,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      width: 22, height: 22,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: _hoverDelete ? const LinearGradient(colors: [AppColors.brand, AppColors.brandDarker]) : null,
                        color: _hoverDelete ? null : Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.brandDark, width: 1.5),
                        boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 4, offset: Offset(0, 1))],
                      ),
                      child: Icon(
                        Icons.close_rounded,
                        size: 12,
                        color: _hoverDelete ? Colors.white : AppColors.brandDark,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─── MENU TRANSLATION CARD ───
// BUGFIX: moved out of the Printer tab — translation is a menu concern.
// Renders the "Show Gujarati / Show Hindi / Auto-translate new items"
// toggles + the big "Translate ALL menu items now" action button right
// at the top of the Menu management tab so the cashier doesn't have to
// hunt for it. Self-contained stateful widget.
class _MenuTranslationCard extends StatefulWidget {
  const _MenuTranslationCard();

  @override
  State<_MenuTranslationCard> createState() => _MenuTranslationCardState();
}

class _MenuTranslationCardState extends State<_MenuTranslationCard> {
  bool _showGujarati = false;
  bool _showHindi = false;
  bool _autoTranslateNewItems = true;
  bool _isLoading = true;
  bool _isTranslating = false;
  int _translateDone = 0;
  int _translateTotal = 0;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final db = await DatabaseHelper.database;
    try {
      final rows = await db.query('settings', where: "key IN ('show_gujarati', 'show_hindi', 'auto_translate_new_items')");
      for (final row in rows) {
        final key = row['key'] as String;
        final value = row['value'] as String? ?? '';
        if (key == 'show_gujarati') _showGujarati = value == '1';
        if (key == 'show_hindi') _showHindi = value == '1';
        if (key == 'auto_translate_new_items') _autoTranslateNewItems = value != '0';
      }
    } catch (_) {}
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _save(String key, String value) async {
    final db = await DatabaseHelper.database;
    await db.insert('settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> _translateAllNow() async {
    if (_isTranslating) return;
    setState(() {
      _isTranslating = true;
      _translateDone = 0;
      _translateTotal = 0;
    });
    try {
      final db = await DatabaseHelper.database;
      final rows = await db.query('menu_items', columns: ['id']);
      if (!mounted) return;
      setState(() => _translateTotal = rows.length);

      final result = await TranslationService().translateAllMenuItems(
        lang: 'both',
        onProgress: (done, total) {
          if (mounted) setState(() => _translateDone = done);
        },
      );
      if (!mounted) return;
      // Refresh the menu so the new names show immediately.
      // ignore: use_build_context_synchronously
      await context.read<MenuProvider>().loadMenu();
      if (!mounted) return;
      // BUGFIX: show per-item count, not per-language. The old message
      // said "602 of 306" which confused the cashier.
      // ignore: use_build_context_synchronously
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          result.failed == 0
              ? 'Translated ${result.translated} items (${result.guTranslated} Gujarati + ${result.hiTranslated} Hindi)'
              : 'Translated ${result.translated} of ${result.total} items (${result.failed} failed — check internet). ${result.guTranslated} ગુજ + ${result.hiTranslated} हिं',
          style: GoogleFonts.poppins(),
        ),
        backgroundColor: result.failed == 0 ? AppColors.success : AppColors.warningDark,
        duration: const Duration(seconds: 5),
        behavior: SnackBarBehavior.floating,
      ));
    } catch (e) {
      if (!mounted) return;
      // ignore: use_build_context_synchronously
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Translation failed: $e', style: GoogleFonts.poppins()),
        backgroundColor: AppColors.brandDark,
        behavior: SnackBarBehavior.floating,
      ));
    } finally {
      if (mounted) setState(() => _isTranslating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFFF1F5), Color(0xFFFFFFFF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE91E63).withValues(alpha: 0.25), width: 1.2),
        boxShadow: [BoxShadow(color: const Color(0xFFE91E63).withValues(alpha: 0.06), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFE91E63), Color(0xFFAD1457)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: [BoxShadow(color: const Color(0xFFE91E63).withValues(alpha: 0.3), blurRadius: 4, offset: const Offset(0, 2))],
                ),
                child: const Icon(Icons.translate_rounded, color: Colors.white, size: 18),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Gujarati & Hindi Translation', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFFAD1457), height: 1.1)),
                    SizedBox(height: 2),
                    Text('Show translated menu names alongside English in the menu & captain app', style: TextStyle(fontSize: 11, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Toggle row 1: Show Gujarati + Show Hindi (side by side)
          Row(
            children: [
              Expanded(child: _miniToggle(
                title: 'Show Gujarati',
                subtitle: 'ગુજરાતી on POS',
                value: _showGujarati,
                onChanged: (v) {
                  setState(() => _showGujarati = v);
                  _save('show_gujarati', v ? '1' : '0');
                },
              )),
              const SizedBox(width: 10),
              Expanded(child: _miniToggle(
                title: 'Show Hindi',
                subtitle: 'हिन्दी on POS',
                value: _showHindi,
                onChanged: (v) {
                  setState(() => _showHindi = v);
                  _save('show_hindi', v ? '1' : '0');
                },
              )),
            ],
          ),
          const SizedBox(height: 10),
          // Auto-translate toggle
          _miniToggle(
            title: 'Auto-translate new menu items',
            subtitle: 'Fetch Gujarati + Hindi in the background when you add an item',
            value: _autoTranslateNewItems,
            onChanged: (v) {
              setState(() => _autoTranslateNewItems = v);
              _save('auto_translate_new_items', v ? '1' : '0');
            },
          ),
          const SizedBox(height: 12),
          // Translate all now action
          InkWell(
            onTap: _isTranslating ? null : _translateAllNow,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFE91E63), Color(0xFFAD1457)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(10),
                boxShadow: [BoxShadow(color: const Color(0xFFE91E63).withValues(alpha: 0.3), blurRadius: 6, offset: const Offset(0, 3))],
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(6)),
                    child: _isTranslating
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.auto_awesome, color: Colors.white, size: 18),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _isTranslating
                            ? 'Translating $_translateDone / $_translateTotal…'
                            : 'Translate ALL menu items now',
                          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        const Text('Uses MyMemory free API. Internet required.', style: TextStyle(color: Colors.white70, fontSize: 10.5, fontWeight: FontWeight.w500)),
                      ],
                    ),
                  ),
                  if (!_isTranslating) const Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 18),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniToggle({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: value ? const Color(0xFFFFE4EC) : AppColors.bgAlt,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: value ? const Color(0xFFE91E63).withValues(alpha: 0.5) : AppColors.border, width: value ? 1.2 : 0.8),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: value ? const Color(0xFFAD1457) : AppColors.textPrimary)),
                  const SizedBox(height: 1),
                  Text(subtitle, style: TextStyle(fontSize: 10, color: value ? const Color(0xFFAD1457).withValues(alpha: 0.7) : AppColors.textTertiary, fontWeight: FontWeight.w500)),
                ],
              ),
            ),
            // Mini switch
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 32,
              height: 18,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: value ? const Color(0xFFE91E63) : const Color(0xFFCCCCCC),
                borderRadius: BorderRadius.circular(9),
              ),
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 180),
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 2)]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────
// Menu Font — pick the typeface used in the menu grid (POS billing
// screen) and the captain's menu list. Persisted to `menu_font` in the
// settings table. Default = Poppins (matches the rest of the app's UI).
//
// Separate from `print_font` because the user wants display fonts that
// may not be available on the thermal printer (or may not look good
// on a 58mm head). Display font is purely for the cashier/captain
// screens; print font is for the KOT/Bill paper output.
// ─────────────────────────────────────────────────────────────────────
class _MenuFontCard extends StatefulWidget {
  const _MenuFontCard();

  @override
  State<_MenuFontCard> createState() => _MenuFontCardState();
}

class _MenuFontCardState extends State<_MenuFontCard> {
  // Same family keys as the print font picker so the same TTF files are
  // reused. Subset: 10 most "UI-friendly" options (skip the monospace
  // ones — they look weird in a menu grid). Family names match the
  // `Receipt*` aliases declared in pubspec.yaml so the bundled TTF
  // assets are picked up at runtime.
  static const List<Map<String, String>> _menuFontOptions = [
    // ── Default (matches rest of app) ──────────────────────────────
    {
      'key': 'poppins', 'name': 'Poppins',
      'family': 'ReceiptPoppins', 'fallback': 'Poppins, Roboto, Arial, sans-serif',
      'blurb': 'Default — friendly, rounded',
    },
    // ── Sans-serif ────────────────────────────────────────────────
    {
      'key': 'montserrat', 'name': 'Montserrat',
      'family': 'ReceiptMontserrat', 'fallback': 'Montserrat, Roboto, Arial, sans-serif',
      'blurb': 'Modern geometric, bold & clean',
    },
    {
      'key': 'manrope', 'name': 'Manrope',
      'family': 'ReceiptManrope', 'fallback': 'Manrope, Roboto, Arial, sans-serif',
      'blurb': 'Modern geometric sans',
    },
    {
      'key': 'dm_sans', 'name': 'DM Sans',
      'family': 'ReceiptDMSans', 'fallback': 'DM Sans, Roboto, Arial, sans-serif',
      'blurb': 'Clean low-contrast sans',
    },
    {
      'key': 'inter', 'name': 'Inter',
      'family': 'ReceiptInter', 'fallback': 'Inter, Roboto, Arial, sans-serif',
      'blurb': 'Sharp UI sans, very readable',
    },
    {
      'key': 'roboto', 'name': 'Roboto',
      'family': 'ReceiptRoboto', 'fallback': 'Roboto, Arial, sans-serif',
      'blurb': 'Stock Android font — universal',
    },
    // ── Bold / Display ────────────────────────────────────────────
    {
      'key': 'bebas', 'name': 'Bebas Neue',
      'family': 'ReceiptBebasNeue', 'fallback': 'Bebas Neue, Impact, Arial Black, sans-serif',
      'blurb': 'Tall condensed display — great for menu headings',
    },
    {
      'key': 'anton', 'name': 'Anton',
      'family': 'ReceiptAnton', 'fallback': 'Anton, Impact, Arial Black, sans-serif',
      'blurb': 'Heavy bold display',
    },
    {
      'key': 'archivo_black', 'name': 'Archivo Black',
      'family': 'ReceiptArchivoBlack', 'fallback': 'Archivo Black, Impact, Arial Black, sans-serif',
      'blurb': 'All-black display — punchy',
    },
  ];

  String _menuFont = 'poppins';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await DatabaseHelper.database;
    try {
      final rows = await db.query('settings', where: "key = 'menu_font'");
      if (rows.isNotEmpty) {
        _menuFont = (rows.first['value'] as String?) ?? 'poppins';
      }
    } catch (_) {}
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _save(String key, String value) async {
    final db = await DatabaseHelper.database;
    await db.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFEFF6FF), Color(0xFFFFFFFF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF3B82F6).withValues(alpha: 0.25), width: 1.2),
        boxShadow: [BoxShadow(color: const Color(0xFF3B82F6).withValues(alpha: 0.06), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: [BoxShadow(color: const Color(0xFF3B82F6).withValues(alpha: 0.3), blurRadius: 4, offset: const Offset(0, 2))],
                ),
                child: const Icon(Icons.text_fields_rounded, color: Colors.white, size: 18),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Menu Font', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF1D4ED8), height: 1.1)),
                    SizedBox(height: 2),
                    Text('Typeface for menu items in the POS & captain app (not for printing)', style: TextStyle(fontSize: 11, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // 2-column font tile grid (responsive — each tile shows a
          // live preview in its own face so the cashier can SEE the
          // change before committing).
          LayoutBuilder(
            builder: (ctx, constraints) {
              final cols = constraints.maxWidth > 480 ? 2 : 1;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _menuFontOptions.map((f) {
                  return _menuFontTile(f, width: cols == 2 ? (constraints.maxWidth - 8) / 2 : constraints.maxWidth);
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _menuFontTile(Map<String, String> f, {required double width}) {
    final selected = f['key'] == _menuFont;
    final family = f['family']!;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          setState(() => _menuFont = f['key']!);
          _save('menu_font', f['key']!);
        },
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: width,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFDBEAFE) : Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? const Color(0xFF1D4ED8) : AppColors.border,
              width: selected ? 1.5 : 0.8,
            ),
            boxShadow: selected
                ? [BoxShadow(color: const Color(0xFF3B82F6).withValues(alpha: 0.2), blurRadius: 6, offset: const Offset(0, 2))]
                : null,
          ),
          child: Row(
            children: [
              // Selected radio
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 16, height: 16,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: selected ? const Color(0xFF1D4ED8) : AppColors.borderStrong, width: 2),
                ),
                child: selected
                    ? Center(
                        child: Container(
                          width: 7, height: 7,
                          decoration: const BoxDecoration(color: Color(0xFF1D4ED8), shape: BoxShape.circle),
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Live preview: the font name in the font itself.
                    // Falls back to system sans if the family isn't loaded.
                    Text(
                      f['name']!,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: selected ? const Color(0xFF1D4ED8) : AppColors.textPrimary,
                        fontFamily: family,
                        height: 1.1,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      f['blurb']!,
                      style: TextStyle(
                        fontSize: 10,
                        color: selected ? const Color(0xFF1D4ED8).withValues(alpha: 0.7) : AppColors.textTertiary,
                        fontWeight: FontWeight.w500,
                        height: 1.1,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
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
}
