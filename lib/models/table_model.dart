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
  // BUGFIX: itemCount is double now so kg-style fractional quantities
  // (1.5 kg, 0.5 plate) display accurately on the table card.
  double itemCount;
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
    return DateTime.now().difference(kotDateTime).inMinutes;
  }
}
