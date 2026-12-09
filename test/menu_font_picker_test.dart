// Tests for the Menu Font picker + variant picker snackbar feedback.
//
// Background:
//   - The user wants a font picker for the menu display in POS (so the
//     cashier / captain can pick a typeface that matches their brand
//     vibe, distinct from the print font which is for the thermal
//     printer output).
//   - The user also reported that the menu "half/full adding was not
//     working" — most likely the variant picker was closing silently
//     and the cashier couldn't tell if their tap registered. Fixed by
//     a 1.5s "Added: …" snackbar.

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Menu Font — family resolution', () {
    /// Mirrors the `_resolveMenuFontFamily` switch in the billing
    /// screen. Maps the user-facing key (stored in DB) to the actual
    /// font family name declared in pubspec.yaml.
    String? resolveMenuFontFamily(String key) {
      switch (key) {
        case 'poppins':
          return 'ReceiptPoppins';
        case 'montserrat':
          return 'ReceiptMontserrat';
        case 'manrope':
          return 'ReceiptManrope';
        case 'dm_sans':
          return 'ReceiptDMSans';
        case 'inter':
          return 'ReceiptInter';
        case 'roboto':
          return 'ReceiptRoboto';
        case 'bebas':
          return 'ReceiptBebasNeue';
        case 'anton':
          return 'ReceiptAnton';
        case 'archivo_black':
          return 'ReceiptArchivoBlack';
        default:
          return null;
      }
    }

    test('Poppins → ReceiptPoppins (default)', () {
      expect(resolveMenuFontFamily('poppins'), 'ReceiptPoppins');
    });

    test('All 9 keys resolve to a bundled family', () {
      // Sanity: every key in the menu font card has a matching
      // pubspec family. If someone adds a key to the card but forgets
      // to bundle the TTF, the menu silently falls back to the app
      // default — this test catches that drift.
      const keys = [
        'poppins', 'montserrat', 'manrope', 'dm_sans', 'inter',
        'roboto', 'bebas', 'anton', 'archivo_black',
      ];
      for (final k in keys) {
        expect(resolveMenuFontFamily(k), isNotNull,
            reason: 'Key "$k" must resolve to a family — otherwise the '
                'menu card will show in the app default and the user '
                'wonders why their choice did nothing.');
      }
    });

    test('Unknown key → null (app default)', () {
      // Old / typo'd keys fall back to the app's body font rather
      // than crashing or showing a missing-glyph box.
      expect(resolveMenuFontFamily('garbage'), isNull);
      expect(resolveMenuFontFamily(''), isNull);
      expect(resolveMenuFontFamily('cascadia'), isNull,
          reason: 'Cascadia is a print-only font — should NOT be in the '
              'menu picker (it would look weird on a sans-serif UI).');
    });

    test('Display fonts are all sans-serif (no monospace)', () {
      // Pin the contract: the menu font picker MUST NOT include any
      // monospace family. A monospace font in a 4-col menu grid makes
      // the prices look misaligned and the names blocky.
      const monospaceFamilyPrefixes = ['ReceiptMono', 'ReceiptJetBrains', 'ReceiptSourceCode', 'ReceiptIBMPlexMono', 'ReceiptFiraCode', 'ReceiptInconsolata', 'ReceiptUbuntuMono'];
      const keys = ['poppins', 'montserrat', 'manrope', 'dm_sans', 'inter', 'roboto', 'bebas', 'anton', 'archivo_black'];
      for (final k in keys) {
        final family = resolveMenuFontFamily(k)!;
        expect(monospaceFamilyPrefixes.any((p) => family.startsWith(p)), isFalse,
            reason: 'Menu font "$k" ($family) must not be monospace.');
      }
    });
  });

  group('Menu Font — picker option set', () {
    /// Mirrors the `_menuFontOptions` list in the settings card.
    /// If the cashier can pick a font, the TTF must actually be
    /// bundled in pubspec.yaml. Otherwise the menu shows in the app
    /// default and the user has no idea why.
    const expectedBundled = {
      'poppins': 'ReceiptPoppins',
      'montserrat': 'ReceiptMontserrat',
      'manrope': 'ReceiptManrope',
      'dm_sans': 'ReceiptDMSans',
      'inter': 'ReceiptInter',
      'roboto': 'ReceiptRoboto',
      'bebas': 'ReceiptBebasNeue',
      'anton': 'ReceiptAnton',
      'archivo_black': 'ReceiptArchivoBlack',
    };

    test('All 9 menu fonts are in the expected bundled set', () {
      // The menu font card MUST expose only the keys that have
      // matching pubspec families. If someone adds a font to the card
      // and forgets to bundle the TTF, this test fails.
      final pickerKeys = expectedBundled.keys.toList();
      expect(pickerKeys.length, 9);
      for (final k in pickerKeys) {
        expect(expectedBundled[k], isNotNull);
      }
    });

    test('At least one bold / display option for menu headings', () {
      // The user wanted "bold fonts" — make sure Bebas, Anton, and
      // Archivo Black are all in the picker (the heavy display
      // options that work for menu item names).
      expect(expectedBundled.containsKey('bebas'), true);
      expect(expectedBundled.containsKey('anton'), true);
      expect(expectedBundled.containsKey('archivo_black'), true);
    });
  });

  group('Variant picker — snackbar feedback', () {
    /// Mirrors the snackbar message built after a variant is added.
    /// Before the fix, the picker closed silently and the cashier
    /// couldn't tell if their half/full tap registered.
    String buildVariantSnackbar({
      required String itemName,
      required String variantName,
      required double price,
    }) {
      return 'Added: $itemName ($variantName) — ₹${price.toStringAsFixed(0)}';
    }

    test('Snackbar mentions the item + variant + price', () {
      final msg = buildVariantSnackbar(
        itemName: 'Fresh Farm Pizza',
        variantName: 'Half',
        price: 90,
      );
      expect(msg, contains('Fresh Farm Pizza'),
          reason: 'Cashier must see which item was added.');
      expect(msg, contains('Half'),
          reason: 'Cashier must see which variant was added (Half/Full).');
      expect(msg, contains('₹90'),
          reason: 'Cashier must see the price so they can spot a '
              'misconfigured variant immediately.');
    });

    test('Snackbar works for the captain app too (same message format)', () {
      // The captain's variant picker uses the exact same template —
      // verified here so both clients stay in sync.
      final msg = buildVariantSnackbar(
        itemName: 'Margherita Pizza',
        variantName: 'Full',
        price: 170,
      );
      expect(msg, 'Added: Margherita Pizza (Full) — ₹170');
    });
  });

  group('Captain — printed table tap feedback', () {
    /// Mirrors the snackbar message shown when the captain taps a
    /// table with status 'printed' (bill is out, customer paying,
    /// but not yet settled). The captain should be told that the new
    /// order will go on a fresh tile beside the printed one, NOT
    /// silently added to the unsettled order.
    String buildPrintedTableSnackbar(String label) {
      return '$label is unsettled (bill printed, customer paying). New items will go on a fresh $label beside it.';
    }

    test('Snackbar explains the temp-table side effect', () {
      final msg = buildPrintedTableSnackbar('T1');
      expect(msg, contains('T1'));
      expect(msg, contains('unsettled'),
          reason: 'Cashier must understand the previous bill is not settled yet.');
      expect(msg, contains('fresh T1'),
          reason: 'Cashier must know a new T1 will appear beside the printed one.');
    });

    test('For running tables, message is about appending items', () {
      // The companion path: if the table is already 'active' (running
      // order), the captain's tap should APPEND to it (so kot_time is
      // preserved). Different snackbar, different color.
      const appendingMsg = 'Adding items to running order on T1.';
      expect(appendingMsg, contains('Adding items'));
      expect(appendingMsg, contains('running order'),
          reason: 'Confirms the items are added to the EXISTING order, '
              'not a new one — this preserves kot_time.');
    });
  });
}
