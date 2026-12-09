import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'captain_app.dart';
import '../../theme/design_system.dart';

class CaptainConnectScreen extends StatefulWidget {
  const CaptainConnectScreen({super.key});
  @override
  State<CaptainConnectScreen> createState() => _CaptainConnectScreenState();
}

class _CaptainConnectScreenState extends State<CaptainConnectScreen> {
  final _ipController = TextEditingController();
  final _portController = TextEditingController(text: '8080');
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _connecting = false;
  bool _scanning = true;
  String? _error;
  String? _foundServer;
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    _tryAutoLogin();
  }

  Future<void> _tryAutoLogin() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString('captain_server_url');
    final savedUser = prefs.getString('captain_username');
    final savedPass = prefs.getString('captain_password');
    final savedName = prefs.getString('captain_name');

    if (savedUrl != null && savedUser != null && savedPass != null) {
      setState(() => _connecting = true);
      // Try saved URL first
      bool loggedIn = false;
      try {
        final res = await http.post(Uri.parse('$savedUrl/api/auth/login'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'username': savedUser, 'password': savedPass}),
        ).timeout(const Duration(seconds: 3));
        final data = jsonDecode(res.body);
        if (data['success'] == true && mounted) {
          Navigator.pushReplacement(context, MaterialPageRoute(
            builder: (_) => CaptainApp(serverUrl: savedUrl, captainName: savedName ?? savedUser),
          ));
          return;
        }
        loggedIn = data['success'] == true;
      } catch (_) {}

      // Saved URL failed — try auto-discover with saved credentials
      if (!loggedIn) {
        try {
          final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
          socket.broadcastEnabled = true;
          socket.send('RENZO_POS_DISCOVER'.codeUnits, InternetAddress('255.255.255.255'), 9999);
          String? discoveredUrl;
          final completer = Completer<String?>();
          socket.listen((event) {
            if (event == RawSocketEvent.read) {
              final dg = socket.receive();
              if (dg != null) {
                final msg = String.fromCharCodes(dg.data);
                if (msg.startsWith('RENZO_POS:')) {
                  final parts = msg.split(':');
                  if (parts.length >= 3 && !completer.isCompleted) {
                    completer.complete('http://${parts[1]}:${parts[2]}');
                  }
                }
              }
            }
          });
          Future.delayed(const Duration(seconds: 3), () { if (!completer.isCompleted) completer.complete(null); });
          discoveredUrl = await completer.future;
          socket.close();

          if (discoveredUrl != null && discoveredUrl != savedUrl) {
            // New IP found — try login with saved credentials on new URL
            final res = await http.post(Uri.parse('$discoveredUrl/api/auth/login'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'username': savedUser, 'password': savedPass}),
            ).timeout(const Duration(seconds: 3));
            final data = jsonDecode(res.body);
            if (data['success'] == true && mounted) {
              // Save new URL
              await prefs.setString('captain_server_url', discoveredUrl);
              Navigator.pushReplacement(context, MaterialPageRoute(
                builder: (_) => CaptainApp(serverUrl: discoveredUrl!, captainName: savedName ?? savedUser),
              ));
              return;
            }
          }
        } catch (_) {}
      }

      setState(() => _connecting = false);
    }
    _autoDiscover();
  }

  Future<void> _autoDiscover() async {
    setState(() => _scanning = true);
    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      socket.send('RENZO_POS_DISCOVER'.codeUnits, InternetAddress('255.255.255.255'), 9999);
      bool found = false;
      socket.listen((event) {
        if (event == RawSocketEvent.read) {
          final dg = socket.receive();
          if (dg != null) {
            final msg = String.fromCharCodes(dg.data);
            if (msg.startsWith('RENZO_POS:')) {
              final parts = msg.split(':');
              if (parts.length >= 3) {
                found = true;
                setState(() { _foundServer = 'http://${parts[1]}:${parts[2]}'; _ipController.text = parts[1]; _portController.text = parts[2]; _scanning = false; });
                socket.close();
              }
            }
          }
        }
      });
      await Future.delayed(const Duration(seconds: 3));
      if (!found) { socket.close(); setState(() => _scanning = false); }
    } catch (e) { setState(() => _scanning = false); }
  }

  Future<void> _login() async {
    final ip = _ipController.text.trim();
    final port = _portController.text.trim();
    final username = _usernameController.text.trim();
    final password = _passwordController.text.trim();
    if (ip.isEmpty || username.isEmpty || password.isEmpty) { setState(() => _error = 'Fill all fields'); return; }
    setState(() { _connecting = true; _error = null; });
    final url = 'http://$ip:$port';
    try {
      final res = await http.post(Uri.parse('$url/api/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'username': username, 'password': password}),
      ).timeout(const Duration(seconds: 5));
      final data = jsonDecode(res.body);
      if (data['success'] == true) {
        // Save credentials
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('captain_server_url', url);
        await prefs.setString('captain_username', username);
        await prefs.setString('captain_password', password);
        await prefs.setString('captain_name', data['name'] ?? username);
        if (!mounted) return;
        Navigator.pushReplacement(context, MaterialPageRoute(
          builder: (_) => CaptainApp(serverUrl: url, captainName: data['name'] ?? username),
        ));
      } else { setState(() { _error = data['error'] ?? 'Login failed'; _connecting = false; }); }
    } catch (e) { setState(() { _error = 'Cannot connect to POS'; _connecting = false; }); }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1A1A2E),
      body: SafeArea(child: Center(child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(children: [
          const SizedBox(height: 20),
          // Renzo Logo
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Image.asset(
              'assets/images/renzo_logo.png',
              width: 90,
              height: 90,
              fit: BoxFit.contain,
            ),
          ),
          const SizedBox(height: 20),
          Text('RENZO', style: GoogleFonts.poppins(fontSize: 28, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: 3)),
          const SizedBox(height: 2),
          Text('Captain App', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w400, color: AppColors.textTertiary, letterSpacing: 1)),
          const SizedBox(height: 30),
          if (_scanning) Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.textTertiary)),
            const SizedBox(width: 8),
            Text('Searching POS...', style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textTertiary)),
          ]),
          if (_foundServer != null) Container(
            margin: const EdgeInsets.only(bottom: 16), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.successDark.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              const Icon(Icons.check_circle, color: AppColors.success, size: 18),
              const SizedBox(width: 8),
              Text('POS found', style: GoogleFonts.poppins(fontSize: 12, color: AppColors.success, fontWeight: FontWeight.w500)),
            ]),
          ),
          const SizedBox(height: 8),
          _field(_ipController, 'POS IP Address', Icons.wifi, false),
          const SizedBox(height: 12),
          _field(_portController, 'Port', Icons.numbers, false),
          const SizedBox(height: 16),
          _field(_usernameController, 'Username', Icons.person_outline, false),
          const SizedBox(height: 12),
          _field(_passwordController, 'Password', Icons.lock_outline, true),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 14),
            child: Text(_error!, style: GoogleFonts.poppins(color: const Color(0xFFEF5350), fontSize: 12), textAlign: TextAlign.center)),
          const SizedBox(height: 24),
          SizedBox(width: double.infinity, height: 52, child: ElevatedButton(
            onPressed: _connecting ? null : _login,
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.brand, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), elevation: 0),
            child: _connecting
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text('Login', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white)),
          )),
          const SizedBox(height: 14),
          TextButton(onPressed: _autoDiscover, child: Text('Scan Again', style: GoogleFonts.poppins(color: AppColors.textTertiary, fontSize: 13))),
        ]),
      ))),
    );
  }

  Widget _field(TextEditingController c, String hint, IconData icon, bool isPassword) {
    return TextField(
      controller: c,
      obscureText: isPassword && _obscurePassword,
      style: GoogleFonts.poppins(fontSize: 14, color: Colors.white),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13),
        prefixIcon: Icon(icon, size: 20, color: AppColors.textSecondary),
        suffixIcon: isPassword ? IconButton(icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility, size: 20, color: AppColors.textSecondary), onPressed: () => setState(() => _obscurePassword = !_obscurePassword)) : null,
        filled: true, fillColor: const Color(0xFF16213E),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      ),
      keyboardType: isPassword ? TextInputType.visiblePassword : TextInputType.text,
    );
  }
}
