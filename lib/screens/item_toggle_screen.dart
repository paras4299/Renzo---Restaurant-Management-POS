import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/menu_provider.dart';
import '../theme/design_system.dart';

class ItemToggleScreen extends StatefulWidget {
  const ItemToggleScreen({super.key});

  @override
  State<ItemToggleScreen> createState() => _ItemToggleScreenState();
}

class _ItemToggleScreenState extends State<ItemToggleScreen> {
  String _searchQuery = '';
  bool _showOnlyUnavailable = false;
  String? _selectedCategoryId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Consumer<MenuProvider>(
        builder: (context, menuProvider, _) {
          // Use allCategories (includes unavailable items) so the cashier can
          // re-enable them — categories already hides them.
          final categories = menuProvider.allCategories;
          if (categories.isEmpty) {
            return _emptyState();
          }
          // Build the full list of items across all categories
          final allItems = <_ItemWithCat>[];
          for (final cat in categories) {
            for (final item in cat.items) {
              allItems.add(_ItemWithCat(item: item, categoryName: cat.name));
            }
          }
          // Apply filters
          var filtered = allItems.where((e) {
            if (_searchQuery.isNotEmpty &&
                !e.item.name.toLowerCase().contains(_searchQuery.toLowerCase())) {
              return false;
            }
            if (_showOnlyUnavailable && e.item.isAvailable) {
              return false;
            }
            if (_selectedCategoryId != null && e.item.category != _selectedCategoryId) {
              return false;
            }
            return true;
          }).toList();

          // Counts
          final availableCount = allItems.where((e) => e.item.isAvailable).length;
          final unavailableCount = allItems.length - availableCount;

          return Column(
            children: [
              _buildHeader(menuProvider, availableCount, unavailableCount, allItems.length),
              _buildToolbar(categories),
              Expanded(
                child: filtered.isEmpty
                    ? _noMatchesState()
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (context, index) {
                          final e = filtered[index];
                          return _ItemToggleCard(
                            item: e.item,
                            categoryName: e.categoryName,
                            onToggle: (val) async {
                              await menuProvider.toggleItemAvailability(e.item.id, val);
                              if (mounted) setState(() {});
                            },
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeader(MenuProvider menuProvider, int available, int unavailable, int total) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(color: Color(0x08000000), blurRadius: 8, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.errorLight, AppColors.errorLight],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.toggle_on_rounded, size: 22, color: AppColors.brandDark),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Item Availability', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.darkBg, height: 1.1)),
                    SizedBox(height: 2),
                    Text('Toggle items on or off without leaving the POS', style: TextStyle(fontSize: 12, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded, color: AppColors.textSecondary),
                tooltip: 'Close',
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _statChip('Total', total, AppColors.info),
              const SizedBox(width: 8),
              _statChip('Available', available, AppColors.success),
              const SizedBox(width: 8),
              _statChip('Off', unavailable, AppColors.brandDark),
              const Spacer(),
              // Bulk actions
              TextButton.icon(
                onPressed: () => _bulkSetAll(menuProvider, true),
                icon: const Icon(Icons.done_all_rounded, size: 14, color: AppColors.success),
                label: const Text('All On', style: TextStyle(color: AppColors.success, fontWeight: FontWeight.w700, fontSize: 11)),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  backgroundColor: AppColors.successLight,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                ),
              ),
              const SizedBox(width: 6),
              TextButton.icon(
                onPressed: () => _bulkSetAll(menuProvider, false),
                icon: const Icon(Icons.power_settings_new_rounded, size: 14, color: AppColors.brandDark),
                label: const Text('All Off', style: TextStyle(color: AppColors.brandDark, fontWeight: FontWeight.w700, fontSize: 11)),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  backgroundColor: AppColors.errorLight,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statChip(String label, int count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$count', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: color, height: 1.0)),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: color, letterSpacing: 0.4)),
        ],
      ),
    );
  }

  Widget _buildToolbar(List categories) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
      color: Colors.white,
      child: Row(
        children: [
          // Search
          Expanded(
            flex: 3,
            child: Container(
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.bg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  const Icon(Icons.search_rounded, size: 18, color: AppColors.textTertiary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      onChanged: (v) => setState(() => _searchQuery = v),
                      decoration: const InputDecoration(
                        hintText: 'Search items by name…',
                        hintStyle: TextStyle(fontSize: 13, color: AppColors.textDisabled),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(vertical: 12),
                      ),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (_searchQuery.isNotEmpty)
                    IconButton(
                      onPressed: () => setState(() => _searchQuery = ''),
                      icon: const Icon(Icons.close_rounded, size: 16, color: AppColors.textTertiary),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          // Category filter dropdown
          Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: _selectedCategoryId != null ? AppColors.errorLight : AppColors.bg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _selectedCategoryId != null ? AppColors.brandDark : AppColors.border),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String?>(
                value: _selectedCategoryId,
                hint: const Text('All Categories', style: TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
                isDense: true,
                icon: const Icon(Icons.expand_more_rounded, size: 18, color: AppColors.textSecondary),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('All Categories', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                  for (final cat in categories)
                    DropdownMenuItem<String?>(value: cat.name, child: Text(cat.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                ],
                onChanged: (v) => setState(() => _selectedCategoryId = v),
              ),
            ),
          ),
          const SizedBox(width: 10),
          // Filter: only unavailable
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => setState(() => _showOnlyUnavailable = !_showOnlyUnavailable),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: _showOnlyUnavailable ? AppColors.brandDark : AppColors.bg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _showOnlyUnavailable ? AppColors.brandDark : AppColors.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _showOnlyUnavailable ? Icons.filter_alt_rounded : Icons.filter_alt_off_rounded,
                      size: 15,
                      color: _showOnlyUnavailable ? Colors.white : AppColors.textSecondary,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Off only',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: _showOnlyUnavailable ? Colors.white : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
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
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.errorLight, AppColors.surface],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: AppColors.brandDark.withValues(alpha: 0.18), blurRadius: 20, offset: const Offset(0, 6))],
              ),
              child: const Icon(Icons.restaurant_menu_rounded, size: 56, color: AppColors.brandDark),
            ),
            const SizedBox(height: 20),
            const Text('No Menu Items', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
            const SizedBox(height: 6),
            const Text('Go to Settings → Menu to add items first', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
          ],
        ),
      ),
    );
  }

  Widget _noMatchesState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(color: AppColors.divider, shape: BoxShape.circle),
              child: const Icon(Icons.search_off_rounded, size: 44, color: AppColors.textTertiary),
            ),
            const SizedBox(height: 14),
            const Text('No items match your filters', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
            const SizedBox(height: 8),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => setState(() {
                  _searchQuery = '';
                  _selectedCategoryId = null;
                  _showOnlyUnavailable = false;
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

  Future<void> _bulkSetAll(MenuProvider menuProvider, bool on) async {
    // Confirm for the destructive op
    if (!on) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Row(children: const [
            Icon(Icons.warning_amber_rounded, color: AppColors.warningDark, size: 26),
            SizedBox(width: 10),
            Text('Turn off all items?'),
          ]),
          content: const Text('This will mark every menu item as unavailable. Are you sure?', style: TextStyle(fontSize: 13)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark),
              child: const Text('Turn all off'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (mounted) _showSnack('Setting all items to ${on ? 'ON' : 'OFF'}…');
    for (final cat in menuProvider.allCategories) {
      for (final item in cat.items) {
        if (item.isAvailable != on) {
          await menuProvider.toggleItemAvailability(item.id, on);
        }
      }
    }
    if (mounted) {
      setState(() {});
      _showSnack('All items turned ${on ? 'ON' : 'OFF'}');
    }
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2), behavior: SnackBarBehavior.floating),
    );
  }
}

class _ItemWithCat {
  final dynamic item;
  final String categoryName;
  _ItemWithCat({required this.item, required this.categoryName});
}

class _ItemToggleCard extends StatefulWidget {
  final dynamic item;
  final String categoryName;
  final ValueChanged<bool> onToggle;
  const _ItemToggleCard({required this.item, required this.categoryName, required this.onToggle});

  @override
  State<_ItemToggleCard> createState() => _ItemToggleCardState();
}

class _ItemToggleCardState extends State<_ItemToggleCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final available = widget.item.isAvailable as bool;
    final isVeg = widget.item.isVeg as bool;
    final price = widget.item.price as double;
    final dotColor = isVeg ? AppColors.success : AppColors.brandDark;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: BoxDecoration(
          color: available ? Colors.white : const Color(0xFFFFFAFA),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: _hover
                ? (available ? AppColors.brand.withValues(alpha: 0.4) : AppColors.brandDark)
                : (available ? AppColors.border : AppColors.errorLight),
            width: _hover ? 1.4 : 1,
          ),
          boxShadow: _hover
              ? [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 6, offset: const Offset(0, 2))]
              : null,
        ),
        child: Row(
          children: [
            // Veg/non-veg indicator
            Container(
              width: 20,
              height: 20,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: dotColor, width: 1.8),
                borderRadius: BorderRadius.circular(3),
              ),
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: 12),
            // Name + category
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.item.name as String,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: available ? AppColors.darkBg : AppColors.textTertiary,
                      decoration: available ? TextDecoration.none : TextDecoration.lineThrough,
                      decorationColor: AppColors.textTertiary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: AppColors.bg,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          widget.categoryName,
                          style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary, letterSpacing: 0.2),
                        ),
                      ),
                      const SizedBox(width: 6),
                      RupeeAmount(
                        amount: price.toStringAsFixed(0),
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: available ? AppColors.success : AppColors.textTertiary,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // Status pill + toggle
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: available
                        ? AppColors.successLight
                        : AppColors.errorLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    available ? 'ON' : 'OFF',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                      color: available
                          ? AppColors.success
                          : AppColors.brandDark,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Switch(
                  value: available,
                  onChanged: widget.onToggle,
                  activeColor: AppColors.success,
                  inactiveThumbColor: AppColors.brandDark,
                  inactiveTrackColor: AppColors.errorLight,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
