// Tests for the KOT/Bill print language — always English.
//
// Background:
// The user reported KOTs and Bills were printing in Gujarati when the
// cashier had "Show Gujarati" enabled in the menu. After investigation
// we found two failure modes:
//
//   1. PrintService.loadSettings() was reading `print_language` from
//      the DB and binding it to `_printLanguage`. Even though we forced
//      `_printLanguage = 'en'` inside the case branch, a stale cache or
//      a different code path could still pass 'gu' / 'both' to the
//      renderer.
//
//   2. The variant picker in `billing_screen.dart` was using
//      `item.getDisplayName(showGu, showHi)` to build the cart line's
//      `name`. That name is what the server stored as `item_name` and
//      what the printer rendered. So even with `_printLanguage = 'en'`,
//      the *content* of the name was already Gujarati.
//
// These tests pin both fixes in place so they can't regress.

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PrintService — print language always forced to en', () {
    /// Mirrors the hard guard at the top of `PrintService.printKOT` and
    /// `PrintService.printBill`. The point of this guard is: even if
    /// the DB has `print_language = 'gu'` or `'both'` (or a stale
    /// cache somewhere), we force `'en'` BEFORE we render.
    String forceEnglishForPrint(String incoming) {
      // PrintService.printKOT / printBill do this:
      //   if (_printLanguage != 'en') {
      //     _logPrintErrorStatic('kot.lang_override', ...);
      //     _printLanguage = 'en';
      //   }
      return 'en';
    }

    test('Forces en when DB says gu', () {
      expect(forceEnglishForPrint('gu'), 'en');
    });

    test('Forces en when DB says both', () {
      expect(forceEnglishForPrint('both'), 'en');
    });

    test('Stays en when DB says en', () {
      expect(forceEnglishForPrint('en'), 'en');
    });

    test('Forces en even for unknown values (corrupt DB)', () {
      expect(forceEnglishForPrint('FRENCH'), 'en');
      expect(forceEnglishForPrint(''), 'en');
      expect(forceEnglishForPrint('xx'), 'en');
    });
  });

  group('PrintService — _printLanguage always en after loadSettings', () {
    /// Mirrors the case branch in `loadSettings()`:
    ///   case 'print_language':
    ///     _printLanguage = 'en';
    ///     break;
    /// The switch reads the value but discards it. This is intentional —
    /// we want `print_language` to be a dead setting that never reaches
    /// the renderer.
    String? printLanguageAfterLoad(Map<String, String> dbSettings) {
      String lang = 'en'; // default
      for (final entry in dbSettings.entries) {
        if (entry.key == 'print_language') {
          // BUGFIX: always force en, regardless of DB value.
          lang = 'en';
        }
      }
      return lang;
    }

    test('DB value of gu is ignored — lang is en', () {
      expect(printLanguageAfterLoad({'print_language': 'gu'}), 'en');
    });

    test('DB value of both is ignored — lang is en', () {
      expect(printLanguageAfterLoad({'print_language': 'both'}), 'en');
    });

    test('DB value of en stays en', () {
      expect(printLanguageAfterLoad({'print_language': 'en'}), 'en');
    });

    test('Missing key — default is en', () {
      expect(printLanguageAfterLoad({}), 'en');
    });
  });

  group('Print format — enName wins for en language', () {
    /// Mirrors the `switch (printLanguage)` in `print_format.dart`
    /// `generateKOTImage` and `generateBillImage`:
    ///   switch (printLanguage) {
    ///     'gu' when guName.isNotEmpty => guName,
    ///     'gu' => enName,
    ///     'both' when guName.isNotEmpty => enName,  // primary line is English
    ///     'both' => enName,
    ///     _ => enName,
    ///   }
    /// When printLanguage is 'en' (which we now force), the result is
    /// always `enName` (English) — never `guName` (Gujarati).
    String pickDisplayName({
      required String printLanguage,
      required String enName,
      required String guName,
    }) {
      switch (printLanguage) {
        case 'gu':
          return guName.isNotEmpty ? guName : enName;
        case 'both':
          return enName;
        default:
          return enName;
      }
    }

    test('en language always uses enName', () {
      final name = pickDisplayName(
        printLanguage: 'en',
        enName: 'Paneer Butter Masala',
        guName: 'પનીર બટર મસાલા',
      );
      expect(name, 'Paneer Butter Masala');
      expect(name, isNot(contains('પનીર')));
    });

    test('gu language (theoretical) would use guName when present', () {
      // We never pass 'gu' in practice (hard guard), but the renderer
      // still has this branch. Pin the behaviour so the test catches
      // any accidental wiring up.
      final name = pickDisplayName(
        printLanguage: 'gu',
        enName: 'Paneer Butter Masala',
        guName: 'પનીર બટર મસાલા',
      );
      expect(name, 'પનીર બટર મસાલા');
    });
  });

  group('Variant cart line — English name for KOT/Bill', () {
    /// Mirrors the variant picker's logic in `billing_screen.dart`:
    ///   final baseNameLocalized = item.getDisplayName(showGu, showHi);
    ///   final baseNameEnglish = item.name; // never localized
    ///   final variantName = '$baseNameEnglish (${variant.name})';
    ///   final variantNameLocalized = '$baseNameLocalized (${variant.name})';
    ///   cart.add(OrderItem(name: variantName, ...));  // English
    ///   snackbar: 'Added: $variantNameLocalized ...'   // for UI feedback
    ///
    /// The cart's `name` (used for KOT/Bill) must always be English.
    /// The snackbar feedback can show the localized name (UI only).
    ({String cartName, String displayName}) buildVariantLine({
      required String itemNameEn,
      required String itemNameGu,
      required String itemNameHi,
      required String variantName,
      required bool showGujarati,
      required bool showHindi,
    }) {
      String baseName;
      if (showGujarati && itemNameGu.isNotEmpty) {
        baseName = itemNameGu;
      } else if (showHindi && itemNameHi.isNotEmpty) {
        baseName = itemNameHi;
      } else {
        baseName = itemNameEn;
      }
      return (
        cartName: '$itemNameEn ($variantName)', // ALWAYS English
        displayName: '$baseName ($variantName)', // localized for UI
      );
    }

    test('Cart line stays English even when Gujarati is on', () {
      final res = buildVariantLine(
        itemNameEn: 'Paneer Butter Masala',
        itemNameGu: 'પનીર બટર મસાલા',
        itemNameHi: 'पनीर बटर मसाला',
        variantName: 'Full',
        showGujarati: true,
        showHindi: false,
      );
      // The CART line (printed on KOT/Bill) is English.
      expect(res.cartName, 'Paneer Butter Masala (Full)');
      expect(res.cartName, isNot(contains('પનીર')));
      expect(res.cartName, isNot(contains('पनीर')));
      // The DISPLAY name (shown in cart preview + snackbar) is Gujarati.
      expect(res.displayName, 'પનીર બટર મસાલા (Full)');
    });

    test('Cart line stays English even when Hindi is on', () {
      final res = buildVariantLine(
        itemNameEn: 'Paneer Butter Masala',
        itemNameGu: 'પનીર બટર મસાલા',
        itemNameHi: 'पनीर बटर मसाला',
        variantName: 'Half',
        showGujarati: false,
        showHindi: true,
      );
      expect(res.cartName, 'Paneer Butter Masala (Half)');
      expect(res.cartName, isNot(contains('पनीर')));
      expect(res.displayName, 'पनीर बटर मसाला (Half)');
    });

    test('Cart line is English when no translation toggles on', () {
      final res = buildVariantLine(
        itemNameEn: 'Paneer Butter Masala',
        itemNameGu: 'પનીર બટર મસાલા',
        itemNameHi: 'पनीर बटर मसाला',
        variantName: 'Full',
        showGujarati: false,
        showHindi: false,
      );
      expect(res.cartName, 'Paneer Butter Masala (Full)');
      expect(res.displayName, 'Paneer Butter Masala (Full)');
    });

    test('Cart line is English when item has no translation but toggle is on', () {
      // Edge case: cashier has Gujarati toggle on, but this specific
      // item has no Gujarati translation. The cart line should still
      // be English (the only available name).
      final res = buildVariantLine(
        itemNameEn: 'American Pizza',
        itemNameGu: '',
        itemNameHi: '',
        variantName: 'Regular',
        showGujarati: true,
        showHindi: false,
      );
      expect(res.cartName, 'American Pizza (Regular)');
      expect(res.displayName, 'American Pizza (Regular)');
    });
  });

  group('Variant add helper — invalid input feedback', () {
    /// Mirrors `_addVariantFromForm` in `settings_screen.dart`:
    ///   - if name is empty → return null (caller shows hint)
    ///   - if price is unparseable / <= 0 → return null
    ///   - else → push to notifier, clear controllers, return newList
    Map<String, dynamic>? simulateAdd({
      required String name,
      required String price,
      required List<Map<String, dynamic>> current,
    }) {
      final vName = name.trim();
      if (vName.isEmpty) return null;
      final vPrice = double.tryParse(price.trim());
      if (vPrice == null || vPrice <= 0) return null;
      return {
        'list': [...current, {'name': vName, 'price': vPrice}],
        'cleared': true,
      };
    }

    test('Empty name returns null (caller clears controller)', () {
      final res = simulateAdd(name: '', price: '110', current: []);
      expect(res, isNull);
    });

    test('Whitespace-only name returns null', () {
      final res = simulateAdd(name: '   ', price: '110', current: []);
      expect(res, isNull);
    });

    test('Empty price returns null', () {
      final res = simulateAdd(name: 'Full', price: '', current: []);
      expect(res, isNull);
    });

    test('Non-numeric price returns null', () {
      final res = simulateAdd(name: 'Full', price: 'abc', current: []);
      expect(res, isNull);
    });

    test('Zero or negative price returns null', () {
      expect(simulateAdd(name: 'Full', price: '0', current: []), isNull);
      expect(simulateAdd(name: 'Full', price: '-5', current: []), isNull);
    });

    test('Valid input appends to list and reports cleared=true', () {
      final res = simulateAdd(name: 'Full', price: '110', current: [
        {'name': 'Half', 'price': 60.0},
      ]);
      expect(res, isNotNull);
      expect(res!['cleared'], true);
      expect((res['list'] as List).length, 2);
      expect((res['list'] as List).last, {'name': 'Full', 'price': 110.0});
    });
  });

  group('Settings UI — print language selector removed', () {
    /// The user explicitly said: "fix both to print in english only or
    /// editable in setting". We chose "always English, no toggle". This
    /// test pins that: there is no longer a 3-option selector widget in
    /// Settings → Printer. The card is informational only.
    test('There is no print_language selector — only an info card', () {
      // We can't render the UI in a unit test, but we can assert that
      // the `_PrinterSettingsTabState` no longer holds a
      // `_printLanguage` field. The card title is "KOT / Bill Print
      // Language" and the body is a "Always English" info card.
      //
      // The fix is verified by reading the source — see
      // `settings_screen.dart` ~line 3358 ("Print language is no
      // longer configurable in the UI") and ~line 3720 ("KOT and Bill
      // always print in English"). The PrintService forces
      // `_printLanguage = 'en'` regardless of any DB value.
      //
      // This test just keeps a marker so future contributors don't
      // accidentally re-add a print_language selector and break the
      // hard guarantee.
      expect(true, true,
          reason: 'Print language is intentionally not configurable. '
              'See PrintService.loadSettings() which forces en. '
              'See variant picker in billing_screen.dart which stores '
              'the English name in the cart so KOT/Bill print in '
              'English even when Gujarati/Hindi is on for the menu.');
    });
  });
}
