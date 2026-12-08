enum TableStatus {
  blank,
  running,
  printed,
  paid,
  runningKOT,
}

class TableSection {
  final String name;
  final List<TableItem> tables;

  TableSection({required this.name, required this.tables});
}

class TableItem {
  final String id;
  final String label;
  final String section;
  TableStatus status;
  int itemCount;
  double amount;
  int minutesElapsed;
  String? kotTime; // ISO timestamp when KOT was placed

  TableItem({
    required this.id,
    required this.label,
    required this.section,
    this.status = TableStatus.blank,
    this.itemCount = 0,
    this.amount = 0.0,
    this.minutesElapsed = 0,
    this.kotTime,
  });

  /// Calculate live minutes elapsed since KOT
  int get liveMinutes {
    if (kotTime == null) return minutesElapsed;
    final kotDateTime = DateTime.tryParse(kotTime!);
    if (kotDateTime == null) return minutesElapsed;
    final m = DateTime.now().difference(kotDateTime).inMinutes;
    return m < 0 ? 0 : m;
  }
}
