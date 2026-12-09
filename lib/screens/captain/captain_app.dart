import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'captain_connect.dart';
import '../../theme/design_system.dart';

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
  int _printQueueCount = 0; // how many KOTs are queued for retry on the POS side
  // BUGFIX: pause the auto-refresh while the table-options bottom
  // sheet is open so the table view behind it doesn't flicker
  // (cashier complained the captain app looked like it was
  // "refreshing in the background" while the sheet was open).
  bool _optionsSheetOpen = false;

  /// BUGFIX (user feedback): the new table that the server auto-creates
  /// when a captain takes a new order on a printed table was sometimes
  /// not visible in the captain app until a manual pull-to-refresh.
  /// We now poll /api/tables every 4 seconds in the background so the
  /// captain sees the new table pop in within ~4s. The poll is paused
  /// when the review screen is on top (the captain is busy ordering)
  /// and resumed when they pop back to the table view.
  Timer? _autoRefreshTimer;
  /// BUGFIX (user feedback): the captain app was showing a refresh
  /// indicator on the dashboard every 2s (the loading spinner).
  /// We now use a SILENT background refresh — the data is fetched
  /// and updated, but the dashboard shows the old data until the
  /// new data is ready, then swaps in. No spinner, no flicker, no
  /// "refreshing" feel. The captain only sees the dashboard update
  /// when something actually changed.
  bool _silentRefreshInFlight = false;

  @override
  void initState() {
    super.initState();
    _load();
    // BUGFIX: reduced from 4s to 2s so the captain sees the new temp
    // table (created when they take a new order on a printed table)
    // within ~2s instead of ~4s. The captain previously saw a stale
    // blank T4 beside the new active T4 because the auto-refresh
    // was too slow. 2s is a good balance between freshness and
    // battery / data usage.
    //
    // BUGFIX: auto-refresh is SILENT — no loading spinner on the
    // dashboard. The captain only sees the table data update when
    // the new data is ready. This is the "bg refresh" the user
    // asked for.
    _autoRefreshTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) {
        if (!mounted) return;
        if (_silentRefreshInFlight) return;
        if (_optionsSheetOpen) return;
        if (_tab != 0) return; // only refresh the table view
        _loadSilent();
      },
    );
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    super.dispose();
  }

  /// Background refresh — fetches the latest data and swaps it in
  /// without ever showing a loading spinner on the dashboard.
  /// The captain sees the old data until the new data arrives, then
  /// the table cards update in one frame. No flicker, no spinner.
  ///
  /// BUGFIX (user feedback): the captain was seeing the dashboard
  /// "refresh" every 2s — the loading indicator flicked on and off,
  /// making the screen feel busy and broken. Silent refresh fixes
  /// this: the data updates in the background and the user only
  /// sees the result.
  Future<void> _loadSilent() async {
    if (_silentRefreshInFlight) return;
    _silentRefreshInFlight = true;
    try {
      await _fetchDataIntoState(showLoading: false);
    } catch (_) {
      // Silent: if the network blips, we keep showing the old data
      // and try again in 2s. We only surface the error if the user
      // does a manual pull-to-refresh (which calls _load() directly).
    } finally {
      _silentRefreshInFlight = false;
    }
  }

  /// Internal: fetch the latest data and write it into state.
  /// [showLoading] controls whether we toggle the _loading spinner
  /// on the dashboard. Background refreshes pass `false` so the
  /// user never sees a spinner for routine auto-refresh.
  Future<void> _fetchDataIntoState({required bool showLoading}) async {
    if (showLoading) {
      setState(() => _loading = true);
    }
    try {
      final m = await http.get(Uri.parse('${widget.serverUrl}/api/menu')).timeout(const Duration(seconds: 5));
      // Captain sees ALL tables — including blank ones, which they tap
      // to assign a customer to. The captain can also see which tables
      // are 'active' (orange, taking the order) or 'printed' (blue,
      // bill printed, awaiting POS settle). The captain app styles
      // blank tables as faded so the focus stays on the in-use ones.
      final t = await http.get(Uri.parse('${widget.serverUrl}/api/tables')).timeout(const Duration(seconds: 5));
      final o = await http.get(Uri.parse('${widget.serverUrl}/api/orders/active')).timeout(const Duration(seconds: 5));
      final h = await http.get(Uri.parse('${widget.serverUrl}/api/orders/history?source=captain')).timeout(const Duration(seconds: 5));
      // Print queue is best-effort. If it fails (e.g. transient network),
      // just keep the old count — the captain doesn't need to see it
      // disappear because of a blip.
      int pq = _printQueueCount;
      try {
        final pqRes = await http.get(Uri.parse('${widget.serverUrl}/api/print-queue')).timeout(const Duration(seconds: 3));
        if (pqRes.statusCode == 200) {
          final pqData = _safeJson(pqRes.body);
          if (pqData != null) {
            pq = (pqData['queue'] as List?)?.length ?? 0;
          }
        }
      } catch (_) { /* keep previous count */ }
      if (m.statusCode != 200 || t.statusCode != 200 || o.statusCode != 200) throw Exception('Server error');
      if (!mounted) return;
      setState(() {
        _menu = jsonDecode(m.body);
        _tables = jsonDecode(t.body);
        _activeOrders = jsonDecode(o.body);
        _orderHistory = h.statusCode == 200 ? jsonDecode(h.body) : [];
        _printQueueCount = pq;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (showLoading) {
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
        if (!mounted) return;
        setState(() { _error = errorMsg; _loading = false; });
      }
    }
  }

  /// Public: fetch the latest data with a visible loading indicator.
  /// Used by the manual refresh button, pull-to-refresh, and the
  /// initial load. Auto-refresh uses [_loadSilent] instead so the
  /// dashboard never flashes a spinner.
  Future<void> _load() async {
    await _fetchDataIntoState(showLoading: true);
  }

  /// Retry using saved credentials — re-authenticates and reloads without
  /// asking for username/password again. Falls back to login screen only if
  /// credentials are gone or server explicitly rejects them.
  Future<void> _retryWithSavedCredentials() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString('captain_server_url');
    final savedUser = prefs.getString('captain_username');
    final savedPass = prefs.getString('captain_password');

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
        const Icon(Icons.wifi_off_rounded, size: 64, color: AppColors.brand),
        const SizedBox(height: 20),
        Text(_error ?? 'Connection error', style: GoogleFonts.poppins(fontSize: 14, color: AppColors.textSecondary, height: 1.5), textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(
          'The POS may be offline, the IP may have changed, or your WiFi dropped. Try the steps below.',
          style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textTertiary, height: 1.4),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        // Primary: retry with the saved URL. Works if the POS is
        // just temporarily slow / network blipped.
        SizedBox(width: double.infinity, height: 50, child: ElevatedButton.icon(
          onPressed: _retryWithSavedCredentials,
          icon: const Icon(Icons.refresh_rounded, color: Colors.white, size: 20),
          label: Text('Retry with saved POS', style: GoogleFonts.poppins(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.brand, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        )),
        const SizedBox(height: 10),
        // Secondary: clear prefs and go back to the connect screen
        // so the captain can re-discover / re-enter the POS URL.
        SizedBox(width: double.infinity, height: 48, child: OutlinedButton.icon(
          onPressed: () async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.clear();
            if (!mounted) return;
            Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const CaptainConnectScreen()));
          },
          icon: const Icon(Icons.wifi_tethering_rounded, size: 18, color: AppColors.brandDark),
          label: Text('Find POS Again', style: GoogleFonts.poppins(color: AppColors.brandDark, fontSize: 14, fontWeight: FontWeight.w700)),
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: AppColors.brand.withValues(alpha: 0.4)),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        )),
        const SizedBox(height: 16),
        // Tertiary: manual entry — only when the captain already
        // knows the POS's new IP (e.g. POS cashier told them).
        TextButton.icon(
          onPressed: () => _showManualEntryDialog(),
          icon: const Icon(Icons.edit_rounded, size: 14, color: AppColors.textTertiary),
          label: Text('Enter POS URL manually', style: GoogleFonts.poppins(color: AppColors.textTertiary, fontSize: 12)),
        ),
      ],
    )));
  }

  /// Re-trigger the UDP auto-discover at any time. Useful when the
  /// captain's saved IP no longer matches the POS (WiFi changed,
  /// router rebooted, POS restarted on a different adapter, etc.).
  /// Sends a broadcast on UDP 9999 with the magic string
  /// "RENZO_POS_DISCOVER"; the POS server replies with its IP +
  /// port. On success, we update the saved URL, refresh the data,
  /// and show a confirmation snackbar.
  Future<void> _rediscoverPos() async {
    if (!mounted) return;
    // Show a "scanning" snackbar so the captain knows something is
    // happening. Auto-dismisses when we get a result (or 4s).
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(SnackBar(
      content: Row(children: [
        const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
        const SizedBox(width: 12),
        Text('Scanning network for POS…', style: GoogleFonts.poppins(color: Colors.white)),
      ]),
      backgroundColor: AppColors.info,
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 4),
    ));
    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      socket.send('RENZO_POS_DISCOVER'.codeUnits, InternetAddress('255.255.255.255'), 9999);
      final completer = Completer<String?>();
      final sub = socket.listen((event) {
        if (event == RawSocketEvent.read) {
          try {
            final dg = socket.receive();
            if (dg == null) return;
            final reply = String.fromCharCodes(dg.data);
            final parts = reply.split('|');
            if (parts.length == 3 && parts[0] == 'RENZO_POS') {
              completer.complete('http://${parts[1]}:${parts[2]}');
            }
          } catch (_) {/* ignore malformed reply */}
        }
      });
      // Wait up to 4s for a reply. UDP broadcast usually responds in
      // <500ms on a local network.
      final url = await completer.future.timeout(const Duration(seconds: 4), onTimeout: () => null);
      sub.cancel();
      socket.close();
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      if (url == null) {
        messenger.showSnackBar(SnackBar(
          content: Text('No POS found on the network. Make sure the POS is running and you\'re on the same WiFi.', style: GoogleFonts.poppins()),
          backgroundColor: AppColors.warningDark,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ));
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('captain_server_url', url);
      if (!mounted) return;
      setState(() { _error = null; _loading = true; });
      await _load();
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text('Connected to $url', style: GoogleFonts.poppins()),
        backgroundColor: AppColors.success,
        behavior: SnackBarBehavior.floating,
      ));
    } catch (e) {
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(
        content: Text('Discover failed: $e', style: GoogleFonts.poppins()),
        backgroundColor: AppColors.brandDark,
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  /// Manual URL entry dialog — escape hatch when neither auto-retry
  /// nor auto-discover can find the POS (e.g. captain is on a
  /// different VLAN and the UDP broadcast doesn't reach the POS).
  Future<void> _showManualEntryDialog() async {
    final controller = TextEditingController();
    final prefs = await SharedPreferences.getInstance();
    controller.text = prefs.getString('captain_server_url') ?? '';
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(children: [
          const Icon(Icons.edit_rounded, color: AppColors.brandDark, size: 20),
          const SizedBox(width: 8),
          Text('Enter POS URL', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w800)),
        ]),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              hintText: 'http://192.168.1.50:8080',
              prefixIcon: const Icon(Icons.link_rounded),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              isDense: true,
            ),
            style: GoogleFonts.poppins(fontSize: 13),
          ),
          const SizedBox(height: 8),
          Text(
            'Get this from POS → Settings → Printer → Network card. The URL is shown as "http://IP:port".',
            style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textTertiary, height: 1.3),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: GoogleFonts.poppins())),
          ElevatedButton(
            onPressed: () async {
              final url = controller.text.trim();
              if (url.isEmpty) return;
              // Basic sanity check.
              if (!url.startsWith('http://') && !url.startsWith('https://')) {
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text('URL must start with http:// or https://'),
                  behavior: SnackBarBehavior.floating,
                ));
                return;
              }
              await prefs.setString('captain_server_url', url);
              if (!mounted) return;
              Navigator.pop(ctx);
              setState(() { _error = null; _loading = true; });
              await _load();
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.brandDark),
            child: Text('Connect', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  /// Pop the print-queue menu — the captain can force-retry every queued
  /// KOT right now (instead of waiting for the 30s background timer), or
  /// refresh the count. This is the captain-side counterpart to the
  /// Print Queue panel in POS → Settings → Printer.
  Future<void> _showPrintQueueMenu(BuildContext context) async {
    if (_printQueueCount == 0) return;
    final RenderBox button = context.findRenderObject() as RenderBox;
    final RenderBox overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final RelativeRect position = RelativeRect.fromRect(
      Rect.fromPoints(
        button.localToGlobal(Offset.zero, ancestor: overlay),
        button.localToGlobal(button.size.bottomRight(Offset.zero), ancestor: overlay),
      ),
      Offset.zero & overlay.size,
    );
    final selected = await showMenu<String>(
      context: context,
      position: position,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      items: [
        PopupMenuItem(
          value: 'retry',
          child: Row(children: [
            const Icon(Icons.refresh_rounded, size: 18, color: AppColors.warningDark),
            const SizedBox(width: 10),
            Text('Retry All Now', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600)),
          ]),
        ),
        PopupMenuItem(
          value: 'test_kot',
          child: Row(children: [
            const Icon(Icons.restaurant_menu_rounded, size: 18, color: AppColors.successDark),
            const SizedBox(width: 10),
            Text('Test KOT Print', style: GoogleFonts.poppins(fontSize: 13)),
          ]),
        ),
        PopupMenuItem(
          value: 'test_bill',
          child: Row(children: [
            const Icon(Icons.receipt_long_rounded, size: 18, color: AppColors.info),
            const SizedBox(width: 10),
            Text('Test Bill Print', style: GoogleFonts.poppins(fontSize: 13)),
          ]),
        ),
        PopupMenuItem(
          value: 'refresh',
          child: Row(children: [
            const Icon(Icons.sync_rounded, size: 18, color: AppColors.textSecondary),
            const SizedBox(width: 10),
            Text('Refresh count', style: GoogleFonts.poppins(fontSize: 13)),
          ]),
        ),
      ],
    );
    if (selected == 'retry') {
      try {
        final res = await http.post(Uri.parse('${widget.serverUrl}/api/print-queue/retry'))
            .timeout(const Duration(seconds: 10));
        final data = _safeJson(res.body) ?? {};
        final remaining = (data['remaining'] as int?) ?? _printQueueCount;
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(remaining == 0
              ? 'All KOTs printed!'
              : '$remaining KOT(s) still queued (printer may be offline).',
              style: GoogleFonts.poppins(fontSize: 12)),
          backgroundColor: remaining == 0 ? AppColors.success : AppColors.warningDark,
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: remaining == 0 ? 3 : 5),
        ));
        await _load();
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Retry failed: $e', style: GoogleFonts.poppins(fontSize: 12)),
          backgroundColor: AppColors.brand,
          behavior: SnackBarBehavior.floating,
        ));
      }
    } else if (selected == 'test_kot' || selected == 'test_bill') {
      await _testPrint(selected == 'test_kot' ? 'kot' : 'bill');
    } else if (selected == 'refresh') {
      await _load();
    }
  }

  /// Run a test print from the captain side. Goes through the server's
  /// `/api/print/test` endpoint which uses the same PrintService the real
  /// KOT/bill prints use — so if the test fails, the captain knows the
  /// captain-side path is broken (not the printer or settings).
  Future<void> _testPrint(String type) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(SnackBar(
      content: Text('Testing ${type == 'kot' ? 'KOT' : 'Bill'} printer…', style: GoogleFonts.poppins(fontSize: 12)),
      backgroundColor: AppColors.info,
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 2),
    ));
    try {
      final res = await http.post(Uri.parse('${widget.serverUrl}/api/print/test'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'type': type}),
      ).timeout(const Duration(seconds: 15));
      final data = _safeJson(res.body) ?? {};
      final printed = data['printed'] == true;
      final printError = data['printError']?.toString() ?? 'unknown error';
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(printed
            ? '✅ ${type == 'kot' ? 'KOT' : 'Bill'} printer works!'
            : '✗ ${type == 'kot' ? 'KOT' : 'Bill'} print failed: $printError',
            style: GoogleFonts.poppins(fontSize: 12)),
        backgroundColor: printed ? AppColors.success : AppColors.brandDark,
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: printed ? 3 : 8),
      ));
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text('Test print failed: $e', style: GoogleFonts.poppins(fontSize: 12)),
        backgroundColor: AppColors.brand,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 5),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        titleSpacing: 14,
        toolbarHeight: 60,
        title: Row(children: [
          // Logo with subtle red glow for the brand pop.
          Container(
            width: 36, height: 36,
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [AppColors.brand, AppColors.brandDark], begin: Alignment.topLeft, end: Alignment.bottomRight),
              borderRadius: BorderRadius.circular(8),
              boxShadow: [BoxShadow(color: AppColors.brand.withValues(alpha: 0.25), blurRadius: 6, offset: const Offset(0, 2))],
            ),
            alignment: Alignment.center,
            child: Text('R', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
          ),
          const SizedBox(width: 10),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Renzo Captain', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.darkBg, height: 1.0)),
              const SizedBox(height: 2),
              Text('Hi, ${widget.captainName}', style: GoogleFonts.poppins(fontSize: 10, color: AppColors.textTertiary, fontWeight: FontWeight.w500, height: 1.0)),
            ],
          ),
        ]),
        actions: [
          // Print-queue badge — visible whenever there are KOTs queued
          // for retry on the POS side (printer was offline / busy when
          // the KOT was created). Tapping it pops a small menu with
          // "Retry All" (force the POS to attempt every queued print
          // right now, instead of waiting for the 30s background timer)
          // and "Refresh" (just re-fetch the count from the server).
          if (_printQueueCount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Tooltip(
                message: '$_printQueueCount KOT(s) waiting to print on POS',
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => _showPrintQueueMenu(context),
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 12),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.warning, width: 1),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.print_outlined, size: 14, color: AppColors.warningDark),
                      const SizedBox(width: 4),
                      Text('$_printQueueCount', style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.warningDark)),
                    ]),
                  ),
                ),
              ),
            ),
          // Refresh button.
          IconButton(
            icon: const Icon(Icons.refresh_rounded, size: 22, color: AppColors.textSecondary),
            onPressed: _load,
            tooltip: 'Refresh',
          ),
          // "Find POS" — re-trigger the UDP auto-discover at any time.
          // Use this when the captain's saved IP no longer matches
          // the POS (WiFi changed, router rebooted, etc.) without
          // having to wait for the connection to fail first.
          IconButton(
            icon: const Icon(Icons.wifi_tethering_rounded, size: 22, color: AppColors.textSecondary),
            onPressed: _rediscoverPos,
            tooltip: 'Find POS',
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.brand))
          : _error != null
              ? _buildErrorView()
              : IndexedStack(index: _tab, children: [_tablesView(), _orderView(), _ordersView(), _settingsView()]),
      // Floating Takeaway / Pickup button. Only shown on the Tables tab
      // (tab 0) so it doesn't overlap content on Menu/Orders/Settings.
      // Style: large pill-shaped FAB with icon + label, so the captain
      // can find it in one glance instead of hunting for a small
      // app-bar icon.
      floatingActionButton: _takeaway && _tab == 0
          ? Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: FloatingActionButton.extended(
                onPressed: () => setState(() { _cart.clear(); _addToOrderId = null; _selectedTableId = null; _selectedTableLabel = null; _orderType = 'pickUp'; _tab = 1; }),
                backgroundColor: AppColors.warning,
                foregroundColor: Colors.white,
                elevation: 4,
                icon: const Icon(Icons.shopping_bag_outlined, size: 22),
                label: Text('Pickup', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: 0.3)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
              ),
            )
          : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Color(0x0D000000), blurRadius: 10, offset: Offset(0, -2))]),
        child: BottomNavigationBar(
          currentIndex: _tab, onTap: (i) => setState(() => _tab = i),
          type: BottomNavigationBarType.fixed, elevation: 0, backgroundColor: Colors.white,
          selectedItemColor: AppColors.brand, unselectedItemColor: AppColors.textDisabled,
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

  // ─── TABLES (3 per row) ─────────────────────────────────────────
  // The captain sees the same 3-col grid for every section, but the
  // cards render differently based on the table's state:
  //   • Active / RunningKOT / Printed — full info card with status
  //     badge, time, amount, item count, captain name. Tap to add more
  //     items (or see the printed hint); long-press for the options
  //     sheet (edit, view KOT, resend KOT, reprint, transfer, settle).
  //   • Blank — clean grey card with just the table number. Tap to
  //     seat the customer and jump to the menu.
  Widget _tablesView() {
    // Empty state — no sections at all (POS hasn't added any tables
    // yet). Distinct from "all tables are blank" — that case still
    // shows the grid with grey cards.
    if (_tables.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        color: AppColors.brand,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(28, 60, 28, 80),
          children: [
            Container(
              width: 96, height: 96,
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [AppColors.brand, AppColors.brandDark], begin: Alignment.topLeft, end: Alignment.bottomRight),
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: AppColors.brand.withValues(alpha: 0.3), blurRadius: 18, offset: const Offset(0, 6))],
              ),
              alignment: Alignment.center,
              child: const Icon(Icons.table_restaurant_rounded, color: Colors.white, size: 48),
            ),
            const SizedBox(height: 22),
            Text('No tables yet', textAlign: TextAlign.center, style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.darkBg)),
            const SizedBox(height: 8),
            Text(
              'Ask the POS cashier to add tables in Settings → Tables. Once they\'re added you\'ll see them here and can start taking orders.',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textTertiary, height: 1.4),
            ),
            const SizedBox(height: 24),
            Center(
              child: OutlinedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text('Refresh', style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.brandDark, side: BorderSide(color: AppColors.brand.withValues(alpha: 0.4)), padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      color: AppColors.brand,
      child: ListView.builder(
        // Tight margins so the cards fill the screen with minimal
        // wasted white space.
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 80),
        itemCount: _tables.length,
        itemBuilder: (ctx, si) {
          final sec = _tables[si];
          final tables = sec['tables'] as List;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // Section header
            Padding(
              padding: const EdgeInsets.only(bottom: 10, top: 6, left: 4),
              child: Text(
                sec['name'],
                style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textSecondary, letterSpacing: 0.3),
              ),
            ),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                // Square cards so the table number + amount fit
                // comfortably on a phone. 6px gaps, no wasted space.
                childAspectRatio: 1.0,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
              ),
              itemCount: tables.length,
              itemBuilder: (ctx, i) {
                final t = tables[i];
                return _buildTableCard(t);
              },
            ),
            const SizedBox(height: 18),
          ]);
        },
      ),
    );
  }

  /// Single table card. Two visual modes:
  ///   1. In-use (active / runningKOT / printed) — white card, full
  ///      info: status badge + timer, big table label, amount, item
  ///      count, captain name.
  ///   2. Blank — grey card with just the table number, tappable to
  ///      seat a customer.
  Widget _buildTableCard(dynamic t) {
    final status = t['status'] ?? 'blank';
    // Captain-visible states:
    //   • 'active'        — POS has a running order
    //   • 'runningKOT'    — captain has a running order, POS untouched
    //   • 'printed'       — bill printed, awaiting settle (still
    //                       "occupied" from the captain's perspective
    //                       so they don't double-seat customers)
    //   • 'blank'         — free, tap to seat
    // 'printed' is shown as a distinct yellow-ish badge ("UNSETTLED")
    // so the captain can see that there's a bill still pending — they
    // can still see the existing order and add more items. The actual
    // settle is POS-only.
    final isActive = status == 'active' || status == 'runningKOT';
    final isPrinted = status == 'printed';
    final inUse = isActive || isPrinted;

    // ── In-use card: full info ────────────────────────────────
    if (inUse) {
      // Item count + captain name from _activeOrders so the captain
      // can see who took the order and how many items are on it.
      final tableOrders = _activeOrders.where((o) => o['tableId'] == t['id']).toList();
      double totalItems = 0;
      String? captainOnTable;
      if (tableOrders.isNotEmpty) {
        captainOnTable = tableOrders.first['captainName'] as String?;
        for (final o in tableOrders) {
          final items = (o['items'] as List?) ?? [];
          for (final i in items) {
            totalItems += (i['quantity'] as num?)?.toDouble() ?? 0;
          }
        }
      }

      // Time-since-KOT, color-coded.
      int? minsSinceKot;
      if (t['kotTime'] != null) {
        try { minsSinceKot = DateTime.now().difference(DateTime.parse(t['kotTime'])).inMinutes; } catch (_) {}
      }
      final Color timeColor = minsSinceKot == null
          ? AppColors.textTertiary
          : minsSinceKot < 15
              ? AppColors.successDark
              : minsSinceKot < 30
                  ? AppColors.warningDark
                  : AppColors.brandDark;

      return GestureDetector(
        onTap: () {
          if (isActive || isPrinted) {
            // BUGFIX: when tapping a table that already has an active
            // (or runningKOT) order, set `_addToOrderId` to that
            // order's id so the captain can APPEND items to it. The
            // previous code set it to null, which made the captain app
            // create a brand-new order via /api/orders on every add —
            // and the server's _createOrder resets kot_time to now,
            // making the "minutes elapsed" timer restart from 0m every
            // time the captain added even one item.
            //
            // For PRINTED tables (bill is out, customer paying), keep
            // _addToOrderId = null so a fresh order is created — the
            // server's _createOrder will auto-create a new temp table
            // (same label, same sort_order) so the POS sees two T1s
            // side by side.
            //
            // BUGFIX (user feedback): NO SNACKBAR on tap. The captain
            // already knows the table is occupied (they can see the
            // yellow card / UNSETTLED badge). A 4s snackbar was annoying
            // — every tap produced a popup. The action is silent now.
            // Visual feedback is the table card itself + the menu
            // screen they navigate to. If the captain needs context
            // they can long-press for the options sheet.
            String? addToOrderId;
            if (isActive) {
              final tableOrders = _activeOrders
                  .where((o) =>
                      o['tableId'] == t['id'] &&
                      (o['status'] == 'active' || o['status'] == 'runningKOT'))
                  .toList();
              if (tableOrders.isNotEmpty) {
                addToOrderId = tableOrders.first['id'] as String?;
              }
            }
            // For printed tables we intentionally leave addToOrderId
            // null so the server's _createOrder auto-creates a fresh
            // temp T1 beside the printed one.
            setState(() {
              _cart.clear();
              _addToOrderId = addToOrderId;
              _selectedTableId = t['id'];
              _selectedTableLabel = t['label'];
              _orderType = 'dineIn';
              _tab = 1;
            });
            // No snackbar — the table card's status badge + the
            // menu screen are the visual feedback. Captains complained
            // that a popup on every tap was annoying.
          }
        },
        onLongPress: () => _showTableOptions(t),
        child: Container(
          decoration: BoxDecoration(
            // YELLOW gradient for every "in use" state — captain is
            // here, bill is printed, either way the table is occupied.
            // The badge in the top-left distinguishes "RUNNING" (captain
            // / POS order in progress) from "UNSETTLED" (bill printed,
            // customer paying, POS still needs to settle).
            gradient: const LinearGradient(colors: [AppColors.warningLighter, Color(0xFFFFECB3)], begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isPrinted ? AppColors.info : AppColors.warning,
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: (isPrinted ? AppColors.info : AppColors.warning).withValues(alpha: 0.25),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(6, 5, 6, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Top row: status badge + timer
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Status badge: "UNSETTLED" for printed tables
                  // (bill out, customer paying) or "RUNNING" for
                  // active / runningKOT. Same yellow card either way.
                  _statusBadge(isActive: isActive, isPrinted: isPrinted),
                  if (minsSinceKot != null)
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.access_time_rounded, size: 10, color: timeColor),
                      const SizedBox(width: 2),
                      Text('${minsSinceKot}m', style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w800, color: timeColor)),
                    ]),
                ],
              ),
              // Middle: big table number
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    t['label'],
                    style: GoogleFonts.poppins(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: AppColors.darkBg,
                      height: 1.0,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
              ),
              // Bottom: amount + items + captain
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      // Big bold ₹ amount — the headline number on
                      // the card. Tied with the table number for the
                      // captain's attention.
                      RupeeAmount(
                        amount: (t['amount'] ?? 0).toStringAsFixed(0),
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: AppColors.successDark,
                      ),
                      const Spacer(),
                      if (totalItems > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(5)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.shopping_basket_rounded, size: 10, color: AppColors.textTertiary),
                            const SizedBox(width: 2),
                            Text(_formatQty(totalItems), style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                          ]),
                        ),
                    ],
                  ),
                  if (captainOnTable != null && captainOnTable.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Row(children: [
                        const Icon(Icons.person_outline_rounded, size: 10, color: AppColors.textTertiary),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            captainOnTable,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(fontSize: 9, fontWeight: FontWeight.w600, color: AppColors.textTertiary),
                          ),
                        ),
                      ]),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    // ── Blank card: just the table number, grey ────────────────
    return GestureDetector(
      onTap: () => _seatTable(t),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          // White card with a subtle border. Tappable to seat the
          // customer. No shadow on blank cards so the active
          // (yellow / blue) cards pop more.
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFD0D0D0)),
        ),
        child: Text(
          t['label'],
          style: GoogleFonts.poppins(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: AppColors.textSecondary,
            height: 1.0,
            letterSpacing: 0.3,
          ),
        ),
      ),
    );
  }

  /// Tiny status pill — "UNSETTLED" for printed tables (bill out,
  /// customer paying) or "RUNNING" for active / runningKOT.
  Widget _statusBadge({required bool isActive, required bool isPrinted}) {
    final String label = isPrinted ? 'UNSETTLED' : 'RUNNING';
    final Color color = isPrinted ? AppColors.infoDark : AppColors.warning;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
      child: Text(label, style: GoogleFonts.poppins(fontSize: 7.5, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 0.4)),
    );
  }

  /// Handle the captain tapping a "blank" table to seat a customer.
  /// No popup — the captain's flow should be friction-free. If the
  /// table has an unsettled printed bill (a previous customer was
  /// billed but the cashier hasn't settled yet), the server will
  /// auto-create a separate "TEMP" table for the new order, so the
  /// two customer batches never collide. Both the old T1 (printed)
  /// and the new T1 (running) tiles will show up on the POS.
  void _seatTable(dynamic table) {
    _doSeatTable(table);
  }

  /// Actually seat the customer: clear cart, set selected table, jump
  /// to the menu tab. Extracted so `_seatTable` can be a thin wrapper
  /// if we ever want to add pre-seat hooks (e.g. customer name) later.
  void _doSeatTable(dynamic table) {
    setState(() {
      _cart.clear();
      _addToOrderId = null;
      _selectedTableId = table['id'];
      _selectedTableLabel = table['label'];
      _orderType = 'dineIn';
      _tab = 1;
    });
  }

  void _showTableOptions(dynamic table) {
    final status = table['status'] ?? 'blank';
    final isActive = status == 'active' || status == 'runningKOT';
    final isPrinted = status == 'printed';
    // BUGFIX (user feedback): the previous modal bottom sheet had a
    // dark scrim over the table view behind it, which the cashier
    // mistook for a refresh/loading state ("captain app shows like
    // it refreshing in bg not like this"). We now use a LIGHT
    // barrier (0.18 alpha — just enough to indicate the sheet is
    // modal, not so much that the table view looks dimmed) AND a
    // solid white background on the sheet itself.
    //
    // Also: the option list was getting cut off at the bottom on
    // shorter phones — the "Merge with another table" row was
    // invisible. Now wrapped in a SingleChildScrollView with a
    // maxHeight of 75% of screen so the user can always see every
    // option, and the sheet itself has a proper white background
    // (not the default translucent one).
    //
    // BUGFIX (user feedback): pause the auto-refresh while the
    // sheet is open so the table view doesn't flicker behind the
    // scrim and the captain isn't distracted by a reload.
    _optionsSheetOpen = true;
    // Force a rebuild so the auto-refresh timer sees the new flag
    // immediately (without waiting for the next periodic tick).
    setState(() {});
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      barrierColor: Colors.black.withValues(alpha: 0.18),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 16),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('Table ${table['label']}', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 12),
              if (isPrinted)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12, left: 8, right: 8),
                  child: Text(
                    'Bill printed, customer is paying. Only the POS can settle this table — you can add more items if the same table gets new customers.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textTertiary, height: 1.3),
                  ),
                ),
              if (isActive || isPrinted) ...[
                // Active / printed tables: edit / view KOT / resend KOT / print / transfer.
                _optionTile(Icons.edit_outlined, 'Edit Order', () { Navigator.pop(ctx); _editTableOrder(table); }),
                const SizedBox(height: 8),
                _optionTile(Icons.receipt_long, 'View KOT', () { Navigator.pop(ctx); _showKOTForTable(table); }),
                const SizedBox(height: 8),
                // "Resend KOT" — useful when the original KOT was queued
                // (printer offline) and the captain wants to force another
                // attempt. Sends a fresh KOT for the latest items on this
                // table.
                _optionTile(Icons.restart_alt_rounded, 'Resend KOT', () { Navigator.pop(ctx); _resendKotForTable(table); }, accent: AppColors.warning),
                const SizedBox(height: 8),
          _optionTile(Icons.print_outlined, 'Print Bill', () { Navigator.pop(ctx); _printBillFromCaptain(table); }),
          const SizedBox(height: 8),
          _optionTile(Icons.swap_horiz, 'Transfer Table', () { Navigator.pop(ctx); _showTransferDialog(table); }),
          // Merge with another table — captain selects 1+ source
          // tables (active or printed) and one destination table;
          // the server moves all their orders to the destination
          // and resets the sources to 'blank'. The destination
          // shows the combined total. BUGFIX: always visible
          // (was hidden when no other active table existed —
          // captain couldn't discover the feature).
          // The dialog itself shows a friendly "no other tables
          // to merge with" message when there's nothing to merge.
          const SizedBox(height: 8),
          _optionTile(Icons.merge_outlined, 'Merge with another table', () { Navigator.pop(ctx); _showMergeDialog(table); }, accent: AppColors.info),
        ],
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      // BUGFIX: resume the auto-refresh when the sheet closes
      // (whether by tapping an option, tapping outside, or back button).
      if (mounted) {
        setState(() {
          _optionsSheetOpen = false;
        });
      }
    });
  }

  /// Force a fresh KOT for this table. Looks up the active order id
  /// from `_activeOrders`, then POSTs to `/api/orders/kot` with the
  /// full current item list. The server's auto-print logic takes
  /// over from there. If the printer is still offline the KOT just
  /// gets queued again — but the captain now has a confirmation
  /// snackbar that shows the actual print result.
  Future<void> _resendKotForTable(dynamic table) async {
    final orders = _activeOrders.where((o) => o['tableId'] == table['id']).toList();
    if (orders.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No active order on this table'),
        backgroundColor: AppColors.warningDark,
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }
    // Aggregate all items across all active orders for this table —
    // matches the bill preview logic so the KOT covers everything
    // that's currently on the table.
    final merged = <String, Map<String, dynamic>>{};
    for (final o in orders) {
      final items = (o['items'] as List?) ?? [];
      for (final raw in items) {
        if (raw is! Map) continue;
        final name = (raw['name'] ?? '').toString();
        if (name.isEmpty) continue;
        final price = (raw['price'] as num?)?.toDouble() ?? 0.0;
        final qty = (raw['quantity'] as num?)?.toDouble() ?? 0.0;
        final note = (raw['note'] ?? '').toString();
        final parcel = raw['isParcel'] == true;
        final key = '$name|$price|$parcel|$note';
        final existing = merged[key];
        if (existing == null) {
          merged[key] = {'id': raw['id'], 'name': name, 'price': price, 'quantity': qty, 'note': note, 'isParcel': parcel};
        } else {
          existing['quantity'] = ((existing['quantity'] as num).toDouble() + qty);
        }
      }
    }
    final mergedItems = merged.values.toList();
    if (mergedItems.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No items to send'),
        backgroundColor: AppColors.warningDark,
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }

    // Show a busy state via the snackbar so the captain knows something
    // is happening.
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Row(children: [
        const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
        const SizedBox(width: 12),
        Text('Resending KOT for Table ${table['label']}…', style: GoogleFonts.poppins(color: Colors.white)),
      ]),
      backgroundColor: AppColors.info,
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 8),
    ));

    try {
      // Use the first order's id for the KOT link — the server
      // re-binds the KOT to that order and re-prints.
      final orderId = orders.first['id'] as String;
      final res = await http.post(
        Uri.parse('${widget.serverUrl}/api/orders/kot'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'orderId': orderId,
          'items': mergedItems,
          'tableLabel': table['label'],
          'orderType': 'dineIn',
          'captainName': widget.captainName,
        }),
      ).timeout(const Duration(seconds: 5));
      // Inline the safe-JSON parse — `_safeJson` lives on
      // _ReviewScreenState (defined further down in the file), not on
      // _CaptainAppState where this method lives, so we can't call
      // it from here without moving it.
      Map<String, dynamic> data = {};
      try {
        final v = jsonDecode(res.body);
        if (v is Map<String, dynamic>) data = v;
      } catch (_) {/* ignore parse error */}
      final printed = data['printed'] == true;
      final printError = data['printError']?.toString();
      if (!mounted) return;
      // More helpful message when the printer isn't configured —
      // the captain often sees "KOT saved (print queued)" and thinks
      // the printer is broken, when really no printer is set up.
      // Tell them exactly where to fix it.
      final String reason = (data['reason'] as String?)?.toLowerCase() ?? '';
      final bool noPrinter = !printed && (reason == 'no_kot_printer' || reason == 'no_bill_printer');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          printed
              ? 'KOT resent & printed for Table ${table['label']}!'
              : (printError != null && printError.isNotEmpty
                  ? 'KOT saved. Print failed: $printError'
                  : noPrinter
                      ? 'KOT saved for Table ${table['label']} — but no KOT printer is set on the POS. Ask the cashier to set it in POS → Settings → Printer.'
                      : 'KOT saved for Table ${table['label']} (print queued)'),
          style: GoogleFonts.poppins(color: Colors.white, fontSize: 12),
        ),
        backgroundColor: printed ? AppColors.success : AppColors.warningDark,
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: noPrinter ? 6 : 4),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Resend failed: $e', style: GoogleFonts.poppins()),
        backgroundColor: AppColors.brand,
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  Widget _optionTile(IconData icon, String label, VoidCallback onTap, {Color? accent}) {
    final color = accent ?? AppColors.textSecondary;
    return ListTile(
      leading: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: AppColors.bgAlt, borderRadius: BorderRadius.circular(10)),
        child: Icon(icon, size: 20, color: color)),
      title: Text(label, style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w500)),
      trailing: const Icon(Icons.chevron_right, color: AppColors.textDisabled),
      onTap: onTap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    );
  }

  void _showKOTForTable(dynamic table) {
    // Merge items from ALL active orders for this table (handles multi-KOT tables)
    final orders = _activeOrders.where((o) => o['tableId'] == table['id']).toList();
    final mergedItems = <String, Map<String, dynamic>>{};
    for (final order in orders) {
      for (final i in (order['items'] as List)) {
        final key = '${i['name']}|${i['price']}|${i['note'] ?? ''}';
        if (mergedItems.containsKey(key)) {
          mergedItems[key]!['quantity'] = (mergedItems[key]!['quantity'] as num).toDouble() + (i['quantity'] as num).toDouble();
        } else {
          mergedItems[key] = Map<String, dynamic>.from(i as Map);
        }
      }
    }
    final allItems = mergedItems.values.toList();

    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text('KOT - Table ${table['label']}', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700)),
      content: SizedBox(
        width: 300,
        child: allItems.isEmpty
          ? Text('No active orders', style: GoogleFonts.poppins(color: AppColors.textTertiary))
          : ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 400),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: allItems.map((i) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(children: [
                      Expanded(child: Text(i['name'] as String, style: GoogleFonts.poppins(fontSize: 13))),
                      if ((i['note'] ?? '').toString().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Text(i['note'] as String, style: GoogleFonts.poppins(fontSize: 11, color: AppColors.warningDark)),
                        ),
                      Text('x${i['quantity']}', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600)),
                    ]),
                  )).toList(),
                ),
              ),
            ),
      ),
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
        Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 14),
        Text('Transfer Table ${table['label']} to:', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 14),
        if (blankTables.isEmpty)
          Padding(padding: const EdgeInsets.all(20), child: Text('No empty tables available', style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textTertiary)))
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
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.border)),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(dest['label'], style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700)),
                      Text(dest['section'], style: GoogleFonts.poppins(fontSize: 9, color: AppColors.textTertiary)),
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
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Table transferred to $toLabel', style: GoogleFonts.poppins()), backgroundColor: AppColors.success, behavior: SnackBarBehavior.floating));
        _load();
      } else {
        throw Exception(data['error'] ?? 'Transfer failed');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e', style: GoogleFonts.poppins()), backgroundColor: AppColors.brand, behavior: SnackBarBehavior.floating));
    }
  }

  /// Return the list of tables that can be merged with [table]. A table
  /// is "mergeable" when it has an active / printed / runningKOT order
  /// AND it's not the current table.
  ///
  /// BUGFIX (user feedback): previously the filter was restricted to
  /// the same section. But the captain may want to merge a FAMILY F3
  /// with a GARDEN T1 (parties moving between sections), or any
  /// other cross-section merge. The server-side merge endpoint
  /// already supports this (no longer requires same section). Now
  /// the UI also lists every in-use table across ALL sections so
  /// the captain can pick any destination.
  ///
  /// BUGFIX (user feedback): `_tables` is the SERVER RESPONSE shape,
  /// i.e. `[{name, tables: [...]}, ...]` — a list of SECTIONS, not a
  /// flat list of tables. The previous version of this function did
  /// `_tables.where((t) => t['id'] != myId ...)` which filtered
  /// sections (not tables), so the section id was compared against
  /// the table id (never match), the section id was never equal to
  /// the table's sectionId (always empty), and the result was always
  /// empty.
  List<dynamic> _getMergeableTables(dynamic table) {
    final myId = table['id'] as String;
    final List<dynamic> out = [];
    for (final sec in _tables) {
      // _tables items are SECTIONS — they have a 'tables' array.
      final tables = (sec as Map)['tables'];
      if (tables is! List) continue;
      for (final t in tables) {
        if (t is! Map) continue;
        if (t['id'] == myId) continue;
        final st = t['status'] as String? ?? 'blank';
        if (st != 'active' && st != 'printed' && st != 'runningKOT') continue;
        out.add(t);
      }
    }
    return out;
  }

  /// Look up the section name for a given table id by scanning the
  /// current `_tables` list. Returns "Unknown" if not found.
  /// Used by the merge dialog to show "T1 (GARDEN)" in the source
  /// list and destination chips so the captain can see which section
  /// each table belongs to.
  String _sectionNameForTable(String tableId) {
    for (final sec in _tables) {
      final tables = (sec as Map)['tables'];
      if (tables is! List) continue;
      for (final t in tables) {
        if (t is! Map) continue;
        if (t['id'] == tableId) {
          return (sec['name'] as String?) ?? 'Unknown';
        }
      }
    }
    return 'Unknown';
  }

  /// Show the merge bill dialog. Captain picks 1+ source tables
  /// (the current table is auto-included) and one destination table.
  /// Server moves all orders to the destination and resets the
  /// sources to 'blank'.
  void _showMergeDialog(dynamic currentTable) {
    final myId = currentTable['id'] as String;
    final myLabel = currentTable['label'] as String;
    // "Sources" are tables whose orders will be MOVED INTO the
    // destination. We auto-include the current table (since the user
    // long-pressed it specifically) so they don't have to remember to
    // also tick it.
    final mergeable = _getMergeableTables(currentTable);
    if (mergeable.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('No other active tables to merge with', style: GoogleFonts.poppins()),
        backgroundColor: AppColors.warningDark,
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }
    // The current table is the default source. Captain can add more
    // sources by tapping them.
    final selectedSources = <String>{myId};
    // Destination defaults to the first mergeable table.
    String? destinationId = mergeable.first['id'] as String;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setDialogState) {
        // Re-compute the running total so the captain can sanity-check
        // the merge before confirming. Combined total = sum of all
        // sources + destination (a table is counted at most once even
        // if it's in both the sources set and the destination).
        //
        // BUGFIX: `_tables` is a list of SECTIONS, not a flat list of
        // tables. We must flatten before iterating.
        double runningTotal = 0;
        for (final sec in _tables) {
          final tables = (sec as Map)['tables'];
          if (tables is! List) continue;
          for (final t in tables) {
            if (t is! Map) continue;
            if (!selectedSources.contains(t['id']) && t['id'] != destinationId) continue;
            runningTotal += (t['amount'] as num?)?.toDouble() ?? 0.0;
          }
        }
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(children: [
            const Icon(Icons.merge_outlined, size: 22, color: AppColors.info),
            const SizedBox(width: 8),
            Expanded(child: Text('Merge Tables into One Bill', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700))),
          ]),
          content: SizedBox(
            width: 360,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Move all items from the source tables to the destination. Sources will go back to BLANK.', style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textTertiary, height: 1.3)),
              const SizedBox(height: 14),
              // Sources list (current table is auto-included).
              Row(children: [
                Text('SOURCE TABLES', style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.textSecondary, letterSpacing: 1.2)),
              ]),
              const SizedBox(height: 6),
              Container(
                constraints: const BoxConstraints(maxHeight: 130),
                decoration: BoxDecoration(
                  color: AppColors.bgAlt,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(4),
                  child: Column(
                    children: [
                      // Current table is always a source (and locked — captain
                      // can't un-include it; they long-pressed it for a reason).
                      _mergeTableRow(
                        label: myLabel,
                        subtitle: '${_sectionNameForTable(myId)} • ₹${((currentTable['amount'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)}',
                        selected: true,
                        locked: true,
                        onTap: null,
                      ),
                      ...mergeable.map((t) {
                        final id = t['id'] as String;
                        final isSelected = selectedSources.contains(id);
                        final isDest = id == destinationId;
                        // The destination table can't also be a source
                        // (mutually exclusive).
                        return _mergeTableRow(
                          label: t['label'] as String,
                          subtitle: '${_sectionNameForTable(id)} • ₹${((t['amount'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)}',
                          selected: isSelected && !isDest,
                          locked: false,
                          onTap: () {
                            setDialogState(() {
                              if (isDest) return; // ignore taps on the dest
                              if (isSelected) {
                                // Don't allow unchecking the current table.
                                if (id != myId) selectedSources.remove(id);
                              } else {
                                selectedSources.add(id);
                              }
                            });
                          },
                        );
                      }),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              // Destination picker.
              Row(children: [
                Text('DESTINATION (single bill goes here)', style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.textSecondary, letterSpacing: 1.2)),
              ]),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  // The current table CAN be the destination (in which
                  // case the user is just merging OTHER tables into it).
                  _destChip('$myLabel (${_sectionNameForTable(myId)})', destinationId == myId, () {
                    setDialogState(() {
                      destinationId = myId;
                      // Current table is always a source, but if it's
                      // also the destination, that's fine — it stays
                      // selected, just doesn't reset.
                    });
                  }),
                  ...mergeable.map((t) {
                    final id = t['id'] as String;
                    return _destChip('${t['label']} (${_sectionNameForTable(id)})', destinationId == id, () {
                      setDialogState(() {
                        destinationId = id;
                        // Destination cannot also be a source.
                        selectedSources.remove(id);
                      });
                    });
                  }),
                ],
              ),
              const SizedBox(height: 14),
              // Live combined total.
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.info.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.info.withValues(alpha: 0.3)),
                ),
                child: Row(children: [
                  Icon(Icons.functions, size: 16, color: AppColors.info),
                  const SizedBox(width: 8),
                  Text('Combined total:', style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecondary)),
                  const Spacer(),
                  RupeeAmount(amount: runningTotal.toStringAsFixed(0), fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.info),
                ]),
              ),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel', style: GoogleFonts.poppins()),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.merge_outlined, size: 16, color: Colors.white),
              label: Text('Merge Now', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w700)),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.info, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              onPressed: () {
                Navigator.pop(ctx);
                _doMergeTables(selectedSources.toList(), destinationId!);
              },
            ),
          ],
        );
      }),
    );
  }

  /// Single table row inside the merge dialog's "sources" list.
  Widget _mergeTableRow({
    required String label,
    required String subtitle,
    required bool selected,
    required bool locked,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.info.withValues(alpha: 0.10) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected ? AppColors.info : Colors.transparent,
            width: 1,
          ),
        ),
        child: Row(children: [
          Icon(
            selected ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
            color: selected ? AppColors.info : AppColors.textTertiary,
            size: 18,
          ),
          const SizedBox(width: 8),
          Text(label, style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600)),
          const Spacer(),
          Text(subtitle, style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecondary)),
          if (locked) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(color: AppColors.bgAlt, borderRadius: BorderRadius.circular(4)),
              child: Text('THIS', style: GoogleFonts.poppins(fontSize: 8, fontWeight: FontWeight.w800, color: AppColors.textTertiary, letterSpacing: 1)),
            ),
          ],
        ]),
      ),
    );
  }

  /// Single destination chip (radio-style, exactly one selected).
  Widget _destChip(String label, bool selected, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppColors.info : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? AppColors.info : AppColors.border, width: 1),
        ),
        child: Text(
          label,
          style: GoogleFonts.poppins(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }

  /// Actually call /api/orders/merge and refresh.
  Future<void> _doMergeTables(List<String> sourceTableIds, String destinationTableId) async {
    if (sourceTableIds.isEmpty || destinationTableId.isEmpty) return;
    // Don't include the destination in the source list.
    final sources = sourceTableIds.where((id) => id != destinationTableId).toList();
    if (sources.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Pick at least one source table to merge from', style: GoogleFonts.poppins()),
        backgroundColor: AppColors.warningDark,
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }
    try {
      final res = await http.post(Uri.parse('${widget.serverUrl}/api/orders/merge'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'sourceTableIds': sources,
          'destinationTableId': destinationTableId,
        }),
      ).timeout(const Duration(seconds: 10));
      final data = _safeJson(res.body);
      if (data == null) {
        throw Exception('Server error: ${res.statusCode} ${res.body.substring(0, res.body.length.clamp(0, 80))}');
      }
      if (data['success'] != true) {
        throw Exception(data['error']?.toString() ?? 'Merge failed');
      }
      if (!mounted) return;
      final movedOrders = data['movedOrders'] as int? ?? 0;
      final combinedTotal = (data['combinedTotal'] as num?)?.toDouble() ?? 0.0;
      final destLabel = data['destinationLabel']?.toString() ?? destinationTableId;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          'Merged $movedOrders order${movedOrders == 1 ? "" : "s"} into $destLabel. Total: ₹${combinedTotal.toStringAsFixed(0)}.',
          style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        backgroundColor: AppColors.success,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ));
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Merge failed: $e', style: GoogleFonts.poppins(fontSize: 12)),
        backgroundColor: AppColors.brand,
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  void _printBillFromCaptain(dynamic table) {
    // BUGFIX: was only taking orders.first — a captain who took an order,
    // deleted some items, then added new ones would see only the FIRST
    // order's items (e.g. just the single starter). Now we aggregate items
    // from ALL active orders for this table, summing quantities for any
    // duplicate (name, price) pair so the captain sees the real running bill.
    final orders = _activeOrders.where((o) => o['tableId'] == table['id']).toList();
    if (orders.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No active order', style: GoogleFonts.poppins()), behavior: SnackBarBehavior.floating));
      return;
    }

    // Merge items across every active order. Key = name|price so two distinct
    // lines (different variants) stay separate but identical lines combine.
    // Skip items that are zero-or-negative quantity (already removed).
    final merged = <String, Map<String, dynamic>>{};
    for (final o in orders) {
      final rawItems = o['items'];
      if (rawItems is! List) continue;
      for (final raw in rawItems) {
        if (raw is! Map) continue;
        final name = (raw['name'] ?? '').toString();
        if (name.isEmpty) continue;
        final price = (raw['price'] as num?)?.toDouble() ?? 0.0;
        final qty = (raw['quantity'] as num?)?.toDouble() ?? 0.0;
        if (qty <= 0) continue;
        final key = '$name|$price';
        final existing = merged[key];
        if (existing == null) {
          merged[key] = {'name': name, 'price': price, 'quantity': qty};
        } else {
          existing['quantity'] = ((existing['quantity'] as num).toDouble() + qty);
        }
      }
    }
    final items = merged.values.toList();

    // Compute total from merged items so the displayed total can never
    // disagree with the line items. (orders.first.total is per-order, not
    // the table's running total.)
    double total = 0;
    for (final i in items) {
      total += (i['price'] as double) * (i['quantity'] as double);
    }

    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Row(children: [
        const Icon(Icons.receipt_long, size: 20, color: AppColors.info),
        const SizedBox(width: 8),
        Text('Bill - Table ${table['label']}', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700)),
      ]),
      content: SizedBox(width: 300, child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text('No items on this table', style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textTertiary)),
          )
        else ...items.map((i) => Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [
          Expanded(child: Text(i['name'] as String, style: GoogleFonts.poppins(fontSize: 12))),
          Text('x${_formatQty(i['quantity'] as double)}', style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textTertiary)),
          const SizedBox(width: 10),
          RupeeAmount(
            amount: (((i['price'] as double) * (i['quantity'] as double))).toStringAsFixed(0),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ]))),
        const SizedBox(height: 12),
        // Big bold total panel — the customer / cashier needs to see the
        // grand total at a glance right before the bill is printed.
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [AppColors.success.withValues(alpha: 0.12), AppColors.success.withValues(alpha: 0.05)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.success.withValues(alpha: 0.35), width: 1.5),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.center, children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('GRAND TOTAL', style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.successDark, letterSpacing: 1.2)),
              const SizedBox(height: 2),
              Text('${items.fold<double>(0, (s, i) => s + (i['quantity'] as num).toDouble()).toInt()} item${items.fold<double>(0, (s, i) => s + (i['quantity'] as num).toDouble()) == 1 ? '' : 's'}', style: GoogleFonts.poppins(fontSize: 10, color: AppColors.textTertiary)),
            ]),
            RupeeAmount(
              amount: total.toStringAsFixed(0),
              fontSize: 28,
              fontWeight: FontWeight.w900,
              color: AppColors.successDark,
            ),
          ]),
        ),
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
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.info, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
        ),
      ],
    ));
  }

  Future<void> _sendPrintBill(String tableId) async {
    try {
      // 35s timeout — must be longer than the server's print outer cap
      // (30s in PrintService._sendBytesToPrinter) plus a few seconds for
      // network/serialization overhead. With the print mutex, a second
      // print request can wait up to 30s for the first to finish, so
      // 35s gives us a safe buffer.
      final res = await http.post(Uri.parse('${widget.serverUrl}/api/orders/print-bill'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'tableId': tableId}),
      ).timeout(const Duration(seconds: 35));
      final data = _safeJson(res.body) ?? {};
      if (data['success'] != true) {
        throw Exception(data['error']?.toString() ?? 'Print failed');
      }
      if (!mounted) return;
      final printed = data['printed'] == true;
      final queued = data['queued'] == true; // NEW: server says the bill is queued
      final printError = data['printError']?.toString();
      if (printed) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Bill printed! Ask POS to settle when payment is done.', style: GoogleFonts.poppins(fontSize: 12)), backgroundColor: AppColors.success, behavior: SnackBarBehavior.floating, duration: const Duration(seconds: 3)));
      } else if (queued) {
        // BUGFIX: was "Bill saved, but print failed" which made the
        // captain think the bill was lost. The server saved the order
        // and queued the bill — use an info-style blue snackbar.
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Bill saved. It will print when the printer is ready.', style: GoogleFonts.poppins(fontSize: 12)),
          backgroundColor: AppColors.info,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Bill saved, but print failed: ${printError ?? 'unknown'}. Check the POS printer.', style: GoogleFonts.poppins(fontSize: 12)),
          backgroundColor: AppColors.warningDark,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 6),
        ));
      }
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e', style: GoogleFonts.poppins()), backgroundColor: AppColors.brand, behavior: SnackBarBehavior.floating));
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
          mergedItems[key]!['quantity'] = (mergedItems[key]!['quantity'] as num).toDouble() + (i['quantity'] as num).toDouble();
        } else {
          mergedItems[key] = {
            'id': i['id'] ?? '',
            'name': i['name'] as String,
            'price': (i['price'] as num).toDouble(),
            'quantity': (i['quantity'] as num).toDouble(),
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
      onResendKot: (t) async { await _resendKotForTable(t); _load(); },
      onSendComplete: () async { await _load(); },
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
            decoration: BoxDecoration(color: AppColors.brand, borderRadius: BorderRadius.circular(8)),
            child: Text('Table $_selectedTableLabel', style: GoogleFonts.poppins(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600))),
          if (_selectedTableLabel == null && _orderType == 'pickUp') Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: AppColors.warning, borderRadius: BorderRadius.circular(8)),
            child: Text('Takeaway', style: GoogleFonts.poppins(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600))),
          if (_selectedTableLabel == null && _orderType == 'dineIn') Text('Select table first', style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textTertiary)),
          const Spacer(),
          if (_cart.isNotEmpty) RupeeAmount(
            amount: _cartTotal.toStringAsFixed(0),
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: AppColors.success,
          ),
        ])),
      // Search
      Container(padding: const EdgeInsets.fromLTRB(14, 0, 14, 10), color: Colors.white,
        child: TextField(
          onChanged: (v) => setState(() => _search = v),
          style: GoogleFonts.poppins(fontSize: 14),
          decoration: InputDecoration(hintText: 'Search items...', hintStyle: GoogleFonts.poppins(color: AppColors.textDisabled, fontSize: 13),
            prefixIcon: const Icon(Icons.search, size: 20, color: AppColors.textDisabled),
            filled: true, fillColor: AppColors.bg,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            contentPadding: const EdgeInsets.symmetric(vertical: 12)),
        )),
      // Categories
      Container(height: 48, color: AppColors.textPrimary,
        child: ListView.builder(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), itemCount: _menu.length,
          itemBuilder: (ctx, i) {
            final sel = i == _catIdx && _search.isEmpty;
            return Padding(padding: const EdgeInsets.only(right: 8), child: GestureDetector(
              onTap: () => setState(() { _catIdx = i; _search = ''; }),
              child: Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                decoration: BoxDecoration(color: sel ? AppColors.brand : Colors.transparent, borderRadius: BorderRadius.circular(20), border: Border.all(color: sel ? AppColors.brand : AppColors.textSecondary)),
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
          return GestureDetector(
            onTap: () => hasV ? _pickVariant(item) : _addToCart(item, (item['price'] as num).toDouble(), null),
            onLongPress: () => _showItemNoteDialog(item),
            child: Container(
              margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12),
                border: inCart ? Border.all(color: AppColors.success, width: 1.5) : null,
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 4)]),
              child: Row(children: [
                Container(width: 4, height: 40, decoration: BoxDecoration(color: AppColors.success, borderRadius: BorderRadius.circular(2))),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(item['name'], style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w500)),
                  if (hasV) Text('${(item['variants'] as List).length} options', style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textTertiary)),
                ])),
                RupeeAmount(
                  amount: (item['price'] as num).toStringAsFixed(0),
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.success,
                ),
                const SizedBox(width: 10),
                // Qty controls or Add button. Supports fractional quantities
                // Qty +/− steppers: each tap is a whole unit (1, 2, 3, …).
                // BUGFIX: was 0.5 steps which forced a double-tap for a
                // plain "one more" — slow for normal orders. The decimal
                // step is still available via the qty-number dialog
                // (tap the number) for half-plates / kg-style items.
                if (inCart && !hasV)
                  Container(
                    decoration: BoxDecoration(border: Border.all(color: AppColors.success), borderRadius: BorderRadius.circular(8)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      InkWell(
                        onTap: () => setState(() {
                          final newQty = ((_cart[cartIdx]['quantity'] as num).toDouble() - 1.0);
                          if (newQty <= 0.0001) {
                            _removeCartItem(cartIdx);
                          } else {
                            _cart[cartIdx]['quantity'] = newQty;
                          }
                        }),
                        child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.remove, size: 16, color: AppColors.success)),
                      ),
                      InkWell(
                        onTap: () => _editQtyDialog(cartIdx),
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 36),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          child: Text(_formatQty((_cart[cartIdx]['quantity'] as num).toDouble()), style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.success)),
                        ),
                      ),
                      InkWell(
                        onTap: () => setState(() => _cart[cartIdx]['quantity'] = ((_cart[cartIdx]['quantity'] as num).toDouble() + 1.0)),
                        child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.add, size: 16, color: AppColors.success)),
                      ),
                    ]),
                  )
                else
                  Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: AppColors.bgAlt, borderRadius: BorderRadius.circular(8)),
                    child: const Icon(Icons.add, size: 18, color: AppColors.brand)),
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
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.brand, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), elevation: 0),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('Review Order • ${_cart.length} items • ', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white)),
            RupeeAmount(
              amount: _cartTotal.toStringAsFixed(0),
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ]),
        )),
      )),
    ]);
  }

  double get _cartTotal => _cart.fold(0.0, (s, i) => s + ((i['price'] as num) * (i['quantity'] as num)));

  /// Display a fractional quantity as a short string ("0.5", "1.5", "2").
  /// Whole numbers show no decimal so the UI stays clean for the common case.
  String _formatQty(double q) {
    if (q == q.roundToDouble()) return q.toInt().toString();
    final fixed = q.toStringAsFixed(1);
    return fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
  }

  /// Open a small dialog to set a precise custom quantity. Used when the
  /// stepper's 0.5 increment isn't enough (e.g. "2.25 kg" or "1.75 plate").
  void _editQtyDialog(int cartIdx) {
    final current = (_cart[cartIdx]['quantity'] as num).toDouble();
    final ctrl = TextEditingController(text: _formatQty(current));
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text('Set quantity for ${_cart[cartIdx]['name']}', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: false),
              style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
              decoration: InputDecoration(
                hintText: 'e.g. 1.5',
                hintStyle: GoogleFonts.poppins(color: AppColors.textDisabled, fontSize: 14),
                filled: true,
                fillColor: AppColors.bg,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              children: [0.25, 0.5, 1.0, 1.5, 2.0, 3.0].map((q) => ActionChip(
                label: Text(_formatQty(q)),
                onPressed: () => ctrl.text = _formatQty(q),
              )).toList(),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              final raw = ctrl.text.trim();
              final parsed = double.tryParse(raw);
              if (parsed != null && parsed > 0) {
                setState(() {
                  _cart[cartIdx]['quantity'] = parsed;
                });
                Navigator.pop(ctx);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
            child: Text('Set', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  void _addToCart(dynamic item, double price, String? variant) {
    final name = variant != null ? '${item['name']} ($variant)' : item['name'] as String;
    final id = variant != null ? '${item['id']}_${variant.toLowerCase().replaceAll(' ', '_')}' : item['id'] as String;
    setState(() {
      final idx = _cart.indexWhere((c) => c['id'] == id);
      if (idx >= 0) {
        // BUGFIX: each menu-item tap adds 1 whole plate. Was 0.5 which
        // forced a double-tap for a normal "one more". For kg-style
        // / half-plate increments the cashier can edit the qty number
        // directly (tap the number) or use the +/− steppers.
        _cart[idx]['quantity'] = ((_cart[idx]['quantity'] as num).toDouble() + 1.0);
      } else {
        // First tap: start a new line at 1.0 (one whole plate).
        _cart.add({'id': id, 'name': name, 'price': price, 'quantity': 1.0, 'note': ''});
      }
    });
  }

  /// Remove the cart line at [index]. Plain removal — no undo snackbar.
  void _removeCartItem(int index) {
    if (index < 0 || index >= _cart.length) return;
    setState(() => _cart.removeAt(index));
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
        decoration: InputDecoration(hintText: 'e.g. less spicy, no onion, extra cheese...', hintStyle: GoogleFonts.poppins(fontSize: 12, color: AppColors.textDisabled),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)), contentPadding: const EdgeInsets.all(12)),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ElevatedButton(onPressed: () { setState(() => _cart[noteIdx]['note'] = noteC.text.trim()); Navigator.pop(ctx); },
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.brand),
          child: Text('Save Note', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600))),
      ],
    ));
  }

  void _pickVariant(dynamic item) {
    final variants = item['variants'] as List;
    showModalBottomSheet(context: context, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 30), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 14),
        Text(item['name'], style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        ...variants.map((v) => InkWell(
          onTap: () {
            Navigator.pop(ctx);
            final price = (v['price'] as num).toDouble();
            final variantName = v['name'].toString();
            _addToCart(item, price, variantName);
            // BUGFIX: the variant picker used to close silently — the
            // captain couldn't tell whether their half/full tap
            // registered. A 1.5s snackbar confirms exactly which
            // variant + price landed in the cart.
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text('Added: ${item['name']} ($variantName) — ₹${price.toStringAsFixed(0)}', style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600)),
              backgroundColor: AppColors.success,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(milliseconds: 1500),
              margin: const EdgeInsets.all(12),
            ));
          },
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.border)),
            child: Row(children: [
              Text(v['name'], style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 14)),
              const Spacer(),
              RupeeAmount(
                amount: (v['price'] as num).toStringAsFixed(0),
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.success,
              ),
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
        Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 16),
        Text('Order Type', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text('Select order type to continue', style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textTertiary)),
        const SizedBox(height: 20),
        // Dine In option
        InkWell(
          onTap: () { Navigator.pop(ctx); _showTablePickerForOrder(); },
          child: Container(
            padding: const EdgeInsets.all(16), margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
            child: Row(children: [
              Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: AppColors.brandLight, borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.table_restaurant, size: 22, color: AppColors.brand)),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Dine In', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w600)),
                Text('Select a table for this order', style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textTertiary)),
              ])),
              const Icon(Icons.chevron_right, color: AppColors.textDisabled),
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
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
            child: Row(children: [
              Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: AppColors.warningLighter, borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.shopping_bag_outlined, size: 22, color: AppColors.warningDark)),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Takeaway', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w600)),
                Text('Pack for pickup', style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textTertiary)),
              ])),
              const Icon(Icons.chevron_right, color: AppColors.textDisabled),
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
        Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 14),
        Text('Select Table', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 14),
        if (allTables.isEmpty)
          Padding(padding: const EdgeInsets.all(20), child: Text('No empty tables', style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textTertiary)))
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
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.border)),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(t['label'], style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700)),
                      Text(t['section'], style: GoogleFonts.poppins(fontSize: 9, color: AppColors.textTertiary)),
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
          child: Text('Skip', style: GoogleFonts.poppins(color: AppColors.textTertiary))),
        ElevatedButton(onPressed: () { setState(() { _customerName = nameC.text.trim(); _customerMobile = mobileC.text.trim(); }); Navigator.pop(ctx); _navigateToReview(); },
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.brand),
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
      onResendKot: (t) async { await _resendKotForTable(t); _load(); },
      onSendComplete: () async { await _load(); },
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
              _miniStat('${_activeOrders.length}', 'Active', AppColors.brand),
              const SizedBox(width: 8),
              _miniStat('${dineInActive.length}', 'Dine In', AppColors.info),
              const SizedBox(width: 8),
              _miniStat('${pickupActive.length}', 'Pickup', AppColors.warningDark),
              const Spacer(),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                RupeeAmount(
                  amount: totalAmount.toStringAsFixed(0),
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppColors.success,
                ),
                Text('Running', style: GoogleFonts.poppins(fontSize: 9, color: AppColors.textTertiary)),
              ]),
            ]),
          ),
          // Tab bar
          Container(
            color: Colors.white,
            child: TabBar(
              labelColor: AppColors.brand,
              unselectedLabelColor: AppColors.textTertiary,
              indicatorColor: AppColors.brand,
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
                  color: AppColors.brand,
                  child: _activeOrders.isEmpty
                    ? ListView(children: [const SizedBox(height: 60), Center(child: Column(children: [
                        const Icon(Icons.receipt_long_outlined, size: 48, color: AppColors.border),
                        const SizedBox(height: 10),
                        Text('No active orders', style: GoogleFonts.poppins(fontSize: 14, color: AppColors.textTertiary)),
                      ]))],)
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 80),
                        children: [
                          if (dineInActive.isNotEmpty) ...[
                            _sectionHeader('Dine In', dineInActive.length, AppColors.info),
                            ...dineInActive.map((o) => _orderCard(o)),
                          ],
                          if (pickupActive.isNotEmpty) ...[
                            _sectionHeader('Pickup / Delivery', pickupActive.length, AppColors.warningDark),
                            ...pickupActive.map((o) => _orderCard(o)),
                          ],
                        ],
                      ),
                ),
                // ── History tab ──
                RefreshIndicator(
                  onRefresh: _load,
                  color: AppColors.brand,
                  child: _orderHistory.isEmpty
                    ? ListView(children: [const SizedBox(height: 60), Center(child: Column(children: [
                        const Icon(Icons.history, size: 48, color: AppColors.border),
                        const SizedBox(height: 10),
                        Text('No completed orders', style: GoogleFonts.poppins(fontSize: 14, color: AppColors.textTertiary)),
                      ]))],)
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 80),
                        itemCount: _orderHistory.length,
                        itemBuilder: (ctx, idx) {
                          final o = _orderHistory[idx];
                          final status = o['status'] as String? ?? 'completed';
                          final isPickup = (o['type'] ?? 'dineIn') != 'dineIn';
                          final statusColor = status == 'completed' ? AppColors.success : AppColors.info;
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
                                  style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textTertiary)),
                              ])),
                              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                                RupeeAmount(
                                  amount: (o['total'] ?? 0).toStringAsFixed(0),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: statusColor,
                                ),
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
            decoration: BoxDecoration(color: isPickup ? AppColors.warningLighter : AppColors.brandLight, borderRadius: BorderRadius.circular(6)),
            child: Text(o['tableLabel'] ?? (isPickup ? 'Takeaway' : 'Dine In'),
              style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w600, color: isPickup ? AppColors.warningDark : AppColors.brand))),
          if (o['captainName'] != null) ...[const SizedBox(width: 6),
            Text('• ${o['captainName']}', style: GoogleFonts.poppins(fontSize: 10, color: AppColors.textTertiary))],
          const Spacer(),
          Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: mins > 30 ? AppColors.brandLight : AppColors.bgAlt, borderRadius: BorderRadius.circular(4)),
            child: Text('${mins}m', style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w600,
              color: mins > 30 ? AppColors.brand : AppColors.textTertiary))),
        ]),
        const SizedBox(height: 10),
        ...items.take(3).map((item) => Padding(padding: const EdgeInsets.only(bottom: 2), child: Row(children: [
          Expanded(child: Text(item['name'], style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecondary))),
          Text('x${item['quantity']}', style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textTertiary)),
        ]))),
        if (items.length > 3) Text('+${items.length - 3} more', style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textDisabled)),
        const SizedBox(height: 10),
        Row(children: [
          RupeeAmount(
            amount: (o['total'] ?? 0).toStringAsFixed(0),
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: AppColors.success,
          ),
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
      child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(color: AppColors.bgAlt, borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 14, color: AppColors.textSecondary), const SizedBox(width: 4), Text(label, style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textSecondary))])));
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
          Text('Server: ${widget.serverUrl}', style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textTertiary)),
          Text('Captain: ${widget.captainName}', style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textTertiary)),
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
          const Icon(Icons.print_disabled, size: 20, color: AppColors.warningDark),
          const SizedBox(width: 8),
          Text('Failed KOT Prints', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600)),
        ]),
        const SizedBox(height: 8),
        Text('KOTs that failed to print will auto-retry every 30 seconds', style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textTertiary)),
        const SizedBox(height: 12),
        FutureBuilder<List<dynamic>>(
          future: _loadPrintQueue(),
          builder: (context, snapshot) {
            if (!snapshot.hasData) return const SizedBox(height: 30, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
            final queue = snapshot.data!;
            if (queue.isEmpty) {
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(8)),
                child: Row(children: [
                  const Icon(Icons.check_circle, size: 16, color: AppColors.success),
                  const SizedBox(width: 8),
                  Text('All KOTs printed successfully', style: GoogleFonts.poppins(fontSize: 12, color: AppColors.success)),
                ]),
              );
            }
            return Column(children: [
              ...queue.map((job) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.warningLight, borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFFFE082))),
                child: Row(children: [
                  const Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.warningDark),
                  const SizedBox(width: 8),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('KOT #${job['kotNumber']} - ${job['tableLabel'] ?? job['orderType']}', style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600)),
                    Text('${job['itemCount']} items • Retried ${job['retryCount']}x', style: GoogleFonts.poppins(fontSize: 10, color: AppColors.textTertiary)),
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
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.warningDark, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)), padding: const EdgeInsets.symmetric(vertical: 10)),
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
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.textTertiary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)), padding: const EdgeInsets.symmetric(vertical: 10)),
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
          Text(sub, style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textTertiary)),
        ])),
        Switch(value: val, onChanged: onC, activeColor: AppColors.success),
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
  /// Optional callback invoked when the captain taps "Resend KOT" in the
  /// post-send snackbar. The captain-side state owns the data + UI for
  /// the resend flow (refetch tables, refresh the queue badge, etc.) so
  /// the review screen just hands the table dict back to the parent.
  final Future<void> Function(Map<String, dynamic> table)? onResendKot;
  /// Optional callback invoked once after the send completes (success or
  /// failure). Parent uses this to refresh the print-queue count so the
  /// captain's app-bar badge updates immediately.
  final Future<void> Function()? onSendComplete;
  const _ReviewScreen({required this.cart, required this.orderType, this.tableId, this.tableLabel, required this.serverUrl, required this.captainName, this.customerName = '', this.customerMobile = '', this.isEditMode = false, this.addToOrderId, required this.onDone, this.onCartUpdate, this.onResendKot, this.onSendComplete});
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

  /// Display a fractional quantity as a short string ("0.5", "1.5", "2").
  /// Whole numbers show no decimal so the UI stays clean for the common case.
  String _formatQty(double q) {
    if (q == q.roundToDouble()) return q.toInt().toString();
    final fixed = q.toStringAsFixed(1);
    return fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) widget.onCartUpdate?.call(_items);
      },
      child: Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.white, elevation: 0.5,
        leading: IconButton(icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary), onPressed: () { widget.onCartUpdate?.call(_items); Navigator.pop(context); }),
        title: Text(widget.isEditMode ? 'Edit Order' : 'Review Order', style: GoogleFonts.poppins(fontSize: 17, fontWeight: FontWeight.w700, color: const Color(0xFF1A1A2E))),
        actions: [
          if (widget.tableLabel != null) Padding(padding: const EdgeInsets.only(right: 14),
            child: Center(child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: AppColors.brand, borderRadius: BorderRadius.circular(8)),
              child: Text('Table ${widget.tableLabel}', style: GoogleFonts.poppins(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600))))),
          if (widget.orderType == 'pickUp') Padding(padding: const EdgeInsets.only(right: 14),
            child: Center(child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: AppColors.warning, borderRadius: BorderRadius.circular(8)),
              child: Text('Takeaway', style: GoogleFonts.poppins(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600))))),
        ],
      ),
      body: _items.isEmpty
        ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.shopping_cart_outlined, size: 56, color: AppColors.border),
            const SizedBox(height: 12),
            Text('No items', style: GoogleFonts.poppins(fontSize: 15, color: AppColors.textTertiary)),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: () { widget.onCartUpdate?.call(_items); Navigator.pop(context); },
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.brand, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              child: Text('Go Back to Menu', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600))),
          ]))
        : Column(children: [
        // Customer info for takeaway
        if (widget.customerName.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), color: AppColors.warningLighter,
            child: Row(children: [
              const Icon(Icons.person_outline, size: 16, color: AppColors.warningDark),
              const SizedBox(width: 8),
              Text('${widget.customerName}  ${widget.customerMobile}', style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecondary)),
            ]),
          ),
        Expanded(child: ListView.builder(
          padding: const EdgeInsets.all(14), itemCount: _items.length,
          itemBuilder: (ctx, i) {
            final item = _items[i];
            // BUGFIX: the previous "remove" UX was a tiny 18px close icon
            // at the row end that was easy to miss on a touch device, and
            // the − stepper silently removed the row only when qty hit
            // 0 (so a captain with qty=1 had to tap − twice to cancel).
            // Row supports three ways to remove an item:
            //   1) Swipe-left to remove (Material standard, mobile-friendly)
            //   2) Tap the red trash button (bigger hit area, obvious)
            //   3) Decrement stepper removes the line at qty 0
            return Dismissible(
              key: ValueKey('review-item-${item['id']}-${item['name']}-${item['note']}'),
              direction: DismissDirection.endToStart,
              background: Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: AppColors.error,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.delete_outline, color: Colors.white, size: 22),
                  const SizedBox(width: 6),
                  Text('Remove', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                ]),
              ),
              onDismissed: (direction) {
                setState(() => _items.removeAt(i));
              },
              child: Container(
                margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(item['name'], style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600))),
                    // Qty steppers: +/− step by 1 whole unit per tap.
                    // BUGFIX: was 0.5 which forced a double-tap for a
                    // normal "one more" and was especially painful for
                    // captains taking 6+ items on a busy table. Fractional
                    // increments (1.25, 0.75 kg) are still possible by
                    // tapping the qty number — opens a precise input.
                    Container(decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(8)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        InkWell(onTap: () => setState(() {
                          final cur = (item['quantity'] as num).toDouble();
                          final next = cur - 1.0;
                          if (next <= 0.0001) {
                            // qty hit 0 — drop the line. No undo snackbar.
                            _items.removeAt(i);
                          } else {
                            item['quantity'] = next;
                          }
                        }),
                          child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.remove, size: 16))),
                        InkWell(
                          onTap: () => _editReviewQty(i),
                          child: Container(
                            constraints: const BoxConstraints(minWidth: 36),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            child: Text(_formatQty((item['quantity'] as num).toDouble()), style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700)),
                          ),
                        ),
                        InkWell(onTap: () => setState(() => item['quantity'] = ((item['quantity'] as num).toDouble() + 1.0)),
                          child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.add, size: 16))),
                      ])),
                    const SizedBox(width: 10),
                    RupeeAmount(
                      amount: ((item['price'] as num) * (item['quantity'] as num)).toStringAsFixed(0),
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.success,
                    ),
                    const SizedBox(width: 8),
                    // BUGFIX: was a tiny 18px close icon. Now a red
                    // filled trash button with a 32×32 hit area —
                    // obviously tappable on a phone, and unambiguous
                    // about what it does.
                    Material(
                      color: AppColors.errorLight,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => setState(() => _items.removeAt(i)),
                        child: const SizedBox(
                          width: 32, height: 32,
                          child: Icon(Icons.delete_outline, size: 18, color: AppColors.error),
                        ),
                      ),
                    ),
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
                        decoration: BoxDecoration(color: AppColors.bgAlt, borderRadius: BorderRadius.circular(8)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.note_add_outlined, size: 14, color: AppColors.textTertiary),
                          const SizedBox(width: 6),
                          Text('Add note', style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textTertiary)),
                        ]),
                      ),
                    )
                  else
                    Expanded(
                      child: InkWell(
                        onTap: () => _showNoteInput(i),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: AppColors.warningLighter, borderRadius: BorderRadius.circular(8)),
                          child: Row(children: [
                            const Icon(Icons.sticky_note_2_outlined, size: 14, color: AppColors.warningDark),
                            const SizedBox(width: 6),
                            Expanded(child: Text(item['note'], style: GoogleFonts.poppins(fontSize: 11, color: AppColors.warningDark, fontStyle: FontStyle.italic))),
                            const Icon(Icons.edit, size: 12, color: AppColors.warningDark),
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
                          color: (item['isParcel'] ?? false) as bool ? AppColors.warningLight : AppColors.bgAlt,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: (item['isParcel'] ?? false) as bool ? AppColors.warningDark : Colors.transparent,
                          ),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(
                            Icons.shopping_bag_outlined,
                            size: 14,
                            color: (item['isParcel'] ?? false) as bool ? AppColors.warningDark : AppColors.textTertiary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            (item['isParcel'] ?? false) as bool ? 'Parcel' : 'Mark Parcel',
                            style: GoogleFonts.poppins(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: (item['isParcel'] ?? false) as bool ? AppColors.warningDark : AppColors.textTertiary,
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ],
                ]),
              ]),
            ),
          );
          },
        )),
        // Bottom
        SafeArea(child: Container(
          padding: const EdgeInsets.all(16), color: Colors.white,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('Total', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
              RupeeAmount(
                amount: _total.toStringAsFixed(0),
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppColors.success,
              ),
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
                    activeColor: AppColors.info,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  Text('Print KOT', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  if (!_sendKOT)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: AppColors.warningLight, borderRadius: BorderRadius.circular(6)),
                      child: Text('Save order only', style: GoogleFonts.poppins(fontSize: 11, color: AppColors.warningDark)),
                    ),
                ]),
              ),
            SizedBox(width: double.infinity, height: 52, child: ElevatedButton.icon(
              onPressed: _sending ? null : _send,
              icon: _sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send, color: Colors.white, size: 20),
              label: Text(_sending ? 'Sending...' : widget.isEditMode ? 'Update Order' : (_sendKOT ? 'Send KOT to Kitchen' : 'Save Order'), style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white)),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.info, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), elevation: 0),
            )),
          ]),
        )),
      ]),
    ));
  }

  /// Open a small dialog to set a precise custom quantity for a cart item
  /// during review (e.g. "2.25 kg", "1.75 plate"). Stepper only allows
  /// whole-unit steps, so this is the way to enter odd fractions.
  void _editReviewQty(int index) {
    final current = (_items[index]['quantity'] as num).toDouble();
    final ctrl = TextEditingController(text: _formatQty(current));
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text('Set quantity for ${_items[index]['name']}', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: ctrl, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: GoogleFonts.poppins(fontSize: 14),
              decoration: InputDecoration(border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)), contentPadding: const EdgeInsets.all(12)),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              children: [0.25, 0.5, 1.0, 1.5, 2.0, 3.0].map((q) => ActionChip(
                label: Text(_formatQty(q)),
                onPressed: () => ctrl.text = _formatQty(q),
              )).toList(),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: GoogleFonts.poppins())),
          ElevatedButton(
            onPressed: () {
              final raw = ctrl.text.trim();
              final parsed = double.tryParse(raw);
              if (parsed != null && parsed > 0) {
                setState(() => _items[index]['quantity'] = parsed);
                Navigator.pop(ctx);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.brand),
            child: Text('Save', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  void _showNoteInput(int index) {
    final noteC = TextEditingController(text: _items[index]['note'] ?? '');
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Text('Note', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w600)),
      content: TextField(
        controller: noteC, autofocus: true, maxLines: 2,
        style: GoogleFonts.poppins(fontSize: 13),
        decoration: InputDecoration(hintText: 'e.g. less spicy, no onion, extra cheese', hintStyle: GoogleFonts.poppins(fontSize: 12, color: AppColors.textDisabled),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)), contentPadding: const EdgeInsets.all(12)),
      ),
      actions: [
        if ((_items[index]['note'] ?? '').toString().isNotEmpty)
          TextButton(onPressed: () { setState(() => _items[index]['note'] = ''); Navigator.pop(ctx); },
            child: Text('Remove', style: GoogleFonts.poppins(color: AppColors.brand))),
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: GoogleFonts.poppins())),
        ElevatedButton(onPressed: () { setState(() => _items[index]['note'] = noteC.text.trim()); Navigator.pop(ctx); },
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.brand),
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
          body: jsonEncode({'tableId': widget.tableId, 'tableLabel': widget.tableLabel, 'items': _items}))
          // 35s timeout for update — should be fast but be safe.
          .timeout(const Duration(seconds: 35));
        // BUGFIX: was `final data = jsonDecode(res.body)` which threw a
        // FormatException on the "Internal Server Error" 500 page and
        // showed the user `FormatException: Unexpected character`. Now
        // we use a safe decoder that returns null on garbage, and
        // surface the actual server error in the snackbar.
        final data = _safeJson(res.body);
        if (data == null) {
          throw Exception('Server error: ${res.statusCode} ${res.body.substring(0, res.body.length.clamp(0, 80))}');
        }
        if (data['success'] != true) {
          throw Exception(data['error']?.toString() ?? 'Update failed');
        }
        if (!mounted) return;
        widget.onDone();
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Order updated!', style: GoogleFonts.poppins()), backgroundColor: AppColors.success, behavior: SnackBarBehavior.floating));
      } else if (widget.addToOrderId != null) {
        // Add items to existing order.
        // BUGFIX: previously this branch ALWAYS called /api/orders/kot,
        // which printed a KOT regardless of the "Print KOT" checkbox.
        // The cashier would uncheck the box, tap "Save Order", and a
        // stray KOT would still print to the kitchen — confusing the
        // cook and wasting paper. Now the checkbox gates the KOT
        // endpoint the same way it does for new orders.
        bool printed = false;
        bool queued = false;
        String? printError;
        String? reason;
        int? kotNumber;
        // Add items to the existing order in DB first regardless of the
        // checkbox — the user always wants the items saved, just
        // not always a kitchen ticket. Saving first also guarantees that
        // any subsequent KOT / auto-print bill sees the complete order.
        final addRes = await http.post(Uri.parse('${widget.serverUrl}/api/orders/add-items'), headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'orderId': widget.addToOrderId, 'tableId': widget.tableId, 'items': _items}))
          .timeout(const Duration(seconds: 15));
        _safeJson(addRes.body); // items are saved to database

        if (_sendKOT) {
          // 60s timeout: covers the server's print outer cap (30s) × 2
          // (if print mutex is held by another print) + buffer.
          final kotRes = await http.post(Uri.parse('${widget.serverUrl}/api/orders/kot'), headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'orderId': widget.addToOrderId, 'items': _items, 'tableLabel': widget.tableLabel, 'orderType': widget.orderType, 'captainName': widget.captainName}))
            .timeout(const Duration(seconds: 60));
          final kotData = _safeJson(kotRes.body) ?? {};
          printed = kotData['printed'] == true;
          queued = kotData['queued'] == true; // server says the KOT is in the retry queue
          printError = kotData['printError']?.toString();
          reason = kotData['reason']?.toString();
          kotNumber = kotData['kotNumber'] as int?;
        }
        if (!mounted) return;
        widget.onDone();
        Navigator.pop(context);
        // Capture the table dict before the async gap — after Navigator.pop
        // the widget tree is torn down and we can't read it from state.
        final Map<String, dynamic> tableSnapshot = {
          'id': widget.tableId ?? '',
          'label': widget.tableLabel ?? '',
        };
        if (!_sendKOT) {
          // BUGFIX: when the user unchecks "Print KOT", we MUST
          // not show "KOT queued" / "KOT print failed" — the user
          // explicitly opted out of printing, so show a clean
          // "Items saved" snackbar instead.
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Items added to ${widget.tableLabel ?? "table"} (no KOT printed).', style: GoogleFonts.poppins()),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
          ));
        } else if (printed) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Items added & KOT #$kotNumber printed!', style: GoogleFonts.poppins()),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ));
        } else if (queued) {
          // BUGFIX: was "KOT queued — printer may be offline" which made
          // the captain think the print failed. The server actually
          // accepted the KOT and put it in the retry queue (it'll print
          // within 2-30s when the printer is back). Use an info-style
          // blue snackbar so the captain knows the KOT is on its way.
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Items saved. KOT #$kotNumber will print in a moment.', style: GoogleFonts.poppins(fontSize: 12)),
            backgroundColor: AppColors.info,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ));
        } else {
          // Genuine failure: KOT was NOT queued (or we got a hard
          // exception). The captain needs to know so they can act
          // (set up a printer, or tap "Resend KOT" later).
          String msg;
          Color bg;
          if (reason == 'no_kot_printer') {
            msg = 'Items saved, but no KOT printer is set on the POS. Ask the cashier to set it in POS → Settings → Printer.';
            bg = AppColors.warningDark;
          } else if (printError != null && printError.isNotEmpty) {
            msg = 'Items saved. KOT print failed: $printError';
            bg = AppColors.warningDark;
          } else {
            msg = 'Items saved. KOT could not be printed — try Resend KOT.';
            bg = AppColors.warningDark;
          }
          // (tableSnapshot was already captured above before the
          // Navigator.pop — same one is reused for the Resend KOT action.)
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(msg, style: GoogleFonts.poppins(fontSize: 12)),
            backgroundColor: bg,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 6),
            action: SnackBarAction(
              label: 'Resend KOT',
              textColor: Colors.white,
              onPressed: () async {
                // Hand the table dict back to the captain-side state —
                // it owns _resendKotForTable and _load. If the captain
                // never wired up the callback, just no-op.
                if (tableSnapshot['id'].toString().isEmpty) return;
                await widget.onResendKot?.call(tableSnapshot);
              },
            ),
          ));
        }
        // Ask the parent to refresh the print-queue count so the badge
        // updates if the KOT landed in the retry queue.
        await widget.onSendComplete?.call();
      } else {
        // Create new order + KOT
        final oRes = await http.post(Uri.parse('${widget.serverUrl}/api/orders'), headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'type': widget.orderType, 'tableId': widget.tableId, 'tableLabel': widget.tableLabel, 'captainName': widget.captainName, 'customerName': widget.customerName, 'customerMobile': widget.customerMobile, 'items': _items}))
          .timeout(const Duration(seconds: 15));
        final oData = _safeJson(oRes.body);
        if (oData == null) {
          throw Exception('Server error: ${oRes.statusCode} ${oRes.body.substring(0, oRes.body.length.clamp(0, 80))}');
        }
        if (oData['success'] != true) {
          throw Exception(oData['error']?.toString() ?? 'Order create failed');
        }
        bool printed = false;
        bool queued = false;
        String? printError;
        String? reason;
        int? kotNumber;
        if (_sendKOT) {
          final kotRes = await http.post(Uri.parse('${widget.serverUrl}/api/orders/kot'), headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'orderId': oData['orderId'], 'items': _items, 'tableLabel': widget.tableLabel, 'orderType': widget.orderType, 'captainName': widget.captainName}))
            .timeout(const Duration(seconds: 60));
          final kotData = _safeJson(kotRes.body) ?? {};
          printed = kotData['printed'] == true;
          queued = kotData['queued'] == true; // NEW: server says the KOT is in the retry queue
          printError = kotData['printError']?.toString();
          reason = kotData['reason']?.toString();
          kotNumber = kotData['kotNumber'] as int?;
        }
        if (!mounted) return;
        widget.onDone();
        Navigator.pop(context);
        // Capture the table dict before the async gap — after Navigator.pop
        // the widget tree is torn down and we can't read it from state.
        final Map<String, dynamic> tableSnapshot = {
          'id': widget.tableId ?? '',
          'label': widget.tableLabel ?? '',
        };
        if (!_sendKOT) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Order saved!', style: GoogleFonts.poppins()),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
          ));
        } else if (printed) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('KOT #$kotNumber sent & printed!', style: GoogleFonts.poppins()),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ));
        } else if (queued) {
          // BUGFIX: was "KOT queued — printer may be offline" which made
          // the captain think the print failed. The server actually
          // accepted the KOT and put it in the retry queue (it'll print
          // within 2-30s when the printer is back). Use an info-style
          // blue snackbar so the captain knows the KOT is on its way.
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Order saved. KOT #$kotNumber will print in a moment.', style: GoogleFonts.poppins(fontSize: 12)),
            backgroundColor: AppColors.info,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ));
        } else {
          // Genuine failure: KOT was NOT queued (or we got a hard
          // exception). The captain needs to know so they can act
          // (set up a printer, or tap "Resend KOT" later).
          //
          // BUGFIX: ALWAYS show the server's printError, even if empty.
          // If we get here with an empty printError it means the
          // server didn't return one (very old server version, or a
          // bug) — we want to SEE the empty string so we can debug
          // the actual cause instead of hiding it behind a friendly
          // fallback.
          String msg;
          if (reason == 'no_kot_printer') {
            msg = 'KOT saved, but no KOT printer is set on the POS. Ask the cashier to set it in POS → Settings → Printer.';
          } else if (printError != null && printError.isNotEmpty) {
            msg = 'KOT saved. Print failed: $printError';
          } else {
            // Server returned an empty printError — show that fact so
            // it's obvious in the snackbar (e.g. "Print failed: <empty>")
            // instead of a vague fallback.
            msg = 'KOT saved. Print failed: <empty> (server returned no error details). Try Resend KOT.';
          }
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(msg, style: GoogleFonts.poppins(fontSize: 12)),
            backgroundColor: AppColors.warningDark,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 8),
            action: SnackBarAction(
              label: 'Resend KOT',
              textColor: Colors.white,
              onPressed: () async {
                if (tableSnapshot['id'].toString().isEmpty) return;
                await widget.onResendKot?.call(tableSnapshot);
              },
            ),
          ));
        }
        // Ask the parent to refresh the print-queue count so the badge
        // updates if the KOT landed in the retry queue.
        await widget.onSendComplete?.call();
      }
    } catch (e) {
      setState(() => _sending = false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e'), backgroundColor: AppColors.brand, behavior: SnackBarBehavior.floating));
    }
  }
}

/// Safely decode a response body. Returns `null` if the body isn't
/// valid JSON (e.g. the server returned an HTML 500 page, which used
/// to crash the captain app with `FormatException`). Top-level so
/// both `_CaptainAppState` and `_ReviewScreenState` can use it
/// without duplicating the try/catch.
Map<String, dynamic>? _safeJson(String body) {
  try {
    final v = jsonDecode(body);
    return v is Map<String, dynamic> ? v : null;
  } catch (_) {
    return null;
  }
}
