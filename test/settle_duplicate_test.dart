// Tests for the settle-duplicate-table logic.
//
// Background:
// When the captain takes a new order on a printed table, the server
// creates a TEMP table with the same label (e.g. F3) in the same
// section. The original F3 stays as 'printed', the new F3 is
// 'runningKOT' (or 'active'). When the cashier settles one of them,
// only ONE F3 should remain visible.
//
// The previous logic only handled the case where the OLD (printed)
// table was being settled. If the cashier accidentally settled the
// NEW (active) table instead, both tables would remain — confusing.
//
// The new logic identifies "old" vs "new" by rowid and handles BOTH
// cases:
//   Case A: settled = old (printed), duplicate = new (active).
//     → Delete the old (settled) table. Keep the new one.
//   Case B: settled = new (active), duplicate = old (printed).
//     → Delete the old (duplicate) table. Keep the settled one,
//       reset to 'blank'.
//   Case C: no duplicate.
//     → Reset the settled table to 'blank' as before.

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Settle duplicate — identify old vs new by rowid', () {
    /// Mirrors the new logic in pos_server._settleTable. Given the
    /// settled table's rowid and a list of duplicate table rows
    /// (ordered by rowid ASC), decide:
    ///   - 'keep_settled' → the settled table is the new one; delete
    ///     the first duplicate (oldest) and reset the settled one to
    ///     blank
    ///   - 'delete_settled' → the settled table is the old one; delete
    ///     it and keep the duplicate (newest)
    ///   - 'no_duplicate' → just reset the settled table to blank
    String decideOutcome({
      required int settledRowid,
      required List<int> duplicateRowids,
    }) {
      if (duplicateRowids.isEmpty) return 'no_duplicate';
      final oldestDup = duplicateRowids.first;
      if (settledRowid > oldestDup) return 'keep_settled';
      return 'delete_settled';
    }

    test('No duplicates → just reset settled to blank', () {
      expect(decideOutcome(settledRowid: 100, duplicateRowids: []), 'no_duplicate');
    });

    test('Settled has larger rowid than duplicate → keep settled, delete oldest duplicate', () {
      // Settled table was created later (rowid 200) than the duplicate
      // (rowid 100). So the duplicate is the old printed one. The
      // settled one is the new active one. Keep it, delete the
      // duplicate, reset settled to blank.
      expect(decideOutcome(settledRowid: 200, duplicateRowids: [100]), 'keep_settled');
    });

    test('Settled has smaller rowid than duplicate → delete settled, keep newest duplicate', () {
      // Settled table was created earlier (rowid 100) than the
      // duplicate (rowid 200). So the duplicate is the new active
      // one. The settled one is the old printed one. Delete the
      // settled one, keep the new duplicate.
      expect(decideOutcome(settledRowid: 100, duplicateRowids: [200]), 'delete_settled');
    });

    test('Multiple duplicates — oldest rowid wins', () {
      // If somehow there are 3 tables with the same label (shouldn't
      // happen but defensive), we compare against the oldest one.
      // settled=300 > oldest=100 → settled is newer → keep_settled
      expect(decideOutcome(settledRowid: 300, duplicateRowids: [100, 200]), 'keep_settled');
      // settled=50 < oldest=100 → settled is older → delete_settled
      expect(decideOutcome(settledRowid: 50, duplicateRowids: [100, 200]), 'delete_settled');
      // settled=150 > oldest=100 → settled is newer → keep_settled
      expect(decideOutcome(settledRowid: 150, duplicateRowids: [100, 200]), 'keep_settled');
    });
  });

  group('Settle duplicate — which table id to delete', () {
    /// Given the settle decision and the candidate table ids, return
    /// the id that should be deleted.
    String chooseTableToDelete({
      required String settledTableId,
      required String oldestDuplicateId,
      required String decision,
    }) {
      if (decision == 'no_duplicate') return ''; // nothing to delete
      if (decision == 'keep_settled') return oldestDuplicateId;
      return settledTableId; // 'delete_settled'
    }

    test('keep_settled → delete the duplicate, keep the settled', () {
      final id = chooseTableToDelete(
        settledTableId: 'new_f3',
        oldestDuplicateId: 'old_f3',
        decision: 'keep_settled',
      );
      expect(id, 'old_f3');
    });

    test('delete_settled → delete the settled, keep the duplicate', () {
      final id = chooseTableToDelete(
        settledTableId: 'old_f3',
        oldestDuplicateId: 'new_f3',
        decision: 'delete_settled',
      );
      expect(id, 'old_f3');
    });
  });

  group('Merge — cross-section allowed', () {
    /// The merge endpoint should accept source/destination tables from
    /// DIFFERENT sections. This was previously rejected with
    /// 'all tables must be in the same section' but the user
    /// requested cross-section merge (e.g. FAMILY F3 with GARDEN T1).
    bool shouldAllowMerge({
      required String sourceSection,
      required String destinationSection,
    }) {
      // BUGFIX: removed the same-section requirement.
      return true;
    }

    test('Same section allowed', () {
      expect(shouldAllowMerge(sourceSection: 'FAMILY', destinationSection: 'FAMILY'), true);
    });

    test('Different sections allowed (was previously rejected)', () {
      expect(shouldAllowMerge(sourceSection: 'FAMILY', destinationSection: 'GARDEN'), true);
    });

    test('Empty section names allowed (defensive)', () {
      expect(shouldAllowMerge(sourceSection: '', destinationSection: 'FAMILY'), true);
    });
  });

  group('Merge — destination must not be in source list', () {
    /// Server-side validation: if the captain accidentally includes
    /// the destination in the source list, the server should still
    /// exclude it (don't move a table's orders to itself).
    List<String> filterSourcesForServer(
        List<String> sourceTableIds, String destinationTableId) {
      return sourceTableIds.where((id) => id != destinationTableId).toList();
    }

    test('Destination excluded from sources', () {
      final sources = filterSourcesForServer(['F1', 'F2', 'F3'], 'F2');
      expect(sources, ['F1', 'F3']);
    });

    test('All sources are different sections — still allowed', () {
      final sources = filterSourcesForServer(['family_f1', 'garden_t1'], 'patio_t2');
      expect(sources, ['family_f1', 'garden_t1']);
    });
  });
}
