// Tests for the Menu Management search feature in Settings → Menu.
//
// Background — the cashier complained that items "weren't showing" in
// the Menu tab. Investigation showed the items WERE rendering, but
// the cashier had to scroll through every category to find a specific
// item. With 30+ items this was painful. Fix:
//   1. Converted the Menu tab to a stateful widget with a search field
//   2. Search filters items by name, Gujarati, Hindi, or category
//   3. Live count chip shows "X of Y items" while searching
//   4. Empty state when no matches (distinct from "menu is empty")
//
// These tests pin the search/filter logic so the contract doesn't drift.

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Menu search — match logic', () {
    /// Mirrors `_matches` in the menu management tab. Pure function
    /// (no DB / provider access) so it's easy to unit-test in isolation.
    bool matches({
      required String itemName,
      required String itemNameGu,
      required String itemNameHi,
      required String categoryName,
      required String search,
    }) {
      if (search.isEmpty) return true;
      final q = search.toLowerCase();
      if (itemName.toLowerCase().contains(q)) return true;
      if (itemNameGu.isNotEmpty && itemNameGu.toLowerCase().contains(q)) return true;
      if (itemNameHi.isNotEmpty && itemNameHi.toLowerCase().contains(q)) return true;
      if (categoryName.toLowerCase().contains(q)) return true;
      return false;
    }

    test('Empty search → every item matches', () {
      expect(matches(
        itemName: 'Paneer Tikka',
        itemNameGu: '',
        itemNameHi: '',
        categoryName: 'Punjabi',
        search: '',
      ), true,
          reason: 'Empty search must show every item — search is a '
              'filter, not a requirement.');
    });

    test('Match on English name (case-insensitive)', () {
      expect(matches(
        itemName: 'Paneer Tikka Masala',
        itemNameGu: '',
        itemNameHi: '',
        categoryName: 'Punjabi',
        search: 'tikka',
      ), true);
      expect(matches(
        itemName: 'Paneer Tikka Masala',
        itemNameGu: '',
        itemNameHi: '',
        categoryName: 'Punjabi',
        search: 'TIKKA',
      ), true,
          reason: 'Search must be case-insensitive (Punjabi items are '
              'often typed in mixed case).');
    });

    test('Match on Gujarati name (when translation exists)', () {
      expect(matches(
        itemName: 'Paneer Tikka',
        itemNameGu: 'પનીર ટિક્કા',
        itemNameHi: '',
        categoryName: 'Punjabi',
        search: 'પનીર',
      ), true,
          reason: 'Cashier can type the Gujarati name and find the item, '
              'even without knowing the English.');
    });

    test('Match on Hindi name (when translation exists)', () {
      expect(matches(
        itemName: 'Paneer Tikka',
        itemNameGu: '',
        itemNameHi: 'पनीर टिक्का',
        categoryName: 'Punjabi',
        search: 'पनीर',
      ), true,
          reason: 'Same as Gujarati — bilingual search is critical for '
              'restaurants serving both communities.');
    });

    test('Match on category name shows ALL items in that category', () {
      // The menu management tab does this for the cashier: if you type
      // "punjabi" you get every Punjabi item, not just items whose
      // name contains "punjabi" (which would be 0 items).
      expect(matches(
        itemName: 'Paneer Tikka',
        itemNameGu: '',
        itemNameHi: '',
        categoryName: 'Punjabi',
        search: 'punjabi',
      ), true,
          reason: 'Searching for a category name should return ALL '
              'items in that category — typing "punjabi" should jump '
              'straight to the Punjabi section.');
    });

    test('No match returns false (and is case-insensitive)', () {
      expect(matches(
        itemName: 'Paneer Tikka',
        itemNameGu: 'પનીર ટિક્કા',
        itemNameHi: '',
        categoryName: 'Punjabi',
        search: 'biryani',
      ), false);
      expect(matches(
        itemName: 'Margherita Pizza',
        itemNameGu: '',
        itemNameHi: '',
        categoryName: 'Italian',
        search: 'burger',
      ), false);
    });

    test('Substring match (not just whole word)', () {
      // "tikka" should match "Paneer Tikka Masala" — cashier might
      // type a partial word. Anchoring to whole-word would be too strict.
      expect(matches(
        itemName: 'Paneer Tikka Masala',
        itemNameGu: '',
        itemNameHi: '',
        categoryName: 'Punjabi',
        search: 'tik',
      ), true,
          reason: 'Substring match is more forgiving — the cashier '
              'doesn\'t have to type the exact name.');
    });
  });

  group('Menu search — filtered category set', () {
    /// Mirrors the filter logic in `_MenuManagementTabState.build`:
    /// for each category, keep only items that match the search, then
    /// drop categories with no matching items.
    List<Map<String, dynamic>> filterCategories({
      required List<Map<String, dynamic>> categories, // [{name, items: [..]}]
      required String search,
      required bool Function(Map<String, dynamic> item, String categoryName) matches,
    }) {
      if (search.isEmpty) return categories;
      final out = <Map<String, dynamic>>[];
      for (final cat in categories) {
        final catName = cat['name'] as String;
        final isCategoryHit = catName.toLowerCase().contains(search.toLowerCase());
        final matching = (cat['items'] as List)
            .where((it) => isCategoryHit || matches(it, catName))
            .toList();
        if (matching.isEmpty) continue;
        out.add({...cat, 'items': matching});
      }
      return out;
    }

    final pindi = {
      'name': 'Punjabi',
      'items': [
        {'name': 'Paneer Tikka'},
        {'name': 'Dal Makhani'},
      ],
    };
    final chinese = {
      'name': 'Chinese',
      'items': [
        {'name': 'Chinese Bhel'},
        {'name': 'Veg Manchurian'},
      ],
    };
    final italian = {
      'name': 'Italian',
      'items': [
        {'name': 'Margherita Pizza'},
      ],
    };

    bool simpleMatch(Map<String, dynamic> item, String cat, String search) {
      final q = search.toLowerCase();
      if ((item['name'] as String).toLowerCase().contains(q)) return true;
      if (cat.toLowerCase().contains(q)) return true;
      return false;
    }

    test('Empty search returns all categories unchanged', () {
      final out = filterCategories(
        categories: [pindi, chinese, italian],
        search: '',
        matches: (it, cat) => simpleMatch(it, cat, ''),
      );
      expect(out.length, 3);
      expect(out[0]['items'].length, 2);
    });

    test('Search for "paneer" returns only Punjabi + 1 item', () {
      final out = filterCategories(
        categories: [pindi, chinese, italian],
        search: 'paneer',
        matches: (it, cat) => simpleMatch(it, cat, 'paneer'),
      );
      expect(out.length, 1, reason: 'Only Punjabi has "paneer" items.');
      expect(out[0]['name'], 'Punjabi');
      expect(out[0]['items'].length, 1);
      expect(out[0]['items'][0]['name'], 'Paneer Tikka');
    });

    test('Search for category name "chinese" returns all items in that category', () {
      final out = filterCategories(
        categories: [pindi, chinese, italian],
        search: 'chinese',
        matches: (it, cat) => simpleMatch(it, cat, 'chinese'),
      );
      expect(out.length, 1);
      expect(out[0]['name'], 'Chinese');
      expect(out[0]['items'].length, 2,
          reason: 'Category-name match returns ALL items in the category, '
              'not just items whose name contains "chinese".');
    });

    test('Search with no matches returns empty list (drives no-matches UI)', () {
      final out = filterCategories(
        categories: [pindi, chinese, italian],
        search: 'biryani',
        matches: (it, cat) => simpleMatch(it, cat, 'biryani'),
      );
      expect(out, isEmpty,
          reason: 'Empty result list → the tab shows the "No items match" '
              'empty state with a Clear search button.');
    });
  });

  group('Menu search — counter chip', () {
    /// Mirrors the live count chip in the search bar:
    /// - No search: shows total item count (e.g. "47 items")
    /// - Searching: shows "X of Y" (X = visible after filter, Y = total)
    String buildCounterChip({
      required String search,
      required int shown,
      required int total,
    }) {
      return search.isEmpty ? '$total items' : '$shown of $total';
    }

    test('No search → "47 items"', () {
      expect(buildCounterChip(search: '', shown: 0, total: 47), '47 items');
    });

    test('Searching with matches → "12 of 47"', () {
      expect(buildCounterChip(search: 'tikka', shown: 12, total: 47), '12 of 47');
    });

    test('Searching with no matches → "0 of 47"', () {
      expect(buildCounterChip(search: 'xyz', shown: 0, total: 47), '0 of 47',
          reason: 'Counter must show the raw count, not blank, so the '
              'cashier knows the menu has 47 items but their search '
              'matched none.');
    });
  });
}
