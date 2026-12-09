class MenuCategory {
  final String id;
  final String name;
  final String displayName;
  /// Gujarati name for the category (શાકભાજી, મીઠાઈઓ, etc.).
  /// Set by the cashier in Settings → Menu → Categories, or auto-
  /// translated via MyMemory API.
  final String nameGu;
  /// Hindi name for the category (सब्ज़ियाँ, मिठाई, etc.). Same
  /// workflow as `nameGu`.
  final String nameHi;
  final int sortOrder;
  final List<MenuItem> items;

  MenuCategory({
    this.id = '',
    required this.name,
    this.displayName = '',
    this.nameGu = '',
    this.nameHi = '',
    this.sortOrder = 0,
    required this.items,
  });

  String get showName => displayName.isNotEmpty ? displayName : name;

  /// Pick the right category name based on the cashier's language
  /// toggle. Mirrors `MenuItem.getDisplayName` so categories and items
  /// stay in the same language in the UI. If the toggle is on but no
  /// translation exists, falls back to the English name.
  String getDisplayName({required bool showGu, required bool showHi}) {
    if (showGu && nameGu.isNotEmpty) return nameGu;
    if (showHi && nameHi.isNotEmpty) return nameHi;
    return showName; // respects displayName override
  }
}

class ItemVariant {
  final String name;
  final double price;

  ItemVariant({required this.name, required this.price});
}

class MenuItem {
  final String id;
  final String name;
  final String displayName; // Gujarati/local name for POS display
  final String nameGu; // Auto-translated Gujarati
  final String nameHi; // Auto-translated Hindi
  final double price;
  final String category;
  final bool isVeg;
  final bool isAvailable;
  final List<ItemVariant> variants;

  MenuItem({
    required this.id,
    required this.name,
    this.displayName = '',
    this.nameGu = '',
    this.nameHi = '',
    required this.price,
    required this.category,
    this.isVeg = true,
    this.isAvailable = true,
    this.variants = const [],
  });

  bool get hasVariants => variants.isNotEmpty;

  /// Effective display price: when item has variants, shows the first/default
  /// variant price (or base price if no variants).
  double get effectivePrice => (hasVariants && variants.isNotEmpty) ? variants.first.price : price;

  /// Show local name if available, otherwise English
  String get showName => displayName.isNotEmpty ? displayName : name;

  /// Pick the right name based on the cashier's language toggle.
  /// If Gujarati is on and the item has a Gujarati name, return that.
  /// Else if Hindi is on and the item has a Hindi name, return that.
  /// Else fall back to the local display name, then English.
  /// Used by the menu grid, the variant picker title, and the note dialog.
  String getDisplayName({required bool showGu, required bool showHi}) {
    if (showGu && nameGu.isNotEmpty) return nameGu;
    if (showHi && nameHi.isNotEmpty) return nameHi;
    return showName; // respects displayName override
  }
}
