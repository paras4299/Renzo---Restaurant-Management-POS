import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../data/database_helper.dart';
import '../models/menu_model.dart';
import '../models/order_model.dart';
import '../models/table_model.dart';
import '../providers/menu_provider.dart';
import '../providers/order_provider.dart';
import '../providers/table_provider.dart';
import '../theme/design_system.dart';
import '../utils/db_num.dart';
import '../utils/money.dart';
import '../utils/order_ops.dart';
import '../utils/print_service.dart';
import '../utils/structured_log.dart';
import '../widgets/menu_item_card.dart';
import '../widgets/sidebar.dart';
import '../widgets/top_navbar.dart';
import 'hold_orders_screen.dart';

class BillingScreen extends StatefulWidget {
  final OrderType orderType;
  final TableItem? table;
  final List<OrderItem>? resumeItems;
  final CustomerDetails? customer;
  final String? captainName;
  final String? orderNote;
  final String? orderId; // passed when opening from recent orders for direct settle

  const BillingScreen({super.key, required this.orderType, this.table, this.resumeItems, this.customer, this.captainName, this.orderNote, this.orderId});

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  late OrderType _currentOrderType;
  int _selectedCategoryIndex = 0;
  // Menu font (set in Settings → Menu → Menu Font). null = app default.
  // Loaded once in initState and applied to every menu card so the
  // cashier sees the menu in their preferred typeface.
  String? _menuFontFamily;
  // Identifier of the action currently in flight, or null when idle.
  // Only the button whose actionId matches gets a spinner; the other
  // buttons are disabled (greyed out) but show their label.
  String? _busyAction;
  // Timer used to enforce a minimum spinner-visible duration (250ms) so
  // a fast local-DB operation still flashes a spinner long enough for the
  // cashier to see it. Cancellable so we never get into a "spinner keeps
  // spinning" loop.
  Timer? _busyTimer;
  // Hard safety-net timer: if any single action takes longer than this
  // (e.g. the print service hangs, DB is locked, network socket stuck),
  // we force-clear the busy state and surface a "timed out" error to the
  // user instead of leaving them staring at a spinner forever.
  Timer? _hardTimeoutTimer;
  // Set when the user explicitly clicks "Cancel" on a hanging operation.
  // The action handler checks this between awaits and bails out cleanly.
  bool _cancelRequested = false;
  // Hard cap for any single user-triggered action. Print has a 5s cap
  // inside PrintService; DB ops are usually <1s with WAL. 30s is generous
  // and guarantees the UI never spins forever, even on slow disks / large
  // order histories. The previous 12s was too aggressive — a slow `loadOrders`
  // on a busy DB could trip it even though the save itself was fine.
  static const Duration _hardTimeout = Duration(seconds: 30);
  static const _actSave = 'save';
  static const _actSaveAndPrint = 'saveAndPrint';
  static const _actSaveEBill = 'saveEBill';
  static const _actKOT = 'kot';
  static const _actKOTAndPrint = 'kotAndPrint';
  static const _actHold = 'hold';
  final List<OrderItem> _orderItems = [];
  final Map<int, bool> _checkedItems = {}; // Track which items are verified
  PaymentMethod _selectedPayment = PaymentMethod.cash;
  bool _isPaid = false;
  bool _isLoyalty = false;
  bool _showCustomerForm = false;
  bool _showSidebar = false;
  bool _showMoreCharges = false;
  // Gujarati / Hindi secondary-name toggles. When ON, the menu grid shows
  // the translated name in a smaller line under the English name.
  // (KOT and Bill print language is a separate setting — `print_language`
  // in Settings ? Printers — and is read directly by PrintService.)
  bool _showGujarati = false;
  bool _showHindi = false;
  double _discountPercent = 0;
  double _discountFlat = 0;
  bool _discountIsPercent = true; // true = %, false = ? flat
  double _gstPercent = 0;
  double _deliveryCharge = 0;
  double _customerPaid = 0;
  final TextEditingController _discountController = TextEditingController(text: '0');
  final TextEditingController _gstController = TextEditingController(text: '0');
  final TextEditingController _deliveryController = TextEditingController(text: '0');
  final TextEditingController _paidController = TextEditingController();
  final CustomerDetails _customer = CustomerDetails();
  final TextEditingController _customerMobileController = TextEditingController();
  final TextEditingController _customerNameController = TextEditingController();
  final TextEditingController _customerAddressController = TextEditingController();
  final TextEditingController _customerLocalityController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _orderNote = '';
  // Toggle: when true, menu grid shows all items including unavailable ones
  // (greyed out with "OUT" overlay). When false, only available items show.
  bool _showAllItems = true;
  // Snapshot of items already saved in DB at the time we loaded this screen.
  // Key = name|price|isParcel  ?  value = quantity at load time.
  // Used so KOT only persists/prints items NEWLY added in this session
  // (prevents doubling totals when reopening a running table via eye icon).
  final Map<String, double> _resumedQuantities = {};
  int? _editingQtyIndex;
  final TextEditingController _qtyEditController = TextEditingController();
  final FocusNode _qtyFocusNode = FocusNode();

  String _itemKey(OrderItem i) => '${i.name}|${i.price}|${i.isParcel ? 1 : 0}|${i.note}';

  /// Currently selected table (mutable so cashier can change tables during billing).
  TableItem? _currentTable;

  /// Returns the table only when the current order type is Dine In.
  /// If the user switched to Pickup/Delivery after opening from a table, ignore the table.
  TableItem? get _effectiveTable => _currentOrderType == OrderType.dineIn ? _currentTable : null;

  /// True when the table bill is already printed — show simplified settle panel.
  /// Also true when opened from recent orders with an explicit orderId (pickup/delivery).
  bool get _isSettleMode =>
      (_currentTable != null && _currentTable!.status == TableStatus.printed) ||
      (widget.orderId != null && _currentTable == null);

  @override
  void initState() {
    super.initState();
    debugPrint('BillingScreen initialized at ${DateTime.now()}');
    _currentTable = widget.table;
    _currentOrderType = widget.orderType;
    _showCustomerForm = false;
    // Load the user's Menu Font choice (from Settings → Menu) so the
    // menu grid uses their preferred typeface. Fire-and-forget — the
    // default (app body font) is used until this returns.
    _loadMenuFont();
    // Pre-fill customer details if coming from a captain order
    if (widget.customer != null &&
        (widget.customer!.name.isNotEmpty || widget.customer!.mobile.isNotEmpty)) {
      _customer.name = widget.customer!.name;
      _customer.mobile = widget.customer!.mobile;
      _customer.address = widget.customer!.address;
      _customer.locality = widget.customer!.locality;
      _customerNameController.text = widget.customer!.name;
      _customerMobileController.text = widget.customer!.mobile;
      _customerAddressController.text = widget.customer!.address;
      _customerLocalityController.text = widget.customer!.locality;
      _showCustomerForm = true;
    }
    // Pre-fill order note if passed in (e.g. reopening an existing order)
    if (widget.orderNote != null && widget.orderNote!.isNotEmpty) {
      _orderNote = widget.orderNote!;
    }
    if (widget.resumeItems != null && widget.resumeItems!.isNotEmpty) {
      _orderItems.addAll(widget.resumeItems!);
      for (final it in widget.resumeItems!) {
        _resumedQuantities[_itemKey(it)] = (_resumedQuantities[_itemKey(it)] ?? 0.0) + it.quantity;
      }
    } else if (widget.table != null && widget.table!.status == TableStatus.printed) {
      // Printed table opened without resumeItems — auto-load from DB
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadSettleItems());
    }
    _loadLanguageSetting();
  }

  Future<void> _loadSettleItems() async {
    if (widget.table == null) return;
    final db = await DatabaseHelper.database;
    final orders = await db.query('orders',
      where: "table_id = ? AND (status = 'active' OR status = 'printed')",
      whereArgs: [widget.table!.id]);
    final allItems = <OrderItem>[];
    for (final order in orders) {
      final rows = await db.query('order_items', where: "order_id = ?", whereArgs: [order['id']]);
      for (final i in rows) {
        allItems.add(OrderItem(
          id: i['item_id'] as String,
          name: i['item_name'] as String,
          price: (i['price'] as num).toDouble(),
          quantity: (i['quantity'] as num).toDouble(),
          isParcel: (i['is_parcel'] as int? ?? 0) == 1,
          note: (i['note'] as String?) ?? '',
        ));
      }
    }
    // Restore the discount / delivery charge that was used on the printed
    // bill, so settling does not silently drop them.
    double savedDiscount = 0, savedDelivery = 0;
    for (final order in orders) {
      savedDiscount += asDouble(order['discount']);
      savedDelivery += asDouble(order['delivery_charge']);
    }
    if (!mounted || allItems.isEmpty) return;
    setState(() {
      _orderItems.addAll(allItems);
      for (final it in allItems) {
        _resumedQuantities[_itemKey(it)] = (_resumedQuantities[_itemKey(it)] ?? 0.0) + it.quantity;
      }
      if (savedDiscount > 0 && _discountPercent == 0 && _discountFlat == 0) {
        _discountIsPercent = false;
        _discountFlat = savedDiscount;
        _discountController.text = savedDiscount.toStringAsFixed(savedDiscount % 1 == 0 ? 0 : 2);
      }
      if (savedDelivery > 0 && _deliveryCharge == 0) {
        _deliveryCharge = savedDelivery;
        _deliveryController.text = savedDelivery.toStringAsFixed(savedDelivery % 1 == 0 ? 0 : 2);
      }
    });
  }

  /// Loads the user's Menu Font choice from the settings table and
  /// caches it in [_menuFontFamily] so the menu grid can apply it.
  /// Fire-and-forget: the menu renders immediately with the default
  /// font, then re-renders once the user's choice loads.
  Future<void> _loadMenuFont() async {
    try {
      final db = await DatabaseHelper.database;
      final rows = await db.query('settings', where: "key = 'menu_font'");
      String? family;
      if (rows.isNotEmpty) {
        final key = (rows.first['value'] as String?) ?? 'poppins';
        family = _resolveMenuFontFamily(key);
      }
      if (!mounted) return;
      setState(() => _menuFontFamily = family);
    } catch (_) {
      // Best-effort — leave _menuFontFamily null and use the app default.
    }
  }

  /// Maps the user-facing menu font key to the actual font family name
  /// declared in pubspec.yaml. Keeps the key in the DB stable so a
  /// future font swap doesn't require a migration.
  String? _resolveMenuFontFamily(String key) {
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
        // 'poppins' / 'cascadia' / unknown → app default.
        return null;
    }
  }

  /// Loads the FULL saved order (old + new) for this table into the cart on
  /// demand (View Order button), so the captain/cashier can see and edit
  /// everything. Sets the resumed snapshot so a later KOT only sends the delta.
  Future<void> _loadFullOrderIntoCart() async {
    if (_currentTable == null) { _msg('No table selected'); return; }
    final db = await DatabaseHelper.database;
    final orders = await db.query('orders',
      where: "table_id = ? AND (status = 'active' OR status = 'printed')",
      whereArgs: [_currentTable!.id]);
    final allItems = <OrderItem>[];
    for (final order in orders) {
      final rows = await db.query('order_items', where: "order_id = ?", whereArgs: [order['id']]);
      for (final i in rows) {
        allItems.add(OrderItem(
          id: i['item_id'] as String,
          name: i['item_name'] as String,
          price: (i['price'] as num).toDouble(),
          quantity: (i['quantity'] as num).toDouble(),
          isParcel: (i['is_parcel'] as int? ?? 0) == 1,
          note: (i['note'] as String?) ?? '',
        ));
      }
    }
    if (!mounted) return;
    if (allItems.isEmpty) { _msg('No saved order on this table yet'); return; }
    setState(() {
      _orderItems
        ..clear()
        ..addAll(allItems);
      _resumedQuantities.clear();
      for (final it in allItems) {
        _resumedQuantities[_itemKey(it)] = (_resumedQuantities[_itemKey(it)] ?? 0.0) + it.quantity;
      }
    });
  }

  /// Returns only items (with quantities) newly added in this session.
  /// Used to drive saveOrUpdateOrder + KOT printing so we never re-save existing items.
  List<OrderItem> _deltaItems() {
    if (_resumedQuantities.isEmpty) return List.from(_orderItems);
    final currentQty = <String, double>{};
    final firstByKey = <String, OrderItem>{};
    for (final it in _orderItems) {
      final k = _itemKey(it);
      currentQty[k] = (currentQty[k] ?? 0.0) + it.quantity;
      firstByKey.putIfAbsent(k, () => it);
    }
    final delta = <OrderItem>[];
    currentQty.forEach((k, qty) {
      final original = _resumedQuantities[k] ?? 0.0;
      final diff = qty - original;
      if (diff > 0.001) {
        final src = firstByKey[k]!;
        delta.add(OrderItem(
          id: src.id,
          name: src.name,
          price: src.price,
          quantity: diff,
          isParcel: src.isParcel,
          note: src.note,
        ));
      }
    });
    return delta;
  }

  Future<void> _loadLanguageSetting() async {
    final db = await DatabaseHelper.database;
    try {
      final rows = await db.query('settings');
      bool gstEnabled = false;
      for (final row in rows) {
        final key = row['key'] as String;
        final value = row['value'] as String? ?? '';
        if (key == 'show_gujarati' && mounted) {
          setState(() => _showGujarati = value == '1');
        }
        if (key == 'show_hindi' && mounted) {
          setState(() => _showHindi = value == '1');
        }
        if (key == 'gst_enabled') gstEnabled = value == '1';
        if (key == 'gst_percent' && value.isNotEmpty) {
          final gst = double.tryParse(value);
          if (gst != null && mounted) setState(() { _gstPercent = gst; _gstController.text = value; });
        }
      }
      // If GST is disabled, set to 0
      if (!gstEnabled && mounted) {
        setState(() { _gstPercent = 0; _gstController.text = '0'; });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _busyTimer?.cancel();
    _busyTimer = null;
    _hardTimeoutTimer?.cancel();
    _hardTimeoutTimer = null;
    _searchController.dispose();
    _discountController.dispose();
    _gstController.dispose();
    _deliveryController.dispose();
    _paidController.dispose();
    _qtyEditController.dispose();
    _qtyFocusNode.dispose();
    _customerMobileController.dispose();
    _customerNameController.dispose();
    _customerAddressController.dispose();
    _customerLocalityController.dispose();
    super.dispose();
  }

  void _addItemToOrder(MenuItem item) {
    if (item.hasVariants) {
      _showVariantPicker(item);
    } else {
      setState(() {
        // BUGFIX: use the full key (name+price+parcel+note) so we never
        // accidentally merge two distinct cart lines (e.g. a parcel item
        // with the same menu id as a dine-in item, or two items with
        // different "extra spicy" notes). The previous check was just
        // `o.id == item.id` which would silently combine them and double
        // the wrong quantity.
        final newItem = OrderItem(
          id: item.id,
          name: item.name,
          nameGu: item.nameGu,
          nameHi: item.nameHi,
          price: item.price,
        );
        final newKey = _itemKey(newItem);
        final idx = _orderItems.indexWhere((o) => _itemKey(o) == newKey);
        if (idx >= 0) {
          _orderItems[idx].quantity += 1;
        } else {
          _orderItems.add(newItem);
        }
      });
    }
  }

  void _showVariantPicker(MenuItem item) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        elevation: 16,
        child: Container(
          width: 380,
          padding: EdgeInsets.zero,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header with gradient + item info
              Container(
                padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [AppColors.brandLighter, AppColors.brandLight],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                ),
                child: Row(
                  children: [
                    // Item icon
                    Container(
                      width: 48, height: 48,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(color: AppColors.brand.withValues(alpha: 0.15), blurRadius: 8, offset: const Offset(0, 2)),
                        ],
                      ),
                      child: const Icon(Icons.restaurant_menu, color: AppColors.brand, size: 22),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            // BUGFIX: show the translated name in the variant
                            // picker title when Gujarati/Hindi is on.
                            item.getDisplayName(showGu: _showGujarati, showHi: _showHindi),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                              letterSpacing: 0.2,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${item.variants.length} variants available',
                              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.brand),
                            ),
                          ),
                        ],
                      ),
                    ),
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: InkWell(
                        onTap: () => Navigator.pop(ctx),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
                          child: const Icon(Icons.close, size: 18, color: AppColors.textTertiary),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Variant section header
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 10),
                child: Row(
                  children: [
                    Container(
                      width: 3, height: 14,
                      decoration: BoxDecoration(color: AppColors.brand, borderRadius: BorderRadius.circular(2)),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'CHOOSE YOUR OPTION',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textSecondary, letterSpacing: 1),
                    ),
                  ],
                ),
              ),
              // Variant cards
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Column(
                  children: item.variants.map((variant) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _VariantCard(
                      name: variant.name,
                      price: variant.price,
                      onTap: () {
                        Navigator.pop(ctx);
                        final variantId = '${item.id}_${variant.name.toLowerCase().replaceAll(' ', '_')}';
                        // For UI feedback (snackbar, cart preview) we show
                        // the localized name when Gujarati/Hindi is on.
                        final baseNameLocalized = item.getDisplayName(showGu: _showGujarati, showHi: _showHindi);
                        // BUGFIX: the cart's `name` field is what gets
                        // sent to the server and printed on the KOT and
                        // the bill. KOTs go to the kitchen — they need
                        // the English name. Bills go to the customer —
                        // they need a clear, unambiguous receipt. The
                        // Gujarati / Hindi display in the menu and order
                        // panel is for the cashier and captain only. So
                        // we ALWAYS store the English base name in the
                        // cart, regardless of the show_gujarati /
                        // show_hindi toggle.
                        final baseNameEnglish = item.name; // never localized
                        final variantName = '$baseNameEnglish (${variant.name})';
                        final variantNameLocalized = '$baseNameLocalized (${variant.name})';
                        setState(() {
                          // BUGFIX: same as _addItemToOrder — use _itemKey
                          // for the merge check so different notes/parcel
                          // flags don't get silently combined.
                          final newItem = OrderItem(
                            id: variantId,
                            name: variantName, // ALWAYS English (for KOT/Bill)
                            nameGu: item.nameGu.isNotEmpty ? '${item.nameGu} (${variant.name})' : '',
                            nameHi: item.nameHi.isNotEmpty ? '${item.nameHi} (${variant.name})' : '',
                            price: variant.price,
                          );
                          final newKey = _itemKey(newItem);
                          final idx = _orderItems.indexWhere((o) => _itemKey(o) == newKey);
                          if (idx >= 0) {
                            _orderItems[idx].quantity += 1;
                          } else {
                            _orderItems.add(newItem);
                          }
                        });
                        // BUGFIX: the variant picker used to close silently
                        // after the user tapped a variant — the cashier
                        // couldn't tell whether the tap registered (e.g.
                        // when the half/full option they expected wasn't
                        // there). A 1.5s snackbar confirms exactly which
                        // variant + price landed in the cart, so there's
                        // never any doubt that the add worked. The
                        // snackbar shows the LOCALIZED name so the cashier
                        // gets visual confirmation that matches what they
                        // saw in the picker, but the cart line itself is
                        // always English so the KOT/Bill stay English.
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(
                              'Added: $variantNameLocalized — ₹${variant.price.toStringAsFixed(0)}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                            backgroundColor: AppColors.success,
                            behavior: SnackBarBehavior.floating,
                            duration: const Duration(milliseconds: 1500),
                            margin: const EdgeInsets.all(12),
                          ));
                        }
                      },
                    ),
                  )).toList(),
                ),
              ),
              const SizedBox(height: 12),
              // Footer
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.vertical(bottom: Radius.circular(16)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.info_outline, size: 13, color: AppColors.textTertiary),
                    const SizedBox(width: 6),
                    const Text(
                      'Tap any variant to add to order',
                      style: TextStyle(fontSize: 11, color: AppColors.textTertiary, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _incrementQty(int index) => setState(() => _orderItems[index].quantity += 1);

  /// Removing a line that was already sent to the kitchen / printed on the
  /// bill asks for confirmation, so nothing disappears by a mis-tap.
  Future<void> _confirmRemoveItem(int index) async {
    if (index < 0 || index >= _orderItems.length) return;
    final item = _orderItems[index];
    final saved = _resumedQuantities[_itemKey(item)] ?? 0;
    if (saved > 0) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Text('Remove ${item.name}?', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          content: Text(
            _isSettleMode
                ? 'This item is on the printed bill. After removing, press "Save & Print" to print the updated bill.'
                : 'This item was already sent to the kitchen. It will be removed from the order.',
            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.error, elevation: 0),
              child: const Text('Remove', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() {
      final i = _orderItems.indexOf(item);
      if (i >= 0) _orderItems.removeAt(i);
      _checkedItems.clear();
      _editingQtyIndex = null;
    });
  }

  void _decrementQty(int index) {
    setState(() {
      if (_orderItems[index].quantity > 1) {
        _orderItems[index].quantity -= 1;
      } else {
        _orderItems.removeAt(index);
      }
    });
  }

  void _startQtyEdit(int index) {
    _qtyEditController.text = _fmtQty(_orderItems[index].quantity);
    _qtyEditController.selection = TextSelection(baseOffset: 0, extentOffset: _qtyEditController.text.length);
    setState(() => _editingQtyIndex = index);
    Future.delayed(const Duration(milliseconds: 30), () => _qtyFocusNode.requestFocus());
  }

  void _commitQtyEdit(int index) {
    final val = double.tryParse(_qtyEditController.text.trim());
    setState(() {
      _editingQtyIndex = null;
      if (val != null && val > 0) {
        _orderItems[index].quantity = val;
      }
    });
  }

  String _fmtQty(double q) => q % 1 == 0 ? q.toInt().toString() : q.toString();

  double get _total => _orderItems.fold(0, (sum, item) => sum + item.total);

  double get _discountAmount => _discountIsPercent ? _total * _discountPercent / 100 : _discountFlat;
  double get _subtotalAfterDiscount => _total - _discountAmount;
  double get _gstAmount => _subtotalAfterDiscount * _gstPercent / 100;
  double get _displayTotal => _grandTotal;
  double get _grandTotal => _subtotalAfterDiscount + _gstAmount + _deliveryCharge;
  double get _returnAmount => _customerPaid > _grandTotal ? _customerPaid - _grandTotal : 0;

  @override
  Widget build(BuildContext context) {
    debugPrint('BillingScreen build - isSettleMode=$_isSettleMode');
    return Scaffold(
      body: Stack(
        children: [
          Column(
            children: [
              _buildTopBar(),
              Expanded(
                child: Row(
                  children: [
                    // Left side: search + sidebar + grid
                    Expanded(
                      child: Column(
                        children: [
                          // Search bar (only spans left area)
                          Container(
                            height: 54,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                colors: [AppColors.darkBorder, AppColors.darkSurface],
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                              ),
                              border: Border(bottom: BorderSide(color: AppColors.darkBg, width: 1)),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(8),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(alpha: 0.15),
                                          blurRadius: 4,
                                          offset: const Offset(0, 1),
                                        ),
                                      ],
                                    ),
                                    child: Row(
                                      children: [
                                        const Padding(
                                          padding: EdgeInsets.only(left: 12),
                                          child: Icon(Icons.search_rounded, size: 18, color: AppColors.brandDark),
                                        ),
                                        Expanded(
                                          child: TextField(
                                            controller: _searchController,
                                            onChanged: (val) => setState(() => _searchQuery = val),
                                            decoration: const InputDecoration(
                                              hintText: 'Search menu items...',
                                              hintStyle: TextStyle(fontSize: 13, color: AppColors.textTertiary, fontWeight: FontWeight.w500),
                                              border: InputBorder.none,
                                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                                              isDense: true,
                                            ),
                                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                        if (_searchQuery.isNotEmpty)
                                          Material(
                                            color: Colors.transparent,
                                            child: InkWell(
                                              onTap: () => setState(() { _searchController.clear(); _searchQuery = ''; }),
                                              borderRadius: BorderRadius.circular(12),
                                              child: const Padding(
                                                padding: EdgeInsets.all(8),
                                                child: Icon(Icons.close_rounded, size: 16, color: AppColors.textSecondary),
                                              ),
                                            ),
                                          )
                                        else
                                          const Padding(
                                            padding: EdgeInsets.only(right: 10),
                                            child: Icon(Icons.keyboard_command_key_rounded, size: 14, color: AppColors.textDisabled),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                // Quick "All Items" / "Available Only" toggle
                                Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    onTap: () => setState(() => _showAllItems = !_showAllItems),
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: _showAllItems
                                            ? AppColors.brand
                                            : Colors.white.withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: _showAllItems
                                              ? AppColors.brand
                                              : Colors.white.withValues(alpha: 0.25),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            _showAllItems ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                                            size: 13,
                                            color: _showAllItems ? Colors.white : Colors.white70,
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            _showAllItems ? 'All' : 'Avail.',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                              color: _showAllItems ? Colors.white : Colors.white70,
                                              letterSpacing: 0.3,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Sidebar + Menu grid
                          Expanded(
                            child: Row(
                              children: [
                                _buildCategorySidebar(),
                                Expanded(child: _buildMenuGrid()),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Right: Order panel
                    SizedBox(width: 780, child: _buildOrderPanel()),
                  ],
                ),
              ),
            ],
          ),
          // Sidebar overlay
          if (_showSidebar) ...[
            GestureDetector(
              onTap: () => setState(() => _showSidebar = false),
              child: Container(color: Colors.black38),
            ),
            AppSidebar(onClose: () => setState(() => _showSidebar = false)),
          ],
        ],
      ),
    );
  }

  // ─── TOP BAR (same as home) ───
  Widget _buildTopBar() {
    return TopNavBar(
      activePanel: _showSidebar ? 'sidebar' : null,
      onMenuTap: () => setState(() => _showSidebar = !_showSidebar),
      onNewOrder: () => Navigator.pop(context),
      onOrdersTap: () => Navigator.pop(context, 'openOrders'),
      onRecentTap: () => Navigator.pop(context, 'openRecent'),
      onHoldTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HoldOrdersScreen())),
    );
  }

  // ─── CATEGORY SIDEBAR (dark theme with icons + counts) ───
  Widget _buildCategorySidebar() {
    final categories = context.watch<MenuProvider>().categories;
    return Container(
      width: 200,
      decoration: const BoxDecoration(
        color: AppColors.darkSurface,
        border: Border(right: BorderSide(color: AppColors.darkBg)),
      ),
      child: Column(
        children: [
          // Sidebar header
          Container(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.darkBorder, width: 1)),
              gradient: LinearGradient(
                colors: [AppColors.darkBorder, AppColors.darkSurface],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: AppColors.brand.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Icon(Icons.category_rounded, size: 16, color: AppColors.brand),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Menu',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.brand,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${categories.length}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Search hint (small)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Row(
              children: [
                const Icon(Icons.touch_app_rounded, size: 12, color: AppColors.textTertiary),
                const SizedBox(width: 5),
                Text(
                  'Tap a category',
                  style: TextStyle(
                    fontSize: 10,
                    color: Colors.grey.shade500,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                ),
              ],
            ),
          ),
          // Category list
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
              itemCount: categories.length,
              itemBuilder: (context, index) {
                final isSelected = index == _selectedCategoryIndex;
                final cat = categories[index];
                final iconData = _categoryIcon(cat.name);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => setState(() => _selectedCategoryIndex = index),
                      borderRadius: BorderRadius.circular(8),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
                        decoration: BoxDecoration(
                          gradient: isSelected
                              ? const LinearGradient(
                                  colors: [AppColors.brand, AppColors.brandDark],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                )
                              : null,
                          color: isSelected ? null : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: isSelected
                              ? [
                                  BoxShadow(
                                    color: AppColors.brand.withValues(alpha: 0.4),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ]
                              : null,
                        ),
                        child: Row(
                          children: [
                            // Icon chip
                            Container(
                              width: 32,
                              height: 32,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? Colors.white.withValues(alpha: 0.22)
                                    : AppColors.darkBorder,
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: Icon(
                                iconData,
                                size: 17,
                                color: isSelected ? Colors.white : AppColors.textDisabled,
                              ),
                            ),
                            const SizedBox(width: 10),
                            // Name — use the cashier's language toggle
                            // so Gujarati / Hindi show if the user
                            // picked them in Settings → Menu. Falls
                            // back to English when no translation
                            // exists.
                            Expanded(
                              child: Text(
                                cat.getDisplayName(showGu: _showGujarati, showHi: _showHindi),
                                style: TextStyle(
                                  color: isSelected ? Colors.white : AppColors.textDisabled,
                                  fontSize: 13,
                                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                                  letterSpacing: 0.1,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            // Item count badge
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? Colors.white.withValues(alpha: 0.25)
                                    : AppColors.darkBg,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${cat.items.length}',
                                style: TextStyle(
                                  color: isSelected ? Colors.white : AppColors.textTertiary,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Map category name to a Material icon. Falls back to a generic
  /// restaurant icon when no match is found.
  IconData _categoryIcon(String name) {
    final n = name.toLowerCase().trim();
    if (n.contains('start') || n.contains('snack') || n.contains('appet')) return Icons.local_dining_rounded;
    if (n.contains('main') || n.contains('curry') || n.contains('sabzi')) return Icons.restaurant_menu_rounded;
    if (n.contains('bread') || n.contains('roti') || n.contains('naan') || n.contains('paratha')) return Icons.bakery_dining_rounded;
    if (n.contains('rice') || n.contains('biryani') || n.contains('pulao')) return Icons.rice_bowl_rounded;
    if (n.contains('drink') || n.contains('beverage') || n.contains('juice') || n.contains('shake') || n.contains('tea') || n.contains('coffee')) return Icons.local_drink_rounded;
    if (n.contains('dessert') || n.contains('sweet') || n.contains('mithai') || n.contains('ice')) return Icons.icecream_rounded;
    if (n.contains('salad') || n.contains('raita')) return Icons.eco_rounded;
    if (n.contains('chinese') || n.contains('noodle') || n.contains('manchurian')) return Icons.ramen_dining_rounded;
    if (n.contains('pizza') || n.contains('pasta') || n.contains('italian')) return Icons.local_pizza_rounded;
    if (n.contains('burger') || n.contains('sandwich') || n.contains('wrap')) return Icons.lunch_dining_rounded;
    if (n.contains('south') || n.contains('dosa') || n.contains('idli')) return Icons.dinner_dining_rounded;
    if (n.contains('combo') || n.contains('meal') || n.contains('thali')) return Icons.set_meal_rounded;
    if (n.contains('side') || n.contains('extra') || n.contains('add')) return Icons.add_circle_outline_rounded;
    if (n.contains('special') || n.contains('chef')) return Icons.star_rounded;
    return Icons.restaurant_rounded;
  }

  // ─── MENU GRID ───
  Widget _buildMenuGrid() {
    final categories = context.watch<MenuProvider>().categories;
    if (categories.isEmpty) {
      return Container(
        color: AppColors.bg,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppColors.brandLight, AppColors.surface],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.brandDark.withValues(alpha: 0.18),
                        blurRadius: 20,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: const Icon(Icons.restaurant_menu_rounded, size: 56, color: AppColors.brandDark),
                ),
                const SizedBox(height: 20),
                const Text(
                  'No Menu Items',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Go to Settings ? Menu to add items or import CSV',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppColors.textTertiary, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final safeIndex = _selectedCategoryIndex < categories.length ? _selectedCategoryIndex : 0;
    final category = categories[safeIndex];
    List<MenuItem> items = category.items;
    if (_searchQuery.isNotEmpty) {
      items = [];
      for (final cat in categories) {
        items.addAll(cat.items.where((i) => i.name.toLowerCase().contains(_searchQuery.toLowerCase())));
      }
    }
    // When the "Available only" toggle is on, hide unavailable items entirely
    // (instead of just greying them out with the "OUT" overlay).
    if (!_showAllItems) {
      items = items.where((i) => i.isAvailable).toList();
    }
    if (items.isEmpty) {
      return Container(
        color: AppColors.bg,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.divider,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.search_off_rounded, size: 44, color: AppColors.textTertiary),
                ),
                const SizedBox(height: 14),
                Text(
                  _searchQuery.isNotEmpty
                      ? 'No items match "${_searchQuery}"'
                      : (_showAllItems ? 'No items in this category' : 'All items in this category are unavailable'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                ),
                if (_searchQuery.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => setState(() { _searchController.clear(); _searchQuery = ''; }),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.brandDark,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'Clear search',
                          style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      color: AppColors.bg,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return GridView.builder(
            padding: const EdgeInsets.all(8),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 240,
              mainAxisExtent: 76,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              // Count how many of this item are already in the current order
              final inCartQty = _orderItems
                  .where((o) => o.id == item.id && !o.isParcel)
                  .fold<double>(0, (s, i) => s + i.quantity)
                  .toInt();
              return MenuItemCard(
                // BUGFIX: when Gujarati/Hindi is on, the card should show
                // ONLY the translated name (not English with Gujarati below).
                // The user wants the menu to look like a pure Gujarati menu
                // when the toggle is on. secondaryName stays for cases like
                // _useLocalLanguage (the manual local override) where the
                // translated name is the only thing we have to show.
                name: item.getDisplayName(showGu: _showGujarati, showHi: _showHindi),
                secondaryName: null,
                price: item.effectivePrice,
                hasVariants: item.hasVariants,
                isVeg: item.isVeg,
                isAvailable: item.isAvailable,
                inCartQuantity: inCartQty,
                // Apply the user's Menu Font choice (Settings → Menu).
                // null = app default (Poppins).
                fontFamily: _menuFontFamily,
                onTap: () => _addItemToOrder(item),
              );
            },
          );
        },
      ),
    );
  }

  // ─── ORDER PANEL ───
  Widget _buildOrderPanel() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(left: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        children: [
          _buildOrderTypeTabs(),
          _buildOrderHeader(),
          _buildItemsHeader(),
          Expanded(child: _buildItemsList()),
          _buildTotalBar(),
          if (_isSettleMode)
            _buildSettlePanel()
          else ...[
            _buildPaymentBar(),
            _buildActionButtons(),
          ],
        ],
      ),
    );
  }

  Widget _buildOrderTypeTabs() {
    return Container(
      height: 50,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppColors.border, width: 1)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          _tab('Dine In', Icons.restaurant_rounded, OrderType.dineIn, AppColors.brand),
          const SizedBox(width: 8),
          _tab('Delivery', Icons.delivery_dining_rounded, OrderType.delivery, AppColors.brandDark),
          const SizedBox(width: 8),
          _tab('Pick Up', Icons.shopping_bag_rounded, OrderType.pickUp, AppColors.warning),
        ],
      ),
    );
  }

  Widget _tab(String label, IconData icon, OrderType type, Color activeColor) {
    final isActive = _currentOrderType == type;
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => setState(() {
            _currentOrderType = type;
            _showCustomerForm = false;
          }),
          borderRadius: BorderRadius.circular(8),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              gradient: isActive
                  ? LinearGradient(
                      colors: [activeColor, activeColor.withValues(alpha: 0.85)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : const LinearGradient(colors: [Colors.transparent, Colors.transparent]),
              borderRadius: BorderRadius.circular(8),
              boxShadow: isActive
                  ? [
                      BoxShadow(
                        color: activeColor.withValues(alpha: 0.3),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: isActive ? Colors.white : AppColors.textTertiary),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: isActive ? Colors.white : AppColors.textSecondary,
                      fontSize: 13,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOrderHeader() {
    if (_showCustomerForm) return _buildCustomerForm();
    final isDineIn = _currentOrderType == OrderType.dineIn;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Row(
        children: [
          // Table number - only for dine in
          if (isDineIn && _currentTable != null)
            InkWell(
              onTap: _showChangeTableDialog,
              borderRadius: BorderRadius.circular(4),
              child: Container(
                width: 40, height: 40,
                decoration: BoxDecoration(border: Border.all(color: AppColors.textDisabled), borderRadius: BorderRadius.circular(4)),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.table_bar_outlined, size: 16, color: AppColors.textSecondary),
                    Text(_currentTable!.label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.info)),
                  ],
                ),
              ),
            ),
          // Select Table button — only when dine in & no table
          if (isDineIn && _currentTable == null)
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: InkWell(
                onTap: _showSelectTableDialog,
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppColors.brandLight,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppColors.brand),
                  ),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.table_bar_outlined, size: 14, color: AppColors.brand),
                    SizedBox(width: 6),
                    Text('Select Table', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.brand)),
                  ]),
                ),
              ),
            ),
          if (isDineIn) const SizedBox(width: 6),
          // Customer details
          _hIconTap(Icons.person_outline, () => _showCustomerInfoDialog()),
          // Number of guests - only for dine in
          if (isDineIn) _hIconTap(Icons.people_alt_outlined, () => _showGuestsDialog()),
          // Order note (with badge if note saved)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                _hIconTap(Icons.edit_note_outlined, () => _showOrderNoteDialog()),
                if (_orderNote.isNotEmpty)
                  Positioned(
                    top: 2, right: 2,
                    child: Container(
                      width: 8, height: 8,
                      decoration: BoxDecoration(
                        color: AppColors.warningDark,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // Merge bill - only for dine in
          if (isDineIn) _hIconTap(Icons.merge_outlined, () => _showMergeBillDialog()),
          // View full order (old + new) - only on a DIRECT table click
          // (hidden when opened via the eye icon, which already loads everything)
          if (isDineIn && _currentTable != null && _currentTable!.status != TableStatus.blank && widget.resumeItems == null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: InkWell(
                  onTap: _loadFullOrderIntoCart,
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    decoration: BoxDecoration(
                      color: AppColors.infoLight,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: AppColors.info),
                    ),
                    child: const Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.visibility_outlined, size: 14, color: AppColors.info),
                      SizedBox(width: 5),
                      Text('View Order', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.info)),
                    ]),
                  ),
                ),
              ),
            ),
          const Spacer(),
          // Section/type label
          if (isDineIn && _currentTable != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(color: AppColors.warning, borderRadius: BorderRadius.circular(4)),
              child: Text(_currentTable!.section, style: const TextStyle(color: Colors.black87, fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          if (!isDineIn)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: _currentOrderType == OrderType.pickUp ? AppColors.warning : AppColors.brandDark,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(_currentOrderType == OrderType.pickUp ? 'Pick Up' : 'Delivery',
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
            ),
        ],
      ),
    );
  }

  Widget _hIconTap(IconData icon, VoidCallback onTap) {
    return _HeaderIconButton(icon: icon, onTap: onTap);
  }

  void _showChangeTableDialog() {
    final tableProvider = context.read<TableProvider>();
    final allTables = <Map<String, dynamic>>[];
    for (final sec in tableProvider.sections) {
      for (final t in sec.tables) {
        if (t.status == TableStatus.blank && t.id != _currentTable?.id) {
          allTables.add({'id': t.id, 'label': t.label, 'section': sec.name});
        }
      }
    }
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Row(children: [
        const Icon(Icons.swap_horiz, size: 20, color: AppColors.info),
        const SizedBox(width: 10),
        Text('Change Table (Current: ${_currentTable?.label ?? "-"})', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
      ]),
      content: SizedBox(width: 320, child: allTables.isEmpty
        ? const Text('No empty tables available', style: TextStyle(fontSize: 13, color: AppColors.textTertiary))
        : SizedBox(height: 200, child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, childAspectRatio: 1.2, crossAxisSpacing: 8, mainAxisSpacing: 8),
            itemCount: allTables.length,
            itemBuilder: (ctx, i) {
              final t = allTables[i];
              return InkWell(
                onTap: () async {
                  Navigator.pop(ctx);
                  final oldTable = _currentTable;
                  final newTable = TableItem(id: t['id'], label: t['label'], section: t['section']);
                  
                  if (oldTable != null) {
                    final db = await DatabaseHelper.database;
                    // Check if an active/printed order already exists in SQLite for the old table
                    final existingOrders = await db.query(
                      'orders',
                      where: "table_id = ? AND (status = 'active' OR status = 'printed')",
                      whereArgs: [oldTable.id],
                    );

                    if (existingOrders.isNotEmpty) {
                      final srcItems = await db.rawQuery('''
                        SELECT oi.price, oi.quantity
                        FROM order_items oi
                        JOIN orders o ON o.id = oi.order_id
                        WHERE o.table_id = ? AND (o.status = 'active' OR o.status = 'printed')
                      ''', [oldTable.id]);
                      double newTotal = 0;
                      double newCount = 0;
                      for (final item in srcItems) {
                        final p = (item['price'] as num).toDouble();
                        final q = (item['quantity'] as num).toDouble();
                        newTotal += p * q;
                        newCount += q;
                      }

                      await db.update('orders',
                        {'table_id': t['id'], 'table_label': t['label'], 'updated_at': DateTime.now().toIso8601String()},
                        where: "table_id = ? AND (status = 'active' OR status = 'printed')", whereArgs: [oldTable.id]);

                      final oldTableStatus = oldTable.status == TableStatus.blank ? TableStatus.runningKOT : oldTable.status;
                      await db.update('tables', {
                        'status': oldTableStatus.name,
                        'item_count': newCount,
                        'amount': newTotal,
                        'kot_time': oldTable.kotTime ?? DateTime.now().toIso8601String(),
                      }, where: "id = ?", whereArgs: [t['id']]);

                      await db.update('tables', {
                        'status': 'blank', 'item_count': 0, 'amount': 0, 'kot_time': null,
                      }, where: "id = ?", whereArgs: [oldTable.id]);
                    }
                  }

                  if (mounted) {
                    setState(() {
                      _currentTable = newTable;
                    });
                    context.read<TableProvider>().loadTables();
                    context.read<OrderProvider>().loadOrders();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Switched to table ${t['label']}'),
                        backgroundColor: AppColors.success,
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  }
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(t['label'], style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    Text(t['section'], style: const TextStyle(fontSize: 9, color: AppColors.textTertiary)),
                  ]),
                ),
              );
            },
          )),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel'))],
    ));
  }

  void _showSelectTableDialog() {
    final tableProvider = context.read<TableProvider>();
    final allTables = <Map<String, dynamic>>[];
    for (final sec in tableProvider.sections) {
      for (final t in sec.tables) {
        if (t.status == TableStatus.blank) {
          allTables.add({'id': t.id, 'label': t.label, 'section': sec.name});
        }
      }
    }
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Row(children: [
          Icon(Icons.table_bar_outlined, size: 20, color: AppColors.brand),
          SizedBox(width: 10),
          Text('Select Table', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ]),
        content: SizedBox(
          width: 360,
          child: allTables.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.info_outline, size: 32, color: AppColors.textDisabled),
                    SizedBox(height: 8),
                    Text('No empty tables available', style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
                    SizedBox(height: 4),
                    Text('Add tables from Home ? "Add Table"', style: TextStyle(fontSize: 11, color: AppColors.textDisabled)),
                  ]),
                )
              : SizedBox(
                  height: 280,
                  child: GridView.builder(
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4, childAspectRatio: 1.1, crossAxisSpacing: 8, mainAxisSpacing: 8,
                    ),
                    itemCount: allTables.length,
                    itemBuilder: (ctx, i) {
                      final t = allTables[i];
                      return MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: InkWell(
                          onTap: () {
                            Navigator.pop(ctx);
                            setState(() {
                              _currentTable = TableItem(id: t['id'], label: t['label'], section: t['section']);
                            });
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(t['label'], style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                                const SizedBox(height: 2),
                                Text(t['section'], style: const TextStyle(fontSize: 9, color: AppColors.textTertiary)),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel'))],
      ),
    );
  }

  void _showCustomerInfoDialog() {
    setState(() => _showCustomerForm = !_showCustomerForm);
  }

  void _showGuestsDialog() {
    final guestC = TextEditingController();
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: const Text('Number of Guests', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      content: TextField(controller: guestC, keyboardType: TextInputType.number, autofocus: true,
        decoration: InputDecoration(hintText: 'Enter number of guests', border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)), prefixIcon: const Icon(Icons.people_outline))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ElevatedButton(onPressed: () { Navigator.pop(ctx); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Guests: ${guestC.text}'), behavior: SnackBarBehavior.floating)); },
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark), child: const Text('Save', style: TextStyle(color: Colors.white))),
      ],
    ));
  }

  void _showOrderNoteDialog() {
    final noteC = TextEditingController(text: _orderNote);
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Row(children: [
        const Icon(Icons.edit_note_outlined, size: 20, color: AppColors.brandDark),
        const SizedBox(width: 10),
        const Text('Order Note', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const Spacer(),
        if (_orderNote.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: AppColors.warningLighter, borderRadius: BorderRadius.circular(10)),
            child: const Text('SAVED', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: AppColors.warningDark)),
          ),
      ]),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('This note will print at the bottom of every KOT sent for this order.', style: TextStyle(fontSize: 11, color: AppColors.textTertiary)),
            const SizedBox(height: 12),
            TextField(
              controller: noteC,
              maxLines: 4,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'e.g. Less spicy, no onion, table near window...',
                hintStyle: const TextStyle(fontSize: 12, color: AppColors.textDisabled),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                contentPadding: const EdgeInsets.all(12),
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (_orderNote.isNotEmpty)
          TextButton(
            onPressed: () {
              setState(() => _orderNote = '');
              Navigator.pop(ctx);
              _msg('Note cleared');
            },
            child: const Text('Clear', style: TextStyle(color: AppColors.brandDark)),
          ),
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () {
            setState(() => _orderNote = noteC.text.trim());
            Navigator.pop(ctx);
            _msg(_orderNote.isEmpty ? 'Note cleared' : 'Order note saved');
          },
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark),
          child: const Text('Save', style: TextStyle(color: Colors.white)),
        ),
      ],
    ));
  }

  void _printCurrentOrder() async {
    if (_orderItems.isEmpty) { _msg('No items to print'); return; }
    final orderProvider = context.read<OrderProvider>();
    final printService = PrintService();
    final table = _effectiveTable;
    int billNumber;
    if (table != null) {
      billNumber = await orderProvider.getBillNumberForTable(table.id);
    } else {
      billNumber = orderProvider.currentBillCounter;
    }
    final printed = await printService.printBill(
      orderType: _currentOrderType.name,
      tableLabel: table?.label,
      customerName: _showCustomerForm ? _customer.name : null,
      customerMobile: _showCustomerForm ? _customer.mobile : null,
      billNumber: billNumber,
      items: _orderItems.map((i) => {'name': i.name, 'quantity': i.quantity, 'price': i.price}).toList(),
      subtotal: _total,
      discount: _discountAmount,
      gst: _gstAmount,
      deliveryCharge: _deliveryCharge,
      grandTotal: _grandTotal,
    );
    if (!mounted) return;
    _msg(printed ? 'Bill sent to printer' : 'Printer not configured. Go to Settings ? Printer');
  }

  void _showMergeBillDialog() {
    if (_currentTable == null) return;
    final tableProvider = context.read<TableProvider>();
    // Get other active tables (not current one)
    final activeTables = <Map<String, dynamic>>[];
    for (final sec in tableProvider.sections) {
      for (final t in sec.tables) {
        if (t.id != _currentTable!.id && t.status != TableStatus.blank) {
          activeTables.add({'id': t.id, 'label': t.label, 'section': sec.name, 'amount': t.amount});
        }
      }
    }

    if (activeTables.isEmpty) {
      _msg('No other active tables to merge');
      return;
    }

    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Row(children: [
        const Icon(Icons.merge, size: 20, color: AppColors.info),
        const SizedBox(width: 10),
        Text('Merge Bill into ${_currentTable!.label}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
      ]),
      content: SizedBox(width: 320, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Select table to merge into this bill:', style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
        const SizedBox(height: 14),
        SizedBox(height: 200, child: ListView.builder(
          itemCount: activeTables.length,
          itemBuilder: (ctx, i) {
            final t = activeTables[i];
            return InkWell(
              onTap: () async {
                Navigator.pop(ctx);
                await _mergeTables(t['id'], t['label']);
              },
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
                child: Row(children: [
                  Container(width: 36, height: 36, decoration: BoxDecoration(color: AppColors.warningLighter, borderRadius: BorderRadius.circular(8)),
                    child: Center(child: Text(t['label'], style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)))),
                  const SizedBox(width: 12),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Table ${t['label']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    Text(t['section'], style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                  ]),
                  const Spacer(),
                  RupeeAmount(
                    amount: (t['amount'] as double).toStringAsFixed(0),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.success,
                  ),
                ]),
              ),
            );
          },
        )),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel'))],
    ));
  }

  Future<void> _mergeTables(String fromTableId, String fromLabel) async {
    final db = await DatabaseHelper.database;
    final currentTableId = _currentTable!.id;

    // Get items from the other table's order
    final otherOrder = await db.query('orders', where: "table_id = ? AND status = 'active'", whereArgs: [fromTableId]);
    if (otherOrder.isEmpty) { _msg('No active order on that table'); return; }

    final otherOrderId = otherOrder.first['id'] as String;
    final otherItems = await db.query('order_items', where: "order_id = ?", whereArgs: [otherOrderId]);

    // Move items to current table's order
    final currentOrder = await db.query('orders', where: "table_id = ? AND status = 'active'", whereArgs: [currentTableId]);
    if (currentOrder.isEmpty) { _msg('No active order on current table'); return; }
    final currentOrderId = currentOrder.first['id'] as String;

    for (final item in otherItems) {
      await db.insert('order_items', {
        'order_id': currentOrderId,
        'item_id': item['item_id'],
        'item_name': item['item_name'],
        'price': item['price'],
        'quantity': item['quantity'],
        'is_parcel': item['is_parcel'] ?? 0,
        'note': item['note'] ?? '',
      });
    }

    // Update current order total
    final allItems = await db.query('order_items', where: "order_id = ?", whereArgs: [currentOrderId]);
    final newTotal = allItems.fold<double>(0, (s, i) => s + ((i['price'] as num) * (i['quantity'] as num)));
    await db.update('orders', {'total': newTotal, 'updated_at': DateTime.now().toIso8601String()}, where: "id = ?", whereArgs: [currentOrderId]);

    // Delete other order and clear that table
    await db.delete('order_items', where: "order_id = ?", whereArgs: [otherOrderId]);
    await db.delete('orders', where: "id = ?", whereArgs: [otherOrderId]);
    await db.update('tables', {'status': 'blank', 'item_count': 0, 'amount': 0, 'kot_time': null}, where: "id = ?", whereArgs: [fromTableId]);

    // Update current table amount
    final totalItems = allItems.fold<double>(0, (s, i) => s + (i['quantity'] as num).toDouble()).round();
    await db.update('tables', {'amount': newTotal, 'item_count': totalItems}, where: "id = ?", whereArgs: [currentTableId]);

    // Reload items in billing
    setState(() {
      _orderItems.clear();
      for (final item in allItems) {
        _orderItems.add(OrderItem(id: item['item_id'] as String, name: item['item_name'] as String, price: (item['price'] as num).toDouble(), quantity: (item['quantity'] as num).toDouble()));
      }
    });

    _msg('Merged table $fromLabel into ${_currentTable!.label}');
  }

  Widget _buildCustomerForm() {
    final isDineIn = _currentOrderType == OrderType.dineIn;
    final isDelivery = _currentOrderType == OrderType.delivery;
    final isPickUp = _currentOrderType == OrderType.pickUp;

    // Tag info based on order type
    final tagLabel = isDineIn
        ? (_currentTable?.section ?? 'Dine In')
        : isPickUp ? 'Pick Up' : 'Delivery';
    final tagColor = isDineIn
        ? AppColors.warning
        : isPickUp ? AppColors.warningDark : AppColors.brandDark;
    final tagTextColor = isDineIn ? Colors.black87 : Colors.white;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Column(
        children: [
          // Same header icons as dine-in
          Row(
            children: [
              _hIconTap(Icons.person_outline, () => setState(() => _showCustomerForm = false)),
              _hIconTap(Icons.edit_note_outlined, () => _showOrderNoteDialog()),
              _hIconTap(Icons.print_outlined, () => _printCurrentOrder()),
              const Spacer(),
              if (isDineIn) _hIconTap(Icons.people_alt_outlined, () => _showGuestsDialog()),
              _hIconTap(Icons.delete_outline, () => setState(() {
                _customer.mobile = '';
                _customer.name = '';
                _customer.address = '';
                _customer.locality = '';
                _showCustomerForm = false;
              })),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: tagColor,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  tagLabel,
                  style: TextStyle(color: tagTextColor, fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Form fields - mobile and name always shown
          _formRow('Mobile:', 'Mobile No.', Icons.phone_outlined, (v) => _customer.mobile = v, controller: _customerMobileController),
          _formRow('Name:', 'Customer Name', Icons.person_outline, (v) => _customer.name = v, controller: _customerNameController),
          // Address & locality only for delivery
          if (isDelivery) ...[
            _formRow('Add:', 'Delivery Address', Icons.location_on_outlined, (v) => _customer.address = v, controller: _customerAddressController),
            _formRow('Locality:', 'Area / Locality', Icons.map_outlined, (v) => _customer.locality = v, controller: _customerLocalityController),
          ],
        ],
      ),
    );
  }

  Widget _formRow(String label, String hint, IconData icon, ValueChanged<String> onChanged, {TextEditingController? controller}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(width: 65, child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary))),
          Expanded(
            child: Container(
              height: 34,
              decoration: BoxDecoration(color: AppColors.surfaceAlt, border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(6)),
              child: TextField(
                controller: controller,
                onChanged: onChanged,
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: const TextStyle(fontSize: 12, color: AppColors.textDisabled),
                  prefixIcon: Icon(icon, size: 16, color: AppColors.textTertiary),
                  prefixIconConstraints: const BoxConstraints(minWidth: 34),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                  isDense: true,
                ),
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --- ITEMS HEADER & LIST ---
  Widget _buildItemsHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [AppColors.surfaceAlt, AppColors.surface],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        border: Border(bottom: BorderSide(color: AppColors.border, width: 1)),
      ),
      child: Row(
        children: [
          const Expanded(
            child: Text('ITEM', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppColors.textTertiary, letterSpacing: 0.9)),
          ),
          Container(
            width: 110,
            alignment: Alignment.center,
            child: const Text('QTY', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppColors.textTertiary, letterSpacing: 0.9)),
          ),
          Container(
            width: 70,
            alignment: Alignment.centerRight,
            child: const Text('AMOUNT', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppColors.textTertiary, letterSpacing: 0.9)),
          ),
          const SizedBox(width: 30),
        ],
      ),
    );
  }

  Widget _buildItemsList() {
    if (_orderItems.isEmpty) {
      return SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.restaurant_menu, size: 48, color: Colors.grey.shade300),
                const SizedBox(height: 10),
                const Text('No Item Selected', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                const SizedBox(height: 4),
                const Text('Please Select Item from Left Menu', style: TextStyle(fontSize: 11, color: AppColors.textTertiary)),
              ],
            ),
          ),
        ),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: _orderItems.length,
      itemBuilder: (context, index) {
        final item = _orderItems[index];
        final isEditing = _editingQtyIndex == index;
        return _OrderItemRow(
          item: item,
          index: index,
          isEditing: isEditing,
          // Items can be added / reduced / removed at any stage, also after
          // the bill was printed (the bill is then re-printed).
          isSettleMode: false,
          // BUGFIX: pass language toggles so the row can render Gujarati
          // when the user has it enabled. The state can't see the parent's
          // private fields otherwise.
          showGujarati: _showGujarati,
          showHindi: _showHindi,
          qtyController: _qtyEditController,
          focusNode: _qtyFocusNode,
          onStartEdit: () => _startQtyEdit(index),
          onCommitEdit: () => _commitQtyEdit(index),
          onDecrement: () => _decrementQty(index),
          onIncrement: () => _incrementQty(index),
          onDelete: () => _confirmRemoveItem(index),
          onToggleParcel: () => setState(() => item.isParcel = !item.isParcel),
          noteChipBuilder: () => _noteChip(item),
        );
      },
    );
  }

  // --- _OrderItemRow - modernized order line (stateful for hover/animation) ---
  // (Implementation appended at end of file)

  // ─── TOTAL, PAYMENT, ACTIONS ───
  Widget _buildTotalBar() {
    return Column(
      children: [
        // Expandable charges section
        if (_showMoreCharges)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: SingleChildScrollView(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  border: const Border(top: BorderSide(color: AppColors.divider)),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 4, offset: const Offset(0, -2))],
                ),
                child: Column(
              children: [
                // Subtotal row
                _chargeDisplayRow('Subtotal', '\u20B9${_total.toStringAsFixed(2)}', null),
                const SizedBox(height: 10),
                // Discount with % / ? toggle
                Row(children: [
                  const SizedBox(width: 70, child: Text('Discount', style: TextStyle(fontSize: 12, color: AppColors.textSecondary))),
                  // Toggle % or ?
                  Container(
                    decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(6)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      InkWell(
                        onTap: () => setState(() => _discountIsPercent = true),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: _discountIsPercent ? AppColors.brandDark : Colors.transparent, borderRadius: BorderRadius.circular(5)),
                          child: Text('%', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _discountIsPercent ? Colors.white : AppColors.textTertiary)),
                        ),
                      ),
                      InkWell(
                        onTap: () => setState(() => _discountIsPercent = false),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: !_discountIsPercent ? AppColors.brandDark : Colors.transparent, borderRadius: BorderRadius.circular(5)),
                          child: RupeeIcon(size: 12, color: !_discountIsPercent ? Colors.white : AppColors.textTertiary),
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(width: 60, height: 28, child: TextField(
                    controller: _discountController,
                    keyboardType: TextInputType.number,
                    onChanged: (v) => setState(() {
                      if (_discountIsPercent) { _discountPercent = double.tryParse(v) ?? 0; }
                      else { _discountFlat = double.tryParse(v) ?? 0; }
                    }),
                    decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                    style: const TextStyle(fontSize: 12), textAlign: TextAlign.center,
                  )),
                  const Spacer(),
                  RupeeAmount(
                    amount: _discountAmount.toStringAsFixed(2),
                    prefix: '- ',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.brandDark,
                  ),
                ]),
                const SizedBox(height: 10),
                // GST
                _chargeInputRow('GST', '%', _gstController, (v) => setState(() => _gstPercent = double.tryParse(v) ?? 0),
                  '+ \u20B9${_gstAmount.toStringAsFixed(2)}', AppColors.success),
                const SizedBox(height: 10),
                // Delivery
                _chargeInputRow('Delivery', '', _deliveryController, (v) => setState(() => _deliveryCharge = double.tryParse(v) ?? 0),
                  '+ \u20B9${_deliveryCharge.toStringAsFixed(2)}', AppColors.textSecondary,
                  suffixWidget: const RupeeIcon(size: 10, color: AppColors.textTertiary)),
                const SizedBox(height: 12),
                // Divider
                Container(height: 1, color: AppColors.border),
                const SizedBox(height: 12),
                // Customer paid
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(color: AppColors.bgAlt, borderRadius: BorderRadius.circular(6)),
                      child: const RupeeAmount(amount: '', prefix: 'Paid ', fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 90,
                      height: 34,
                      child: TextField(
                        controller: _paidController,
                        keyboardType: TextInputType.number,
                        onChanged: (v) => setState(() => _customerPaid = double.tryParse(v) ?? 0),
                        decoration: InputDecoration(
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.border)),
                          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.success, width: 1.5)),
                          isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), hintText: '0',
                        ),
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const Spacer(),
                    if (_returnAmount > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(colors: [AppColors.successLight, AppColors.successLight]),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.arrow_back, size: 12, color: AppColors.success),
                          const SizedBox(width: 4),
                          RupeeAmount(
                            amount: _returnAmount.toStringAsFixed(2),
                            prefix: 'Return: ',
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.success,
                          ),
                        ]),
                      ),
                  ],
                ),
              ],
            ),
          ),
            ),
          ),
        // Arrow centered above total
        Center(
          child: InkWell(
            onTap: () => setState(() => _showMoreCharges = !_showMoreCharges),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.divider,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(_showMoreCharges ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up, size: 18, color: AppColors.textSecondary),
            ),
          ),
        ),
        // Total row — gradient header, prominent total
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [AppColors.brandLight, AppColors.surface],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            border: Border(top: BorderSide(color: AppColors.brandLighter, width: 1.5)),
          ),
          child: Row(
            children: [
              // Split button — modernized
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: _orderItems.isEmpty ? null : () => _showSplitBillDialog(),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                      gradient: _orderItems.isEmpty
                          ? const LinearGradient(colors: [AppColors.border, AppColors.textDisabled])
                          : const LinearGradient(colors: [AppColors.brand, AppColors.brandDark]),
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: _orderItems.isEmpty
                          ? null
                          : [
                              BoxShadow(
                                color: AppColors.brandDark.withValues(alpha: 0.3),
                                blurRadius: 5,
                                offset: const Offset(0, 2),
                              ),
                            ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Icon(Icons.call_split_rounded, size: 14, color: Colors.white),
                        SizedBox(width: 5),
                        Text('Split', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.3)),
                      ],
                    ),
                  ),
                ),
              ),
              const Spacer(),
              // Item count chip
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.warningLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${_orderItems.length} item${_orderItems.length == 1 ? '' : 's'}',
                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppColors.warningDark),
                ),
              ),
              const SizedBox(width: 10),
              // Total amount
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text('TOTAL', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppColors.textTertiary, letterSpacing: 1.2)),
                  const SizedBox(height: 1),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // BUGFIX: was `Text('?')` which rendered as `?` on
                      // Windows because the monospace font lacks the
                      // rupee glyph in bold. Use the Material icon
                      // instead — renders reliably in every weight.
                      const RupeeIcon(
                        size: 22,
                        color: AppColors.brandDark,
                        padding: EdgeInsets.only(top: 4),
                      ),
                      Text(
                        _displayTotal.toStringAsFixed(0),
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          color: AppColors.brandDark,
                          height: 1.0,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _chargeDisplayRow(String label, String value, Color? valueColor) {
    // BUGFIX: wrap the value in RupeeAmount when it starts with the
    // rupee char (so the icon + digits render correctly). The old
    // plain Text fallback path is preserved for any non-rupee values.
    final color = valueColor ?? AppColors.textPrimary;
    final isRupee = value.trimLeft().startsWith('\u20B9') || value.contains('\u20B9');
    final valueWidget = isRupee
        ? RupeeAmount(
            amount: value.replaceAll('\u20B9', '').trim(),
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: color,
          )
        : Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color));
    return Row(
      children: [
        Text(label, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        const Spacer(),
        valueWidget,
      ],
    );
  }

  Widget _chargeInputRow(String label, String suffix, TextEditingController controller, ValueChanged<String> onChanged, String resultText, Color resultColor, {Widget? suffixWidget}) {
    return Row(
      children: [
        SizedBox(width: 90, child: Text(label, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary))),
        Container(
          width: 70, height: 32,
          decoration: BoxDecoration(color: AppColors.surfaceAlt, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
          child: Row(children: [
            Expanded(child: TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              onChanged: onChanged,
              decoration: const InputDecoration(border: InputBorder.none, isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8)),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              textAlign: TextAlign.center,
            )),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: const BoxDecoration(border: Border(left: BorderSide(color: AppColors.border))),
              child: suffixWidget ?? Text(suffix, style: const TextStyle(fontSize: 10, color: AppColors.textTertiary)),
            ),
          ]),
        ),
        const Spacer(),
        // BUGFIX: resultText often starts with `₹` which renders as `?`
        // in the bundled monospace font. Use RupeeAmount if it has a
        // rupee prefix; fall back to plain Text otherwise.
        resultText.contains('\u20B9')
            ? RupeeAmount(
                amount: resultText.replaceAll('\u20B9', '').trim(),
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: resultColor,
              )
            : Text(resultText, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: resultColor)),
      ],
    );
  }

  // --- SETTLE PANEL (shown when bill is already printed) -------------------
  Widget _buildSettlePanel() {
    final paid = double.tryParse(_paidController.text) ?? 0;
    final returnAmt = paid > _displayTotal ? paid - _displayTotal : 0.0;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border, width: 1.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // -- Payment method --
          Row(
            children: [
              _settlePayChip(PaymentMethod.cash, 'Cash'),
              const SizedBox(width: 6),
              _settlePayChip(PaymentMethod.card, 'Card'),
              const SizedBox(width: 6),
              _settlePayChip(PaymentMethod.due, 'Due'),
              const SizedBox(width: 6),
              _settlePayChip(PaymentMethod.other, 'UPI'),
            ],
          ),
          const SizedBox(height: 10),
          // -- Amount paid input --
          Row(
            children: [
              const Expanded(
                child: Text('Amount Received', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
              ),
              SizedBox(
                width: 130,
                height: 36,
                child: TextField(
                  controller: _paidController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.right,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    prefixText: '? ',
                    prefixStyle: const TextStyle(fontSize: 13, color: AppColors.textTertiary),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    filled: true,
                    fillColor: AppColors.bg,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: AppColors.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: AppColors.border)),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: AppColors.brand, width: 1.5)),
                  ),
                ),
              ),
            ],
          ),
          if (returnAmt > 0) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const Expanded(child: Text('Return to Customer', style: TextStyle(fontSize: 12, color: AppColors.textTertiary))),
                Text('?${returnAmt.toStringAsFixed(2)}',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.brandDark)),
              ],
            ),
          ],
          const SizedBox(height: 12),
          // -- Buttons --
          Row(
            children: [
              // New items added after the bill was printed → let the
              // cashier send them to the kitchen first.
              if (_deltaItems().isNotEmpty) ...[
                Expanded(
                  child: _btn(
                    icon: Icons.soup_kitchen_rounded,
                    label: 'KOT',
                    gradient: const LinearGradient(
                      colors: [AppColors.purple, AppColors.purpleDark],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    onTap: _onKOTAndPrint,
                    actionId: _actKOTAndPrint,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: _btn(
                  icon: Icons.print_rounded,
                  label: _cartDirty ? 'Update & Print' : 'Save & Print',
                  gradient: const LinearGradient(
                    colors: [_cKotTop, _cKotBottom],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  onTap: _onSaveAndPrint,
                  actionId: _actSaveAndPrint,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: _btn(
                  icon: Icons.check_circle_rounded,
                  label: 'Settle & Save',
                  gradient: const LinearGradient(
                    colors: [AppColors.success, AppColors.successDark],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  onTap: _onSettleAndSave,
                  actionId: 'settleAndSave',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _settlePayChip(PaymentMethod method, String label) {
    final sel = _selectedPayment == method;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _selectedPayment = method),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: sel ? AppColors.success : AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: sel ? AppColors.success : AppColors.border),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: sel ? Colors.white : AppColors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _onSettleAndSave() async {
    if (_busyAction != null) {
      debugPrint('_onSettleAndSave: ignored (already busy: $_busyAction)');
      return;
    }
    debugPrint('_onSettleAndSave: start');
    _setBusy('settleAndSave');
    try {
      if (_orderItems.isEmpty) { _msg('No items on this order'); return; }
      final tableProvider = context.read<TableProvider>();
      final orderProvider = context.read<OrderProvider>();
      final table = _currentTable;

      // 1. Items changed after the bill was printed? Save them first, so the
      //    settled sale is exactly what is on screen.
      if (_cartDirty) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: const Text('Items changed after printing', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            content: Text(
              'Settle with the new total ₹${_displayTotal.toStringAsFixed(2)}?\n'
              'Tip: use "Save & Print" first if the customer needs the updated bill.',
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.success, elevation: 0),
                child: const Text('Settle', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        );
        if (ok != true || !mounted) return;
        await _persistCart(autoKot: false);
      }

      // 2. Store the final bill (same formula as the printed bill).
      final bill = MoneyCalcResult.from(
        subtotal: Money.fromOrderItems(_orderItems).rupees,
        discountPercent: _discountIsPercent ? _discountPercent : null,
        discountFlat: _discountIsPercent ? null : _discountFlat,
        taxPercent: _gstPercent,
        extra: _deliveryCharge,
      );
      final paidTyped = double.tryParse(_paidController.text.trim());
      final paid = (paidTyped != null && paidTyped > 0) ? paidTyped : bill.grandTotal.rupees;

      if (table != null) {
        final primaryId = await orderProvider.consolidateTable(table.id);
        if (primaryId == null) { _msg('No open order on this table'); return; }
        await orderProvider.saveBillTotals(primaryId,
            discount: bill.discount.rupees, tax: bill.tax.rupees,
            deliveryCharge: bill.extra.rupees, grandTotal: bill.grandTotal.rupees);
        // 3. Settle as one bill + blank the table (or remove its duplicate).
        await orderProvider.settleTable(table.id, _selectedPayment.name, paidAmount: paid);
        await tableProvider.loadTables();
      } else if (widget.orderId != null) {
        await orderProvider.saveBillTotals(widget.orderId!,
            discount: bill.discount.rupees, tax: bill.tax.rupees,
            deliveryCharge: bill.extra.rupees, grandTotal: bill.grandTotal.rupees);
        await orderProvider.completeOrderWith(widget.orderId!, _selectedPayment.name, paidAmount: paid);
      } else {
        _msg('No order to settle');
        return;
      }

      if (!mounted) return;
      _msg('Settled ₹${bill.grandTotal.rupees.toStringAsFixed(2)} (${paymentLabel(_selectedPayment.name)})');
      Navigator.pop(context);
    } catch (e, stack) {
      debugPrint('_onSettleAndSave error: $e\n$stack');
      if (mounted) _msg('Settle failed: $e');
    } finally {
      debugPrint('_onSettleAndSave: end');
      _clearBusy();
    }
  }

  Widget _buildPaymentBar() {
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border, width: 1.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Column(
          children: [
            // Payment methods - 5 columns layout (like PetPooja)
            Row(
              children: [
                Expanded(child: _payChip(PaymentMethod.cash, 'Cash', Icons.account_balance_wallet_outlined, AppColors.success)),
                const SizedBox(width: 6),
                Expanded(child: _payChip(PaymentMethod.card, 'Card', Icons.credit_card_outlined, AppColors.info)),
                const SizedBox(width: 6),
                Expanded(child: _payChip(PaymentMethod.due, 'Due', Icons.schedule_outlined, const Color(0xFFF57C00))),
                const SizedBox(width: 6),
                Expanded(child: _payChip(PaymentMethod.other, 'Other', Icons.more_horiz, AppColors.purple)),
                const SizedBox(width: 8),
                // More charges button
                _buildMoreButton(),
              ],
            ),
            const SizedBox(height: 10),
            // Checkboxes row
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _buildPaidCheckbox(),
                const SizedBox(width: 12),
                _buildLoyaltyCheckbox(),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMoreButton() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _showMoreCharges = !_showMoreCharges),
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            gradient: _showMoreCharges
                ? const LinearGradient(colors: [AppColors.brandLight, AppColors.surface])
                : null,
            color: _showMoreCharges ? null : Colors.white,
            border: Border.all(
              color: _showMoreCharges ? AppColors.brand : AppColors.border,
              width: _showMoreCharges ? 1.5 : 1,
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedRotation(
                turns: _showMoreCharges ? 0.5 : 0,
                duration: const Duration(milliseconds: 200),
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: _showMoreCharges ? AppColors.brandDark : AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 1),
              Text('More', style: TextStyle(fontSize: 10, color: _showMoreCharges ? AppColors.brandDark : AppColors.textSecondary, fontWeight: _showMoreCharges ? FontWeight.w800 : FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPaidCheckbox() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _isPaid = !_isPaid),
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            gradient: _isPaid
                ? const LinearGradient(colors: [AppColors.successLight, AppColors.successLight])
                : null,
            color: _isPaid ? null : Colors.white,
            border: Border.all(
              color: _isPaid ? AppColors.success : AppColors.border,
              width: _isPaid ? 1.5 : 1,
            ),
            borderRadius: BorderRadius.circular(8),
            boxShadow: _isPaid
                ? [
                    BoxShadow(
                      color: AppColors.success.withValues(alpha: 0.18),
                      blurRadius: 5,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  gradient: _isPaid
                      ? const LinearGradient(colors: [AppColors.success, AppColors.success])
                      : null,
                  color: _isPaid ? null : Colors.white,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: _isPaid ? AppColors.success : AppColors.textDisabled,
                    width: _isPaid ? 0 : 1.5,
                  ),
                ),
                child: _isPaid
                    ? const Icon(Icons.check_rounded, size: 13, color: Colors.white)
                    : null,
              ),
              const SizedBox(width: 6),
              Text("It's Paid", style: TextStyle(fontSize: 12, fontWeight: _isPaid ? FontWeight.w800 : FontWeight.w600, color: _isPaid ? AppColors.successDark : AppColors.textPrimary)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoyaltyCheckbox() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _isLoyalty = !_isLoyalty),
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            gradient: _isLoyalty
                ? const LinearGradient(colors: [AppColors.pinkLight, Color(0xFFF8BBD0)])
                : null,
            color: _isLoyalty ? null : Colors.white,
            border: Border.all(
              color: _isLoyalty ? const Color(0xFFEC407A) : AppColors.border,
              width: _isLoyalty ? 1.5 : 1,
            ),
            borderRadius: BorderRadius.circular(8),
            boxShadow: _isLoyalty
                ? [
                    BoxShadow(
                      color: const Color(0xFFEC407A).withValues(alpha: 0.18),
                      blurRadius: 5,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  gradient: _isLoyalty
                      ? const LinearGradient(colors: [Color(0xFFEC407A), Color(0xFFC2185B)])
                      : null,
                  color: _isLoyalty ? null : Colors.white,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: _isLoyalty ? const Color(0xFFC2185B) : AppColors.textDisabled,
                    width: _isLoyalty ? 0 : 1.5,
                  ),
                ),
                child: _isLoyalty
                    ? const Icon(Icons.check_rounded, size: 13, color: Colors.white)
                    : null,
              ),
              const SizedBox(width: 6),
              Text("Loyalty", style: TextStyle(fontSize: 12, fontWeight: _isLoyalty ? FontWeight.w800 : FontWeight.w600, color: _isLoyalty ? const Color(0xFF880E4F) : AppColors.textPrimary)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _payChip(PaymentMethod method, String label, IconData icon, Color activeColor) {
    final sel = _selectedPayment == method;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _selectedPayment = method),
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
          decoration: BoxDecoration(
            gradient: sel
                ? LinearGradient(
                    colors: [activeColor, activeColor.withValues(alpha: 0.85)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : null,
            color: sel ? null : Colors.white,
            border: Border.all(
              color: sel ? activeColor : AppColors.border,
              width: sel ? 1.5 : 1,
            ),
            borderRadius: BorderRadius.circular(8),
            boxShadow: sel
                ? [
                    BoxShadow(
                      color: activeColor.withValues(alpha: 0.35),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: sel ? Colors.white : AppColors.textTertiary),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                  color: sel ? Colors.white : AppColors.textSecondary,
                  letterSpacing: 0.2,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --- DESIGN TOKENS (migrated to AppColors from design_system.dart) -----
  // Single source of truth for the action bar so the look stays consistent
  // and a future theme switch is one place to change.
  static const _cSaveTop = AppColors.brand;
  static const _cSaveBottom = AppColors.brandDark;
  static const _cKotTop = AppColors.info;
  static const _cKotBottom = AppColors.infoDark;
  static const _cHoldTop = AppColors.textSecondary;
  static const _cHoldBottom = AppColors.ink;
  static const _cSuccess = AppColors.success;
  static const _cBgSoft = AppColors.surfaceAlt;
  static const _cBorder = AppColors.border;

  Widget _buildActionButtons() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: _cBorder, width: 1)),
        boxShadow: [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 16,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Always-visible slim status strip
          _buildBusyStatusStrip(),
          // Buttons
          Container(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
            child: Column(
              children: [
                // Row 1: Save actions (red gradient)
                Row(
                  children: [
                    Expanded(child: _btn(
                      icon: Icons.save_rounded,
                      label: 'Save',
                      gradient: const LinearGradient(
                        colors: [_cSaveTop, _cSaveBottom],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      onTap: _onSave,
                      actionId: _actSave,
                    )),
                    const SizedBox(width: 8),
                    Expanded(child: _btn(
                      icon: Icons.print_rounded,
                      label: 'Save & Print',
                      gradient: const LinearGradient(
                        colors: [_cSaveTop, _cSaveBottom],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      onTap: _onSaveAndPrint,
                      actionId: _actSaveAndPrint,
                    )),
                    const SizedBox(width: 8),
                    Expanded(child: _btn(
                      icon: Icons.email_rounded,
                      label: 'Save & EBill',
                      gradient: const LinearGradient(
                        colors: [_cSaveTop, _cSaveBottom],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      onTap: _onSaveEBill,
                      actionId: _actSaveEBill,
                    )),
                  ],
                ),
                const SizedBox(height: 8),
                // Row 2: KOT + Hold
                Row(
                  children: [
                    Expanded(child: _btn(
                      icon: Icons.restaurant_menu_rounded,
                      label: 'KOT',
                      gradient: const LinearGradient(
                        colors: [_cKotTop, _cKotBottom],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      onTap: _onKOT,
                      actionId: _actKOT,
                    )),
                    const SizedBox(width: 8),
                    Expanded(child: _btn(
                      icon: Icons.print_outlined,
                      label: 'KOT & Print',
                      gradient: const LinearGradient(
                        colors: [_cKotTop, _cKotBottom],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      onTap: _onKOTAndPrint,
                      actionId: _actKOTAndPrint,
                    )),
                    const SizedBox(width: 8),
                    Expanded(child: _btn(
                      icon: Icons.pause_circle_filled_rounded,
                      label: 'Hold',
                      gradient: const LinearGradient(
                        colors: [_cHoldTop, _cHoldBottom],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      onTap: _onHold,
                      actionId: _actHold,
                    )),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Slim status strip — shows the running action with a small spinner +
  /// label so the cashier always has visible feedback, even when the
  /// per-button spinner flickers too fast to see on a fast local DB write.
  Widget _buildBusyStatusStrip() {
    final busy = _busyAction;
    if (busy == null) {
      return Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.centerLeft,
        decoration: const BoxDecoration(
          color: _cBgSoft,
          border: Border(bottom: BorderSide(color: _cBorder, width: 1)),
        ),
        child: Row(
          children: [
            Container(
              width: 6, height: 6,
              decoration: const BoxDecoration(
                color: _cSuccess,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Ready',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade600,
                letterSpacing: 0.4,
              ),
            ),
          ],
        ),
      );
    }
    final label = _actionLabel(busy);
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.centerLeft,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [AppColors.warningLighter, Color(0xFFFFECB3)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        border: Border(bottom: BorderSide(color: Color(0xFFFFD54F), width: 1)),
      ),
      child: Row(
        children: [
          // BUGFIX: was a 14x14 tiny spinner that often rendered as a single
          // pixel. Now: 20x20 with a backing circle + thicker stroke so the
          // orange spinner is unmistakable against the cream gradient strip.
          const SizedBox(
            width: 22, height: 22,
            child: Padding(
              padding: EdgeInsets.all(2),
              child: CircularProgressIndicator(
                strokeWidth: 2.6,
                valueColor: AlwaysStoppedAnimation<Color>(AppColors.warningDark),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.warningDark,
                  letterSpacing: 0.2,
                ),
              ),
            ),
          ),
          const Spacer(),
          // Cancel button so the cashier is never stuck. The hard
          // 12s timeout is the real safety net, but this lets the user
          // bail out early if they realize they hit the wrong button.
          InkWell(
            onTap: _requestCancel,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.warningDark.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.warningDark.withValues(alpha: 0.5)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  Icon(Icons.close_rounded, size: 13, color: AppColors.warningDark),
                  SizedBox(width: 3),
                  Text(
                    'Cancel',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppColors.warningDark,
                      letterSpacing: 0.3,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _actionLabel(String actionId) {
    switch (actionId) {
      case _actSave: return 'Saving order';
      case _actSaveAndPrint: return 'Saving & printing bill';
      case _actSaveEBill: return 'Saving & emailing bill';
      case _actKOT: return 'Sending to kitchen';
      case _actKOTAndPrint: return 'Sending KOT to kitchen & printer';
      case _actHold: return 'Putting order on hold';
      case 'settleAndSave': return 'Settling & saving';
      default: return 'Working';
    }
  }

  /// Modern action button with gradient, icon, label, and a clear
  /// loading state. [actionId] is matched against the current
  /// [_busyAction] to decide who shows the spinner.
  Widget _btn({
    required IconData icon,
    required String label,
    required Gradient gradient,
    required VoidCallback onTap,
    required String actionId,
  }) {
    final bool anyBusy = _busyAction != null;
    final bool isThisBusy = _busyAction == actionId;
    final grad = isThisBusy
        ? const LinearGradient(colors: [Color(0xFF607D8B), AppColors.darkSurface], begin: Alignment.topLeft, end: Alignment.bottomRight)
        : gradient;

    return Opacity(
      opacity: (anyBusy && !isThisBusy) ? 0.55 : 1.0,
      child: Material(
        elevation: isThisBusy ? 1 : (anyBusy ? 0 : 3),
        shadowColor: Colors.black.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: anyBusy ? null : () {
            try {
              onTap();
            } catch (e, stack) {
              debugPrint('Button "$label" threw: $e\n$stack');
              if (mounted) _msg('Error: $label failed: $e');
            }
          },
          borderRadius: BorderRadius.circular(10),
          splashColor: Colors.white.withValues(alpha: 0.2),
          highlightColor: Colors.white.withValues(alpha: 0.1),
          child: Ink(
            decoration: BoxDecoration(
              gradient: grad,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isThisBusy) ...[
                    // BUGFIX: previous 18x18 spinner was rendering as a tiny
                    // dash. Now: 24x24 with a contrasting dark backdrop so the
                    // white spinner is unmistakable, plus a subtle pulse.
                    const _PulsingSpinner(),
                    const SizedBox(width: 8),
                    const Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'Working...',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ),
                  ] else ...[
                    Icon(icon, color: Colors.white, size: 18),
                    const SizedBox(width: 7),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3,
                            height: 1.0,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ─── ACTIONS ───
  void _showSplitBillDialog() {
    final splitCount = TextEditingController(text: '2');
    showDialog(context: context, builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDState) {
        final count = int.tryParse(splitCount.text) ?? 2;
        final perPerson = count > 0 ? _grandTotal / count : _grandTotal;
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Row(children: [
            Icon(Icons.call_split, size: 20, color: AppColors.brandDark),
            SizedBox(width: 10),
            Text('Split Bill', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ]),
          content: SizedBox(width: 350, child: Column(mainAxisSize: MainAxisSize.min, children: [
            // Total
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: AppColors.bgAlt, borderRadius: BorderRadius.circular(8)),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('Total Bill', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                RupeeAmount(
                  amount: _grandTotal.toStringAsFixed(2),
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.success,
                ),
              ]),
            ),
            const SizedBox(height: 20),
            // Split by number
            const Text('Split equally by number of people:', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            const SizedBox(height: 12),
            Row(children: [
              InkWell(onTap: () { final c = (int.tryParse(splitCount.text) ?? 2); if (c > 2) setDState(() => splitCount.text = '${c - 1}'); },
                child: Container(width: 36, height: 36, decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(8)),
                  child: const Icon(Icons.remove, size: 18))),
              const SizedBox(width: 12),
              SizedBox(width: 60, child: TextField(
                controller: splitCount, textAlign: TextAlign.center, keyboardType: TextInputType.number,
                onChanged: (_) => setDState(() {}),
                decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true, contentPadding: EdgeInsets.symmetric(vertical: 10)),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              )),
              const SizedBox(width: 12),
              InkWell(onTap: () => setDState(() => splitCount.text = '${(int.tryParse(splitCount.text) ?? 2) + 1}'),
                child: Container(width: 36, height: 36, decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(8)),
                  child: const Icon(Icons.add, size: 18))),
              const SizedBox(width: 20),
              const Text('people', style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
            ]),
            const SizedBox(height: 20),
            // Per person amount
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(8)),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('Per Person', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                RupeeAmount(
                  amount: perPerson.toStringAsFixed(2),
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.success,
                ),
              ]),
            ),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ],
        );
      },
    ));
  }

  /// Validates that dine-in orders have a table selected.
  /// Returns true if valid, false otherwise (and shows error).
  bool _validateTableForDineIn() {
    if (_currentOrderType == OrderType.dineIn && _currentTable == null) {
      _msg('Please select a table for Dine In orders');
      return false;
    }
    return true;
  }

  /// Computes total amount and item count for ALL active orders on this table.
  // --- Per-item note chip + dialog ---
  Widget _noteChip(OrderItem item) {
    final hasNote = item.note.trim().isNotEmpty;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => _showItemNoteDialog(item),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: hasNote ? AppColors.infoLight : AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: hasNote ? AppColors.info : AppColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(hasNote ? Icons.sticky_note_2 : Icons.add_comment_outlined,
                  size: 10, color: hasNote ? AppColors.info : AppColors.textTertiary),
              const SizedBox(width: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: Text(
                  hasNote ? item.note : 'Add Note',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600,
                      color: hasNote ? AppColors.info : AppColors.textTertiary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showItemNoteDialog(OrderItem item) {
    final ctl = TextEditingController(text: item.note);
    const presets = ['Spicy', 'Non Spicy', 'Less Spicy', 'No Onion', 'No Garlic', 'Jain', 'Extra'];
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          // BUGFIX: use the localized name in the note dialog title too.
          title: Text('Note for ${item.getDisplayName(showGu: _showGujarati, showHi: _showHindi)}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: ctl,
                  autofocus: true,
                  maxLines: 2,
                  decoration: InputDecoration(
                    hintText: 'e.g. Spicy, No onion, Less salt',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: presets.map((s) => MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () => setLocal(() => ctl.text = s),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceAlt,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Text(s, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
                      ),
                    ),
                  )).toList(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () { setState(() => item.note = ''); Navigator.pop(ctx); },
              child: const Text('Clear', style: TextStyle(color: AppColors.brandDark)),
            ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () { setState(() => item.note = ctl.text.trim()); Navigator.pop(ctx); },
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.brand),
              child: const Text('Save', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }

  /// Returns (amount, itemCount).
  Future<(double, double)> _computeTableTotals(String tableId) async {
    final db = await DatabaseHelper.database;
    final orders = await db.query('orders',
      where: "table_id = ? AND (status = 'active' OR status = 'printed')",
      whereArgs: [tableId]);
    double total = 0;
    double count = 0;
    for (final o in orders) {
      final items = await db.query('order_items', where: "order_id = ?", whereArgs: [o['id']]);
      for (final i in items) {
        total += (i['price'] as num).toDouble() * (i['quantity'] as num).toDouble();
        count += (i['quantity'] as num).toDouble();
      }
    }
    return (total, count);
  }

  /// Fetches ALL items (name/qty/price) for active+printed orders on a table,
  /// aggregating duplicate name+price lines. Used so a printed bill shows the
  /// FULL order (past + newly added), not just the newly punched items.
  Future<List<Map<String, dynamic>>> _fetchFullOrderItems(String tableId) async {
    final db = await DatabaseHelper.database;
    final orders = await db.query('orders',
      where: "table_id = ? AND (status = 'active' OR status = 'printed')",
      whereArgs: [tableId]);
    final map = <String, Map<String, dynamic>>{};
    final order = <String>[];
    for (final o in orders) {
      final items = await db.query('order_items', where: "order_id = ?", whereArgs: [o['id']]);
      for (final i in items) {
        final name = i['item_name'] as String;
        final price = (i['price'] as num).toDouble();
        // BUGFIX: keep fractional qty on bills — was .toInt()
        final qty = (i['quantity'] as num).toDouble();
        final key = '$name|$price';
        if (map.containsKey(key)) {
          map[key]!['quantity'] = (map[key]!['quantity'] as num).toDouble() + qty;
        } else {
          map[key] = {'name': name, 'quantity': qty, 'price': price};
          order.add(key);
        }
      }
    }
    return order.map((k) => map[k]!).toList();
  }

  /// True when a saved line was reduced or removed in this session.
  bool _hasRemovals() {
    if (_resumedQuantities.isEmpty) return false;
    return _resumedQuantities.keys.any((k) {
      final current = _orderItems.where((i) => _itemKey(i) == k).fold<double>(0, (s, i) => s + i.quantity);
      return current < (_resumedQuantities[k] ?? 0) - 0.0001;
    });
  }

  /// Cart differs from what is saved (something added, reduced or removed).
  bool get _cartDirty => _deltaItems().isNotEmpty || _hasRemovals();

  void _resetSavedSnapshot() {
    _resumedQuantities.clear();
    for (final it in _orderItems) {
      _resumedQuantities[_itemKey(it)] = (_resumedQuantities[_itemKey(it)] ?? 0.0) + it.quantity;
    }
  }

  /// Saves the cart.
  ///  • Only additions → appended as a delta (existing behaviour, keeps the
  ///    auto-KOT for running tables).
  ///  • Any reduction / removal (also after the bill was printed), or an
  ///    existing pickup/delivery order → the FULL cart is written with
  ///    OrderOps.syncItems (one transaction, every change logged).
  /// `newItems` of the result = what is new for the kitchen.
  Future<SaveOrderResult> _persistCart({bool autoKot = true}) async {
    final orderProvider = context.read<OrderProvider>();
    final table = _effectiveTable;
    final existingNonTable = table == null && widget.orderId != null && widget.orderId!.isNotEmpty;
    if (existingNonTable || (table != null && _hasRemovals())) {
      final r = await orderProvider.syncItems(
        items: _orderItems,
        tableId: table?.id,
        orderId: table == null ? widget.orderId : null,
        tableLabel: table?.label,
      );
      int? kotNo;
      if (autoKot && r.added.isNotEmpty && r.orderId.isNotEmpty) {
        kotNo = await orderProvider.generateKOT(orderId: r.orderId, items: r.added);
      }
      if (r.orderId.isNotEmpty) {
        _resetSavedSnapshot();
        return SaveOrderResult(orderId: r.orderId, newItems: r.added, wasAppend: true, kotNumber: kotNo);
      }
      // Order no longer open (e.g. settled elsewhere) → fall through and
      // save the cart as a new order.
    }
    final result = await orderProvider.saveOrUpdateOrder(
      type: _currentOrderType,
      items: _deltaItems(),
      tableId: table?.id,
      tableLabel: table?.label,
      customer: _showCustomerForm ? _customer : null,
      paymentMethod: _selectedPayment,
      orderNote: _orderNote.isNotEmpty ? _orderNote : null,
      autoKot: autoKot,
    );
    _resetSavedSnapshot();
    return result;
  }

  /// Re-reads a table's amount / item count after an edit (status kept;
  /// a printed table whose bill changed goes back to running).
  Future<void> _refreshTableAfterEdit() async {
    final table = _effectiveTable;
    if (table == null) return;
    final db = await DatabaseHelper.database;
    final (amount, count) = await OrderOps.tableTotals(db, table.id);
    if (!mounted) return;
    final tableProvider = context.read<TableProvider>();
    if (count <= 0) {
      await tableProvider.updateTableStatus(table.id, TableStatus.blank);
      return;
    }
    final stillPrinted = (await db.query('orders', columns: ['id'],
            where: "table_id = ? AND status = 'active'", whereArgs: [table.id], limit: 1))
        .isEmpty;
    await tableProvider.updateTableStatus(
      table.id,
      stillPrinted ? TableStatus.printed : TableStatus.runningKOT,
      itemCount: count,
      amount: amount,
    );
  }

  void _onSave() async {
    if (_busyAction != null) {
      debugPrint('_onSave: ignored (already busy: $_busyAction)');
      return;
    }
    debugPrint('_onSave: start');
    _lastActionId = _actSave;
    _actionHandlers[_actSave] = _onSave;
    _setBusy(_actSave);
    try {
      if (_orderItems.isEmpty) {
        _msg('Add items first');
        return;
      }
      if (!_validateTableForDineIn()) return;
      final orderProvider = context.read<OrderProvider>();
      final tableProvider = context.read<TableProvider>();
      final table = _effectiveTable;
      // Adds go out as a delta; removals / qty decreases (also after the bill
      // was printed) are written as the full cart. See _persistCart.
      final result = await _persistCart();
      final newItems = result.newItems;
      // BUGFIX: Save must NOT mark the table as 'printed' — that was the
      // behavior of the "Save & Print" button being incorrectly applied here.
      if (table != null) {
        final (combinedAmount, combinedCount) = await _computeTableTotals(table.id);
        // kot_time is the customer's seat time — it tracks from FIRST order
        // to LATEST, never resets on append. We only set it for brand-new
        // orders; for appends we leave it alone so the captain and POS both
        // see a continuous timer.
        // BUGFIX: status 'runningKOT' (not 'running') so the POS table card
        // renders YELLOW (matches the captain app's colour scheme and the
        // user's "should be yellow not this" request).
        await tableProvider.updateTableStatus(
          table.id,
          TableStatus.runningKOT,
          itemCount: combinedCount,
          amount: combinedAmount,
        );
        if (!result.wasAppend) {
          // Brand-new order — start the seat timer from now.
          await tableProvider.setKotTime(table.id, DateTime.now().toIso8601String());
        }
        // For appends: kot_time is preserved by updateTableStatus (it does
        // not touch that column at all any more). The new KOT for the
        // appended items has its own created_at in the kots table.
      }

      // AUTO-PRINT: When a save APPENDS items to a running table, a KOT was
      // auto-generated above. Print it to the kitchen right now — same as if
      // the cashier had pressed the "KOT & Print" button on a fresh order.
      // Best-effort: a print failure must NOT fail the save (the KOT is
      // already in the database and can be reprinted from Recent Orders).
      bool autoKotPrinted = false;
      String? autoKotPrintError;
      if (result.wasAppend && result.kotNumber != null && newItems.isNotEmpty) {
        try {
          final printService = PrintService();
          await printService.loadSettings();
          if (printService.kotPrinter.isNotEmpty) {
            // Split into dine-in and parcel — same logic as the KOT button,
            // because a parcel item should go through a separate KOT if the
            // user marked it as parcel.
            final dineInItems = newItems.where((i) => !i.isParcel).toList();
            final parcelItems = newItems.where((i) => i.isParcel).toList();
            bool allOk = true;
            if (dineInItems.isNotEmpty) {
              final ok = await printService.printKOT(
                kotNumber: result.kotNumber!,
                orderType: _currentOrderType.name,
                tableLabel: table?.label,
                customerName: _showCustomerForm ? _customer.name : null,
                customerMobile: _showCustomerForm ? _customer.mobile : null,
                items: dineInItems.map((i) => {'name': i.name, 'quantity': i.quantity, 'note': i.note}).toList(),
                isRepeatKOT: true, // second+ batch to a running table
                orderNote: _orderNote.isNotEmpty ? _orderNote : null,
              );
              if (!ok) {
                allOk = false;
                autoKotPrintError = 'KOT printer not reachable';
              }
            }
            if (parcelItems.isNotEmpty) {
              final ok = await printService.printKOT(
                kotNumber: result.kotNumber!,
                orderType: _currentOrderType.name,
                tableLabel: table?.label,
                customerName: _showCustomerForm ? _customer.name : null,
                customerMobile: _showCustomerForm ? _customer.mobile : null,
                items: parcelItems.map((i) => {'name': i.name, 'quantity': i.quantity, 'note': i.note}).toList(),
                isParcelKOT: true,
                orderNote: _orderNote.isNotEmpty ? _orderNote : null,
              );
              if (!ok && allOk) {
                allOk = false;
                autoKotPrintError = 'KOT printer not reachable';
              }
            }
            autoKotPrinted = allOk;
            debugPrint('_onSave: auto-KOT #${result.kotNumber} print result: $allOk');
          } else {
            debugPrint('_onSave: auto-KOT #${result.kotNumber} skipped — no KOT printer configured');
            autoKotPrintError = 'No KOT printer configured';
          }
        } catch (e, st) {
          debugPrint('_onSave: auto-KOT print exception: $e\n$st');
          autoKotPrintError = e.toString();
        }
      }

      // Reload orders in the background (fire-and-forget) so the recent
      // orders list on home is fresh. We don't await it because the user
      // is already navigating back to home and the auto-refresh there will
      // pick up the new order within 5s anyway.
      // ignore: discarded_futures
      orderProvider.loadOrders();
      if (!mounted) return;
      // Tell the cashier what just happened — especially useful when
      // an auto-KOT was generated.
      if (result.wasAppend && result.kotNumber != null) {
        if (autoKotPrinted) {
          _msg('Saved. KOT #${result.kotNumber} sent to kitchen.');
        } else if (autoKotPrintError != null) {
          _msg('Saved. KOT #${result.kotNumber} saved — print: $autoKotPrintError');
        } else {
          _msg('Saved. KOT #${result.kotNumber} saved (no printer configured).');
        }
      } else if (result.wasAppend) {
        _msg('Order updated');
      } else {
        _msg('Order saved');
      }
      Navigator.pop(context);
    } catch (e, stack) {
      debugPrint('_onSave error: $e\n$stack');
      if (mounted) _msg('Save failed: $e');
    } finally {
      debugPrint('_onSave: end');
      _clearBusy();
    }
  }

  /// Mark an action as busy. Cancels any pending clear so we can't be in two
  /// states at once. Also arms a hard safety-net timeout so the UI can
  /// never get stuck on a spinner, no matter what the underlying call does.
  void _setBusy(String actionId) {
    _busyTimer?.cancel();
    _busyTimer = null;
    _hardTimeoutTimer?.cancel();
    _cancelRequested = false;
    setState(() => _busyAction = actionId);
    _hardTimeoutTimer = Timer(_hardTimeout, () {
      if (!mounted) return;
      // Force-clear so the cashier is never stuck. Show a clear error
      // instead of leaving them guessing.
      debugPrint('BillingScreen: ?? hard timeout (${_hardTimeout.inSeconds}s) reached for $actionId — force-clearing');
      _hardTimeoutTimer = null;
      _busyTimer?.cancel();
      _busyTimer = null;
      final label = _actionLabel(actionId);
      setState(() => _busyAction = null);
      _showHardTimeoutDialog(label);
    });
  }

  /// Mark the current action as done. Spinner stays for at least 250ms so
  /// a fast local DB write still flashes a spinner. Always cancellable so
  /// a new click immediately takes over. Also disarms the hard safety-net
  /// timer.
  void _clearBusy() {
    _hardTimeoutTimer?.cancel();
    _hardTimeoutTimer = null;
    if (!mounted) return;
    _busyTimer?.cancel();
    _busyTimer = Timer(const Duration(milliseconds: 250), () {
      _busyTimer = null;
      if (!mounted) return;
      setState(() => _busyAction = null);
    });
  }

  /// User clicked the Cancel / X button on a hanging operation. We just
  /// set a flag — the action handler is responsible for actually bailing
  /// out. The hard timeout is the real safety net if the handler doesn't
  /// check the flag.
  void _requestCancel() {
    debugPrint('BillingScreen: cancel requested (busy=$_busyAction)');
    _cancelRequested = true;
    _msg('Cancelling...');
  }

  /// Stores the last action that was attempted, so the timeout dialog
  /// can offer a "Retry" button that re-invokes the same action.
  String? _lastActionId;

  /// Map of action id ? handler. Set by each action wrapper so the
  /// timeout dialog can re-invoke the right one on Retry.
  final Map<String, void Function()> _actionHandlers = {};

  Future<void> _showHardTimeoutDialog(String actionLabel) async {
    if (!mounted) return;
    final retryHandler = _actionHandlers[_lastActionId ?? ''];
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(children: const [
          Icon(Icons.timer_off_outlined, color: AppColors.brandDark, size: 28),
          SizedBox(width: 12),
          Expanded(child: Text('Operation Timed Out', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
        ]),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '"$actionLabel" took longer than ${_hardTimeout.inSeconds} seconds and was cancelled.',
              style: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.warningLight,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.warning),
              ),
              child: const Row(children: [
                Icon(Icons.lightbulb_outline, color: AppColors.warningDark, size: 20),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Your data is safe — the order was saved to the database. You can retry this action or print from Recent Orders.',
                    style: TextStyle(fontSize: 12, color: AppColors.warningDark, fontWeight: FontWeight.w600),
                  ),
                ),
              ]),
            ),
          ],
        ),
        actions: [
          if (retryHandler != null)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                // Small delay so the dialog is gone before we re-invoke
                Future.microtask(() => retryHandler());
              },
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: AppColors.brandDark,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.refresh_rounded, size: 16, color: Colors.white),
                  SizedBox(width: 6),
                  Text('Retry', style: TextStyle(fontWeight: FontWeight.w800)),
                ],
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.textSecondary,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
            child: const Text('OK', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  void _onSaveAndPrint() async {
    if (_busyAction != null) {
      debugPrint('_onSaveAndPrint: ignored (already busy: $_busyAction)');
      return;
    }
    debugPrint('_onSaveAndPrint: start');
    _lastActionId = _actSaveAndPrint;
    _actionHandlers[_actSaveAndPrint] = _onSaveAndPrint;
    _setBusy(_actSaveAndPrint);
    try {
      await _onSaveAndPrintImpl();
    } catch (e, stack) {
      debugPrint('_onSaveAndPrint error: $e\n$stack');
      if (mounted) _msg('Save & Print failed: $e');
    } finally {
      debugPrint('_onSaveAndPrint: end');
      _clearBusy();
    }
  }

  Future<void> _onSaveAndPrintImpl() async {
    if (_orderItems.isEmpty) { _msg('Add items first'); return; }
    if (!_validateTableForDineIn()) return;
    final orderProvider = context.read<OrderProvider>();
    final tableProvider = context.read<TableProvider>();
    final table = _effectiveTable;
    // BUGFIX: save FIRST, then print. Old version did the print check first
    // and bailed out before saving, so a printer failure meant the order
    // never landed in Recent Orders.
    final result = await _persistCart();
    // One table = one bill: merge captain + POS orders before printing so
    // the bill number and stored total belong to a single order.
    final consolidatedId = table != null ? await orderProvider.consolidateTable(table.id) : null;
    final orderId = consolidatedId ?? result.orderId;

    // Build the bill from the FULL order (past + new) for tables, or the
    // current cart for non-table orders.
    List<Map<String, dynamic>> billItems;
    double billSubtotal;
    if (table != null) {
      billItems = await _fetchFullOrderItems(table.id);
      // BUGFIX: was .toInt() which silently truncated fractional quantities
      // (0.5 kg → 0 kg, 1.5 plates → 1 plate) — caused wrong subtotal on
      // the printed bill even though the cart showed the correct value.
      // Use Money helper for all bill math so the same value goes to
      // every place (subtotal, discount, GST, delivery, grand total).
      billSubtotal = Money.fromOrderItems(billItems).rupees;
      if (billItems.isEmpty) {
        billItems = _orderItems.map((i) => {'name': i.name, 'quantity': i.quantity, 'price': i.price}).toList();
        billSubtotal = Money.fromOrderItems(_orderItems).rupees;
      }
    } else {
      billItems = _orderItems.map((i) => {'name': i.name, 'quantity': i.quantity, 'price': i.price}).toList();
      billSubtotal = Money.fromOrderItems(_orderItems).rupees;
    }
    // ─── SINGLE bill-calculation formula. The same numbers feed the
    // print, the table's stored amount, and the success message. No
    // other place in the code should recalculate grand total.
    final bill = MoneyCalcResult.from(
      subtotal: billSubtotal,
      discountPercent: _discountIsPercent ? _discountPercent : null,
      discountFlat: _discountIsPercent ? null : _discountFlat,
      taxPercent: _gstPercent,
      extra: _deliveryCharge,
    );
    // `bill` is the MoneyCalcResult — the single source of truth for
    // all bill math. The print, the table amount, and any user message
    // read from it. Don't re-derive any of these elsewhere.

    // Mark the order as 'printed' so the cashier can settle payment next.
    if (table != null) {
      final db = await DatabaseHelper.database;
      await db.update('orders', {'status': 'printed', 'updated_at': DateTime.now().toIso8601String()},
        where: "table_id = ? AND status = 'active'", whereArgs: [table.id]);
      // BUGFIX: keep fractional qty — was .round() of int, dropped halves.
      await tableProvider.updateTableStatus(
        table.id,
        TableStatus.printed,
        itemCount: billItems.fold<double>(0, (s, i) => s + (i['quantity'] as num).toDouble()),
        amount: bill.grandTotal.rupees,
      );
      // Bill printed — restart the timer so the cashier sees how long
      // since the bill was printed (not since the customer was seated).
      await tableProvider.setKotTime(table.id, DateTime.now().toIso8601String());
    }

    final printService = PrintService();
    await printService.loadSettings(force: true);
    final effectiveOrderId = orderId.isNotEmpty ? orderId : (widget.orderId ?? '');
    final billNumber = await orderProvider.getBillNumber(effectiveOrderId);
    // Store the real bill amount (after discount / GST / delivery) so the
    // reports show the actual sale, not just the item subtotal.
    if (effectiveOrderId.isNotEmpty) {
      await orderProvider.saveBillTotals(
        effectiveOrderId,
        discount: bill.discount.rupees,
        tax: bill.tax.rupees,
        deliveryCharge: bill.extra.rupees,
        grandTotal: bill.grandTotal.rupees,
        countPrint: true,
      );
    }

    // User clicked Cancel? Skip the print (the bill is already in the DB).
    if (_cancelRequested) {
      debugPrint('_onSaveAndPrint: cancelled by user, skipping print');
      if (!mounted) return;
      _msg('Cancelled — Bill #$billNumber saved without print');
      Navigator.pop(context);
      return;
    }

    bool printed = true;
    String printerStatus = '';
    if (printService.billPrinter.isEmpty) {
      printed = false;
      printerStatus = 'No Bill printer configured in Settings';
    } else {
      printed = await printService.printBill(
        orderType: _currentOrderType.name,
        tableLabel: table?.label,
        customerName: _showCustomerForm ? _customer.name : null,
        customerMobile: _showCustomerForm ? _customer.mobile : null,
        billNumber: billNumber,
        items: billItems,
        // All totals come from the same MoneyCalcResult — single source
        // of truth. No re-calc, no float drift, no chance of the printed
        // bill disagreeing with the DB total.
        subtotal: bill.subtotal.rupees,
        discount: bill.discount.rupees,
        gst: bill.tax.rupees,
        deliveryCharge: bill.extra.rupees,
        grandTotal: bill.grandTotal.rupees,
      );
      if (!printed) {
        printerStatus = 'Could not connect to Bill printer (${printService.billPrinter})';
      }
    }

    if (!mounted) return;

    if (printed) {
      // For pickup/delivery (non-table) orders: mark as completed after bill print
      // so they disappear from the recent orders panel.
      if (table == null && effectiveOrderId.isNotEmpty) {
        // Settle through the shared logic so the sale is stored with its
        // bill number, final amount and settle time.
        await orderProvider.completeOrderWith(effectiveOrderId, _selectedPayment.name);
      }
      _msg('? Bill #$billNumber printed');
      Navigator.pop(context);
    } else {
      // Print failed but the order + bill are saved. Show error, then on OK
      // go back to home so the cashier can retry from Recent Orders.
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              Icon(printService.billPrinter.isEmpty ? Icons.print_disabled : Icons.warning_amber_rounded,
                  color: Colors.orange, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Text(printService.billPrinter.isEmpty
                    ? 'Printer Not Configured'
                    : 'Printer Not Connected'),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.orange.shade200),
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, color: Colors.orange.shade700, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        printerStatus,
                        style: TextStyle(fontSize: 14, color: Colors.orange.shade900, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.green.shade200),
                ),
                child: Row(
                  children: [
                    Icon(Icons.check_circle, color: Colors.green.shade700, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Bill #$billNumber saved in Recent Orders',
                        style: TextStyle(fontSize: 14, color: Colors.green.shade900, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'You can reprint this bill later from Recent Orders.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              style: TextButton.styleFrom(
                foregroundColor: Colors.blue.shade700,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              ),
              child: const Text('OK', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );
      if (!mounted) return;
      Navigator.pop(context);
    }
  }

  void _onSaveEBill() async {
    if (_busyAction != null) {
      debugPrint('_onSaveEBill: ignored (already busy: $_busyAction)');
      return;
    }
    debugPrint('_onSaveEBill: start');
    _lastActionId = _actSaveEBill;
    _actionHandlers[_actSaveEBill] = _onSaveEBill;
    _setBusy(_actSaveEBill);
    try {
      if (_orderItems.isEmpty) { _msg('Add items first'); return; }
      if (!_validateTableForDineIn()) return;
      final orderProvider = context.read<OrderProvider>();
      final tableProvider = context.read<TableProvider>();
      final table = _effectiveTable;
      await _persistCart();
      if (table != null) {
        final (combinedAmount, combinedCount) = await _computeTableTotals(table.id);
        // BUGFIX: 'runningKOT' (yellow) not 'running' (was light blue).
        await tableProvider.updateTableStatus(
          table.id,
          TableStatus.runningKOT,
          itemCount: combinedCount,
          amount: combinedAmount,
        );
        // Start the seat timer only for brand-new orders. For appends
        // (table already had a running order) updateTableStatus preserves
        // the existing kot_time, so we don't touch it here.
        if (table.kotTime == null) {
          await tableProvider.setKotTime(table.id, DateTime.now().toIso8601String());
        }
      }
      if (!mounted) return;
      _msg('Order saved');
      Navigator.pop(context);
    } catch (e, stack) {
      debugPrint('_onSaveEBill error: $e\n$stack');
      if (mounted) _msg('Save & EBill failed: $e');
    } finally {
      debugPrint('_onSaveEBill: end');
      _clearBusy();
    }
  }

  void _onKOT() async {
    if (_busyAction != null) {
      debugPrint('_onKOT: ignored (already busy: $_busyAction)');
      return;
    }
    debugPrint('_onKOT: start');
    _lastActionId = _actKOT;
    _actionHandlers[_actKOT] = _onKOT;
    _setBusy(_actKOT);
    try {
      if (_orderItems.isEmpty) {
        _msg('Add items first');
        return;
      }
      if (!_validateTableForDineIn()) return;
      if (!_cartDirty) {
        _msg('No new items to send');
        return;
      }

      final orderProvider = context.read<OrderProvider>();
      final tableProvider = context.read<TableProvider>();
      final table = _effectiveTable;

      // autoKot: false — this button creates its own KOT below (the old code
      // got TWO KOT records for every append: one auto, one here).
      final saveResult = await _persistCart(autoKot: false);
      final newItems = saveResult.newItems;
      final orderId = saveResult.orderId.isNotEmpty ? saveResult.orderId : (widget.orderId ?? '');
      if (orderId.isEmpty) {
        _msg('Could not save order');
        return;
      }
      if (newItems.isEmpty) {
        // Only removals / reductions — saved, nothing new for the kitchen.
        await _refreshTableAfterEdit();
        if (!mounted) return;
        _msg('Order updated');
        Navigator.pop(context);
        return;
      }

      // BUGFIX: actually generate the KOT. Previously this method just saved
      // the order and never wrote a row into `kots` / `kot_items`, so the
      // kitchen never saw a ticket and the KOT panel in Recent Orders was
      // empty. Now we create the KOT record.
      final kotNumber = await orderProvider.generateKOT(
        orderId: orderId,
        items: newItems,
      );

      if (table != null) {
        final (combinedAmount, combinedCount) = await _computeTableTotals(table.id);
        // BUGFIX: simplify — always promote blank → runningKOT (yellow).
        // Previously the ternary could resolve to TableStatus.running
        // (light blue) which looked wrong on the table card.
        final newStatus = table.status == TableStatus.blank
            ? TableStatus.runningKOT
            : table.status;
        await tableProvider.updateTableStatus(
          table.id,
          newStatus,
          itemCount: combinedCount,
          amount: combinedAmount,
        );
        // Start the seat timer only for brand-new orders. For appends
        // to a running table, updateTableStatus preserves kot_time.
        if (table.kotTime == null) {
          await tableProvider.setKotTime(table.id, DateTime.now().toIso8601String());
        }
      }

      if (!mounted) return;
      _msg('KOT #$kotNumber sent to kitchen');
      Navigator.pop(context);
    } catch (e, stack) {
      debugPrint('_onKOT error: $e\n$stack');
      if (mounted) _msg('KOT failed: $e');
    } finally {
      debugPrint('_onKOT: end');
      _clearBusy();
    }
  }

  void _onKOTAndPrint() async {
    if (_busyAction != null) {
      debugPrint('_onKOTAndPrint: ignored (already busy: $_busyAction)');
      return;
    }
    debugPrint('_onKOTAndPrint: start');
    _lastActionId = _actKOTAndPrint;
    _actionHandlers[_actKOTAndPrint] = _onKOTAndPrint;
    _setBusy(_actKOTAndPrint);
    try {
      if (_orderItems.isEmpty) {
        _msg('Add items first');
        return;
      }
      if (!_validateTableForDineIn()) return;
      if (!_cartDirty) {
        _msg('No new items to send');
        return;
      }

      final orderProvider = context.read<OrderProvider>();
      final tableProvider = context.read<TableProvider>();
      final table = _effectiveTable;

      // BUGFIX: save the order + create the KOT record FIRST, then attempt
      // the print. autoKot: false — this button makes its own KOT below.
      final saveResult = await _persistCart(autoKot: false);
      final newItems = saveResult.newItems;
      final orderId = saveResult.orderId.isNotEmpty ? saveResult.orderId : (widget.orderId ?? '');
      if (orderId.isEmpty) {
        _msg('Could not save order');
        return;
      }
      if (newItems.isEmpty) {
        await _refreshTableAfterEdit();
        if (!mounted) return;
        _msg('Order updated');
        Navigator.pop(context);
        return;
      }

      final kotNumber = await orderProvider.generateKOT(
        orderId: orderId,
        items: newItems,
      );

      if (table != null) {
        final (combinedAmount, combinedCount) = await _computeTableTotals(table.id);
        await tableProvider.updateTableStatus(
          table.id,
          TableStatus.runningKOT,
          itemCount: combinedCount,
          amount: combinedAmount,
        );
        // Start the seat timer only for brand-new orders. For appends
        // to a running table, updateTableStatus preserves kot_time.
        if (table.kotTime == null) {
          await tableProvider.setKotTime(table.id, DateTime.now().toIso8601String());
        }
      }

      // Now attempt the print (with a 10s hard cap inside PrintService).
      final printService = PrintService();
      // No await on loadSettings here — the cache means it's a no-op after
      // the first call. We DO need fresh settings if the user just changed
      // printers, so force a reload.
      await printService.loadSettings(force: true);

      // If the user clicked Cancel, bail out before hitting the printer
      // (DB writes above have already happened, so the KOT is in the
      // database and can be reprinted from Recent Orders).
      if (_cancelRequested) {
        debugPrint('_onKOTAndPrint: cancelled by user, skipping print');
        if (!mounted) return;
        _msg('Cancelled — KOT #$kotNumber saved without print');
        Navigator.pop(context);
        return;
      }

      bool printed = true;
      String printerStatus = '';
      if (printService.kotPrinter.isEmpty) {
        printed = false;
        printerStatus = 'No KOT printer configured in Settings';
      } else {
        // Detect repeat KOT only for dine-in tables
        bool isRepeat = false;
        if (table != null) {
          final db = await DatabaseHelper.database;
          final existing = await db.query('kots',
            where: "order_id IN (SELECT id FROM orders WHERE table_id = ? AND status IN ('active','printed')) AND kot_number != ?",
            whereArgs: [table.id, kotNumber],
          );
          isRepeat = existing.isNotEmpty;
        }

        if (_currentOrderType != OrderType.dineIn) {
          final ok = await printService.printKOT(
            kotNumber: kotNumber,
            orderType: _currentOrderType.name,
            tableLabel: null,
            customerName: _showCustomerForm ? _customer.name : null,
            customerMobile: _showCustomerForm ? _customer.mobile : null,
            items: newItems.map((i) => {'name': i.name, 'quantity': i.quantity, 'note': i.note}).toList(),
            orderNote: _orderNote.isNotEmpty ? _orderNote : null,
          );
          printed = ok;
          if (!ok) {
            printerStatus = 'Could not connect to KOT printer (${printService.kotPrinter})';
          }
        } else {
          final dineInItems = newItems.where((i) => !i.isParcel).toList();
          final parcelItems = newItems.where((i) => i.isParcel).toList();

          if (dineInItems.isNotEmpty) {
            final ok = await printService.printKOT(
              kotNumber: kotNumber,
              orderType: _currentOrderType.name,
              tableLabel: table?.label,
              customerName: _showCustomerForm ? _customer.name : null,
              customerMobile: _showCustomerForm ? _customer.mobile : null,
              items: dineInItems.map((i) => {'name': i.name, 'quantity': i.quantity, 'note': i.note}).toList(),
              isRepeatKOT: isRepeat,
              orderNote: _orderNote.isNotEmpty ? _orderNote : null,
            );
            if (!ok) {
              printed = false;
              printerStatus = 'Could not connect to KOT printer (${printService.kotPrinter})';
            }
          }
          if (parcelItems.isNotEmpty) {
            final ok = await printService.printKOT(
              kotNumber: kotNumber,
              orderType: _currentOrderType.name,
              tableLabel: table?.label,
              customerName: _showCustomerForm ? _customer.name : null,
              customerMobile: _showCustomerForm ? _customer.mobile : null,
              items: parcelItems.map((i) => {'name': i.name, 'quantity': i.quantity, 'note': i.note}).toList(),
              isParcelKOT: true,
              orderNote: _orderNote.isNotEmpty ? _orderNote : null,
            );
            if (!ok && printed) {
              printed = false;
              printerStatus = 'Could not connect to KOT printer (${printService.kotPrinter})';
            }
          }
        }
      }

      if (!mounted) return;
      debugPrint('KOT #$kotNumber print result: printed=$printed status=$printerStatus');

      if (printed) {
        // All good — go back to home
        _msg('? KOT #$kotNumber sent to kitchen');
        Navigator.pop(context);
      } else {
        // Print failed but the KOT is already in the database. Tell the user
        // it was saved, then go back to home when they click OK.
        await showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: Row(
              children: [
                Icon(printService.kotPrinter.isEmpty ? Icons.print_disabled : Icons.warning_amber_rounded,
                    color: Colors.orange, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(printService.kotPrinter.isEmpty
                      ? 'Printer Not Configured'
                      : 'Printer Not Connected'),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.orange.shade200),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: Colors.orange.shade700, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          printerStatus,
                          style: TextStyle(fontSize: 14, color: Colors.orange.shade900, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.green.shade200),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle, color: Colors.green.shade700, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'KOT #$kotNumber saved in Recent Orders',
                          style: TextStyle(fontSize: 14, color: Colors.green.shade900, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (printService.kotPrinter.isNotEmpty) ...[
                  const Text(
                    'You can print this KOT later from Recent Orders.',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ] else ...[
                  const Text(
                    'To enable printing, go to Settings ? Printer Configuration.',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.blue.shade700,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                ),
                child: const Text('OK', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        );
        if (!mounted) return;
        // KOT is saved in DB regardless of print success. Go back to home.
        Navigator.pop(context);
      }
    } catch (e, stack) {
      debugPrint('_onKOTAndPrint error: $e\n$stack');
      if (mounted) {
        _msg(e.toString().contains('database is locked')
            ? 'Database busy. Please try again.'
            : 'KOT & Print failed: $e');
      }
    } finally {
      debugPrint('_onKOTAndPrint: end');
      _clearBusy();
    }
  }

  /// Called when items are removed from an existing order (delta is empty but items changed).
  /// Replaces all order_items in DB for the current table's active order with the current cart.
  Future<void> _saveUpdatedOrderItems() async {
    final table = _effectiveTable;
    if (table == null) return;
    final db = await DatabaseHelper.database;
    final orderRows = await db.query('orders',
      where: "table_id = ? AND status IN ('active','printed')",
      whereArgs: [table.id]);
    if (orderRows.isEmpty) return;
    final orderId = orderRows.first['id'] as String;

    // BUGFIX: was N+1 individual DELETE/INSERT calls spread across
    // multiple `await`s with no transaction — if the app died or
    // lost the connection mid-update, the table could be left with
    // stale items, or with new items + an old total. Wrap the whole
    // "delete-secondary + replace-items + update-total" sequence in
    // a single transaction so it's atomic.
    final newTotal = Money.fromOrderItems(_orderItems).rupees;
    await db.transaction((txn) async {
      // Delete secondary order records (merged from multiple KOTs)
      for (int i = 1; i < orderRows.length; i++) {
        final secId = orderRows[i]['id'] as String;
        await txn.delete('order_items', where: "order_id = ?", whereArgs: [secId]);
        await txn.delete('orders', where: "id = ?", whereArgs: [secId]);
      }
      // Replace items on primary order
      await txn.delete('order_items', where: "order_id = ?", whereArgs: [orderId]);
      for (final item in _orderItems) {
        await txn.insert('order_items', {
          'order_id': orderId,
          'item_id': item.id,
          'item_name': item.name,
          'price': item.price,
          'quantity': item.quantity,
          'is_parcel': item.isParcel ? 1 : 0,
          'note': item.note,
        });
      }
      await txn.update('orders', {
        'total': newTotal,
        'updated_at': DateTime.now().toIso8601String(),
      }, where: "id = ?", whereArgs: [orderId]);
    });

    // Update table amount
    final tableProvider = context.read<TableProvider>();
    final orderProvider = context.read<OrderProvider>();
    final (combinedAmount, combinedCount) = await _computeTableTotals(table.id);
    // kot_time is intentionally NOT touched — updateTableStatus preserves it.
    await tableProvider.updateTableStatus(table.id, table.status, itemCount: combinedCount, amount: combinedAmount);
    await orderProvider.loadOrders();
    logOrderAppend(orderId: orderId, newItems: _orderItems.length, addedAmount: 0, newTotal: newTotal, kotNumber: null);
    _msg('Order updated');
  }

  void _onHold() async {
    if (_busyAction != null) {
      debugPrint('_onHold: ignored (already busy: $_busyAction)');
      return;
    }
    debugPrint('_onHold: start');
    _lastActionId = _actHold;
    _actionHandlers[_actHold] = _onHold;
    _setBusy(_actHold);
    try {
      if (_orderItems.isEmpty) { _msg('Add items first'); return; }
      final orderProvider = context.read<OrderProvider>();
      await orderProvider.holdOrder(
        type: _currentOrderType,
        items: _orderItems,
        tableId: _currentTable?.id,
        tableLabel: _currentTable?.label,
        customer: _showCustomerForm ? _customer : null,
      );
      if (!mounted) return;
      _msg('Order on hold');
      Navigator.pop(context);
    } catch (e, stack) {
      debugPrint('_onHold error: $e\n$stack');
      if (mounted) _msg('Hold failed: $e');
    } finally {
      debugPrint('_onHold: end');
      _clearBusy();
    }
  }

  void _msg(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 2), behavior: SnackBarBehavior.floating));
}

class _VariantCard extends StatefulWidget {
  final String name;
  final double price;
  final VoidCallback onTap;

  const _VariantCard({required this.name, required this.price, required this.onTap});

  @override
  State<_VariantCard> createState() => _VariantCardState();
}

class _VariantCardState extends State<_VariantCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: _hover ? AppColors.brandLighter : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _hover ? AppColors.brand : AppColors.border,
              width: _hover ? 1.5 : 1,
            ),
            boxShadow: _hover ? [
              BoxShadow(color: AppColors.brand.withValues(alpha: 0.12), blurRadius: 8, offset: const Offset(0, 3)),
            ] : null,
          ),
          child: Row(
            children: [
              // Radio indicator
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 18, height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: _hover ? AppColors.brand : AppColors.textTertiary,
                    width: 2,
                  ),
                ),
                child: _hover
                    ? Center(
                        child: Container(
                          width: 8, height: 8,
                          decoration: const BoxDecoration(color: AppColors.brand, shape: BoxShape.circle),
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  widget.name,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: _hover ? AppColors.brand : AppColors.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _hover ? AppColors.brand : AppColors.successLight,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: RupeeAmount(
                  amount: widget.price.toStringAsFixed(0),
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: _hover ? Colors.white : AppColors.success,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// BUGFIX: the previous loading state used a plain `CircularProgressIndicator`
/// inside an 18x18 `SizedBox`, which on a constrained-width button rendered
/// as a 1-pixel dash. This widget gives the spinner a contrasting dark
/// backdrop circle and a subtle scale pulse so the cashier can see at a
/// glance that work is happening.
class _PulsingSpinner extends StatefulWidget {
  const _PulsingSpinner();

  @override
  State<_PulsingSpinner> createState() => _PulsingSpinnerState();
}

class _PulsingSpinnerState extends State<_PulsingSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        // Pulse between 0.85 and 1.0
        final scale = 0.85 + 0.15 * _ctrl.value;
        // BUGFIX: previous version had a dark backdrop (alpha 0.18 black)
        // which was invisible on the dark blue-grey busy button — looked
        // like a tiny dash. New version uses a bright white ring + white
        // spinner so it's unmistakable on ANY busy gradient.
        return Transform.scale(
          scale: scale,
          child: SizedBox(
            width: 26,
            height: 26,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Bright white ring outline so the spinner has a visible
                // "container" against any background gradient
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.25),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.7),
                      width: 2,
                    ),
                  ),
                ),
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.6,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Modern order item row used in the right order panel of the billing screen.
/// Has its own hover/animation state for a more tactile feel:
///  - hover: subtle red-tinted background + soft shadow
///  - delete button: only reveals on hover (avoids accidental taps)
///  - qty stepper: bigger buttons with ripple feedback
///  - parcel tag: orange gradient when active
///  - amount: large, bold
class _OrderItemRow extends StatefulWidget {
  final OrderItem item;
  final int index;
  final bool isEditing;
  final bool isSettleMode;
  final bool showGujarati;
  final bool showHindi;
  final TextEditingController qtyController;
  final FocusNode focusNode;
  final VoidCallback onStartEdit;
  final VoidCallback onCommitEdit;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final VoidCallback onDelete;
  final VoidCallback onToggleParcel;
  final Widget Function() noteChipBuilder;

  const _OrderItemRow({
    required this.item,
    required this.index,
    required this.isEditing,
    required this.isSettleMode,
    required this.showGujarati,
    required this.showHindi,
    required this.qtyController,
    required this.focusNode,
    required this.onStartEdit,
    required this.onCommitEdit,
    required this.onDecrement,
    required this.onIncrement,
    required this.onDelete,
    required this.onToggleParcel,
    required this.noteChipBuilder,
  });

  @override
  State<_OrderItemRow> createState() => _OrderItemRowState();
}

class _OrderItemRowState extends State<_OrderItemRow> {
  bool _hover = false;
  bool _hoverDelete = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOutCubic,
        margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
        decoration: BoxDecoration(
          color: _hover ? const Color(0xFFFFFAFA) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: _hover
                ? AppColors.brandLighter
                : AppColors.border,
            width: 1,
          ),
          boxShadow: _hover
              ? [
                  BoxShadow(
                    color: AppColors.brand.withValues(alpha: 0.10),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // -- Serial number badge --
            Container(
              width: 22,
              height: 22,
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.brandLight, AppColors.brandLighter],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(6),
              ),
              alignment: Alignment.center,
              child: Text(
                '${widget.index + 1}',
                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.brandDark),
              ),
            ),
            // -- Name + parcel tag --
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // BUGFIX: order panel shows Gujarati/Hindi when toggle
                  // is on, instead of always-English.
                  Text(
                    item.getDisplayName(showGu: widget.showGujarati, showHi: widget.showHindi),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary, height: 1.2),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      // Parcel / Dine-In toggle
                      MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: widget.onToggleParcel,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              gradient: item.isParcel
                                  ? const LinearGradient(colors: [AppColors.warningDark, AppColors.warning])
                                  : null,
                              color: item.isParcel ? null : AppColors.surfaceAlt,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: item.isParcel
                                    ? AppColors.warning
                                    : AppColors.border,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  item.isParcel ? Icons.shopping_bag_outlined : Icons.restaurant_outlined,
                                  size: 10,
                                  color: item.isParcel ? Colors.white : AppColors.textTertiary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  item.isParcel ? 'Parcel' : 'Dine In',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: item.isParcel ? Colors.white : AppColors.textTertiary,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      widget.noteChipBuilder(),
                    ],
                  ),
                ],
              ),
            ),
            // -- QTY stepper --
            SizedBox(
              width: 110,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (!widget.isSettleMode) _qtyBtn(Icons.remove, widget.onDecrement),
                  const SizedBox(width: 4),
                  widget.isEditing
                      ? SizedBox(
                          width: 44,
                          height: 30,
                          child: TextField(
                            controller: widget.qtyController,
                            focusNode: widget.focusNode,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                            decoration: InputDecoration(
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
                              filled: true,
                              fillColor: AppColors.brandLighter,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: AppColors.brand, width: 1.5)),
                              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: AppColors.brand, width: 1.5)),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: AppColors.brand, width: 1.5)),
                            ),
                            onSubmitted: (_) => widget.onCommitEdit(),
                            onTapOutside: (_) => widget.onCommitEdit(),
                          ),
                        )
                      : MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            onTap: widget.onStartEdit,
                            child: Container(
                              width: 44,
                              height: 30,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [AppColors.surface, AppColors.surfaceAlt],
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                ),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: AppColors.border),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                _fmtQty(item.quantity),
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                              ),
                            ),
                          ),
                        ),
                  const SizedBox(width: 4),
                  if (!widget.isSettleMode) _qtyBtn(Icons.add, widget.onIncrement),
                ],
              ),
            ),
            // -- Amount --
            SizedBox(
              width: 70,
              child: RupeeAmount(
                amount: item.total.toStringAsFixed(0),
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: AppColors.textPrimary,
                textAlign: TextAlign.right,
              ),
            ),
            // -- Delete (hover-revealed red button) --
            if (!widget.isSettleMode)
              MouseRegion(
                onEnter: (_) => setState(() => _hoverDelete = true),
                onExit: (_) => setState(() => _hoverDelete = false),
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: widget.onDelete,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    width: 28,
                    height: 28,
                    margin: const EdgeInsets.only(left: 2),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: _hoverDelete
                          ? const LinearGradient(colors: [AppColors.brand, AppColors.brandDarker])
                          : null,
                      color: _hoverDelete ? null : (_hover ? AppColors.brandLight : Colors.transparent),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(
                      Icons.delete_outline_rounded,
                      size: 16,
                      color: _hoverDelete ? Colors.white : AppColors.textDisabled,
                    ),
                  ),
                ),
              )
            else
              const SizedBox(width: 30),
          ],
        ),
      ),
    );
  }

  String _fmtQty(double q) {
    if (q == q.toInt()) return q.toInt().toString();
    return q.toStringAsFixed(q.truncateToDouble() == q ? 0 : 1);
  }

  Widget _qtyBtn(IconData icon, VoidCallback onTap) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [AppColors.surface, AppColors.surfaceAlt],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: AppColors.border),
          ),
          child: Icon(icon, size: 14, color: AppColors.textSecondary),
        ),
      ),
    );
  }
}

/// Modern header icon button (used in the order panel top row for
/// customer, guests, note, merge, etc). Rounded square with hover lift
/// and a soft gradient on hover.
class _HeaderIconButton extends StatefulWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _HeaderIconButton({required this.icon, required this.onTap});

  @override
  State<_HeaderIconButton> createState() => _HeaderIconButtonState();
}

class _HeaderIconButtonState extends State<_HeaderIconButton> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOutCubic,
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: _hover
                  ? const LinearGradient(colors: [AppColors.brandLight, AppColors.surface], begin: Alignment.topLeft, end: Alignment.bottomRight)
                  : null,
              color: _hover ? null : Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _hover ? AppColors.brand.withValues(alpha: 0.4) : AppColors.border,
                width: 1,
              ),
              boxShadow: _hover
                  ? [
                      BoxShadow(
                        color: AppColors.brand.withValues(alpha: 0.18),
                        blurRadius: 5,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: Icon(
              widget.icon,
              size: 19,
              color: _hover ? AppColors.brandDark : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

