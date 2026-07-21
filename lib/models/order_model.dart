enum OrderType { dineIn, delivery, pickUp }

enum PaymentMethod { cash, card, due, other }

class OrderItem {
  final String id;
  final String name;
  final double price;
  double quantity;
  bool isChecked;
  bool isParcel;
  String note;

  OrderItem({
    required this.id,
    required this.name,
    required this.price,
    double quantity = 1,
    this.isChecked = false,
    this.isParcel = false,
    this.note = '',
  }) : quantity = quantity;

  double get total => price * quantity;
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
