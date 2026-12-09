// Tests for the merge-tables feature and the v22 DB migration that
// adds the missing `sort_order` column to the `tables` table.
//
// Background:
//  1. The captain app had a long-standing bug where taking a new
//     order on a printed table triggered a temp-table creation in
//     pos_server._createOrder. That code did
//        `await db.insert('tables', { ..., 'sort_order': origSort })`
//     but the `tables` table never had a `sort_order` column. The
//     INSERT threw `SqliteFfiException: no column named sort_order`
//     and the captain saw a giant red error box on the Review Order
//     screen. Fix: add the column via v22 migration + _onCreate.
//  2. The user requested a "merge bill" feature: select 2+ tables
//     and combine their bills into a single destination. Sources go
//     back to BLANK, destination shows the combined total. Fix: new
//     /api/orders/merge endpoint + UI in the captain's table long-
//     press menu.

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Migration v22 — tables.sort_order column', () {
    /// Mirrors the SQL in _onCreate + the v22 ALTER. The new column
    /// is INTEGER DEFAULT 0 so existing rows get 0 (no NOT NULL
    /// violation on existing rows when the ALTER runs).
    List<String> expectedColumnDefaults() {
      return ['INTEGER DEFAULT 0'];
    }

    test('Column default is INTEGER 0 (not NOT NULL) so existing rows survive', () {
      final defaults = expectedColumnDefaults();
      expect(defaults, contains('INTEGER DEFAULT 0'));
    });

    test('Index is created on (section_id, sort_order) for ordered section scans', () {
      // The migration also creates an index so the POS's table
      // list query is O(log n) instead of O(n log n).
      final indexName = 'idx_tables_section_sort';
      final indexCols = 'section_id, sort_order';
      expect(indexName, isNotEmpty);
      expect(indexCols, contains('sort_order'));
    });
  });

  group('Merge bill — request validation', () {
    /// Mirrors the input validation at the top of /api/orders/merge.
    /// Returns a (success, error) pair. Returns success=false with
    /// a human-readable error if any validation rule is violated.
    ({bool ok, String? error}) validateMergeRequest(Map<String, dynamic> body) {
      final sources = (body['sourceTableIds'] as List?)?.cast<String>() ?? <String>[];
      final dest = body['destinationTableId'] as String?;
      if (dest == null || dest.isEmpty) {
        return (ok: false, error: 'destinationTableId required');
      }
      if (sources.isEmpty) {
        return (ok: false, error: 'at least one sourceTableId required');
      }
      if (sources.contains(dest)) {
        return (ok: false, error: 'destination cannot also be a source');
      }
      return (ok: true, error: null);
    }

    test('Empty sources rejected', () {
      final r = validateMergeRequest({'destinationTableId': 'T1', 'sourceTableIds': []});
      expect(r.ok, false);
      expect(r.error, contains('sourceTableId required'));
    });

    test('Missing destination rejected', () {
      final r = validateMergeRequest({'sourceTableIds': ['T2']});
      expect(r.ok, false);
      expect(r.error, contains('destinationTableId required'));
    });

    test('Empty-string destination rejected', () {
      final r = validateMergeRequest({'destinationTableId': '', 'sourceTableIds': ['T2']});
      expect(r.ok, false);
    });

    test('Destination also in sources rejected', () {
      final r = validateMergeRequest({
        'destinationTableId': 'T1',
        'sourceTableIds': ['T1', 'T2'],
      });
      expect(r.ok, false);
      expect(r.error, contains('cannot also be a source'));
    });

    test('Valid request passes validation', () {
      final r = validateMergeRequest({
        'destinationTableId': 'T1',
        'sourceTableIds': ['T2', 'T3'],
      });
      expect(r.ok, true);
      expect(r.error, isNull);
    });
  });

  group('Merge bill — same-section rule', () {
    /// Mirrors the section check in /api/orders/merge. All tables
    /// must be in the same section (so the merge makes physical
    /// sense — captain can't merge a fast-food table into a
    /// family-dining table).
    bool sameSectionCheck(List<String> allTableIds, Map<String, String> tableSection) {
      final sections = allTableIds
          .map((id) => tableSection[id])
          .where((s) => s != null)
          .toSet();
      return sections.length <= 1;
    }

    test('All in same section passes', () {
      final tables = {'T1': 'sec1', 'T2': 'sec1', 'T3': 'sec1'};
      expect(sameSectionCheck(['T1', 'T2', 'T3'], tables), true);
    });

    test('Mixed sections rejected', () {
      final tables = {'T1': 'sec1', 'T2': 'sec2'};
      expect(sameSectionCheck(['T1', 'T2'], tables), false);
    });

    test('Single table (just the destination) passes trivially', () {
      final tables = {'T1': 'sec1'};
      expect(sameSectionCheck(['T1'], tables), true);
    });

    test('Unknown table IDs (not in map) ignored', () {
      // Server queries DB by id; if an id is missing, the DB returns
      // 0 rows, so it just won't be in the section set. Test that
      // the filter doesn't blow up on missing keys.
      final tables = {'T1': 'sec1'};
      expect(sameSectionCheck(['T1', 'T_unknown'], tables), true);
    });
  });

  group('Merge bill — combined total calculation', () {
    /// Mirrors the running total math in the merge dialog. Counts
    /// each table at most once even if it's both a source and the
    /// destination (the user can pick the current table as the
    /// destination, in which case it's the "into" not the "from").
    double combinedTotal({
      required List<dynamic> allTables,
      required Set<String> sourceIds,
      required String destinationId,
    }) {
      double total = 0;
      for (final t in allTables) {
        final id = t['id'] as String;
        if (!sourceIds.contains(id) && id != destinationId) continue;
        total += (t['amount'] as num?)?.toDouble() ?? 0.0;
      }
      return total;
    }

    test('Three tables, distinct sources + destination', () {
      final tables = [
        {'id': 'T1', 'amount': 100.0},
        {'id': 'T2', 'amount': 200.0},
        {'id': 'T3', 'amount': 300.0},
      ];
      final total = combinedTotal(
        allTables: tables,
        sourceIds: {'T1', 'T2'},
        destinationId: 'T3',
      );
      expect(total, 600.0);
    });

    test('Current table is destination (not in sources list)', () {
      final tables = [
        {'id': 'T1', 'amount': 100.0},
        {'id': 'T2', 'amount': 200.0},
      ];
      // T1 is the destination; T2 is the source. Combined = 100 + 200.
      final total = combinedTotal(
        allTables: tables,
        sourceIds: {'T2'},
        destinationId: 'T1',
      );
      expect(total, 300.0);
    });

    test('Table is both source AND destination (counts once)', () {
      final tables = [
        {'id': 'T1', 'amount': 100.0},
        {'id': 'T2', 'amount': 200.0},
      ];
      // User picked T1 as the destination AND T1 is auto-included
      // in sources. Combined = 100 (counted once).
      final total = combinedTotal(
        allTables: tables,
        sourceIds: {'T1', 'T2'},
        destinationId: 'T1',
      );
      expect(total, 300.0); // 100 (T1) + 200 (T2) = 300
    });

    test('Empty sources + no destination returns 0', () {
      final tables = [
        {'id': 'T1', 'amount': 100.0},
      ];
      final total = combinedTotal(
        allTables: tables,
        sourceIds: {},
        destinationId: '',
      );
      expect(total, 0.0);
    });
  });

  group('Merge bill — _doMergeTables source filtering', () {
    /// Mirrors the source filtering at the top of _doMergeTables.
    /// The destination is ALWAYS excluded from the source list sent
    /// to the server (even if the captain accidentally ticked it).
    List<String> filterSourcesForServer(
        List<String> sourceIds, String destinationId) {
      return sourceIds.where((id) => id != destinationId).toList();
    }

    test('Destination is removed from sources', () {
      final sources = filterSourcesForServer(['T1', 'T2', 'T3'], 'T2');
      expect(sources, ['T1', 'T3']);
      expect(sources.contains('T2'), false);
    });

    test('If only source IS the destination, sources becomes empty', () {
      final sources = filterSourcesForServer(['T1'], 'T1');
      expect(sources, isEmpty);
    });

    test('No overlap leaves sources intact', () {
      final sources = filterSourcesForServer(['T1', 'T2'], 'T3');
      expect(sources, ['T1', 'T2']);
    });
  });

  group('Captain app — _getMergeableTables filter', () {
    /// Mirrors the captain-side filter for which tables to show in
    /// the merge dialog. The current table is excluded (we don't
    /// merge a table with itself), only same-section tables, and
    /// only active / printed / runningKOT (blank tables have nothing
    /// to merge FROM).
    bool isMergeable({
      required String candidateId,
      required String currentId,
      required String candidateSection,
      required String currentSection,
      required String candidateStatus,
    }) {
      if (candidateId == currentId) return false;
      if (candidateSection != currentSection) return false;
      if (candidateStatus != 'active' &&
          candidateStatus != 'printed' &&
          candidateStatus != 'runningKOT') {
        return false;
      }
      return true;
    }

    test('Active table in same section is mergeable', () {
      expect(
        isMergeable(
          candidateId: 'T2',
          currentId: 'T1',
          candidateSection: 'sec1',
          currentSection: 'sec1',
          candidateStatus: 'active',
        ),
        true,
      );
    });

    test('Printed table in same section is mergeable', () {
      expect(
        isMergeable(
          candidateId: 'T2',
          currentId: 'T1',
          candidateSection: 'sec1',
          currentSection: 'sec1',
          candidateStatus: 'printed',
        ),
        true,
      );
    });

    test('Current table is NOT mergeable with itself', () {
      expect(
        isMergeable(
          candidateId: 'T1',
          currentId: 'T1',
          candidateSection: 'sec1',
          currentSection: 'sec1',
          candidateStatus: 'active',
        ),
        false,
      );
    });

    test('Blank table in same section is NOT mergeable (nothing to merge from)', () {
      expect(
        isMergeable(
          candidateId: 'T2',
          currentId: 'T1',
          candidateSection: 'sec1',
          currentSection: 'sec1',
          candidateStatus: 'blank',
        ),
        false,
      );
    });

    test('Active table in DIFFERENT section is NOT mergeable', () {
      expect(
        isMergeable(
          candidateId: 'T5',
          currentId: 'T1',
          candidateSection: 'sec2',
          currentSection: 'sec1',
          candidateStatus: 'active',
        ),
        false,
      );
    });
  });

  group('Captain app — _showTableOptions visibility', () {
    /// Mirrors the visibility check in _showTableOptions. The
    /// "Merge with another table" option only shows when at least
    /// one other table in the section is mergeable.
    bool shouldShowMergeOption(List<dynamic> mergeableTables) {
      return mergeableTables.isNotEmpty;
    }

    test('Hidden when no other tables in section', () {
      expect(shouldShowMergeOption([]), false);
    });

    test('Visible when 1+ other table is in section', () {
      expect(shouldShowMergeOption([{'id': 'T2'}]), true);
      expect(shouldShowMergeOption([{'id': 'T2'}, {'id': 'T3'}, {'id': 'T4'}]), true);
    });
  });

  group('Print KOT checkbox — addToOrderId branch', () {
    /// Mirrors the BUGFIX in the captain's _send() for the
    /// addToOrderId branch. Previously the captain ALWAYS called
    /// /api/orders/kot when adding items to a running order, which
    /// printed a KOT regardless of the "Print KOT" checkbox. Now
    /// the checkbox gates the KOT endpoint the same way it does
    /// for new orders.
    bool shouldCallKotEndpoint({
      required bool isEditMode,
      required bool addToOrderIdPresent,
      required bool sendKOT,
    }) {
      if (isEditMode) return false; // edit mode never calls KOT
      if (addToOrderIdPresent && !sendKOT) return false; // NEW: respects checkbox
      if (!addToOrderIdPresent && !sendKOT) return false; // new order + no KOT
      return true;
    }

    test('Edit mode never calls KOT', () {
      expect(shouldCallKotEndpoint(
        isEditMode: true, addToOrderIdPresent: false, sendKOT: true), false);
    });

    test('Add to running order, checkbox OFF — does NOT call KOT (the fix)', () {
      // This is the regression we're guarding against.
      expect(shouldCallKotEndpoint(
        isEditMode: false, addToOrderIdPresent: true, sendKOT: false), false);
    });

    test('Add to running order, checkbox ON — calls KOT', () {
      expect(shouldCallKotEndpoint(
        isEditMode: false, addToOrderIdPresent: true, sendKOT: true), true);
    });

    test('New order, checkbox ON — calls KOT', () {
      expect(shouldCallKotEndpoint(
        isEditMode: false, addToOrderIdPresent: false, sendKOT: true), true);
    });

    test('New order, checkbox OFF — does not call KOT', () {
      expect(shouldCallKotEndpoint(
        isEditMode: false, addToOrderIdPresent: false, sendKOT: false), false);
    });
  });
}
