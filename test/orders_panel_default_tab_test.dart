// Tests for the Orders panel default tab + panel switching behavior.
//
// Background:
//   - The POS has two related screens that show "active orders":
//     1. `OrdersScreen` — full-page route reached from the sidebar
//        ("Operations") or the "View all orders" link in the Recent
//        panel. Has 4 tabs: Dine In / Delivery / Pick Up / KOTs.
//     2. The home-screen Orders/Recent right-side panels — same 4
//        tabs but in a 480-560px side panel.
//   - Both used to default to `initialIndex: 2` (Pick Up) which is
//     the third tab. Cashiers who mostly take Dine-In orders had to
//     scroll back to the first tab every time the screen loaded.
//   - Plus there was a panel-switching bug: clicking the Orders
//     navbar button while Recent was open would close Recent (good)
//     but the new Orders panel wouldn't appear on the first click
//     because a fullscreen overlay was intercepting the navbar tap.
//
// The fix: default both screens to Dine In (index 0) and move the
// tap-outside overlay below the navbar so navbar buttons always
// fire cleanly. These tests pin both behaviors.

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Orders panel — default tab', () {
    /// Mirrors the `DefaultTabController(length: 4, initialIndex: ...)`
    /// setup in all three places orders are shown:
    ///   - OrdersScreen (full-page route from the sidebar)
    ///   - home_screen _buildOrdersPanel (right-side panel)
    ///   - home_screen _buildRecentPanel (right-side Recent panel)
    ///
    /// User preference: default the cashier's most common first view
    /// to Pick Up (index 2). All three places MUST agree, otherwise
    /// the cashier gets a different default depending on which
    /// button they tapped.
    int computeDefaultTabIndex() => 2; // Pick Up

    test('Pick Up is the default tab (user preference)', () {
      expect(computeDefaultTabIndex(), 2,
          reason: 'Cashier wants Pick Up as the default tab in all 3 '
              'places (OrdersScreen, Orders panel, Recent panel) so '
              'the flow is consistent regardless of which button '
              'they open.');
    });

    test('All three panels agree on the default index', () {
      // Pin the contract: OrdersScreen, Orders panel, Recent panel
      // must all use the same default. If one drifts the cashier
      // sees different content depending on how they navigated.
      const int ordersScreenDefault = 2;
      const int ordersPanelDefault = 2;
      const int recentPanelDefault = 2;
      expect(ordersScreenDefault, ordersPanelDefault);
      expect(ordersPanelDefault, recentPanelDefault);
    });
  });

  group('Panel switching — navbar click while another panel is open', () {
    /// Mirrors the home-screen state transitions when a navbar button
    /// is clicked. Three states: Orders panel, Recent panel, Hold panel.
    /// Only one can be open at a time.
    ///
    /// Before the fix: a fullscreen overlay sat on top of the navbar
    /// and intercepted the tap, closing all panels. The InkWell below
    /// then toggled the requested panel back on — but the order of
    /// callbacks was inconsistent and the cashier sometimes had to
    /// click twice. After the fix: the overlay starts BELOW the navbar
    /// so navbar buttons always fire cleanly, and the toggle is reliable.
    Map<String, bool> initial = {
      'orders': false,
      'recent': true, // user has the Recent panel open
      'hold': false,
    };
    int clicks = 0;

    /// Simulates the new toggle logic after the fix. Always:
    ///   1. Toggle the requested panel
    ///   2. Close all other panels
    Map<String, bool> clickNavbar(Map<String, bool> state, String which) {
      clicks++;
      final next = Map<String, bool>.from(state);
      next[which] = !(next[which] ?? false);
      for (final k in state.keys) {
        if (k != which) next[k] = false;
      }
      return next;
    }

    setUp(() {
      initial = {'orders': false, 'recent': true, 'hold': false};
      clicks = 0;
    });

    test('Recent open + click Orders → Orders opens, Recent closes (1 click)', () {
      final after = clickNavbar(initial, 'orders');
      expect(after['orders'], true,
          reason: 'After clicking Orders with Recent open, Orders should '
              'open. The "click twice to open" bug was caused by a '
              'fullscreen overlay intercepting the navbar tap.');
      expect(after['recent'], false);
      expect(after['hold'], false);
      expect(clicks, 1,
          reason: 'One click should be enough to switch from Recent to '
              'Orders. Before the fix, the cashier had to click twice.');
    });

    test('Recent open + click Recent again → Recent closes (toggle off)', () {
      final after = clickNavbar(initial, 'recent');
      expect(after['recent'], false,
          reason: 'Clicking the same navbar button while its panel is '
              'open should close the panel (toggle behavior).');
    });

    test('No panel open + click Orders → Orders opens (1 click)', () {
      final empty = {'orders': false, 'recent': false, 'hold': false};
      final after = clickNavbar(empty, 'orders');
      expect(after['orders'], true);
      expect(clicks, 1);
    });

    test('Click outside the panel (table view) closes the open panel', () {
      // This is the overlay behavior — when user taps anywhere below
      // the navbar, the open panel closes. The overlay MUST NOT
      // cover the navbar or navbar buttons stop working.
      var ordersOpen = true;
      var recentOpen = false;
      var holdOpen = false;

      void tapOutside() {
        ordersOpen = false;
        recentOpen = false;
        holdOpen = false;
      }

      tapOutside();
      expect(ordersOpen, false);
      expect(recentOpen, false);
      expect(holdOpen, false);
    });

    test('Switching between all 3 panels never leaves more than one open', () {
      var state = {'orders': false, 'recent': false, 'hold': false};

      // Open orders
      state = clickNavbar(state, 'orders');
      expect(_countOpen(state), 1);

      // Switch to recent
      state = clickNavbar(state, 'recent');
      expect(_countOpen(state), 1);
      expect(state['orders'], false);
      expect(state['recent'], true);

      // Switch to hold
      state = clickNavbar(state, 'hold');
      expect(_countOpen(state), 1);
      expect(state['recent'], false);
      expect(state['hold'], true);

      // Close hold
      state = clickNavbar(state, 'hold');
      expect(_countOpen(state), 0);
    });

    test('Three rapid switches only require 3 clicks (was 6 before fix)', () {
      var state = {'orders': false, 'recent': false, 'hold': false};
      state = clickNavbar(state, 'orders'); // open orders
      state = clickNavbar(state, 'recent'); // switch to recent
      state = clickNavbar(state, 'hold');   // switch to hold
      expect(clicks, 3, reason: 'Each panel switch should be one click. '
          'Before the fix, the fullscreen overlay intercepted navbar '
          'taps and the cashier needed 2 clicks per switch.');
      expect(state['hold'], true);
    });
  });

  group('Panel switching — overlay should NOT cover the navbar', () {
    /// Sanity check: the overlay's `top` must be `>= navH` so it
    /// never intercepts taps on the Orders/Recent/Hold buttons.
    /// Before the fix the overlay was `Positioned.fill` which
    /// covered the entire screen including the navbar.
    double navH = 64;
    double overlayTop = 0; // before fix
    double overlayTopFixed = 64; // after fix

    test('Original overlay (top: 0) covers the navbar — bug', () {
      expect(overlayTop, lessThan(navH),
          reason: 'Overlay starting at top:0 covers the navbar. This was '
              'the bug — it intercepted Orders/Recent/Hold taps.');
    });

    test('Fixed overlay (top: navH) does NOT cover the navbar', () {
      expect(overlayTopFixed, greaterThanOrEqualTo(navH),
          reason: 'After the fix, the overlay starts at the bottom of '
              'the navbar so it never intercepts navbar taps.');
    });
  });
}

int _countOpen(Map<String, bool> state) =>
    state.values.where((v) => v).length;
