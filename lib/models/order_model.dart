enum OrderType { dineIn, delivery, pickUp }

enum PaymentMethod { cash, card, due, other }

/// Never-throwing parsers. The DB can hold values written by other screens
/// or older builds (e.g. 'upi', 'part', 'not_paid', 'pickup'); a plain
/// `firstWhere` without `orElse` crashed the whole order list on those.
OrderType parseOrderType(Object? raw) {
  final s = (raw ?? '').toString().toLowerCase().replaceAll('_', '').replaceAll(' ', '');
  for (final t in OrderType.values) {
    if (t.name.toLowerCase() == s) return t;
  }
  if (s == 'takeaway' || s == 'parcel') return OrderType.pickUp;
  return OrderType.dineIn;
}

PaymentMethod parsePaymentMethod(Object? raw) {
  final s = (raw ?? '').toString().toLowerCase();
  for (final p in PaymentMethod.values) {
    if (p.name == s) return p;
  }
  if (s == 'upi' || s == 'online' || s == 'part') return PaymentMethod.other;
  if (s == 'not_paid' || s == 'notpaid') return PaymentMethod.due;
  return PaymentMethod.cash;
}

/// Human label for any stored payment method string.
String paymentLabel(Object? raw) {
  final s = (raw ?? '').toString().toLowerCase();
  switch (s) {
    case 'cash': return 'Cash';
    case 'card': return 'Card';
    case 'due': return 'Due';
    case 'not_paid': return 'Not Paid';
    case 'upi': return 'UPI';
    case 'part': return 'Part';
    case 'other': return 'UPI / Other';
    case '': return 'Unknown';
    default: return s[0].toUpperCase() + s.substring(1);
  }
}

class OrderItem {
  final String id;
  final String name;
  /// Gujarati translation (cached at add-to-cart time so the order panel
  /// can render Gujarati without a second DB lookup). Empty string when
  /// no translation is available.
  final String nameGu;
  /// Hindi translation (same as above). Empty when unavailable.
  final String nameHi;
  final double price;
  double quantity;
  bool isChecked;
  bool isParcel;
  String note;

  OrderItem({
    required this.id,
    required this.name,
    this.nameGu = '',
    this.nameHi = '',
    required this.price,
    double quantity = 1,
    this.isChecked = false,
    this.isParcel = false,
    this.note = '',
  }) : quantity = quantity;

  double get total => price * quantity;

  /// Pick the right display name based on the cashier's language toggle.
  /// Used by the order panel + note dialog + variant picker.
  /// `showGu` / `showHi` come from Settings → Menu.
  /// Falls back to English when no translation is present.
  String getDisplayName({required bool showGu, required bool showHi}) {
    if (showGu && nameGu.isNotEmpty) return nameGu;
    if (showHi && nameHi.isNotEmpty) return nameHi;
    return name;
  }
}

class CustomerDetails {
  String mobile;
  String name;
  String address;
  String locality;

  CustomerDetails({
    this.mobile = '',
    this.name = '',
    this.address = '',
    this.locality = '',
  });
}

class Order {
  final String id;
  final OrderType type;
  final String? tableId;
  final String? tableLabel;
  final List<OrderItem> items;
  final CustomerDetails? customer;
  PaymentMethod paymentMethod;
  DateTime createdAt;
  final String? orderNote;

  Order({
    required this.id,
    required this.type,
    this.tableId,
    this.tableLabel,
    List<OrderItem>? items,
    this.customer,
    this.paymentMethod = PaymentMethod.cash,
    DateTime? createdAt,
    this.orderNote,
  })  : items = items ?? [],
        createdAt = createdAt ?? DateTime.now();

  double get total => items.fold(0, (sum, item) => sum + item.total);
}

class HoldOrder {
  final String id;
  final OrderType orderType;
  final String? tableId;
  final String? tableLabel;
  final String? customerMobile;
  final String? customerName;
  final List<OrderItem> items;
  final double total;
  final DateTime createdAt;

  HoldOrder({
    required this.id,
    required this.orderType,
    this.tableId,
    this.tableLabel,
    this.customerMobile,
    this.customerName,
    required this.items,
    required this.total,
    required this.createdAt,
  });
}

