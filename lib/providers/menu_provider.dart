import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../data/database_helper.dart';
import '../models/menu_model.dart';
import '../utils/translation_service.dart';

class MenuProvider extends ChangeNotifier {
  List<MenuCategory> _categories = [];
  List<MenuCategory> _allCategories = []; // includes unavailable items for settings

  List<MenuCategory> get categories => _categories;
  List<MenuCategory> get allCategories => _allCategories;

  Future<void> loadMenu() async {
    final db = await DatabaseHelper.database;
    final catRows = await db.query('categories', orderBy: 'sort_order');

    if (catRows.isEmpty) {
      _categories = [];
      _allCategories = [];
      notifyListeners();
      return;
    }

    // BUGFIX: was N+1 — for each category queried items, then for each item
    // queried variants. 100 items => 1 + 100 + 100 = 201 queries. Now: 3
    // queries total (categories, items, variants).
    final allItemRows = await db.query('menu_items', orderBy: 'name');
    final allVariantRows = await db.query('item_variants');

    // Index variants by item_id for O(1) lookup
    final variantsByItem = <String, List<ItemVariant>>{};
    for (final v in allVariantRows) {
      final itemId = v['item_id'] as String;
      variantsByItem.putIfAbsent(itemId, () => []).add(
        ItemVariant(
          name: v['variant_name'] as String,
          price: (v['price'] as num).toDouble(),
        ),
      );
    }

    _categories = [];
    _allCategories = [];
    for (final cat in catRows) {
      final catId = cat['id'] as String;
      final catName = cat['name'] as String;
      final catDisplay = (cat['display_name'] as String?) ?? '';
      final catNameGu = (cat['name_gu'] as String?) ?? '';
      final catNameHi = (cat['name_hi'] as String?) ?? '';
      final catSortOrder = (cat['sort_order'] as int?) ?? 0;

      final billingItems = <MenuItem>[];
      final allItems = <MenuItem>[];
      for (final i in allItemRows.where((i) => i['category_id'] == catId)) {
        final itemId = i['id'] as String;
        final variants = variantsByItem[itemId] ?? const [];
        final model = MenuItem(
          id: itemId,
          name: i['name'] as String,
          displayName: (i['display_name'] as String?) ?? '',
          nameGu: (i['name_gu'] as String?) ?? '',
          nameHi: (i['name_hi'] as String?) ?? '',
          price: (i['price'] as num).toDouble(),
          category: catName,
          isVeg: (i['is_veg'] as int) == 1,
          isAvailable: (i['is_available'] as int) == 1,
          variants: variants,
        );
        allItems.add(model);
        if ((i['is_available'] as int) == 1) {
          billingItems.add(model);
        }
      }
      _categories.add(MenuCategory(
        id: catId,
        name: catName,
        displayName: catDisplay,
        nameGu: catNameGu,
        nameHi: catNameHi,
        sortOrder: catSortOrder,
        items: billingItems,
      ));
      _allCategories.add(MenuCategory(
        id: catId,
        name: catName,
        displayName: catDisplay,
        nameGu: catNameGu,
        nameHi: catNameHi,
        sortOrder: catSortOrder,
        items: allItems,
      ));
    }
    notifyListeners();
  }

  Future<void> toggleItemAvailability(String itemId, bool available) async {
    final db = await DatabaseHelper.database;
    await db.update('menu_items', {'is_available': available ? 1 : 0}, where: "id = ?", whereArgs: [itemId]);
    await loadMenu();
  }

  Future<void> addCategory(String name) async {
    final db = await DatabaseHelper.database;
    final catId = const Uuid().v4();
    final countResult = await db.rawQuery('SELECT COUNT(*) as cnt FROM categories');
    final sortOrder = (countResult.first['cnt'] as int?) ?? 0;
    await db.insert('categories', {'id': catId, 'name': name, 'display_name': '', 'sort_order': sortOrder});
    await loadMenu();
  }

  Future<void> addMenuItem(
    String name,
    double price,
    String categoryId,
    bool isVeg, {
    String nameGu = '',
    String nameHi = '',
    List<ItemVariant>? variants,
  }) async {
    final db = await DatabaseHelper.database;
    final id = const Uuid().v4();
    await db.transaction((txn) async {
      await txn.insert('menu_items', {
        'id': id,
        'name': name,
        'display_name': '',
        'name_gu': nameGu,
        'name_hi': nameHi,
        'price': price,
        'category_id': categoryId,
        'is_veg': isVeg ? 1 : 0,
        'is_available': 1,
      });
      if (variants != null) {
        for (final v in variants) {
          if (v.name.trim().isNotEmpty && v.price > 0) {
            await txn.insert('item_variants', {
              'item_id': id,
              'variant_name': v.name.trim(),
              'price': v.price,
            });
          }
        }
      }
    });
    await loadMenu();

    // Auto-translate new items in the background IF the cashier
    // didn't already provide them.
    if (nameGu.isEmpty || nameHi.isEmpty) {
      // ignore: discarded_futures
      _autoTranslateItem(id, name);
    }
  }

  Future<void> _autoTranslateItem(String id, String name) async {
    try {
      final db = await DatabaseHelper.database;
      final autoRow = await db.query('settings', where: "key = 'auto_translate_new_items'");
      if (autoRow.isNotEmpty && autoRow.first['value'] == '0') {
        return;
      }
      final results = await TranslationService().translateBoth(name);
      if (results.gu.isNotEmpty || results.hi.isNotEmpty) {
        final update = <String, dynamic>{};
        if (results.gu.isNotEmpty) update['name_gu'] = results.gu;
        if (results.hi.isNotEmpty) update['name_hi'] = results.hi;
        await db.update('menu_items', update, where: "id = ?", whereArgs: [id]);
        await loadMenu();
      }
    } catch (e) {
      debugPrint('MenuProvider: _autoTranslateItem failed for $name: $e');
    }
  }

  /// Atomic, single-transaction update for menu items including category,
  /// display name, translations, and variants (Half / Full, etc.).
  /// Guarantees database consistency without race conditions.
  Future<void> updateFullMenuItem({
    required String id,
    required String name,
    required double price,
    required bool isVeg,
    String? categoryId,
    String? displayName,
    String? nameGu,
    String? nameHi,
    List<ItemVariant>? variants,
  }) async {
    final db = await DatabaseHelper.database;
    await db.transaction((txn) async {
      final updateData = <String, dynamic>{
        'name': name,
        'price': price,
        'is_veg': isVeg ? 1 : 0,
      };
      if (categoryId != null && categoryId.isNotEmpty) {
        updateData['category_id'] = categoryId;
      }
      if (displayName != null) {
        updateData['display_name'] = displayName;
      }
      if (nameGu != null) {
        updateData['name_gu'] = nameGu.trim();
      }
      if (nameHi != null) {
        updateData['name_hi'] = nameHi.trim();
      }

      await txn.update('menu_items', updateData, where: "id = ?", whereArgs: [id]);

      if (variants != null) {
        await txn.delete('item_variants', where: "item_id = ?", whereArgs: [id]);
        for (final v in variants) {
          if (v.name.trim().isNotEmpty && v.price > 0) {
            await txn.insert('item_variants', {
              'item_id': id,
              'variant_name': v.name.trim(),
              'price': v.price,
            });
          }
        }
      }
    });

    await loadMenu();
  }

  Future<void> updateMenuItem(String id, String name, double price, bool isVeg) async {
    final db = await DatabaseHelper.database;
    await db.update('menu_items', {
      'name': name,
      'price': price,
      'is_veg': isVeg ? 1 : 0,
    }, where: "id = ?", whereArgs: [id]);
    await loadMenu();
  }

  Future<void> deleteMenuItem(String id) async {
    final db = await DatabaseHelper.database;
    await db.delete('item_variants', where: "item_id = ?", whereArgs: [id]);
    await db.delete('menu_items', where: "id = ?", whereArgs: [id]);
    await loadMenu();
  }

  // ─── VARIANT MANAGEMENT ───
  Future<void> addVariant(String itemId, String variantName, double price) async {
    final db = await DatabaseHelper.database;
    await db.insert('item_variants', {'item_id': itemId, 'variant_name': variantName, 'price': price});
    await loadMenu();
  }

  Future<void> deleteVariant(int variantId) async {
    final db = await DatabaseHelper.database;
    await db.delete('item_variants', where: "id = ?", whereArgs: [variantId]);
    await loadMenu();
  }

  Future<void> setVariants(String itemId, List<ItemVariant> variants) async {
    final db = await DatabaseHelper.database;
    await db.delete('item_variants', where: "item_id = ?", whereArgs: [itemId]);
    for (final v in variants) {
      await db.insert('item_variants', {'item_id': itemId, 'variant_name': v.name, 'price': v.price});
    }
    await loadMenu();
  }

  Future<void> updateDisplayName(String itemId, String displayName) async {
    final db = await DatabaseHelper.database;
    await db.update('menu_items', {'display_name': displayName}, where: "id = ?", whereArgs: [itemId]);
    await loadMenu();
  }

  /// Manually set the Gujarati and/or Hindi translation for an item.
  /// Used by the Edit dialog so the cashier can correct an auto-translate
  /// mistake. Empty string is allowed (clears the translation).
  Future<void> updateTranslations(String itemId, {String? nameGu, String? nameHi}) async {
    final db = await DatabaseHelper.database;
    final update = <String, dynamic>{};
    if (nameGu != null) update['name_gu'] = nameGu.trim();
    if (nameHi != null) update['name_hi'] = nameHi.trim();
    if (update.isEmpty) return;
    await db.update('menu_items', update, where: "id = ?", whereArgs: [itemId]);
    await loadMenu();
  }

  Future<void> updateCategoryDisplayName(String catName, String displayName) async {
    final db = await DatabaseHelper.database;
    await db.update('categories', {'display_name': displayName}, where: "name = ?", whereArgs: [catName]);
    await loadMenu();
  }

  /// Update a category's Gujarati / Hindi translations. Called from the
  /// Settings → Menu → Categories edit dialog. Pass null for any
  /// language to leave it unchanged.
  Future<void> updateCategoryTranslations(String categoryId, {String? nameGu, String? nameHi}) async {
    final db = await DatabaseHelper.database;
    final update = <String, dynamic>{};
    if (nameGu != null) update['name_gu'] = nameGu.trim();
    if (nameHi != null) update['name_hi'] = nameHi.trim();
    if (update.isEmpty) return;
    await db.update('categories', update, where: "id = ?", whereArgs: [categoryId]);
    await loadMenu();
  }

  /// Get category ID by name
  Future<String?> getCategoryId(String categoryName) async {
    final db = await DatabaseHelper.database;
    final rows = await db.query('categories', where: "name = ?", whereArgs: [categoryName]);
    if (rows.isEmpty) return null;
    return rows.first['id'] as String;
  }
}
