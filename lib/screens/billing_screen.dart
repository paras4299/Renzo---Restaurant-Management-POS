import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../data/database_helper.dart';
import '../models/menu_model.dart';
import '../models/order_model.dart';
import '../models/table_model.dart';
import '../providers/menu_provider.dart';
import '../providers/order_provider.dart';
import '../providers/table_provider.dart';
import '../utils/db_num.dart';
import '../utils/print_service.dart';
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
  final List<OrderItem> _orderItems = [];
  final Map<int, bool> _checkedItems = {}; // Track which items are verified
  PaymentMethod _selectedPayment = PaymentMethod.cash;
  bool _isPaid = false;
  bool _isLoyalty = false;
  bool _showCustomerForm = false;
  bool _showSidebar = false;
  bool _showMoreCharges = false;
  bool _useLocalLanguage = false;
  double _discountPercent = 0;
  double _discountFlat = 0;
  bool _discountIsPercent = true; // true = %, false = ₹ flat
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
  // Snapshot of items already saved in DB at the time we loaded this screen.
  // Key = name|price|isParcel  →  value = quantity at load time.
  // Used so KOT only persists/prints items NEWLY added in this session
  // (prevents doubling totals when reopening a running table via eye icon).
  final Map<String, double> _resumedQuantities = {};
  // Open order this screen is editing (loaded from DB). Null for a new order.
  String? _orderId;
  int _billNumber = 0;
  // Bill for the saved items has been printed and nothing changed since.
  bool _billPrinted = false;
  // Buttons stay disabled until the saved order has loaded from the DB, so a
  // quick click can never overwrite the table with an empty/partial cart.
  bool _ready = false;
  // Prevents double taps on Save/KOT/Settle running the same action twice.
  bool _busy = false;
  int _loadAttempts = 0;
  int? _editingQtyIndex;
  final TextEditingController _qtyEditController = TextEditingController();
  final FocusNode _qtyFocusNode = FocusNode();

  String _itemKey(OrderItem i) => OrderProvider.itemKey(i);

  /// Returns the table only when the current order type is Dine In.
  /// If the user switched to Pickup/Delivery after opening from a table, ignore the table.
  TableItem? get _effectiveTable => _currentOrderType == OrderType.dineIn ? widget.table : null;

  /// Settle panel is shown when the bill is printed (table or pickup/delivery
  /// opened from Recent). Items can STILL be added / removed in this mode —
  /// the bill is then re-printed with the same bill number.
  bool get _isSettleMode => _billPrinted || (widget.orderId != null && widget.table == null && _orderId != null);

  /// Current cart differs from what is saved in the DB.
  bool get _isDirty {
    final cur = <String, double>{};
    for (final it in _orderItems) {
      cur[_itemKey(it)] = (cur[_itemKey(it)] ?? 0) + it.quantity;
    }
    if (cur.length != _resumedQuantities.length) return true;
    for (final e in cur.entries) {
      if (((_resumedQuantities[e.key] ?? -1) - e.value).abs() > 0.0001) return true;
    }
    return false;
  }

  /// Quantity of this line that is already saved (sent to kitchen / on bill).
  double _savedQtyOf(OrderItem i) => _resumedQuantities[_itemKey(i)] ?? 0;

  @override
  void initState() {
    super.initState();
    _currentOrderType = widget.orderType;
    _showCustomerForm = false;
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
    // The DB is the single source of truth for anything already saved.
    // Opening a running/printed table (any entry point: tap, eye icon, recent
    // orders) always loads the FULL saved order, so items can be added,
    // reduced or removed at any stage — before KOT, after KOT, after bill print.
    if (widget.table != null || widget.orderId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadExistingOrder());
    } else {
      if (widget.resumeItems != null) _orderItems.addAll(widget.resumeItems!.map(_copyItem));
      _ready = true;
    }
    _loadLanguageSetting();
  }

  static OrderItem _copyItem(OrderItem i) => OrderItem(
      id: i.id, name: i.name, price: i.price, quantity: i.quantity, isParcel: i.isParcel, note: i.note);

  Future<void> _loadExistingOrder() async {
    final orderProvider = context.read<OrderProvider>();
    TableCart cart = const TableCart();
    try {
      if (widget.table != null) {
        cart = await orderProvider.loadTableCart(widget.table!.id);
      }
      if (cart.orderId == null && widget.orderId != null && widget.orderId!.isNotEmpty) {
        cart = await orderProvider.loadOrderCart(widget.orderId!);
      }
      final db = await DatabaseHelper.database;
      double savedDiscount = 0, savedDelivery = 0;
      if (cart.orderId != null) {
        final row = await db.query('orders', columns: ['discount', 'delivery_charge'], where: 'id = ?', whereArgs: [cart.orderId]);
        if (row.isNotEmpty) {
          savedDiscount = asDouble(row.first['discount']);
          savedDelivery = asDouble(row.first['delivery_charge']);
        }
      }
      if (!mounted) return;
      setState(() {
        _orderItems.clear();
        _resumedQuantities.clear();
        _orderItems.addAll(cart.items.map(_copyItem));
        for (final it in cart.items) {
          _resumedQuantities[_itemKey(it)] = (_resumedQuantities[_itemKey(it)] ?? 0.0) + it.quantity;
        }
        _orderId = cart.orderId;
        _billNumber = cart.billNumber;
        _billPrinted = cart.isPrinted;
        if (cart.orderId != null && widget.table == null) _currentOrderType = cart.type;
        if ((_orderNote.isEmpty) && (cart.orderNote?.isNotEmpty ?? false)) _orderNote = cart.orderNote!;
        final c = cart.customer;
        if (c != null && _customer.name.isEmpty && _customer.mobile.isEmpty) {
          _customer
            ..name = c.name
            ..mobile = c.mobile
            ..address = c.address
            ..locality = c.locality;
          _customerNameController.text = c.name;
          _customerMobileController.text = c.mobile;
          _customerAddressController.text = c.address;
          _customerLocalityController.text = c.locality;
        }
        // Restore discount / delivery used on the printed bill so settling
        // doesn't silently drop them.
        if (savedDiscount > 0) {
          _discountIsPercent = false;
          _discountFlat = savedDiscount;
          _discountController.text = savedDiscount.toStringAsFixed(savedDiscount % 1 == 0 ? 0 : 2);
        }
        if (savedDelivery > 0) {
          _deliveryCharge = savedDelivery;
          _deliveryController.text = savedDelivery.toStringAsFixed(savedDelivery % 1 == 0 ? 0 : 2);
        }
        // Items carried over from a held order / "Select Table" are NEW items:
        // add them on top of what is saved.
        if (widget.orderId == null && widget.resumeItems != null) {
          for (final it in widget.resumeItems!) {
            final idx = _orderItems.indexWhere((o) => _itemKey(o) == _itemKey(it));
            if (idx >= 0) {
              _orderItems[idx].quantity += it.quantity;
            } else {
              _orderItems.add(_copyItem(it));
            }
          }
        }
        _ready = true;
      });
    } catch (e) {
      // Never let the user edit on top of an order we could not read — saving
      // would overwrite it. Retry a few times, then ask them to reopen.
      if (!mounted) return;
      _loadAttempts++;
      if (_loadAttempts < 4) {
        Future.delayed(const Duration(milliseconds: 800), () { if (mounted) _loadExistingOrder(); });
      } else {
        _msg('Could not load the saved order ($e). Please go back and open the table again.');
      }
    }
  }

  /// Re-reads the saved order from the DB (discarding unsaved edits).
  Future<void> _loadFullOrderIntoCart() async {
    if (_isDirty) {
      final ok = await _confirm('Discard unsaved changes?', 'Reload the saved order and discard the changes made on this screen?', 'Reload');
      if (!ok) return;
    }
    setState(() => _ready = false);
    await _loadExistingOrder();
  }

  Future<void> _loadLanguageSetting() async {
    final db = await DatabaseHelper.database;
    try {
      final rows = await db.query('settings');
      bool gstEnabled = false;
      for (final row in rows) {
        final key = row['key'] as String;
        final value = row['value'] as String? ?? '';
        if (key == 'display_language' && mounted) {
          setState(() => _useLocalLanguage = value == 'gujarati');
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
    if (!_ready) return;
    if (item.hasVariants) {
      _showVariantPicker(item);
    } else {
      setState(() {
        final idx = _orderItems.indexWhere((o) => o.id == item.id && o.note.isEmpty && !o.isParcel);
        if (idx >= 0) {
          _orderItems[idx].quantity += 1;
        } else {
          _orderItems.add(OrderItem(id: item.id, name: item.name, price: item.price));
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
                    colors: [Color(0xFFFFF5F5), Color(0xFFFFEBEE)],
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
                          BoxShadow(color: const Color(0xFFE53935).withValues(alpha: 0.15), blurRadius: 8, offset: const Offset(0, 2)),
                        ],
                      ),
                      child: const Icon(Icons.restaurant_menu, color: Color(0xFFE53935), size: 22),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF1A1D26),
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
                              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFFE53935)),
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
                          child: const Icon(Icons.close, size: 18, color: Color(0xFF888888)),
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
                      decoration: BoxDecoration(color: const Color(0xFFE53935), borderRadius: BorderRadius.circular(2)),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'CHOOSE YOUR OPTION',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF555555), letterSpacing: 1),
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
                        final variantName = '${item.name} (${variant.name})';
                        setState(() {
                          final idx = _orderItems.indexWhere((o) => o.id == variantId && o.note.isEmpty && !o.isParcel);
                          if (idx >= 0) {
                            _orderItems[idx].quantity += 1;
                          } else {
                            _orderItems.add(OrderItem(id: variantId, name: variantName, price: variant.price));
                          }
                        });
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
                  color: Color(0xFFFAFBFC),
                  borderRadius: BorderRadius.vertical(bottom: Radius.circular(16)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.info_outline, size: 13, color: Color(0xFF888888)),
                    const SizedBox(width: 6),
                    const Text(
                      'Tap any variant to add to order',
                      style: TextStyle(fontSize: 11, color: Color(0xFF888888), fontWeight: FontWeight.w500),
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

  void _decrementQty(int index) {
    if (index < 0 || index >= _orderItems.length) return;
    final item = _orderItems[index];
    if (item.quantity > 1) {
      setState(() => item.quantity -= 1);
    } else {
      _removeItem(index);
    }
  }

  /// Removes a cart line. Lines already saved (sent to kitchen / on a printed
  /// bill) ask for confirmation first, so nothing disappears by a mis-tap.
  Future<void> _removeItem(int index) async {
    if (index < 0 || index >= _orderItems.length) return;
    final item = _orderItems[index];
    if (_savedQtyOf(item) > 0) {
      final where = _billPrinted ? 'is on the printed bill' : 'was already sent to the kitchen';
      final ok = await _confirm(
        'Remove ${item.name}?',
        'This item $where. It will be removed from the order${_billPrinted ? ' and the bill must be printed again' : ''}.',
        'Remove',
      );
      if (!ok || !mounted) return;
    }
    setState(() {
      final i = _orderItems.indexOf(item);
      if (i >= 0) _orderItems.removeAt(i);
      _checkedItems.clear();
      _editingQtyIndex = null;
    });
  }

  Future<bool> _confirm(String title, String message, String okLabel) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        content: SizedBox(width: 360, child: Text(message, style: const TextStyle(fontSize: 13, color: Color(0xFF555555)))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
            child: Text(okLabel, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
    return r == true;
  }

  void _startQtyEdit(int index) {
    _qtyEditController.text = _fmtQty(_orderItems[index].quantity);
    _qtyEditController.selection = TextSelection(baseOffset: 0, extentOffset: _qtyEditController.text.length);
    setState(() => _editingQtyIndex = index);
    Future.delayed(const Duration(milliseconds: 30), () => _qtyFocusNode.requestFocus());
  }

  void _commitQtyEdit(int index) {
    if (_editingQtyIndex != index) return; // already committed (submit + tap-outside)
    final val = double.tryParse(_qtyEditController.text.trim());
    setState(() {
      _editingQtyIndex = null;
      if (index >= 0 && index < _orderItems.length && val != null && val > 0 && val <= 9999) {
        _orderItems[index].quantity = val;
      }
    });
    // Typing 0 removes the line (with confirmation if it was saved).
    if (val != null && val == 0) _removeItem(index);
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
                            height: 50,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: const BoxDecoration(
                              color: Color(0xFF2D2D2D),
                            ),
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                children: [
                                  const Padding(
                                    padding: EdgeInsets.only(left: 12),
                                    child: Icon(Icons.search, size: 18, color: Color(0xFF999999)),
                                  ),
                                  Expanded(
                                    child: TextField(
                                      controller: _searchController,
                                      onChanged: (val) => setState(() => _searchQuery = val),
                                      decoration: const InputDecoration(
                                        hintText: 'Search Item',
                                        hintStyle: TextStyle(fontSize: 13, color: Color(0xFF999999)),
                                        border: InputBorder.none,
                                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                                        isDense: true,
                                      ),
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  ),
                                  if (_searchQuery.isNotEmpty)
                                    InkWell(
                                      onTap: () => setState(() { _searchController.clear(); _searchQuery = ''; }),
                                      child: const Padding(
                                        padding: EdgeInsets.only(right: 12),
                                        child: Icon(Icons.close, size: 16, color: Color(0xFF999999)),
                                      ),
                                    ),
                                ],
                              ),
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

  // â”€â”€â”€ TOP BAR (same as home) â”€â”€â”€
  Widget _buildTopBar() {
    return TopNavBar(
      onMenuTap: () => setState(() => _showSidebar = !_showSidebar),
      onNewOrder: () => Navigator.pop(context),
      onOrdersTap: () => Navigator.pop(context, 'openOrders'),
      onRecentTap: () => Navigator.pop(context, 'openRecent'),
      onHoldTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HoldOrdersScreen())),
    );
  }

  Widget _buildSearchBox(String hint) {
    return Container(
      width: 110,
      height: 30,
      decoration: BoxDecoration(
        color: const Color(0xFFF5F5F5),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: const Color(0xFFE0E0E0)),
      ),
      child: Row(
        children: [
          const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.search, size: 14, color: Color(0xFF999999))),
          Expanded(
            child: TextField(
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: const TextStyle(fontSize: 11, color: Color(0xFF999999)),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                isDense: true,
              ),
              style: const TextStyle(fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  // â”€â”€â”€ CATEGORY SIDEBAR (dark red like PetPooja) â”€â”€â”€
  Widget _buildCategorySidebar() {
    final categories = context.watch<MenuProvider>().categories;
    return Container(
      width: 160,
      decoration: const BoxDecoration(
        color: Color(0xFF2B2D3A),
        border: Border(right: BorderSide(color: Color(0xFF1A1C26))),
      ),
      child: ListView.builder(
        padding: EdgeInsets.zero,
        itemCount: categories.length,
        itemBuilder: (context, index) {
          final isSelected = index == _selectedCategoryIndex;
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: InkWell(
              onTap: () => setState(() => _selectedCategoryIndex = index),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                decoration: BoxDecoration(
                  color: isSelected ? const Color(0xFFE53935) : Colors.transparent,
                  border: const Border(bottom: BorderSide(color: Color(0xFF353849), width: 0.5)),
                ),
                child: Text(
                  _useLocalLanguage ? categories[index].showName : categories[index].name,
                  style: TextStyle(
                    color: isSelected ? Colors.white : const Color(0xFFCDD1DC),
                    fontSize: 15,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    height: 1.3,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // â”€â”€â”€ MENU GRID â”€â”€â”€
  Widget _buildMenuGrid() {
    final categories = context.watch<MenuProvider>().categories;
    if (categories.isEmpty) {
      return Container(
        color: const Color(0xFFEEEEEE),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFEBEE),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.restaurant_menu_outlined, size: 48, color: Color(0xFFD32F2F)),
              ),
              const SizedBox(height: 16),
              const Text(
                'No Menu Items',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF333333)),
              ),
              const SizedBox(height: 6),
              const Text(
                'Go to Settings → Menu to add items or import CSV',
                style: TextStyle(fontSize: 12, color: Color(0xFF888888)),
              ),
            ],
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
    return Container(
      color: const Color(0xFFF5F6FA),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          // Petpooja-style: 4 columns, items are wide but compact
          final crossAxisCount = width > 1200 ? 4 : width > 900 ? 3 : width > 600 ? 2 : 2;
          // Calculate item width and set fixed height
          return GridView.builder(
            padding: const EdgeInsets.all(6),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 220,
              mainAxisExtent: 68,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              final dotColor = item.isVeg ? const Color(0xFF43A047) : const Color(0xFFD32F2F);
              return MenuItemCard(
                name: _useLocalLanguage ? item.showName : item.name,
                price: item.price,
                hasVariants: item.hasVariants,
                vegColor: dotColor,
                onTap: () => _addItemToOrder(item),
              );
            },
          );
        },
      ),
    );
  }

  // â”€â”€â”€ ORDER PANEL â”€â”€â”€
  Widget _buildOrderPanel() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(left: BorderSide(color: Color(0xFFE0E0E0))),
      ),
      child: Column(
        children: [
          _buildOrderTypeTabs(),
          _buildOrderHeader(),
          _buildItemsHeader(),
          Expanded(
            child: !_ready
                ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                    SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.5, color: Color(0xFFE53935))),
                    SizedBox(height: 10),
                    Text('Loading saved order…', style: TextStyle(fontSize: 12, color: Color(0xFF888888))),
                  ]))
                : _buildItemsList(),
          ),
          if (_ready && _orderId != null) _buildStatusBanner(),
          _buildTotalBar(),
          AbsorbPointer(
            absorbing: _busy || !_ready,
            child: Opacity(
              opacity: (_busy || !_ready) ? 0.55 : 1,
              child: _isSettleMode
                  ? _buildSettlePanel()
                  : Column(mainAxisSize: MainAxisSize.min, children: [
                      _buildPaymentBar(),
                      _buildActionButtons(),
                    ]),
            ),
          ),
        ],
      ),
    );
  }

  /// Shows the bill number, print state and unsaved changes of a saved order.
  Widget _buildStatusBanner() {
    final dirty = _isDirty;
    final Color color;
    final IconData icon;
    final String text;
    if (dirty && _billPrinted) {
      color = const Color(0xFFE65100);
      icon = Icons.warning_amber_rounded;
      text = 'Bill #$_billNumber changed after printing — use "Save & Print" to print the updated bill';
    } else if (dirty) {
      color = const Color(0xFF1565C0);
      icon = Icons.edit_outlined;
      text = 'Unsaved changes on Bill #$_billNumber — press KOT or Save to apply';
    } else if (_billPrinted) {
      color = const Color(0xFF2E7D32);
      icon = Icons.receipt_long_outlined;
      text = 'Bill #$_billNumber printed — you can still add or remove items';
    } else {
      color = const Color(0xFF5A5F72);
      icon = Icons.receipt_outlined;
      text = 'Bill #$_billNumber · running order';
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        border: Border(top: BorderSide(color: color.withValues(alpha: 0.25))),
      ),
      child: Row(children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: color))),
        if (dirty)
          InkWell(
            onTap: _loadFullOrderIntoCart,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text('Undo', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: color, decoration: TextDecoration.underline)),
            ),
          ),
      ]),
    );
  }

  Widget _buildOrderTypeTabs() {
    return Container(
      height: 44,
      decoration: const BoxDecoration(
        color: Color(0xFF2D2D2D),
        border: Border(bottom: BorderSide(color: Color(0xFF1A1A1A), width: 1)),
      ),
      child: Row(
        children: [
          _tab('Dine In', OrderType.dineIn, const Color(0xFFE53935)),
          _tab('Delivery', OrderType.delivery, const Color(0xFFD32F2F)),
          _tab('Pick Up', OrderType.pickUp, const Color(0xFFF9A825)),
        ],
      ),
    );
  }

  Widget _tab(String label, OrderType type, Color activeColor) {
    final isActive = _currentOrderType == type;
    return Expanded(
      child: InkWell(
        onTap: () {
          if (type == _currentOrderType) return;
          if (widget.table != null && _orderId != null && type != OrderType.dineIn) {
            _msg('This table already has a saved order. Settle it or move it with "Change Table".');
            return;
          }
          setState(() {
            _currentOrderType = type;
            _showCustomerForm = false;
          });
        },
        child: Container(
          decoration: BoxDecoration(
            color: isActive ? activeColor : Colors.transparent,
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: isActive ? Colors.white : const Color(0xFF888888),
                fontSize: 14,
                fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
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
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFE8E8E8)))),
      child: Row(
        children: [
          // Table number - only for dine in
          if (isDineIn && widget.table != null)
            InkWell(
              onTap: () {
                if (_orderItems.isEmpty) { _msg('Add items before changing table'); return; }
                _showChangeTableDialog();
              },
              borderRadius: BorderRadius.circular(4),
              child: Container(
                width: 40, height: 40,
                decoration: BoxDecoration(border: Border.all(color: const Color(0xFFBDBDBD)), borderRadius: BorderRadius.circular(4)),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.table_bar_outlined, size: 16, color: Color(0xFF555555)),
                    Text(widget.table!.label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF1565C0))),
                  ],
                ),
              ),
            ),
          // Select Table button — only when dine in & no table
          if (isDineIn && widget.table == null)
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: InkWell(
                onTap: _showSelectTableDialog,
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFEBEE),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFE53935)),
                  ),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.table_bar_outlined, size: 14, color: Color(0xFFE53935)),
                    SizedBox(width: 6),
                    Text('Select Table', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFFE53935))),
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
                        color: const Color(0xFFFF8F00),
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
          if (_orderId != null && _isDirty)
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
                      color: const Color(0xFFE3F2FD),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFF1976D2)),
                    ),
                    child: const Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.visibility_outlined, size: 14, color: Color(0xFF1976D2)),
                      SizedBox(width: 5),
                      Text('Reload Saved', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF1976D2))),
                    ]),
                  ),
                ),
              ),
            ),
          const Spacer(),
          // Section/type label
          if (isDineIn && widget.table != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(color: const Color(0xFFF9A825), borderRadius: BorderRadius.circular(4)),
              child: Text(widget.table!.section, style: const TextStyle(color: Colors.black87, fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          if (!isDineIn)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: _currentOrderType == OrderType.pickUp ? const Color(0xFFF9A825) : const Color(0xFFD32F2F),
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: Container(
          width: 38, height: 38,
          decoration: BoxDecoration(border: Border.all(color: const Color(0xFFDDDDDD)), borderRadius: BorderRadius.circular(5), color: Colors.white),
          child: Icon(icon, size: 20, color: const Color(0xFF555555)),
        ),
      ),
    );
  }

  void _showChangeTableDialog() {
    final tableProvider = context.read<TableProvider>();
    final allTables = <Map<String, dynamic>>[];
    for (final sec in tableProvider.sections) {
      for (final t in sec.tables) {
        if (t.status == TableStatus.blank) {
          allTables.add({'id': t.id, 'label': t.label, 'section': sec.name});
        }
      }
    }
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Row(children: [
        const Icon(Icons.swap_horiz, size: 20, color: Color(0xFF1565C0)),
        const SizedBox(width: 10),
        Text('Change Table (Current: ${widget.table?.label ?? "-"})', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
      ]),
      content: SizedBox(width: 320, child: allTables.isEmpty
        ? const Text('No empty tables available', style: TextStyle(fontSize: 13, color: Color(0xFF999999)))
        : SizedBox(height: 200, child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, childAspectRatio: 1.2, crossAxisSpacing: 8, mainAxisSpacing: 8),
            itemCount: allTables.length,
            itemBuilder: (ctx, i) {
              final t = allTables[i];
              return InkWell(
                onTap: () {
                  Navigator.pop(ctx);
                  _run(() => _moveToTable(t['id'] as String, t['label'] as String));
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFE0E0E0))),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(t['label'], style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    Text(t['section'], style: const TextStyle(fontSize: 9, color: Color(0xFF999999))),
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
          Icon(Icons.table_bar_outlined, size: 20, color: Color(0xFFE53935)),
          SizedBox(width: 10),
          Text('Select Table', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ]),
        content: SizedBox(
          width: 360,
          child: allTables.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.info_outline, size: 32, color: Color(0xFFBDBDBD)),
                    SizedBox(height: 8),
                    Text('No empty tables available', style: TextStyle(fontSize: 13, color: Color(0xFF999999))),
                    SizedBox(height: 4),
                    Text('Add tables from Home → "Add Table"', style: TextStyle(fontSize: 11, color: Color(0xFFBDBDBD))),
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
                            // Navigate to billing screen with selected table
                            final orderProvider = context.read<OrderProvider>();
                            Navigator.pushReplacement(
                              context,
                              MaterialPageRoute(
                                builder: (_) => BillingScreen(
                                  orderType: OrderType.dineIn,
                                  table: TableItem(id: t['id'], label: t['label'], section: t['section']),
                                  resumeItems: _orderItems.isNotEmpty ? List.from(_orderItems) : null,
                                ),
                              ),
                            ).then((_) {
                              if (mounted) {
                                tableProvider.loadTables();
                                orderProvider.loadOrders();
                              }
                            });
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFFE0E0E0)),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(t['label'], style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF222222))),
                                const SizedBox(height: 2),
                                Text(t['section'], style: const TextStyle(fontSize: 9, color: Color(0xFF999999))),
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
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)), child: const Text('Save', style: TextStyle(color: Colors.white))),
      ],
    ));
  }

  void _showOrderNoteDialog() {
    final noteC = TextEditingController(text: _orderNote);
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Row(children: [
        const Icon(Icons.edit_note_outlined, size: 20, color: Color(0xFFD32F2F)),
        const SizedBox(width: 10),
        const Text('Order Note', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const Spacer(),
        if (_orderNote.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: const Color(0xFFFFF8E1), borderRadius: BorderRadius.circular(10)),
            child: const Text('SAVED', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Color(0xFFFF8F00))),
          ),
      ]),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('This note will print at the bottom of every KOT sent for this order.', style: TextStyle(fontSize: 11, color: Color(0xFF888888))),
            const SizedBox(height: 12),
            TextField(
              controller: noteC,
              maxLines: 4,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'e.g. Less spicy, no onion, table near window...',
                hintStyle: const TextStyle(fontSize: 12, color: Color(0xFFBDBDBD)),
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
            child: const Text('Clear', style: TextStyle(color: Color(0xFFD32F2F))),
          ),
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () {
            setState(() => _orderNote = noteC.text.trim());
            Navigator.pop(ctx);
            _msg(_orderNote.isEmpty ? 'Note cleared' : 'Order note saved');
          },
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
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
    final int billNumber = _orderId != null
        ? await orderProvider.getBillNumber(_orderId!)
        : (table != null ? await orderProvider.getBillNumberForTable(table.id) : orderProvider.currentBillCounter + 1);
    final printed = await printService.printBill(
      orderType: _currentOrderType.name,
      tableLabel: table?.label,
      customerName: _showCustomerForm ? _customer.name : null,
      customerMobile: _showCustomerForm ? _customer.mobile : null,
      billNumber: billNumber,
      items: _billLines(),
      subtotal: _total,
      discount: _discountAmount,
      gst: _gstAmount,
      deliveryCharge: _deliveryCharge,
      grandTotal: _grandTotal,
    );
    if (!mounted) return;
    _msg(printed ? 'Bill sent to printer' : 'Printer not configured. Go to Settings → Printer');
  }

  void _showMergeBillDialog() {
    if (widget.table == null) return;
    final tableProvider = context.read<TableProvider>();
    // Get other active tables (not current one)
    final activeTables = <Map<String, dynamic>>[];
    for (final sec in tableProvider.sections) {
      for (final t in sec.tables) {
        if (t.id != widget.table!.id && t.status != TableStatus.blank) {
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
        const Icon(Icons.merge, size: 20, color: Color(0xFF1565C0)),
        const SizedBox(width: 10),
        Text('Merge Bill into ${widget.table!.label}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
      ]),
      content: SizedBox(width: 320, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Select table to merge into this bill:', style: TextStyle(fontSize: 12, color: Color(0xFF888888))),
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
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFE0E0E0))),
                child: Row(children: [
                  Container(width: 36, height: 36, decoration: BoxDecoration(color: const Color(0xFFFFF8E1), borderRadius: BorderRadius.circular(8)),
                    child: Center(child: Text(t['label'], style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)))),
                  const SizedBox(width: 12),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Table ${t['label']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    Text(t['section'], style: const TextStyle(fontSize: 11, color: Color(0xFF888888))),
                  ]),
                  const Spacer(),
                  Text('\u20B9${(t['amount'] as double).toStringAsFixed(0)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF2E7D32))),
                ]),
              ),
            );
          },
        )),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel'))],
    ));
  }

  /// Moves this table's whole open order (incl. printed bill, KOTs and the
  /// running timer) to an empty table.
  Future<void> _moveToTable(String toId, String toLabel) async {
    final from = widget.table;
    if (from == null) return;
    if (_isDirty || _orderId == null) await _persist();
    final db = await DatabaseHelper.database;
    final tableProvider = context.read<TableProvider>();
    final src = await db.query('tables', columns: ['kot_time'], where: 'id = ?', whereArgs: [from.id]);
    final kotTime = src.isNotEmpty ? src.first['kot_time'] as String? : null;
    final now = DateTime.now().toIso8601String();
    await db.transaction((txn) async {
      await txn.update('orders', {'table_id': toId, 'table_label': toLabel, 'updated_at': now},
          where: "table_id = ? AND status IN ('active','printed')", whereArgs: [from.id]);
      // Carry the timer over so it keeps counting from the first order.
      await txn.update('tables', {'status': 'running', 'kot_time': kotTime ?? now}, where: 'id = ?', whereArgs: [toId]);
    });
    await tableProvider.refreshTableFromOrders(toId);
    await tableProvider.refreshTableFromOrders(from.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Order moved to table $toLabel'), backgroundColor: const Color(0xFF43A047), behavior: SnackBarBehavior.floating));
    Navigator.pop(context);
  }

  /// Merges another table's open order (items, KOTs) into this table's bill.
  Future<void> _mergeTables(String fromTableId, String fromLabel) async {
    await _run(() async {
      final current = widget.table;
      if (current == null) return;
      final db = await DatabaseHelper.database;
      final other = await db.query('orders', columns: ['id'],
          where: "table_id = ? AND status IN ('active','printed')", whereArgs: [fromTableId]);
      if (other.isEmpty) { _msg('No open order on table $fromLabel'); return; }
      // Save this table first so nothing typed here is lost.
      if (_isDirty || (_orderId == null && _orderItems.isNotEmpty)) await _persist();
      if (!mounted) return;
      final tableProvider = context.read<TableProvider>();
      final orderProvider = context.read<OrderProvider>();
      await db.update('orders', {'table_id': current.id, 'table_label': current.label, 'updated_at': DateTime.now().toIso8601String()},
          where: "table_id = ? AND status IN ('active','printed')", whereArgs: [fromTableId]);
      // Reload everything now on this table and save once to merge into one bill.
      final cart = await orderProvider.loadTableCart(current.id);
      await orderProvider.syncOrder(
        type: OrderType.dineIn, items: cart.items, tableId: current.id, tableLabel: current.label,
      );
      await tableProvider.refreshTableFromOrders(fromTableId);
      await tableProvider.refreshTableFromOrders(current.id);
      if (!mounted) return;
      setState(() => _ready = false);
      await _loadExistingOrder();
      _msg('Merged table $fromLabel into ${current.label}');
    });
  }

  Widget _hIcon(IconData icon) {
    return _hIconTap(icon, () {});
  }

  Widget _buildCustomerForm() {
    final isDineIn = _currentOrderType == OrderType.dineIn;
    final isDelivery = _currentOrderType == OrderType.delivery;
    final isPickUp = _currentOrderType == OrderType.pickUp;

    // Tag info based on order type
    final tagLabel = isDineIn
        ? (widget.table?.section ?? 'Dine In')
        : isPickUp ? 'Pick Up' : 'Delivery';
    final tagColor = isDineIn
        ? const Color(0xFFF9A825)
        : isPickUp ? const Color(0xFFFF8F00) : const Color(0xFFD32F2F);
    final tagTextColor = isDineIn ? Colors.black87 : Colors.white;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: Color(0xFFE8E8E8)))),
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
          SizedBox(width: 65, child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF555555)))),
          Expanded(
            child: Container(
              height: 34,
              decoration: BoxDecoration(color: const Color(0xFFF8F8F8), border: Border.all(color: const Color(0xFFE8E8E8)), borderRadius: BorderRadius.circular(6)),
              child: TextField(
                controller: controller,
                onChanged: onChanged,
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: const TextStyle(fontSize: 12, color: Color(0xFFBDBDBD)),
                  prefixIcon: Icon(icon, size: 16, color: const Color(0xFF999999)),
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

  // ─── ITEMS HEADER & LIST ───
  Widget _buildItemsHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      color: const Color(0xFFF8F9FC),
      child: Row(
        children: [
          const Expanded(
            child: Text('ITEM', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF9CA3B4), letterSpacing: 0.8)),
          ),
          Container(
            width: 108,
            alignment: Alignment.center,
            child: const Text('QTY', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF9CA3B4), letterSpacing: 0.8)),
          ),
          Container(
            width: 64,
            alignment: Alignment.centerRight,
            child: const Text('AMOUNT', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF9CA3B4), letterSpacing: 0.8)),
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
                const Text('No Item Selected', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF444444))),
                const SizedBox(height: 4),
                const Text('Please Select Item from Left Menu', style: TextStyle(fontSize: 11, color: Color(0xFF999999))),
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
        return Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
          decoration: BoxDecoration(
            color: Colors.white,
            border: const Border(bottom: BorderSide(color: Color(0xFFF0F1F5))),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // \u2500\u2500 Serial number \u2500\u2500
              Container(
                width: 20,
                height: 20,
                margin: const EdgeInsets.only(right: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F8),
                  borderRadius: BorderRadius.circular(4),
                ),
                alignment: Alignment.center,
                child: Text(
                  '${index + 1}',
                  style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF9CA3B4)),
                ),
              ),
              // \u2500\u2500 Name + parcel tag \u2500\u2500
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.name,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xFF1A1D26)),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: () => setState(() => item.isParcel = !item.isParcel),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: item.isParcel ? const Color(0xFFFFF3E0) : const Color(0xFFF3F4F8),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: item.isParcel ? const Color(0xFFFF8F00) : const Color(0xFFE4E7EC),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                item.isParcel ? Icons.shopping_bag_outlined : Icons.restaurant_outlined,
                                size: 10,
                                color: item.isParcel ? const Color(0xFFFF8F00) : const Color(0xFF9CA3B4),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                item.isParcel ? 'Parcel' : 'Dine In',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: item.isParcel ? const Color(0xFFFF8F00) : const Color(0xFF9CA3B4),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    _noteChip(item),
                    if (_orderId != null) _changeChip(item),
                      ],
                    ),
                  ],
                ),
              ),
              // \u2500\u2500 QTY stepper \u2500\u2500
              SizedBox(
                width: 108,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _qtyBtn(Icons.remove, () => _decrementQty(index)),
                    const SizedBox(width: 4),
                    isEditing
                        ? SizedBox(
                            width: 42,
                            height: 30,
                            child: TextField(
                              controller: _qtyEditController,
                              focusNode: _qtyFocusNode,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF1A1D26)),
                              decoration: InputDecoration(
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
                                filled: true,
                                fillColor: const Color(0xFFFFF5F5),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: Color(0xFFE53935), width: 1.5)),
                                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: Color(0xFFE53935), width: 1.5)),
                                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: Color(0xFFE53935), width: 1.5)),
                              ),
                              onSubmitted: (_) => _commitQtyEdit(index),
                              onTapOutside: (_) => _commitQtyEdit(index),
                            ),
                          )
                        : MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: GestureDetector(
                              onTap: () => _startQtyEdit(index),
                              child: Container(
                                width: 42,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8F9FC),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: const Color(0xFFE4E7EC)),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  _fmtQty(item.quantity),
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF1A1D26)),
                                ),
                              ),
                            ),
                          ),
                    const SizedBox(width: 4),
                    _qtyBtn(Icons.add, () => _incrementQty(index)),
                  ],
                ),
              ),
              // \u2500\u2500 Amount \u2500\u2500
              SizedBox(
                width: 64,
                child: Text(
                  '\u20B9${item.total.toStringAsFixed(0)}',
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF1A1D26)),
                ),
              ),
              // \u2500\u2500 Delete (always available; saved items ask to confirm) \u2500\u2500
              ...[
                const SizedBox(width: 6),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: InkWell(
                    onTap: () => _removeItem(index),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(6)),
                      child: const Icon(Icons.delete_outline, size: 16, color: Color(0xFFE57373)),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _qtyBtn(IconData icon, VoidCallback onTap) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 26, height: 26,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFFE4E7EC)),
            color: Colors.white,
          ),
          child: Icon(icon, size: 13, color: const Color(0xFF5A5F72)),
        ),
      ),
    );
  }

  // â”€â”€â”€ TOTAL, PAYMENT, ACTIONS â”€â”€â”€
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
                  color: const Color(0xFFFCFCFE),
                  border: const Border(top: BorderSide(color: Color(0xFFEEEFF3))),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 4, offset: const Offset(0, -2))],
                ),
                child: Column(
              children: [
                // Subtotal row
                _chargeDisplayRow('Subtotal', '\u20B9${_total.toStringAsFixed(2)}', null),
                const SizedBox(height: 10),
                // Discount with % / ₹ toggle
                Row(children: [
                  const SizedBox(width: 70, child: Text('Discount', style: TextStyle(fontSize: 12, color: Color(0xFF555555)))),
                  // Toggle % or ₹
                  Container(
                    decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE0E0E0)), borderRadius: BorderRadius.circular(6)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      InkWell(
                        onTap: () => setState(() => _discountIsPercent = true),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: _discountIsPercent ? const Color(0xFFD32F2F) : Colors.transparent, borderRadius: BorderRadius.circular(5)),
                          child: Text('%', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _discountIsPercent ? Colors.white : const Color(0xFF888888))),
                        ),
                      ),
                      InkWell(
                        onTap: () => setState(() => _discountIsPercent = false),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: !_discountIsPercent ? const Color(0xFFD32F2F) : Colors.transparent, borderRadius: BorderRadius.circular(5)),
                          child: Text('\u20B9', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: !_discountIsPercent ? Colors.white : const Color(0xFF888888))),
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
                  Text('- \u20B9${_discountAmount.toStringAsFixed(2)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFD32F2F))),
                ]),
                const SizedBox(height: 10),
                // GST
                _chargeInputRow('GST', '%', _gstController, (v) => setState(() => _gstPercent = double.tryParse(v) ?? 0),
                  '+ \u20B9${_gstAmount.toStringAsFixed(2)}', const Color(0xFF43A047)),
                const SizedBox(height: 10),
                // Delivery
                _chargeInputRow('Delivery', '\u20B9', _deliveryController, (v) => setState(() => _deliveryCharge = double.tryParse(v) ?? 0),
                  '+ \u20B9${_deliveryCharge.toStringAsFixed(2)}', const Color(0xFF555555)),
                const SizedBox(height: 12),
                // Divider
                Container(height: 1, color: const Color(0xFFE8EAF0)),
                const SizedBox(height: 12),
                // Customer paid
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(color: const Color(0xFFF5F5F5), borderRadius: BorderRadius.circular(6)),
                      child: const Text('Paid \u20B9', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF333333))),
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
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFFE0E0E0))),
                          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF2E7D32), width: 1.5)),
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
                          gradient: const LinearGradient(colors: [Color(0xFFE8F5E9), Color(0xFFC8E6C9)]),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.arrow_back, size: 12, color: Color(0xFF2E7D32)),
                          const SizedBox(width: 4),
                          Text('Return: \u20B9${_returnAmount.toStringAsFixed(2)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF2E7D32))),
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
                color: const Color(0xFFEEEEEE),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(_showMoreCharges ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up, size: 18, color: const Color(0xFF555555)),
            ),
          ),
        ),
        // Total row
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: const BoxDecoration(color: Color(0xFFF8F8F8)),
          child: Row(
            children: [
              InkWell(
                onTap: _orderItems.isEmpty ? null : () => _showSplitBillDialog(),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  decoration: BoxDecoration(color: const Color(0xFFD32F2F), borderRadius: BorderRadius.circular(4)),
                  child: const Text('Split', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              ),
              const Spacer(),
              const Text('Total', style: TextStyle(fontSize: 15, color: Color(0xFF555555))),
              const SizedBox(width: 10),
              Text('\u20B9${_displayTotal.toStringAsFixed(0)}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _chargeRow(String label, String value) {
    return _chargeDisplayRow(label, value, null);
  }

  Widget _chargeDisplayRow(String label, String value, Color? valueColor) {
    return Row(
      children: [
        Text(label, style: const TextStyle(fontSize: 13, color: Color(0xFF5A5F72))),
        const Spacer(),
        Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: valueColor ?? const Color(0xFF1A1D26))),
      ],
    );
  }

  Widget _chargeInputRow(String label, String suffix, TextEditingController controller, ValueChanged<String> onChanged, String resultText, Color resultColor) {
    return Row(
      children: [
        SizedBox(width: 90, child: Text(label, style: const TextStyle(fontSize: 13, color: Color(0xFF5A5F72)))),
        Container(
          width: 70, height: 32,
          decoration: BoxDecoration(color: const Color(0xFFF3F4F8), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFE8EAF0))),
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
              decoration: const BoxDecoration(border: Border(left: BorderSide(color: Color(0xFFE8EAF0)))),
              child: Text(suffix, style: const TextStyle(fontSize: 10, color: Color(0xFF9CA3B4))),
            ),
          ]),
        ),
        const Spacer(),
        Text(resultText, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: resultColor)),
      ],
    );
  }

  // ─── SETTLE PANEL (shown when bill is already printed) ───────────────────
  Widget _buildSettlePanel() {
    final paid = double.tryParse(_paidController.text) ?? 0;
    final returnAmt = paid > _displayTotal ? paid - _displayTotal : 0.0;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE0E0E0), width: 1.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Payment method ──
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
          // ── Amount paid input ──
          Row(
            children: [
              const Expanded(
                child: Text('Amount Received', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF555555))),
              ),
              SizedBox(
                width: 130,
                height: 36,
                child: TextField(
                  controller: _paidController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.right,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF1A1D26)),
                  decoration: InputDecoration(
                    prefixText: '₹ ',
                    prefixStyle: const TextStyle(fontSize: 13, color: Color(0xFF888888)),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    filled: true,
                    fillColor: const Color(0xFFF8F9FC),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: Color(0xFFE4E7EC))),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: Color(0xFFE4E7EC))),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: Color(0xFFE53935), width: 1.5)),
                  ),
                ),
              ),
            ],
          ),
          if (returnAmt > 0) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const Expanded(child: Text('Return to Customer', style: TextStyle(fontSize: 12, color: Color(0xFF888888)))),
                Text('₹${returnAmt.toStringAsFixed(2)}',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFFD32F2F))),
              ],
            ),
          ],
          const SizedBox(height: 12),
          // ── Buttons ──
          Row(
            children: [
              if (_isDirty) ...[
                Expanded(
                  child: _btn('KOT & Print', const Color(0xFF5E35B1), _onKOTAndPrint, 12),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: _btn(_isDirty ? 'Update & Reprint' : 'Reprint Bill', const Color(0xFF1976D2), _onSaveAndPrint, 12),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: _btn('Settle & Save', const Color(0xFF2E7D32), _onSettleAndSave, 13),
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
            color: sel ? const Color(0xFF2E7D32) : const Color(0xFFF3F4F8),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: sel ? const Color(0xFF2E7D32) : const Color(0xFFE4E7EC)),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: sel ? Colors.white : const Color(0xFF5A5F72),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPaymentBar() {
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFFE0E0E0), width: 1.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Column(
          children: [
            // Payment methods - 5 columns layout (like PetPooja)
            Row(
              children: [
                Expanded(child: _payChip(PaymentMethod.cash, 'Cash', Icons.account_balance_wallet_outlined, const Color(0xFF43A047))),
                const SizedBox(width: 6),
                Expanded(child: _payChip(PaymentMethod.card, 'Card', Icons.credit_card_outlined, const Color(0xFF1976D2))),
                const SizedBox(width: 6),
                Expanded(child: _payChip(PaymentMethod.due, 'Due', Icons.schedule_outlined, const Color(0xFFF57C00))),
                const SizedBox(width: 6),
                Expanded(child: _payChip(PaymentMethod.other, 'Other', Icons.more_horiz, const Color(0xFF7B1FA2))),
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
    return InkWell(
      onTap: () => setState(() => _showMoreCharges = !_showMoreCharges),
      borderRadius: BorderRadius.circular(6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0xFFE0E0E0)),
          borderRadius: BorderRadius.circular(6),
          color: Colors.white,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                _showMoreCharges ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                size: 16,
                color: const Color(0xFF666666),
              ),
              const SizedBox(height: 2),
              const Text('More', style: TextStyle(fontSize: 10, color: Color(0xFF666666), fontWeight: FontWeight.w500)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPaidCheckbox() {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFE0E0E0)),
        borderRadius: BorderRadius.circular(4),
        color: _isPaid ? const Color(0xFFC8E6C9) : Colors.white,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: Checkbox(
                value: _isPaid,
                onChanged: (v) => setState(() => _isPaid = v ?? false),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                activeColor: const Color(0xFF43A047),
                side: const BorderSide(color: Color(0xFFBDBDBD), width: 1.5),
              ),
            ),
            const SizedBox(width: 6),
            const Text("It's Paid", style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: Color(0xFF333333))),
          ],
        ),
      ),
    );
  }

  Widget _buildLoyaltyCheckbox() {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFE0E0E0)),
        borderRadius: BorderRadius.circular(4),
        color: _isLoyalty ? const Color(0xFFFCE4EC) : Colors.white,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: Checkbox(
                value: _isLoyalty,
                onChanged: (v) => setState(() => _isLoyalty = v ?? false),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                activeColor: const Color(0xFFC2185B),
                side: const BorderSide(color: Color(0xFFBDBDBD), width: 1.5),
              ),
            ),
            const SizedBox(width: 6),
            const Text('Loyalty', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: Color(0xFF333333))),
          ],
        ),
      ),
    );
  }

  Widget _payChip(PaymentMethod method, String label, IconData icon, Color activeColor) {
    final sel = _selectedPayment == method;
    return InkWell(
      onTap: () => setState(() => _selectedPayment = method),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: sel ? activeColor.withValues(alpha: 0.15) : Colors.white,
          border: Border.all(
            color: sel ? activeColor : const Color(0xFFE0E0E0),
            width: sel ? 1.5 : 1,
          ),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: sel ? activeColor : const Color(0xFF999999)),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                color: sel ? activeColor : const Color(0xFF666666),
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButtons() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE0E0E0), width: 1.5)),
      ),
      child: Column(
        children: [
          // Row 1: Save buttons (red theme)
          Row(
            children: [
              Expanded(child: _btn('Save', const Color(0xFFE53935), _onSave, 11)),
              const SizedBox(width: 6),
              Expanded(child: _btn('Save & Print', const Color(0xFFE53935), _onSaveAndPrint, 11)),
              const SizedBox(width: 6),
              Expanded(child: _btn('Save & EBill', const Color(0xFFE53935), _onSaveEBill, 11)),
            ],
          ),
          const SizedBox(height: 8),
          // Row 2: KOT + Hold buttons (blue & gray)
          Row(
            children: [
              Expanded(child: _btn('KOT', const Color(0xFF1976D2), _onKOT, 11)),
              const SizedBox(width: 6),
              Expanded(child: _btn('KOT & Print', const Color(0xFF1976D2), _onKOTAndPrint, 11)),
              const SizedBox(width: 6),
              Expanded(child: _btn('Hold', const Color(0xFF616161), _onHold, 11)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _btn(String label, Color color, VoidCallback onTap, double fontSize) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: Colors.white,
                fontSize: fontSize,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // â”€â”€â”€ ACTIONS â”€â”€â”€
  void _showSplitBillDialog() {
    final splitCount = TextEditingController(text: '2');
    showDialog(context: context, builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDState) {
        final count = int.tryParse(splitCount.text) ?? 2;
        final perPerson = count > 0 ? _grandTotal / count : _grandTotal;
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Row(children: [
            Icon(Icons.call_split, size: 20, color: Color(0xFFD32F2F)),
            SizedBox(width: 10),
            Text('Split Bill', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ]),
          content: SizedBox(width: 350, child: Column(mainAxisSize: MainAxisSize.min, children: [
            // Total
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: const Color(0xFFF5F5F5), borderRadius: BorderRadius.circular(8)),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('Total Bill', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                Text('\u20B9${_grandTotal.toStringAsFixed(2)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF2E7D32))),
              ]),
            ),
            const SizedBox(height: 20),
            // Split by number
            const Text('Split equally by number of people:', style: TextStyle(fontSize: 13, color: Color(0xFF555555))),
            const SizedBox(height: 12),
            Row(children: [
              InkWell(onTap: () { final c = (int.tryParse(splitCount.text) ?? 2); if (c > 2) setDState(() => splitCount.text = '${c - 1}'); },
                child: Container(width: 36, height: 36, decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE0E0E0)), borderRadius: BorderRadius.circular(8)),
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
                child: Container(width: 36, height: 36, decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE0E0E0)), borderRadius: BorderRadius.circular(8)),
                  child: const Icon(Icons.add, size: 18))),
              const SizedBox(width: 20),
              const Text('people', style: TextStyle(fontSize: 13, color: Color(0xFF888888))),
            ]),
            const SizedBox(height: 20),
            // Per person amount
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: const Color(0xFFE8F5E9), borderRadius: BorderRadius.circular(8)),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('Per Person', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                Text('\u20B9${perPerson.toStringAsFixed(2)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF2E7D32))),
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
    if (_currentOrderType == OrderType.dineIn && widget.table == null) {
      _msg('Please select a table for Dine In orders');
      return false;
    }
    return true;
  }

  /// Computes total amount and item count for ALL active orders on this table.
  /// Small tag showing unsaved changes on a line ("+2 new" / "-1").
  Widget _changeChip(OrderItem item) {
    final saved = _savedQtyOf(item);
    // Total qty of this key in cart (a key can appear once; be safe anyway).
    final cur = _orderItems.where((i) => _itemKey(i) == _itemKey(item)).fold<double>(0, (s, i) => s + i.quantity);
    final diff = cur - saved;
    if (diff.abs() < 0.0001) return const SizedBox.shrink();
    final isAdd = diff > 0;
    final color = isAdd ? const Color(0xFF2E7D32) : const Color(0xFFD32F2F);
    final label = saved == 0 ? 'NEW' : '${isAdd ? '+' : '-'}${fmtQty(diff.abs())} unsaved';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color)),
    );
  }

  // ─── Per-item note chip + dialog ───
  Widget _noteChip(OrderItem item) {
    final hasNote = item.note.trim().isNotEmpty;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => _showItemNoteDialog(item),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: hasNote ? const Color(0xFFE3F2FD) : const Color(0xFFF3F4F8),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: hasNote ? const Color(0xFF1976D2) : const Color(0xFFE4E7EC)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(hasNote ? Icons.sticky_note_2 : Icons.add_comment_outlined,
                  size: 10, color: hasNote ? const Color(0xFF1976D2) : const Color(0xFF9CA3B4)),
              const SizedBox(width: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: Text(
                  hasNote ? item.note : 'Add Note',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600,
                      color: hasNote ? const Color(0xFF1976D2) : const Color(0xFF9CA3B4)),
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
          title: Text('Note for ${item.name}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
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
                          color: const Color(0xFFF3F4F8),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFE4E7EC)),
                        ),
                        child: Text(s, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF555555))),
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
              child: const Text('Clear', style: TextStyle(color: Color(0xFFD32F2F))),
            ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () { setState(() => item.note = ctl.text.trim()); Navigator.pop(ctx); },
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE53935)),
              child: const Text('Save', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════
  // ACTIONS — every button writes the FULL cart with OrderProvider.syncOrder
  // (one transaction), then prints / refreshes. Works the same before KOT,
  // after KOT and after the bill was printed.
  // ═══════════════════════════════════════════════════════════════════════

  CustomerDetails? get _customerForSave =>
      (_customer.name.trim().isNotEmpty || _customer.mobile.trim().isNotEmpty) ? _customer : null;

  /// Runs an action once: ignores taps while loading or while another action runs.
  Future<void> _run(Future<void> Function() action) async {
    if (!_ready) { _msg('Loading saved order, please wait…'); return; }
    if (_busy) return;
    setState(() { _busy = true; _editingQtyIndex = null; });
    try {
      await action();
    } catch (e, st) {
      debugPrint('Billing action failed: $e\n$st');
      if (mounted) _msg('Something went wrong: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Saves the cart to the DB and resets the "saved" snapshot.
  Future<SyncResult> _persist() async {
    final table = _effectiveTable;
    final res = await context.read<OrderProvider>().syncOrder(
      type: _currentOrderType,
      items: _orderItems,
      orderId: _orderId,
      tableId: table?.id,
      tableLabel: table?.label,
      customer: _customerForSave,
      orderNote: _orderNote,
      captainName: widget.captainName,
      paymentMethod: _selectedPayment,
    );
    _orderId = res.orderId.isEmpty ? null : res.orderId;
    if (res.billNumber > 0) _billNumber = res.billNumber;
    _resumedQuantities.clear();
    for (final it in _orderItems) {
      _resumedQuantities[_itemKey(it)] = (_resumedQuantities[_itemKey(it)] ?? 0.0) + it.quantity;
    }
    if (res.added.isNotEmpty || res.removed.isNotEmpty) _billPrinted = false;
    return res;
  }

  Future<void> _refreshTable({TableStatus? forceStatus, double? amount}) async {
    final table = _effectiveTable ?? widget.table;
    if (table == null) return;
    await context.read<TableProvider>().refreshTableFromOrders(table.id, forceStatus: forceStatus, amountOverride: amount);
  }

  /// Bill lines: cart merged by name + price (parcel/note variations together).
  List<Map<String, dynamic>> _billLines() {
    final map = <String, Map<String, dynamic>>{};
    final order = <String>[];
    for (final i in _orderItems) {
      if (i.quantity <= 0) continue;
      final k = '${i.name}|${i.price.toStringAsFixed(2)}';
      if (map.containsKey(k)) {
        map[k]!['quantity'] = (map[k]!['quantity'] as double) + i.quantity;
      } else {
        map[k] = {'name': i.name, 'quantity': i.quantity, 'price': i.price};
        order.add(k);
      }
    }
    return order.map((k) => map[k]!).toList();
  }

  /// Returns false if the user cancelled removing every item.
  Future<bool> _confirmEmptyCart() async {
    if (_orderItems.isNotEmpty) return true;
    if (_orderId == null) { _msg('Add items first'); return false; }
    return _confirm('Cancel this order?', 'All items were removed. The order will be cancelled and the table cleared.', 'Cancel Order');
  }

  // ── KOT / KOT & Print ────────────────────────────────────────────────────
  void _onKOT() => _run(() => _kot(print: false));
  void _onKOTAndPrint() => _run(() => _kot(print: true));

  Future<void> _kot({required bool print}) async {
    if (!_validateTableForDineIn()) return;
    if (!_isDirty) { _msg(_orderItems.isEmpty ? 'Add items first' : 'No changes to send'); return; }
    if (!await _confirmEmptyCart()) return;
    final hadKots = await _orderHasKots();
    final res = await _persist();
    if (!mounted) return;
    final orderProvider = context.read<OrderProvider>();
    final table = _effectiveTable;

    if (res.orderId.isNotEmpty && print) {
      final printService = PrintService();
      bool printed = true;
      if (res.added.isNotEmpty) {
        final kotNumber = await orderProvider.generateKOT(orderId: res.orderId, items: res.added);
        final groups = _currentOrderType == OrderType.dineIn
            ? [res.added.where((i) => !i.isParcel).toList(), res.added.where((i) => i.isParcel).toList()]
            : [res.added];
        for (var g = 0; g < groups.length; g++) {
          if (groups[g].isEmpty) continue;
          final ok = await printService.printKOT(
            kotNumber: kotNumber,
            orderType: _currentOrderType.name,
            tableLabel: table?.label,
            captainName: widget.captainName,
            items: groups[g].map((i) => {'name': i.name, 'quantity': i.quantity, 'note': i.note}).toList(),
            isParcelKOT: _currentOrderType == OrderType.dineIn && g == 1,
            isRepeatKOT: hadKots,
            orderNote: _orderNote.isNotEmpty ? _orderNote : null,
          );
          if (!ok) printed = false;
        }
        if (printed) await orderProvider.markKotPrinted(res.orderId, kotNumber);
      }
      // Tell the kitchen about removed items that it already received.
      if (res.removed.isNotEmpty && hadKots) {
        final cancelItems = res.removed
            .map((i) => OrderItem(id: i.id, name: 'CANCEL ${i.name}', price: i.price, quantity: i.quantity, isParcel: i.isParcel, note: i.note))
            .toList();
        final cancelNo = await orderProvider.generateKOT(orderId: res.orderId, items: cancelItems, status: 'cancelled');
        final ok = await printService.printKOT(
          kotNumber: cancelNo,
          orderType: _currentOrderType.name,
          tableLabel: table?.label,
          captainName: widget.captainName,
          items: cancelItems.map((i) => {'name': i.name, 'quantity': i.quantity, 'note': 'REMOVE FROM ORDER'}).toList(),
          orderNote: 'CANCELLED ITEMS',
        );
        if (!ok) printed = false;
      }
      if (!printed) _msg('Saved. KOT printer not reachable / not configured');
    }

    await _refreshTable();
    if (!mounted) return;
    Navigator.pop(context);
  }

  Future<bool> _orderHasKots() async {
    if (_orderId == null) return false;
    final db = await DatabaseHelper.database;
    final r = await db.query('kots', columns: ['id'], where: "order_id = ? AND (status IS NULL OR status != 'cancelled')", whereArgs: [_orderId], limit: 1);
    return r.isNotEmpty;
  }

  // ── Save / Save & Print / Save & EBill ──────────────────────────────────
  void _onSave() => _run(() => _saveBill(print: false));
  void _onSaveAndPrint() => _run(() => _saveBill(print: true));
  void _onSaveEBill() => _run(() => _saveBill(print: false));

  Future<void> _saveBill({required bool print}) async {
    if (!_validateTableForDineIn()) return;
    if (_orderItems.isEmpty) {
      if (_orderId != null && await _confirmEmptyCart()) {
        await _persist();
        await _refreshTable();
        if (mounted) Navigator.pop(context);
      } else if (_orderId == null) {
        _msg('Add items first');
      }
      return;
    }
    final res = await _persist();
    if (!mounted || res.orderId.isEmpty) return;
    final orderProvider = context.read<OrderProvider>();

    final subtotal = _total;
    final discount = _discountAmount.clamp(0, subtotal).toDouble();
    final gst = _gstAmount;
    final grand = money(_grandTotal);

    bool printed = true;
    if (print) {
      printed = await PrintService().printBill(
        orderType: _currentOrderType.name,
        tableLabel: _effectiveTable?.label,
        customerName: _customerForSave?.name,
        customerMobile: _customerForSave?.mobile,
        billNumber: res.billNumber,
        items: _billLines(),
        subtotal: subtotal,
        discount: discount,
        gst: gst,
        deliveryCharge: _deliveryCharge,
        grandTotal: grand,
      );
    }
    await orderProvider.markBillPrinted(res.orderId,
        discount: discount, tax: gst, deliveryCharge: _deliveryCharge, grandTotal: grand);
    _billPrinted = true;

    if (_isPaid) {
      // "Paid" ticked: settle right away with the selected payment method.
      await _completeCurrent(_selectedPayment.name, grand);
      await _refreshTable();
    } else {
      await _refreshTable(forceStatus: TableStatus.printed, amount: grand);
    }
    if (!mounted) return;
    if (print && !printed) _msg('Bill saved (bill printer not reachable / not configured)');
    Navigator.pop(context);
  }

  Future<void> _completeCurrent(String method, double paid) async {
    final orderProvider = context.read<OrderProvider>();
    final table = _effectiveTable;
    if (table != null) {
      await orderProvider.settleTable(table.id, method, paidAmount: paid);
    } else if (_orderId != null) {
      await orderProvider.completeOrderWith(_orderId!, method, paidAmount: paid);
    }
  }

  // ── Settle ───────────────────────────────────────────────────────────────
  void _onSettleAndSave() => _run(_settle);

  Future<void> _settle() async {
    if (_orderItems.isEmpty) {
      if (_orderId != null && await _confirmEmptyCart()) {
        await _persist();
        await _refreshTable();
        if (mounted) Navigator.pop(context);
      }
      return;
    }
    if (_isDirty) {
      final ok = await _confirm(
        'Items changed after printing',
        'The bill was printed before these changes. Settle with the NEW total ₹${_grandTotal.toStringAsFixed(0)}?\n(Tip: use "Save & Print" to give the customer an updated bill.)',
        'Settle',
      );
      if (!ok) return;
    }
    final res = await _persist();
    if (res.orderId.isEmpty) { _msg('No order to settle'); return; }
    if (!mounted) return;
    final orderProvider = context.read<OrderProvider>();
    final grand = money(_grandTotal);
    // Store the final breakdown without changing print count.
    await orderProvider.saveBillTotals(res.orderId,
        discount: _discountAmount.clamp(0, _total).toDouble(), tax: _gstAmount, deliveryCharge: _deliveryCharge, grandTotal: grand);
    final paidTyped = double.tryParse(_paidController.text.trim());
    await _completeCurrent(_selectedPayment.name, (paidTyped != null && paidTyped > 0) ? paidTyped : grand);
    await _refreshTable();
    if (!mounted) return;
    Navigator.pop(context);
  }

  void _onHold() async {
    if (_orderItems.isEmpty) { _msg('Add items first'); return; }
    if (_orderId != null) {
      _msg('This order is already saved. Use KOT or Save instead of Hold.');
      return;
    }
    final orderProvider = context.read<OrderProvider>();
    await orderProvider.holdOrder(
      type: _currentOrderType,
      items: _orderItems,
      tableId: widget.table?.id,
      tableLabel: widget.table?.label,
      customer: _customerForSave,
    );
    if (!mounted) return;
    _msg('Order on hold');
    Navigator.pop(context);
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
            color: _hover ? const Color(0xFFFFF5F5) : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _hover ? const Color(0xFFE53935) : const Color(0xFFE0E0E0),
              width: _hover ? 1.5 : 1,
            ),
            boxShadow: _hover ? [
              BoxShadow(color: const Color(0xFFE53935).withValues(alpha: 0.12), blurRadius: 8, offset: const Offset(0, 3)),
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
                    color: _hover ? const Color(0xFFE53935) : const Color(0xFFCCCCCC),
                    width: 2,
                  ),
                ),
                child: _hover
                    ? Center(
                        child: Container(
                          width: 8, height: 8,
                          decoration: const BoxDecoration(color: Color(0xFFE53935), shape: BoxShape.circle),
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
                    color: _hover ? const Color(0xFFE53935) : const Color(0xFF222222),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _hover ? const Color(0xFFE53935) : const Color(0xFFE8F5E9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '\u20B9${widget.price.toStringAsFixed(0)}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: _hover ? Colors.white : const Color(0xFF2E7D32),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
