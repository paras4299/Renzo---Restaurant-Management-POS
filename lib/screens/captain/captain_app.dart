import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'captain_connect.dart';

class CaptainApp extends StatefulWidget {
  final String serverUrl;
  final String captainName;
  const CaptainApp({super.key, required this.serverUrl, required this.captainName});
  @override
  State<CaptainApp> createState() => _CaptainAppState();
}

class _CaptainAppState extends State<CaptainApp> {
  int _tab = 0;
  List<dynamic> _tables = [], _menu = [], _activeOrders = [], _orderHistory = [];
  bool _loading = true;
  String? _error;
  String? _selectedTableId, _selectedTableLabel;
  String _orderType = 'dineIn';
  String? _addToOrderId; // When adding items to existing order
  final List<Map<String, dynamic>> _cart = [];
  int _catIdx = 0;
  String _search = '';
  bool _takeaway = true;
  bool _askCustomerDetails = false;
  String _customerName = '';
  String _customerMobile = '';

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final m = await http.get(Uri.parse('${widget.serverUrl}/api/menu')).timeout(const Duration(seconds: 5));
      final t = await http.get(Uri.parse('${widget.serverUrl}/api/tables')).timeout(const Duration(seconds: 5));
      final o = await http.get(Uri.parse('${widget.serverUrl}/api/orders/active?source=captain')).timeout(const Duration(seconds: 5));
      final h = await http.get(Uri.parse('${widget.serverUrl}/api/orders/history?source=captain')).timeout(const Duration(seconds: 5));
      if (m.statusCode != 200 || t.statusCode != 200 || o.statusCode != 200) throw Exception('Server error');
      setState(() { _menu = jsonDecode(m.body); _tables = jsonDecode(t.body); _activeOrders = jsonDecode(o.body); _orderHistory = h.statusCode == 200 ? jsonDecode(h.body) : []; _loading = false; _error = null; });
    } catch (e) {
      final msg = e.toString();
      String errorMsg;
      if (msg.contains('TimeoutException') || msg.contains('timed out')) {
        errorMsg = 'POS not responding.\nCheck if POS is running and you\'re on same WiFi.';
      } else if (msg.contains('SocketException') || msg.contains('Connection refused') || msg.contains('No route')) {
        errorMsg = 'Cannot reach POS.\nWiFi disconnected or IP changed.';
      } else if (msg.contains('ClientException')) {
        errorMsg = 'Network error.\nCheck your WiFi connection.';
      } else {
        errorMsg = 'Connection failed.\nTap refresh to retry.';
      }
      setState(() { _error = errorMsg; _loading = false; });
    }
  }

  /// Retry using saved credentials — re-authenticates and reloads without
  /// asking for username/password again. Falls back to login screen only if
  /// credentials are gone or server explicitly rejects them.
  Future<void> _retryWithSavedCredentials() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString('captain_server_url');
    final savedUser = prefs.getString('captain_username');
    final savedPass = prefs.getString('captain_password');
    final savedName = prefs.getString('captain_name');

    // If no saved credentials at all, go to login
    if (savedUrl == null || savedUser == null || savedPass == null) {
      if (!mounted) return;
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const CaptainConnectScreen()));
      return;
    }

    setState(() { _loading = true; _error = null; });
    try {
      // Re-authenticate first
      final authRes = await http.post(Uri.parse('$savedUrl/api/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'username': savedUser, 'password': savedPass}),
      ).timeout(const Duration(seconds: 5));
      final authData = jsonDecode(authRes.body);
      if (authData['success'] != true) {
        // Credentials rejected — must log in again
        if (!mounted) return;
        Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const CaptainConnectScreen()));
        return;
      }
      // Auth OK — reload data using existing serverUrl
      await _load();
    } catch (_) {
      // Network still down — just retry _load (shows error again without clearing creds)
      await _load();
    }
  }

  Widget _buildErrorView() {
    return Center(child: Padding(padding: const EdgeInsets.all(32), child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.wifi_off_rounded, size: 64, color: Color(0xFFE53935)),
        const SizedBox(height: 20),
        Text(_error ?? 'Connection error', style: GoogleFonts.poppins(fontSize: 14, color: const Color(0xFF555555), height: 1.5), textAlign: TextAlign.center),
        const SizedBox(height: 24),
        SizedBox(width: double.infinity, height: 48, child: ElevatedButton.icon(
          onPressed: _retryWithSavedCredentials,
          icon: const Icon(Icons.refresh, color: Colors.white),
          label: Text('Retry', style: GoogleFonts.poppins(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE53935), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        )),
        const SizedBox(height: 12),
        TextButton(
          onPressed: () async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.clear();
            if (!mounted) return;
            Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const CaptainConnectScreen()));
          },
          child: Text('Change Server / Reconnect', style: GoogleFonts.poppins(color: const Color(0xFF888888), fontSize: 13)),
        ),
      ],
    )));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: AppBar(
        backgroundColor: Colors.white, elevation: 0.5,
        title: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.asset('assets/images/renzo_logo.png', width: 30, height: 30, fit: BoxFit.contain),
          ),
          const SizedBox(width: 8),
          Text('Renzo', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w700, color: const Color(0xFF1A1A2E))),
          const SizedBox(width: 8),
          Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(color: const Color(0xFFF0F0F0), borderRadius: BorderRadius.circular(12)),
            child: Text(widget.captainName, style: GoogleFonts.poppins(fontSize: 11, color: const Color(0xFF666666)))),
        ]),
        actions: [
          if (_takeaway) Padding(padding: const EdgeInsets.only(right: 4),
            child: IconButton(
              icon: Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: const Color(0xFFFFF3E0), borderRadius: BorderRadius.circular(8)),
                child: const Icon(Icons.shopping_bag_outlined, size: 18, color: Color(0xFFFF8F00))),
              tooltip: 'Takeaway',
              onPressed: () => setState(() { _cart.clear(); _addToOrderId = null; _selectedTableId = null; _selectedTableLabel = null; _orderType = 'pickUp'; _tab = 1; }),
            )),
          if (_cart.isNotEmpty) Padding(padding: const EdgeInsets.only(right: 8),
            child: GestureDetector(
              onTap: () => _openReview(),
              child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: const Color(0xFF2E7D32), borderRadius: BorderRadius.circular(8)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.receipt_long, size: 14, color: Colors.white),
                  const SizedBox(width: 5),
                  Text('${_cart.fold<int>(0, (s, i) => s + (i['quantity'] as num).round())}', style: GoogleFonts.poppins(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                ])),
            ),
          ),
          IconButton(icon: const Icon(Icons.refresh, size: 20, color: Color(0xFF888888)), onPressed: _load),
        ],
      ),
      body: _loading ? const Center(child: CircularProgressIndicator(color: Color(0xFFE53935)))
        : _error != null ? _buildErrorView()
        : IndexedStack(index: _tab, children: [_tablesView(), _orderView(), _ordersView(), _settingsView()]),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Color(0x0D000000), blurRadius: 10, offset: Offset(0, -2))]),
        child: BottomNavigationBar(
          currentIndex: _tab, onTap: (i) => setState(() => _tab = i),
          type: BottomNavigationBarType.fixed, elevation: 0, backgroundColor: Colors.white,
          selectedItemColor: const Color(0xFFE53935), unselectedItemColor: const Color(0xFFBDBDBD),
          selectedLabelStyle: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w600),
          unselectedLabelStyle: GoogleFonts.poppins(fontSize: 11),
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.grid_view_rounded), label: 'Tables'),
            BottomNavigationBarItem(icon: Icon(Icons.restaurant_menu), label: 'Menu'),
            BottomNavigationBarItem(icon: Icon(Icons.receipt_long), label: 'Orders'),
            BottomNavigationBarItem(icon: Icon(Icons.settings_outlined), label: 'Settings'),
          ],
        ),
      ),
    );
  }

  // ─── TABLES (3 per row) ───
  Widget _tablesView() {
    return RefreshIndicator(onRefresh: _load, color: const Color(0xFFE53935), child: ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 80), itemCount: _tables.length,
      itemBuilder: (ctx, si) {
        final sec = _tables[si];
        final tables = sec['tables'] as List;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(bottom: 12, top: 4),
            child: Row(children: [
              Container(width: 4, height: 18, decoration: BoxDecoration(color: const Color(0xFFE53935), borderRadius: BorderRadius.circular(2))),
              const SizedBox(width: 8),
              Text(sec['name'], style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700, color: const Color(0xFF1A1A2E))),
              const SizedBox(width: 8),
              Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: const Color(0xFFF0F0F0), borderRadius: BorderRadius.circular(8)),
                child: Text('${tables.length}', style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w600, color: const Color(0xFF888888)))),
            ])),
          GridView.builder(
            shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, childAspectRatio: 1.1, crossAxisSpacing: 10, mainAxisSpacing: 10),
            itemCount: tables.length,
            itemBuilder: (ctx, i) {
              final t = tables[i];
              final status = t['status'] ?? 'blank';
              final occupied = status != 'blank' && status != 'printed';
              // Captain sees printed tables as free (can take new orders)
              // Only POS shows them as "billed" for settlement
              final isActive = occupied;

              return GestureDetector(
                onTap: () => setState(() {
                  _cart.clear();
                  _addToOrderId = null;
                  _selectedTableId = t['id']; _selectedTableLabel = t['label']; _orderType = 'dineIn'; _tab = 1;
                }),
                onLongPress: occupied ? () => _showTableOptions(t) : null,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: occupied
                            ? const LinearGradient(colors: [Color(0xFFFFF8E1), Color(0xFFFFECB3)], begin: Alignment.topLeft, end: Alignment.bottomRight)
                            : null,
                    color: isActive ? null : Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: occupied ? const Color(0xFFFFB74D) : const Color(0xFFE8E8E8),
                      width: isActive ? 2 : 1,
                    ),
                    boxShadow: [
                      if (isActive) BoxShadow(color: const Color(0xFFFFB74D).withValues(alpha: 0.2), blurRadius: 8, offset: const Offset(0, 3)),
                    ],
                  ),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(t['label'], style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.w800, color: isActive ? const Color(0xFF1A1A2E) : const Color(0xFF666666))),
                    if (occupied) ...[
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(6)),
                        child: Text('\u20B9${(t['amount'] ?? 0).toStringAsFixed(0)}', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: const Color(0xFF2E7D32))),
                      ),
                      if (t['kotTime'] != null)
                        Builder(builder: (_) {
                          final mins = DateTime.now().difference(DateTime.parse(t['kotTime'])).inMinutes;
                          return Padding(padding: const EdgeInsets.only(top: 3),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Icons.access_time, size: 10, color: mins > 30 ? const Color(0xFFE53935) : const Color(0xFF999999)),
                              const SizedBox(width: 3),
                              Text('${mins}m', style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w500, color: mins > 30 ? const Color(0xFFE53935) : const Color(0xFF999999))),
                            ]));
                        }),
                    ],
                  ]),
                ),
              );
            },
          ),
          const SizedBox(height: 20),
        ]);
      },
    ));
  }

  Widget _tableActionIcon(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 30, height: 30,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFE0E0E0)),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 2, offset: const Offset(0, 1))]),
        child: Icon(icon, size: 16, color: const Color(0xFF555555)),
      ),
    );
  }

  void _showTableOptions(dynamic table) {
    showModalBottomSheet(context: context, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 30), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFFE0E0E0), borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 16),
        Text('Table ${table['label']}', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 20),
        _optionTile(Icons.edit_outlined, 'Edit Order', () { Navigator.pop(ctx); _editTableOrder(table); }),
        const SizedBox(height: 8),
        _optionTile(Icons.receipt_long, 'View KOT', () { Navigator.pop(ctx); _showKOTForTable(table); }),
        const SizedBox(height: 8),
        _optionTile(Icons.print_outlined, 'Print Bill', () { Navigator.pop(ctx); _printBillFromCaptain(table); }),
        const SizedBox(height: 8),
        _optionTile(Icons.swap_horiz, 'Transfer Table', () { Navigator.pop(ctx); _showTransferDialog(table); }),
      ]))),
    );
  }

  Widget _optionTile(IconData icon, String label, VoidCallback onTap) {
    return ListTile(
      leading: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: const Color(0xFFF5F5F5), borderRadius: BorderRadius.circular(10)),
        child: Icon(icon, size: 20, color: const Color(0xFF555555))),
      title: Text(label, style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w500)),
      trailing: const Icon(Icons.chevron_right, color: Color(0xFFBDBDBD)),
      onTap: onTap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    );
  }

  void _showKOTForTable(dynamic table) {
    final orders = _activeOrders.where((o) => o['tableId'] == table['id']).toList();
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text('KOT - Table ${table['label']}', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700)),
      content: SizedBox(width: 300, child: orders.isEmpty
        ? Text('No active orders', style: GoogleFonts.poppins(color: const Color(0xFF999999)))
        : Column(mainAxisSize: MainAxisSize.min, children: orders.expand((o) => (o['items'] as List).map((i) =>
          Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
            Expanded(child: Text(i['name'], style: GoogleFonts.poppins(fontSize: 13))),
            Text('x${i['quantity']}', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600)),
          ])))).toList())),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
    ));
  }

  void _showTransferDialog(dynamic table) {
    // Get all blank tables to transfer to
    final blankTables = <Map<String, dynamic>>[];
    for (final sec in _tables) {
      for (final t in (sec['tables'] as List)) {
        if ((t['status'] ?? 'blank') == 'blank' && t['id'] != table['id']) {
          blankTables.add({'id': t['id'], 'label': t['label'], 'section': sec['name']});
        }
      }
    }

    showModalBottomSheet(context: context, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFFE0E0E0), borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 14),
        Text('Transfer Table ${table['label']} to:', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 14),
        if (blankTables.isEmpty)
          Padding(padding: const EdgeInsets.all(20), child: Text('No empty tables available', style: GoogleFonts.poppins(fontSize: 13, color: const Color(0xFF999999))))
        else
          SizedBox(
            height: 200,
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, childAspectRatio: 1.3, crossAxisSpacing: 8, mainAxisSpacing: 8),
              itemCount: blankTables.length,
              itemBuilder: (ctx, i) {
                final dest = blankTables[i];
                return GestureDetector(
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _transferTable(table['id'], dest['id'], dest['label']);
                  },
                  child: Container(
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFE0E0E0))),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(dest['label'], style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700)),
                      Text(dest['section'], style: GoogleFonts.poppins(fontSize: 9, color: const Color(0xFF999999))),
                    ]),
                  ),
                );
              },
            ),
          ),
      ]))),
    );
  }

  Future<void> _transferTable(String fromId, String toId, String toLabel) async {
    try {
      final res = await http.post(Uri.parse('${widget.serverUrl}/api/orders/transfer'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'fromTableId': fromId, 'toTableId': toId, 'toTableLabel': toLabel}),
      ).timeout(const Duration(seconds: 5));
      final data = jsonDecode(res.body);
      if (data['success'] == true) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Table transferred to $toLabel', style: GoogleFonts.poppins()), backgroundColor: const Color(0xFF43A047), behavior: SnackBarBehavior.floating));
        _load();
      } else {
        throw Exception(data['error'] ?? 'Transfer failed');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e', style: GoogleFonts.poppins()), backgroundColor: const Color(0xFFE53935), behavior: SnackBarBehavior.floating));
    }
  }

  void _printBillFromCaptain(dynamic table) {
    // Find order for this table
    final orders = _activeOrders.where((o) => o['tableId'] == table['id']).toList();
    if (orders.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No active order', style: GoogleFonts.poppins()), behavior: SnackBarBehavior.floating));
      return;
    }
    final order = orders.first;
    final items = order['items'] as List;
    final total = (order['total'] ?? 0) as num;

    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Row(children: [
        const Icon(Icons.receipt_long, size: 20, color: Color(0xFF1565C0)),
        const SizedBox(width: 8),
        Text('Bill - Table ${table['label']}', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700)),
      ]),
      content: SizedBox(width: 300, child: Column(mainAxisSize: MainAxisSize.min, children: [
        ...items.map((i) => Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [
          Expanded(child: Text(i['name'], style: GoogleFonts.poppins(fontSize: 12))),
          Text('x${i['quantity']}', style: GoogleFonts.poppins(fontSize: 12, color: const Color(0xFF888888))),
          const SizedBox(width: 10),
          Text('\u20B9${((i['price'] as num) * (i['quantity'] as num)).toStringAsFixed(0)}', style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600)),
        ]))),
        const Divider(height: 20),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('Total', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700)),
          Text('\u20B9${total.toStringAsFixed(0)}', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w800, color: const Color(0xFF2E7D32))),
        ]),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: GoogleFonts.poppins())),
        ElevatedButton.icon(
          onPressed: () async {
            Navigator.pop(ctx);
            await _sendPrintBill(table['id']);
          },
          icon: const Icon(Icons.print, size: 18, color: Colors.white),
          label: Text('Print & Close Table', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1565C0), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
        ),
      ],
    ));
  }

  Future<void> _sendPrintBill(String tableId) async {
    try {
      final res = await http.post(Uri.parse('${widget.serverUrl}/api/orders/print-bill'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'tableId': tableId}),
      ).timeout(const Duration(seconds: 5));
      final data = jsonDecode(res.body);
      if (data['success'] == true) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Bill printed! Table will be cleared after payment on POS.', style: GoogleFonts.poppins(fontSize: 12)), backgroundColor: const Color(0xFF43A047), behavior: SnackBarBehavior.floating, duration: const Duration(seconds: 3)));
        _load();
      } else {
        throw Exception(data['error'] ?? 'Print failed');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e', style: GoogleFonts.poppins()), backgroundColor: const Color(0xFFE53935), behavior: SnackBarBehavior.floating));
    }
  }

  void _editTableOrder(dynamic table) async {
    // Collect ALL active/printed orders for this table and merge their items
    final orders = _activeOrders.where((o) => o['tableId'] == table['id']).toList();
    if (orders.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No order found for this table', style: GoogleFonts.poppins()), behavior: SnackBarBehavior.floating));
      return;
    }

    // Merge items from ALL orders for this table into one list
    final mergedItems = <String, Map<String, dynamic>>{};
    for (final order in orders) {
      for (final i in (order['items'] as List)) {
        final key = '${i['name']}|${i['price']}|${(i['isParcel'] ?? false)}|${(i['note'] ?? '')}';
        if (mergedItems.containsKey(key)) {
          mergedItems[key]!['quantity'] = _q((mergedItems[key]!['quantity'] as num) + (i['quantity'] as num));
        } else {
          mergedItems[key] = {
            'id': i['id'] ?? '',
            'name': i['name'] as String,
            'price': (i['price'] as num).toDouble(),
            'quantity': _q(i['quantity'] as num),
            'note': (i['note'] ?? '') as String,
            'isParcel': (i['isParcel'] ?? false) == true,
          };
        }
      }
    }
    final items = mergedItems.values.toList();

    // Use the first order's orderId for the update call
    final firstOrderId = orders.first['id'] as String;

    Navigator.push(context, MaterialPageRoute(builder: (_) => _ReviewScreen(
      cart: items, orderType: 'dineIn', tableId: table['id'], tableLabel: table['label'],
      serverUrl: widget.serverUrl, captainName: widget.captainName,
      isEditMode: true,
      addToOrderId: firstOrderId,
      onDone: () { _load(); },
      onCartUpdate: (updated) { setState(() { _cart.clear(); _cart.addAll(updated); _selectedTableId = table['id']; _selectedTableLabel = table['label']; }); },
    )));
  }

  // ─── MENU / ORDER ───
  Widget _orderView() {
    if (_menu.isEmpty) return Center(child: Text('No menu', style: GoogleFonts.poppins()));
    final safeIdx = _catIdx < _menu.length ? _catIdx : 0;
    List items = (_menu[safeIdx]['items'] as List);
    if (_search.isNotEmpty) {
      items = [];
      for (final c in _menu) { items.addAll((c['items'] as List).where((i) => (i['name'] as String).toLowerCase().contains(_search.toLowerCase()))); }
    }
    return Column(children: [
      // Top bar
      Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), color: Colors.white,
        child: Row(children: [
          if (_selectedTableLabel != null) Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: const Color(0xFFE53935), borderRadius: BorderRadius.circular(8)),
            child: Text('Table $_selectedTableLabel', style: GoogleFonts.poppins(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600))),
          if (_selectedTableLabel == null && _orderType == 'pickUp') Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: const Color(0xFFF9A825), borderRadius: BorderRadius.circular(8)),
            child: Text('Takeaway', style: GoogleFonts.poppins(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600))),
          if (_selectedTableLabel == null && _orderType == 'dineIn') Text('Select table first', style: GoogleFonts.poppins(fontSize: 12, color: const Color(0xFF999999))),
          const Spacer(),
          if (_cart.isNotEmpty) Text('\u20B9${_cartTotal.toStringAsFixed(0)}', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700, color: const Color(0xFF2E7D32))),
        ])),
      // Search
      Container(padding: const EdgeInsets.fromLTRB(14, 0, 14, 10), color: Colors.white,
        child: TextField(
          onChanged: (v) => setState(() => _search = v),
          style: GoogleFonts.poppins(fontSize: 14),
          decoration: InputDecoration(hintText: 'Search items...', hintStyle: GoogleFonts.poppins(color: const Color(0xFFBDBDBD), fontSize: 13),
            prefixIcon: const Icon(Icons.search, size: 20, color: Color(0xFFBDBDBD)),
            filled: true, fillColor: const Color(0xFFF5F6FA),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            contentPadding: const EdgeInsets.symmetric(vertical: 12)),
        )),
      // Categories
      Container(height: 48, color: const Color(0xFF2D2D2D),
        child: ListView.builder(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), itemCount: _menu.length,
          itemBuilder: (ctx, i) {
            final sel = i == _catIdx && _search.isEmpty;
            return Padding(padding: const EdgeInsets.only(right: 8), child: GestureDetector(
              onTap: () => setState(() { _catIdx = i; _search = ''; }),
              child: Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                decoration: BoxDecoration(color: sel ? const Color(0xFFE53935) : Colors.transparent, borderRadius: BorderRadius.circular(20), border: Border.all(color: sel ? const Color(0xFFE53935) : const Color(0xFF555555))),
                child: Center(child: Text(_menu[i]['name'], style: GoogleFonts.poppins(color: sel ? Colors.white : const Color(0xFFBBBBBB), fontSize: 12, fontWeight: FontWeight.w500)))),
            ));
          })),
      // Items
      Expanded(child: ListView.builder(
        padding: const EdgeInsets.all(12), itemCount: items.length,
        itemBuilder: (ctx, i) {
          final item = items[i];
          final hasV = (item['variants'] as List).isNotEmpty;
          final cartIdx = _cart.indexWhere((c) => (c['id'] as String).startsWith(item['id'] as String));
          final inCart = cartIdx >= 0;
          final qty = inCart ? (_cart[cartIdx]['quantity'] as num).round() : 0;
          return GestureDetector(
            onTap: () => hasV ? _pickVariant(item) : _addToCart(item, (item['price'] as num).toDouble(), null),
            onLongPress: () => _showItemNoteDialog(item),
            child: Container(
              margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12),
                border: inCart ? Border.all(color: const Color(0xFF4CAF50), width: 1.5) : null,
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 4)]),
              child: Row(children: [
                Container(width: 4, height: 40, decoration: BoxDecoration(color: const Color(0xFF4CAF50), borderRadius: BorderRadius.circular(2))),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(item['name'], style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w500)),
                  if (hasV) Text('${(item['variants'] as List).length} options', style: GoogleFonts.poppins(fontSize: 11, color: const Color(0xFF999999))),
                ])),
                Text('\u20B9${(item['price'] as num).toStringAsFixed(0)}', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700, color: const Color(0xFF2E7D32))),
                const SizedBox(width: 10),
                // Qty controls or Add button
                if (inCart && !hasV)
                  Container(
                    decoration: BoxDecoration(border: Border.all(color: const Color(0xFF4CAF50)), borderRadius: BorderRadius.circular(8)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      InkWell(onTap: () => setState(() { if (qty > 1) _cart[cartIdx]['quantity']--; else _cart.removeAt(cartIdx); }),
                        child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.remove, size: 16, color: Color(0xFF4CAF50)))),
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text('$qty', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700, color: const Color(0xFF4CAF50)))),
                      InkWell(onTap: () => setState(() => _cart[cartIdx]['quantity']++),
                        child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.add, size: 16, color: Color(0xFF4CAF50)))),
                    ]),
                  )
                else
                  Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: const Color(0xFFF5F5F5), borderRadius: BorderRadius.circular(8)),
                    child: const Icon(Icons.add, size: 18, color: Color(0xFFE53935))),
              ]),
            ),
          );
        },
      )),
      // Bottom bar
      if (_cart.isNotEmpty) SafeArea(child: Container(
        padding: const EdgeInsets.all(14), color: Colors.white,
        child: SizedBox(width: double.infinity, height: 50, child: ElevatedButton(
          onPressed: _openReview,
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE53935), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), elevation: 0),
          child: Text('Review Order • ${_cart.length} items • \u20B9${_cartTotal.toStringAsFixed(0)}', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white)),
        )),
      )),
    ]);
  }

  double get _cartTotal => _cart.fold(0.0, (s, i) => s + ((i['price'] as num) * (i['quantity'] as num)));

  void _addToCart(dynamic item, double price, String? variant) {
    final name = variant != null ? '${item['name']} ($variant)' : item['name'] as String;
    final id = variant != null ? '${item['id']}_${variant.toLowerCase().replaceAll(' ', '_')}' : item['id'] as String;
    setState(() {
      final idx = _cart.indexWhere((c) => c['id'] == id);
      if (idx >= 0) { _cart[idx]['quantity']++; } else { _cart.add({'id': id, 'name': name, 'price': price, 'quantity': 1, 'note': ''}); }
    });
  }

  void _showItemNoteDialog(dynamic item) {
    final id = item['id'] as String;
    final cartIdx = _cart.indexWhere((c) => (c['id'] as String).startsWith(id));
    if (cartIdx < 0) {
      // Item not in cart, add first then show note
      _addToCart(item, (item['price'] as num).toDouble(), null);
    }
    final noteIdx = _cart.indexWhere((c) => (c['id'] as String).startsWith(id));
    if (noteIdx < 0) return;
    final noteC = TextEditingController(text: _cart[noteIdx]['note'] ?? '');
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Text('Note for ${_cart[noteIdx]['name']}', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w600)),
      content: TextField(
        controller: noteC, autofocus: true, maxLines: 2,
        style: GoogleFonts.poppins(fontSize: 13),
        decoration: InputDecoration(hintText: 'e.g. less spicy, no onion, extra cheese...', hintStyle: GoogleFonts.poppins(fontSize: 12, color: const Color(0xFFBDBDBD)),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)), contentPadding: const EdgeInsets.all(12)),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ElevatedButton(onPressed: () { setState(() => _cart[noteIdx]['note'] = noteC.text.trim()); Navigator.pop(ctx); },
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE53935)),
          child: Text('Save Note', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600))),
      ],
    ));
  }

  void _pickVariant(dynamic item) {
    final variants = item['variants'] as List;
    showModalBottomSheet(context: context, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 30), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFFE0E0E0), borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 14),
        Text(item['name'], style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        ...variants.map((v) => InkWell(
          onTap: () { Navigator.pop(ctx); _addToCart(item, (v['price'] as num).toDouble(), v['name']); },
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFE8E8E8))),
            child: Row(children: [
              Text(v['name'], style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 14)),
              const Spacer(),
              Text('\u20B9${(v['price'] as num).toStringAsFixed(0)}', style: GoogleFonts.poppins(fontWeight: FontWeight.w700, fontSize: 14, color: const Color(0xFF2E7D32))),
            ]),
          ),
        )),
      ]))),
    );
  }

  // ─── REVIEW PAGE ───
  void _openReview() {
    if (_cart.isEmpty) return;
    
    // If no table selected and not takeaway, ask what type of order
    if (_selectedTableId == null && _orderType != 'pickUp') {
      _showOrderTypeDialog();
      return;
    }
    
    // Ask customer details only for takeaway when enabled
    if (_askCustomerDetails && _orderType == 'pickUp' && _customerName.isEmpty) {
      _showCustomerDetailsDialog();
      return;
    }
    _navigateToReview();
  }

  void _showOrderTypeDialog() {
    showModalBottomSheet(context: context, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 30), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFFE0E0E0), borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 16),
        Text('Order Type', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text('Select order type to continue', style: GoogleFonts.poppins(fontSize: 13, color: const Color(0xFF888888))),
        const SizedBox(height: 20),
        // Dine In option
        InkWell(
          onTap: () { Navigator.pop(ctx); _showTablePickerForOrder(); },
          child: Container(
            padding: const EdgeInsets.all(16), margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE0E0E0))),
            child: Row(children: [
              Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: const Color(0xFFFFEBEE), borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.table_restaurant, size: 22, color: Color(0xFFE53935))),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Dine In', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w600)),
                Text('Select a table for this order', style: GoogleFonts.poppins(fontSize: 12, color: const Color(0xFF888888))),
              ])),
              const Icon(Icons.chevron_right, color: Color(0xFFBDBDBD)),
            ]),
          ),
        ),
        // Takeaway option
        InkWell(
          onTap: () {
            Navigator.pop(ctx);
            setState(() => _orderType = 'pickUp');
            if (_askCustomerDetails) { _showCustomerDetailsDialog(); } else { _navigateToReview(); }
          },
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE0E0E0))),
            child: Row(children: [
              Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: const Color(0xFFFFF8E1), borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.shopping_bag_outlined, size: 22, color: Color(0xFFFF8F00))),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Takeaway', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w600)),
                Text('Pack for pickup', style: GoogleFonts.poppins(fontSize: 12, color: const Color(0xFF888888))),
              ])),
              const Icon(Icons.chevron_right, color: Color(0xFFBDBDBD)),
            ]),
          ),
        ),
      ]))),
    );
  }

  void _showTablePickerForOrder() {
    final allTables = <Map<String, dynamic>>[];
    for (final sec in _tables) {
      for (final t in (sec['tables'] as List)) {
        if ((t['status'] ?? 'blank') == 'blank') {
          allTables.add({'id': t['id'], 'label': t['label'], 'section': sec['name']});
        }
      }
    }

    showModalBottomSheet(context: context, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFFE0E0E0), borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 14),
        Text('Select Table', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 14),
        if (allTables.isEmpty)
          Padding(padding: const EdgeInsets.all(20), child: Text('No empty tables', style: GoogleFonts.poppins(fontSize: 13, color: const Color(0xFF999999))))
        else
          SizedBox(
            height: 200,
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, childAspectRatio: 1.3, crossAxisSpacing: 8, mainAxisSpacing: 8),
              itemCount: allTables.length,
              itemBuilder: (ctx, i) {
                final t = allTables[i];
                return GestureDetector(
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() { _selectedTableId = t['id']; _selectedTableLabel = t['label']; _orderType = 'dineIn'; });
                    _navigateToReview();
                  },
                  child: Container(
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFE0E0E0))),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(t['label'], style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700)),
                      Text(t['section'], style: GoogleFonts.poppins(fontSize: 9, color: const Color(0xFF999999))),
                    ]),
                  ),
                );
              },
            ),
          ),
      ]))),
    );
  }

  void _showCustomerDetailsDialog() {
    final nameC = TextEditingController(text: _customerName);
    final mobileC = TextEditingController(text: _customerMobile);
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Text('Customer Details', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700)),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: nameC, style: GoogleFonts.poppins(fontSize: 14),
          decoration: InputDecoration(labelText: 'Customer Name', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)), prefixIcon: const Icon(Icons.person_outline, size: 20))),
        const SizedBox(height: 12),
        TextField(controller: mobileC, style: GoogleFonts.poppins(fontSize: 14), keyboardType: TextInputType.phone,
          decoration: InputDecoration(labelText: 'Mobile Number', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)), prefixIcon: const Icon(Icons.phone_outlined, size: 20))),
      ]),
      actions: [
        TextButton(onPressed: () { Navigator.pop(ctx); setState(() { _customerName = ''; _customerMobile = ''; }); _navigateToReview(); },
          child: Text('Skip', style: GoogleFonts.poppins(color: const Color(0xFF888888)))),
        ElevatedButton(onPressed: () { setState(() { _customerName = nameC.text.trim(); _customerMobile = mobileC.text.trim(); }); Navigator.pop(ctx); _navigateToReview(); },
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE53935)),
          child: Text('Continue', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600))),
      ],
    ));
  }

  void _navigateToReview() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => _ReviewScreen(
      cart: _cart, orderType: _orderType, tableId: _selectedTableId, tableLabel: _selectedTableLabel, serverUrl: widget.serverUrl, captainName: widget.captainName,
      customerName: _customerName, customerMobile: _customerMobile,
      addToOrderId: _addToOrderId,
      onDone: () { setState(() { _cart.clear(); _addToOrderId = null; _customerName = ''; _customerMobile = ''; }); _load(); },
      onCartUpdate: (updatedItems) { setState(() { _cart.clear(); _cart.addAll(updatedItems); }); },
    )));
  }

  // ─── ORDERS (Active + History) ───
  Widget _ordersView() {
    final dineInActive = _activeOrders.where((o) => o['type'] == 'dineIn').toList();
    final pickupActive = _activeOrders.where((o) => o['type'] != 'dineIn').toList();
    final totalAmount = _activeOrders.fold<double>(0, (s, o) => s + ((o['total'] ?? 0) as num).toDouble());

    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          // Stats bar
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            color: Colors.white,
            child: Row(children: [
              _miniStat('${_activeOrders.length}', 'Active', const Color(0xFFE53935)),
              const SizedBox(width: 8),
              _miniStat('${dineInActive.length}', 'Dine In', const Color(0xFF1565C0)),
              const SizedBox(width: 8),
              _miniStat('${pickupActive.length}', 'Pickup', const Color(0xFFFF8F00)),
              const Spacer(),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('\u20B9${totalAmount.toStringAsFixed(0)}', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w800, color: const Color(0xFF2E7D32))),
                Text('Running', style: GoogleFonts.poppins(fontSize: 9, color: const Color(0xFF999999))),
              ]),
            ]),
          ),
          // Tab bar
          Container(
            color: Colors.white,
            child: TabBar(
              labelColor: const Color(0xFFE53935),
              unselectedLabelColor: const Color(0xFF888888),
              indicatorColor: const Color(0xFFE53935),
              labelStyle: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700),
              unselectedLabelStyle: GoogleFonts.poppins(fontSize: 13),
              tabs: const [Tab(text: 'Active'), Tab(text: 'History')],
            ),
          ),
          // Tab views
          Expanded(
            child: TabBarView(
              children: [
                // ── Active tab ──
                RefreshIndicator(
                  onRefresh: _load,
                  color: const Color(0xFFE53935),
                  child: _activeOrders.isEmpty
                    ? ListView(children: [const SizedBox(height: 60), Center(child: Column(children: [
                        const Icon(Icons.receipt_long_outlined, size: 48, color: Color(0xFFE0E0E0)),
                        const SizedBox(height: 10),
                        Text('No active orders', style: GoogleFonts.poppins(fontSize: 14, color: const Color(0xFF999999))),
                      ]))],)
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 80),
                        children: [
                          if (dineInActive.isNotEmpty) ...[
                            _sectionHeader('Dine In', dineInActive.length, const Color(0xFF1565C0)),
                            ...dineInActive.map((o) => _orderCard(o)),
                          ],
                          if (pickupActive.isNotEmpty) ...[
                            _sectionHeader('Pickup / Delivery', pickupActive.length, const Color(0xFFFF8F00)),
                            ...pickupActive.map((o) => _orderCard(o)),
                          ],
                        ],
                      ),
                ),
                // ── History tab ──
                RefreshIndicator(
                  onRefresh: _load,
                  color: const Color(0xFFE53935),
                  child: _orderHistory.isEmpty
                    ? ListView(children: [const SizedBox(height: 60), Center(child: Column(children: [
                        const Icon(Icons.history, size: 48, color: Color(0xFFE0E0E0)),
                        const SizedBox(height: 10),
                        Text('No completed orders', style: GoogleFonts.poppins(fontSize: 14, color: const Color(0xFF999999))),
                      ]))],)
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 80),
                        itemCount: _orderHistory.length,
                        itemBuilder: (ctx, idx) {
                          final o = _orderHistory[idx];
                          final status = o['status'] as String? ?? 'completed';
                          final isPickup = (o['type'] ?? 'dineIn') != 'dineIn';
                          final statusColor = status == 'completed' ? const Color(0xFF43A047) : const Color(0xFF1565C0);
                          final statusLabel = status == 'completed' ? 'Paid' : 'Billed';
                          final items = o['items'] as List? ?? [];
                          final updatedAt = o['updatedAt'] != null ? DateTime.tryParse(o['updatedAt'] as String) : null;
                          final timeStr = updatedAt != null
                            ? '${updatedAt.hour.toString().padLeft(2, '0')}:${updatedAt.minute.toString().padLeft(2, '0')}'
                            : '';
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: statusColor.withValues(alpha: 0.2)),
                            ),
                            child: Row(children: [
                              Container(
                                width: 44, height: 44,
                                decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                                child: Icon(isPickup ? Icons.shopping_bag_outlined : Icons.restaurant_menu, color: statusColor, size: 20),
                              ),
                              const SizedBox(width: 12),
                              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(o['tableLabel'] ?? (isPickup ? 'Pickup' : 'Dine In'),
                                  style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700)),
                                Text('${items.length} items  •  $timeStr',
                                  style: GoogleFonts.poppins(fontSize: 11, color: const Color(0xFF999999))),
                              ])),
                              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                                Text('\u20B9${(o['total'] ?? 0).toStringAsFixed(0)}',
                                  style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w800, color: statusColor)),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(4)),
                                  child: Text(statusLabel, style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w700, color: statusColor)),
                                ),
                              ]),
                            ]),
                          );
                        },
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, int count, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
      child: Row(children: [
        Container(width: 4, height: 16, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 8),
        Text(title, style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
          child: Text('$count', style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w700, color: color)),
        ),
      ]),
    );
  }

  Widget _orderCard(dynamic o) {
    final items = o['items'] as List;
    final isPickup = o['type'] == 'pickUp';
    final mins = DateTime.now().difference(DateTime.parse(o['createdAt'] ?? DateTime.now().toIso8601String())).inMinutes;
    return Container(
      margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 4)]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: isPickup ? const Color(0xFFFFF8E1) : const Color(0xFFFFEBEE), borderRadius: BorderRadius.circular(6)),
            child: Text(o['tableLabel'] ?? (isPickup ? 'Takeaway' : 'Dine In'),
              style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w600, color: isPickup ? const Color(0xFFFF8F00) : const Color(0xFFE53935)))),
          if (o['captainName'] != null) ...[const SizedBox(width: 6),
            Text('• ${o['captainName']}', style: GoogleFonts.poppins(fontSize: 10, color: const Color(0xFF999999)))],
          const Spacer(),
          Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: mins > 30 ? const Color(0xFFFFEBEE) : const Color(0xFFF5F5F5), borderRadius: BorderRadius.circular(4)),
            child: Text('${mins}m', style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w600,
              color: mins > 30 ? const Color(0xFFE53935) : const Color(0xFF888888)))),
        ]),
        const SizedBox(height: 10),
        ...items.take(3).map((item) => Padding(padding: const EdgeInsets.only(bottom: 2), child: Row(children: [
          Expanded(child: Text(item['name'], style: GoogleFonts.poppins(fontSize: 12, color: const Color(0xFF555555)))),
          Text('x${item['quantity']}', style: GoogleFonts.poppins(fontSize: 11, color: const Color(0xFF888888))),
        ]))),
        if (items.length > 3) Text('+${items.length - 3} more', style: GoogleFonts.poppins(fontSize: 11, color: const Color(0xFFBDBDBD))),
        const SizedBox(height: 10),
        Row(children: [
          Text('\u20B9${(o['total'] ?? 0).toStringAsFixed(0)}',
            style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700, color: const Color(0xFF2E7D32))),
          const Spacer(),
          _quickBtn(Icons.add, 'Add', () { setState(() { _cart.clear(); _selectedTableId = o['tableId']; _selectedTableLabel = o['tableLabel']; _orderType = o['type'] ?? 'dineIn'; _addToOrderId = o['id']; _tab = 1; }); }),
          const SizedBox(width: 6),
          _quickBtn(Icons.visibility_outlined, 'KOT', () { _showOrderKOT(o); }),
        ]),
      ]),
    );
  }

  Widget _miniStat(String val, String label, Color c) {
    return Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: c.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
      child: Column(children: [
        Text(val, style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w800, color: c)),
        Text(label, style: GoogleFonts.poppins(fontSize: 9, color: c)),
      ]));
  }

  Widget _quickBtn(IconData icon, String label, VoidCallback onTap) {
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(8),
      child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(color: const Color(0xFFF5F5F5), borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 14, color: const Color(0xFF555555)), const SizedBox(width: 4), Text(label, style: GoogleFonts.poppins(fontSize: 11, color: const Color(0xFF555555)))])));
  }

  void _showOrderKOT(dynamic o) {
    final items = o['items'] as List;
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Text('KOT - ${o['tableLabel'] ?? 'Order'}', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700)),
      content: Column(mainAxisSize: MainAxisSize.min, children: items.map((i) => Padding(padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [Expanded(child: Text(i['name'], style: GoogleFonts.poppins(fontSize: 13))), Text('x${i['quantity']}', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600))]))).toList()),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Close', style: GoogleFonts.poppins()))],
    ));
  }

  // ─── SETTINGS ───
  Widget _settingsView() {
    return ListView(padding: const EdgeInsets.all(20), children: [
      Text('Settings', style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.w700)),
      const SizedBox(height: 20),
      _toggle('Takeaway Orders', 'Show takeaway button in app bar', _takeaway, (v) => setState(() => _takeaway = v)),
      const SizedBox(height: 10),
      _toggle('Ask Customer Details', 'Ask name & mobile for takeaway orders', _askCustomerDetails, (v) => setState(() => _askCustomerDetails = v)),
      const SizedBox(height: 20),
      // Failed KOT Print Queue
      _buildPrintQueueSection(),
      const SizedBox(height: 20),
      Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Connection', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text('Server: ${widget.serverUrl}', style: GoogleFonts.poppins(fontSize: 12, color: const Color(0xFF888888))),
          Text('Captain: ${widget.captainName}', style: GoogleFonts.poppins(fontSize: 12, color: const Color(0xFF888888))),
        ])),
      const SizedBox(height: 20),
      SizedBox(width: double.infinity, height: 48, child: ElevatedButton(
        onPressed: () async {
          final prefs = await SharedPreferences.getInstance();
          await prefs.clear();
          if (!mounted) return;
          Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const CaptainConnectScreen()));
        },
        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF424242), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        child: Text('Logout', style: GoogleFonts.poppins(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
      )),
    ]);
  }

  Widget _buildPrintQueueSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.print_disabled, size: 20, color: Color(0xFFFF8F00)),
          const SizedBox(width: 8),
          Text('Failed KOT Prints', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600)),
        ]),
        const SizedBox(height: 8),
        Text('KOTs that failed to print will auto-retry every 30 seconds', style: GoogleFonts.poppins(fontSize: 11, color: const Color(0xFF888888))),
        const SizedBox(height: 12),
        FutureBuilder<List<dynamic>>(
          future: _loadPrintQueue(),
          builder: (context, snapshot) {
            if (!snapshot.hasData) return const SizedBox(height: 30, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
            final queue = snapshot.data!;
            if (queue.isEmpty) {
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFE8F5E9), borderRadius: BorderRadius.circular(8)),
                child: Row(children: [
                  const Icon(Icons.check_circle, size: 16, color: Color(0xFF43A047)),
                  const SizedBox(width: 8),
                  Text('All KOTs printed successfully', style: GoogleFonts.poppins(fontSize: 12, color: const Color(0xFF43A047))),
                ]),
              );
            }
            return Column(children: [
              ...queue.map((job) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFFFF3E0), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFFFE082))),
                child: Row(children: [
                  const Icon(Icons.warning_amber_rounded, size: 16, color: Color(0xFFFF8F00)),
                  const SizedBox(width: 8),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('KOT #${job['kotNumber']} - ${job['tableLabel'] ?? job['orderType']}', style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600)),
                    Text('${job['itemCount']} items • Retried ${job['retryCount']}x', style: GoogleFonts.poppins(fontSize: 10, color: const Color(0xFF888888))),
                  ])),
                ]),
              )),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: ElevatedButton.icon(
                  onPressed: () async {
                    try {
                      await http.post(Uri.parse('${widget.serverUrl}/api/print-queue/retry'), headers: {'Content-Type': 'application/json'});
                      setState(() {});
                    } catch (_) {}
                  },
                  icon: const Icon(Icons.refresh, size: 16, color: Colors.white),
                  label: Text('Retry Now', style: GoogleFonts.poppins(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w600)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFF8F00), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)), padding: const EdgeInsets.symmetric(vertical: 10)),
                )),
                const SizedBox(width: 8),
                Expanded(child: ElevatedButton.icon(
                  onPressed: () async {
                    try {
                      await http.post(Uri.parse('${widget.serverUrl}/api/print-queue/clear'), headers: {'Content-Type': 'application/json'});
                      setState(() {});
                    } catch (_) {}
                  },
                  icon: const Icon(Icons.delete_outline, size: 16, color: Colors.white),
                  label: Text('Clear All', style: GoogleFonts.poppins(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w600)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF757575), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)), padding: const EdgeInsets.symmetric(vertical: 10)),
                )),
              ]),
            ]);
          },
        ),
      ]),
    );
  }

  Future<List<dynamic>> _loadPrintQueue() async {
    try {
      final res = await http.get(Uri.parse('${widget.serverUrl}/api/print-queue'));
      final data = jsonDecode(res.body);
      return data['queue'] as List<dynamic>;
    } catch (_) {
      return [];
    }
  }

  Widget _toggle(String title, String sub, bool val, ValueChanged<bool> onC) {
    return Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600)),
          Text(sub, style: GoogleFonts.poppins(fontSize: 12, color: const Color(0xFF888888))),
        ])),
        Switch(value: val, onChanged: onC, activeColor: const Color(0xFF4CAF50)),
      ]));
  }
}

// ─── REVIEW SCREEN ───
class _ReviewScreen extends StatefulWidget {
  final List<Map<String, dynamic>> cart;
  final String orderType;
  final String? tableId, tableLabel;
  final String serverUrl;
  final String captainName;
  final String customerName;
  final String customerMobile;
  final bool isEditMode;
  final String? addToOrderId;
  final VoidCallback onDone;
  final ValueChanged<List<Map<String, dynamic>>>? onCartUpdate;
  const _ReviewScreen({required this.cart, required this.orderType, this.tableId, this.tableLabel, required this.serverUrl, required this.captainName, this.customerName = '', this.customerMobile = '', this.isEditMode = false, this.addToOrderId, required this.onDone, this.onCartUpdate});
  @override
  State<_ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<_ReviewScreen> {
  late List<Map<String, dynamic>> _items;
  bool _sending = false;
  bool _sendKOT = true; // whether to print KOT when sending

  @override
  void initState() { super.initState(); _items = widget.cart.map((i) => Map<String, dynamic>.from(i)).toList(); }

  double get _total => _items.fold(0.0, (s, i) => s + ((i['price'] as num) * (i['quantity'] as num)));

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) widget.onCartUpdate?.call(_items);
      },
      child: Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: AppBar(
        backgroundColor: Colors.white, elevation: 0.5,
        leading: IconButton(icon: const Icon(Icons.arrow_back, color: Color(0xFF333333)), onPressed: () { widget.onCartUpdate?.call(_items); Navigator.pop(context); }),
        title: Text(widget.isEditMode ? 'Edit Order' : 'Review Order', style: GoogleFonts.poppins(fontSize: 17, fontWeight: FontWeight.w700, color: const Color(0xFF1A1A2E))),
        actions: [
          if (widget.tableLabel != null) Padding(padding: const EdgeInsets.only(right: 14),
            child: Center(child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: const Color(0xFFE53935), borderRadius: BorderRadius.circular(8)),
              child: Text('Table ${widget.tableLabel}', style: GoogleFonts.poppins(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600))))),
          if (widget.orderType == 'pickUp') Padding(padding: const EdgeInsets.only(right: 14),
            child: Center(child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: const Color(0xFFF9A825), borderRadius: BorderRadius.circular(8)),
              child: Text('Takeaway', style: GoogleFonts.poppins(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600))))),
        ],
      ),
      body: _items.isEmpty
        ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.shopping_cart_outlined, size: 56, color: Color(0xFFE0E0E0)),
            const SizedBox(height: 12),
            Text('No items', style: GoogleFonts.poppins(fontSize: 15, color: const Color(0xFF999999))),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: () { widget.onCartUpdate?.call(_items); Navigator.pop(context); },
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE53935), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              child: Text('Go Back to Menu', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600))),
          ]))
        : Column(children: [
        // Customer info for takeaway
        if (widget.customerName.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), color: const Color(0xFFFFF8E1),
            child: Row(children: [
              const Icon(Icons.person_outline, size: 16, color: Color(0xFFFF8F00)),
              const SizedBox(width: 8),
              Text('${widget.customerName}  ${widget.customerMobile}', style: GoogleFonts.poppins(fontSize: 12, color: const Color(0xFF555555))),
            ]),
          ),
        Expanded(child: ListView.builder(
          padding: const EdgeInsets.all(14), itemCount: _items.length,
          itemBuilder: (ctx, i) {
            final item = _items[i];
            return Container(
              margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(item['name'], style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600))),
                  // Qty
                  Container(decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE0E0E0)), borderRadius: BorderRadius.circular(8)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      InkWell(onTap: () => setState(() { if (item['quantity'] > 1) item['quantity']--; else _items.removeAt(i); }),
                        child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.remove, size: 16))),
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text('${item['quantity']}', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700))),
                      InkWell(onTap: () => setState(() => item['quantity']++),
                        child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.add, size: 16))),
                    ])),
                  const SizedBox(width: 10),
                  Text('\u20B9${((item['price'] as num) * (item['quantity'] as num)).toStringAsFixed(0)}', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700, color: const Color(0xFF2E7D32))),
                  const SizedBox(width: 8),
                  InkWell(onTap: () => setState(() => _items.removeAt(i)), child: const Icon(Icons.close, size: 18, color: Color(0xFFE53935))),
                ]),
                const SizedBox(height: 8),
                // Row: Note + Parcel toggle (Dine-in tables only)
                Row(children: [
                  // Note: show chip if no note, show note text + edit if has note
                  if ((item['note'] ?? '').toString().isEmpty)
                    InkWell(
                      onTap: () => _showNoteInput(i),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(color: const Color(0xFFF5F5F5), borderRadius: BorderRadius.circular(8)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.note_add_outlined, size: 14, color: Color(0xFF999999)),
                          const SizedBox(width: 6),
                          Text('Add note', style: GoogleFonts.poppins(fontSize: 11, color: const Color(0xFF999999))),
                        ]),
                      ),
                    )
                  else
                    Expanded(
                      child: InkWell(
                        onTap: () => _showNoteInput(i),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: const Color(0xFFFFF8E1), borderRadius: BorderRadius.circular(8)),
                          child: Row(children: [
                            const Icon(Icons.sticky_note_2_outlined, size: 14, color: Color(0xFFFF8F00)),
                            const SizedBox(width: 6),
                            Expanded(child: Text(item['note'], style: GoogleFonts.poppins(fontSize: 11, color: const Color(0xFFFF8F00), fontStyle: FontStyle.italic))),
                            const Icon(Icons.edit, size: 12, color: Color(0xFFFF8F00)),
                          ]),
                        ),
                      ),
                    ),
                  // Parcel toggle — only show for dine-in
                  if (widget.tableId != null) ...[
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () => setState(() {
                        _items[i]['isParcel'] = !((_items[i]['isParcel'] ?? false) as bool);
                      }),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: (item['isParcel'] ?? false) as bool ? const Color(0xFFFFE0B2) : const Color(0xFFF5F5F5),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: (item['isParcel'] ?? false) as bool ? const Color(0xFFFF8F00) : Colors.transparent,
                          ),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(
                            Icons.shopping_bag_outlined,
                            size: 14,
                            color: (item['isParcel'] ?? false) as bool ? const Color(0xFFFF8F00) : const Color(0xFF999999),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            (item['isParcel'] ?? false) as bool ? 'Parcel' : 'Mark Parcel',
                            style: GoogleFonts.poppins(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: (item['isParcel'] ?? false) as bool ? const Color(0xFFFF8F00) : const Color(0xFF999999),
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ],
                ]),
              ]),
            );
          },
        )),
        // Bottom
        SafeArea(child: Container(
          padding: const EdgeInsets.all(16), color: Colors.white,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('Total', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600, color: const Color(0xFF555555))),
              Text('\u20B9${_total.toStringAsFixed(0)}', style: GoogleFonts.poppins(fontSize: 22, fontWeight: FontWeight.w800, color: const Color(0xFF2E7D32))),
            ]),
            const SizedBox(height: 14),
            // KOT toggle (only shown for new orders, not edit mode)
            if (!widget.isEditMode)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(children: [
                  Checkbox(
                    value: _sendKOT,
                    onChanged: (v) => setState(() => _sendKOT = v ?? true),
                    activeColor: const Color(0xFF1565C0),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  Text('Print KOT', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  if (!_sendKOT)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: const Color(0xFFFFF3E0), borderRadius: BorderRadius.circular(6)),
                      child: Text('Save order only', style: GoogleFonts.poppins(fontSize: 11, color: const Color(0xFFFF8F00))),
                    ),
                ]),
              ),
            SizedBox(width: double.infinity, height: 52, child: ElevatedButton.icon(
              onPressed: _sending ? null : _send,
              icon: _sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send, color: Colors.white, size: 20),
              label: Text(_sending ? 'Sending...' : widget.isEditMode ? 'Update Order' : (_sendKOT ? 'Send KOT to Kitchen' : 'Save Order'), style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white)),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1565C0), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), elevation: 0),
            )),
          ]),
        )),
      ]),
    ));
  }

  void _showNoteInput(int index) {
    final noteC = TextEditingController(text: _items[index]['note'] ?? '');
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Text('Note', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w600)),
      content: TextField(
        controller: noteC, autofocus: true, maxLines: 2,
        style: GoogleFonts.poppins(fontSize: 13),
        decoration: InputDecoration(hintText: 'e.g. less spicy, no onion, extra cheese', hintStyle: GoogleFonts.poppins(fontSize: 12, color: const Color(0xFFBDBDBD)),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)), contentPadding: const EdgeInsets.all(12)),
      ),
      actions: [
        if ((_items[index]['note'] ?? '').toString().isNotEmpty)
          TextButton(onPressed: () { setState(() => _items[index]['note'] = ''); Navigator.pop(ctx); },
            child: Text('Remove', style: GoogleFonts.poppins(color: const Color(0xFFE53935)))),
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: GoogleFonts.poppins())),
        ElevatedButton(onPressed: () { setState(() => _items[index]['note'] = noteC.text.trim()); Navigator.pop(ctx); },
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE53935)),
          child: Text('Save', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600))),
      ],
    ));
  }

  Future<void> _send() async {
    if (_items.isEmpty) return;
    setState(() => _sending = true);
    try {
      if (widget.isEditMode) {
        // Update existing order (no new KOT)
        final res = await http.post(Uri.parse('${widget.serverUrl}/api/orders/update'), headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'tableId': widget.tableId, 'tableLabel': widget.tableLabel, 'items': _items}));
        final data = jsonDecode(res.body);
        if (data['success'] != true) throw Exception('Update failed');
        if (!mounted) return;
        widget.onDone();
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Order updated!', style: GoogleFonts.poppins()), backgroundColor: const Color(0xFF43A047), behavior: SnackBarBehavior.floating));
      } else if (widget.addToOrderId != null) {
        // Add items to existing order — only create KOT, add items to existing order
        final kotRes = await http.post(Uri.parse('${widget.serverUrl}/api/orders/kot'), headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'orderId': widget.addToOrderId, 'items': _items, 'tableLabel': widget.tableLabel, 'orderType': widget.orderType, 'captainName': widget.captainName}));
        final kotData = jsonDecode(kotRes.body);
        final printed = kotData['printed'] == true;
        // Also add items to the existing order in DB
        await http.post(Uri.parse('${widget.serverUrl}/api/orders/add-items'), headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'orderId': widget.addToOrderId, 'tableId': widget.tableId, 'items': _items}));
        if (!mounted) return;
        widget.onDone();
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(printed ? 'Items added & KOT printed!' : 'Items added! (print queued)', style: GoogleFonts.poppins()),
          backgroundColor: printed ? const Color(0xFF43A047) : const Color(0xFFFF8F00),
          behavior: SnackBarBehavior.floating,
        ));
      } else {
        // Create new order + KOT
        final oRes = await http.post(Uri.parse('${widget.serverUrl}/api/orders'), headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'type': widget.orderType, 'tableId': widget.tableId, 'tableLabel': widget.tableLabel, 'captainName': widget.captainName, 'customerName': widget.customerName, 'customerMobile': widget.customerMobile, 'items': _items}));
        final oData = jsonDecode(oRes.body);
        if (oData['success'] != true) throw Exception('Failed');
        bool printed = false;
        if (_sendKOT) {
          final kotRes = await http.post(Uri.parse('${widget.serverUrl}/api/orders/kot'), headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'orderId': oData['orderId'], 'items': _items, 'tableLabel': widget.tableLabel, 'orderType': widget.orderType, 'captainName': widget.captainName}));
          final kotData = jsonDecode(kotRes.body);
          printed = kotData['printed'] == true;
        }
        if (!mounted) return;
        widget.onDone();
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_sendKOT ? (printed ? 'KOT sent & printed!' : 'KOT sent! (print queued)') : 'Order saved!', style: GoogleFonts.poppins()),
          backgroundColor: _sendKOT ? (printed ? const Color(0xFF43A047) : const Color(0xFFFF8F00)) : const Color(0xFF43A047),
          behavior: SnackBarBehavior.floating,
        ));
      }
    } catch (e) {
      setState(() => _sending = false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e'), backgroundColor: const Color(0xFFE53935), behavior: SnackBarBehavior.floating));
    }
  }
}


/// Server quantities may arrive as 1.0 (REAL column). Show whole numbers as int.
num _q(num v) => v == v.roundToDouble() ? v.round() : v;
