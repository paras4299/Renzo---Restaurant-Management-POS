class MenuCategory {
  final String name;
  final String displayName;
  final List<MenuItem> items;

  MenuCategory({required this.name, this.displayName = '', required this.items});

  String get showName => displayName.isNotEmpty ? displayName : name;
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
  final double price;
  final String category;
  final bool isVeg;
  final bool isAvailable;
  final List<ItemVariant> variants;

  MenuItem({
    required this.id,
    required this.name,
    this.displayName = '',
    required this.price,
    required this.category,
    this.isVeg = true,
    this.isAvailable = true,
    this.variants = const [],
  });

  bool get hasVariants => variants.isNotEmpty;

  /// Show local name if available, otherwise English
  String get showName => displayName.isNotEmpty ? displayName : name;
}
