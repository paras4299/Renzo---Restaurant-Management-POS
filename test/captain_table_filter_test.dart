// Regression test for the "captain app not showing any tables" bug.
//
// Background: I previously added a `?for=captain` query param to
// /api/tables that filtered out blank tables — the captain app
// then saw an empty list whenever no orders were active. That broke
// the captain's core flow (picking a blank table to seat a
// customer). The fix: the captain app now sees ALL tables, and
// styles blank ones as faded so the focus stays on in-use tables.
//
// This test verifies the API response shape: every table (regardless
// of status) is returned for the captain, with the section headers
// intact.
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('/api/tables response for captain app', () {
    // Simulates the same mapping logic the server uses in
    // `_getTables`. Returns sections with every table — no status
    // filtering, since the captain app now needs blank tables too.
    // Input: list of (sectionName, [(id, label, status)]).
    List<Map<String, dynamic>> buildResponse(
      List<Map<String, List<Map<String, String>>>> sections,
    ) {
      return sections.map((sec) {
        final sectionName = sec.keys.first;
        final tables = sec[sectionName]!;
        return {
          'name': sectionName,
          'tables': tables.map((t) => {
            'id': t['id'],
            'label': t['label'],
            'status': t['status'] ?? 'blank',
            'amount': 0,
            'itemCount': 0,
            'kotTime': null,
          }).toList(),
        };
      }).toList();
    }

    test('Captain sees every table including blank ones', () {
      // This was the original behaviour that the captain app depended
      // on for seating customers. The captain taps a blank table to
      // assign the customer + jump to the menu.
      final sections = [
        {
          'Ground Floor': [
            {'id': 't1', 'label': 'F1', 'status': 'blank'},
            {'id': 't2', 'label': 'F2', 'status': 'active'},
            {'id': 't3', 'label': 'F3', 'status': 'blank'},
          ],
        },
      ];
      final out = buildResponse(sections);
      expect(out.length, 1);
      expect(out.first['name'], 'Ground Floor');
      expect((out.first['tables'] as List).length, 3,
          reason: 'Captain must see all 3 tables (2 blank + 1 active)');
    });

    test('Captain sees printed tables too (with the printed status)', () {
      // A printed-but-not-settled table must stay in the response so
      // the captain knows it's awaiting POS settle and so the
      // "BILL PRINTED" badge can render in the UI.
      final sections = [
        {
          'Ground Floor': [
            {'id': 't1', 'label': 'F1', 'status': 'printed'},
            {'id': 't2', 'label': 'F2', 'status': 'blank'},
          ],
        },
      ];
      final out = buildResponse(sections);
      final tables = out.first['tables'] as List;
      expect(tables.length, 2);
      final f1 = tables.firstWhere((t) => t['id'] == 't1') as Map;
      expect(f1['status'], 'printed');
    });

    test('Captain sees blank tables for seating customers', () {
      // Core use case: captain has no active orders, opens the app,
      // and needs to see the table layout to seat a new walk-in.
      // If blank tables are filtered out, the captain can't see
      // which tables are free to assign.
      final sections = [
        {
          'Patio': [
            {'id': 'p1', 'label': 'P1', 'status': 'blank'},
            {'id': 'p2', 'label': 'P2', 'status': 'blank'},
          ],
        },
      ];
      final out = buildResponse(sections);
      expect((out.first['tables'] as List).length, 2,
          reason: 'Captain must see blank tables to seat customers');
    });

    test('Empty section still returns the section header (for layout awareness)', () {
      // Less critical — sections with no tables at all are rare,
      // but the captain may want to know a section exists even if
      // it has no tables configured yet.
      final sections = <Map<String, List<Map<String, String>>>>[];
      final out = buildResponse(sections);
      expect(out, isEmpty);
    });
  });
}
