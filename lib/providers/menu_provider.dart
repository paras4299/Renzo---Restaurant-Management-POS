import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../data/database_helper.dart';
import '../models/menu_model.dart';
import '../utils/db_num.dart';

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

    _categories = [];
    _allCategories = [];
    for (final cat in catRows) {
      final catId = cat['id'] as String;

      // Available items only (for billing)
      final itemRows = await db.query('menu_items', where: "category_id = ? AND is_available = 1", whereArgs: [catId]);
      final billingItems = <MenuItem>[];
      for (final i in itemRows) {
        final itemId = i['id'] as String;
        final variants = await db.query('item_variants', where: "item_id = ?", whereArgs: [itemId]);
        billingItems.add(MenuItem(
          id: itemId,
          name: i['name'] as String,
          displayName: (i['display_name'] as String?) ?? '',
          price: (i['price'] as num).toDouble(),
          category: cat['name'] as String,
          isVeg: asInt(i['is_veg'], 1) == 1,
          variants: variants.map((v) => ItemVariant(name: v['variant_name'] as String, price: (v['price'] as num).toDouble())).toList(),
        ));
      }
      _categories.add(MenuCategory(name: cat['name'] as String, displayName: (cat['display_name'] as String?) ?? '', items: billingItems));

      // All items (for settings)
      final allItemRows = await db.query('menu_items', where: "category_id = ?", whereArgs: [catId]);
      final allItems = <MenuItem>[];
      for (final i in allItemRows) {
        final itemId = i['id'] as String;
        final variants = await db.query('item_variants', where: "item_id = ?", whereArgs: [itemId]);
        allItems.add(MenuItem(
          id: itemId,
          name: i['name'] as String,
          displayName: (i['display_name'] as String?) ?? '',
          price: (i['price'] as num).toDouble(),
          category: cat['name'] as String,
          isVeg: asInt(i['is_veg'], 1) == 1,
          isAvailable: asInt(i['is_available'], 1) == 1,
          variants: variants.map((v) => ItemVariant(name: v['variant_name'] as String, price: (v['price'] as num).toDouble())).toList(),
        ));
      }
      _allCategories.add(MenuCategory(name: cat['name'] as String, displayName: (cat['display_name'] as String?) ?? '', items: allItems));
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
    final sortOrder = asInt(countResult.first['cnt']);
    await db.insert('categories', {'id': catId, 'name': name, 'display_name': '', 'sort_order': sortOrder});
    await loadMenu();
  }

  Future<void> addMenuItem(String name, double price, String categoryId, bool isVeg) async {
    final db = await DatabaseHelper.database;
    final id = const Uuid().v4();
    await db.insert('menu_items', {
      'id': id,
      'name': name,
      'display_name': '',
      'price': price,
      'category_id': categoryId,
      'is_veg': isVeg ? 1 : 0,
      'is_available': 1,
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

  Future<void> updateCategoryDisplayName(String catName, String displayName) async {
    final db = await DatabaseHelper.database;
    await db.update('categories', {'display_name': displayName}, where: "name = ?", whereArgs: [catName]);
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
