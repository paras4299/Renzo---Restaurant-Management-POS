import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import '../data/database_helper.dart';
import 'print_format.dart';

/// Service to handle actual printing to thermal printers.
/// Supports:
/// - Network printers via TCP socket (IP:port format, e.g. 192.168.1.50:9100)
/// - Windows shared printers via raw print command
class PrintService {
  static final PrintService _instance = PrintService._();
  factory PrintService() => _instance;
  PrintService._();

  String _billPrinter = '';
  String _kotPrinter = '';
  String _restaurantName = '';
  String _restaurantPhone = '';
  String _restaurantAddress = '';
  String _printSize = 'normal'; // compact | normal | large
  int _dotsWide = 576; // 80mm = 576, 58mm = 384
  bool _autoPrintKOT = true;
  bool _autoPrintBill = false;
  int _kotCopies = 1;

  bool get autoPrintKOT => _autoPrintKOT;
  bool get autoPrintBill => _autoPrintBill;
  int get kotCopies => _kotCopies;
  String get billPrinter => _billPrinter;
  String get kotPrinter => _kotPrinter;
  String get restaurantName => _restaurantName;
  String get restaurantPhone => _restaurantPhone;
  String get restaurantAddress => _restaurantAddress;
  String get printSize => _printSize;
  int get dotsWide => _dotsWide;

  /// Load printer settings from database
  Future<void> loadSettings() async {
    final db = await DatabaseHelper.database;
    try {
      final rows = await db.query('settings');
      for (final row in rows) {
        final key = row['key'] as String;
        final value = row['value'] as String? ?? '';
        switch (key) {
          case 'bill_printer': _billPrinter = value; break;
          case 'kot_printer': _kotPrinter = value; break;
          case 'auto_print_kot': _autoPrintKOT = value == '1'; break;
          case 'auto_print_bill': _autoPrintBill = value == '1'; break;
          case 'kot_copies': _kotCopies = int.tryParse(value) ?? 1; break;
          case 'restaurant_name': _restaurantName = value; break;
          case 'restaurant_phone': _restaurantPhone = value; break;
          case 'phone_number': if (value.isNotEmpty) _restaurantPhone = value; break;
          case 'restaurant_address': _restaurantAddress = value; break;
          case 'address': if (value.isNotEmpty) _restaurantAddress = value; break;
          case 'print_size': if (value.isNotEmpty) _printSize = value; break;
          case 'paper_width': if (value == '58') { _dotsWide = 384; } else { _dotsWide = 576; } break;
        }
      }
    } catch (_) {}
  }

  /// Print bill to the configured bill printer
  Future<bool> printBill({
    required String orderType,
    String? tableLabel,
    String? customerName,
    String? customerMobile,
    required int billNumber,
    required List<Map<String, dynamic>> items,
    required double subtotal,
    double discount = 0,
    double gst = 0,
    double deliveryCharge = 0,
    required double grandTotal,
  }) async {
    await loadSettings();
    if (_billPrinter.isEmpty) {
      debugPrint('PrintService: No bill printer configured');
      return false;
    }

    final imageBytes = await generateBillImage(
      restaurantName: _restaurantName.isNotEmpty ? _restaurantName : 'RENZO RESTAURANT',
      address: _restaurantAddress,
      phone: _restaurantPhone,
      orderType: orderType,
      tableLabel: tableLabel,
      customerName: customerName,
      customerMobile: customerMobile,
      billNumber: billNumber,
      items: items,
      subtotal: subtotal,
      discount: discount,
      gst: gst,
      deliveryCharge: deliveryCharge,
      grandTotal: grandTotal,
      dotsWide: _dotsWide,
    );

    return await _sendBytesToPrinter(_billPrinter, imageBytes);
  }

  /// Print KOT to the configured KOT printer
  Future<bool> printKOT({
    required int kotNumber,
    required String orderType,
    String? tableLabel,
    String? captainName,
    String? customerName,
    String? customerMobile,
    required List<Map<String, dynamic>> items,
    bool isParcelKOT = false,
    bool isRepeatKOT = false,
    String? orderNote,
  }) async {
    await loadSettings();
    if (_kotPrinter.isEmpty) {
      debugPrint('PrintService: No KOT printer configured');
      return false;
    }

    final imageBytes = await generateKOTImage(
      kotNumber: kotNumber,
      orderType: orderType,
      tableLabel: tableLabel,
      captainName: captainName,
      customerName: customerName,
      customerMobile: customerMobile,
      items: items,
      isParcelKOT: isParcelKOT,
      isRepeatKOT: isRepeatKOT,
      orderNote: orderNote,
      dotsWide: _dotsWide,
    );

    bool result = false;
    // Multiple copies only for dine-in; pickup/delivery always print once
    final copies = (orderType == 'dineIn') ? _kotCopies : 1;
    for (int i = 0; i < copies; i++) {
      result = await _sendBytesToPrinter(_kotPrinter, imageBytes);
      if (!result) break;
      if (i < copies - 1) {
        await Future.delayed(const Duration(milliseconds: 300));
      }
    }
    return result;
  }

  /// Send raw bytes (e.g. ESC/POS raster image) to printer
  Future<bool> _sendBytesToPrinter(String printer, List<int> bytes) async {
    if (bytes.isEmpty) {
      debugPrint('PrintService: nothing to print (empty bytes)');
      return false;
    }
    try {
      // Init printer, then image bytes, then feed + cut
      final payload = <int>[
        0x1B, 0x40,       // ESC @ - reset
        0x1B, 0x61, 0x01, // center align the raster image
        ...bytes,
        0x1B, 0x61, 0x00, // back to left
        0x0A, 0x0A, 0x0A, 0x0A, // feed
        0x1D, 0x56, 0x00, // full cut
      ];
      if (printer.contains(':') && !printer.startsWith('COM')) {
        return await _sendRawNetwork(printer, payload);
      }
      return await _sendRawWindows(printer, payload);
    } catch (e) {
      debugPrint('PrintService error (bytes): $e');
      return false;
    }
  }

  Future<bool> _sendRawNetwork(String address, List<int> bytes) async {
    Socket? socket;
    try {
      final parts = address.split(':');
      if (parts.length != 2) {
        debugPrint('PrintService: Invalid printer address: $address');
        return false;
      }
      final ip = parts[0].trim();
      final port = int.tryParse(parts[1].trim());
      if (ip.isEmpty || port == null) return false;

      socket = await Socket.connect(ip, port, timeout: const Duration(seconds: 4));
      socket.add(bytes);
      await socket.flush();
      await Future.delayed(const Duration(milliseconds: 300));
      await socket.close();
      debugPrint('PrintService: ✓ Sent image to network printer $address');
      return true;
    } on SocketException catch (e) {
      debugPrint('PrintService: ✗ Network error for $address: ${e.message}');
      try { socket?.destroy(); } catch (_) {}
      return false;
    } on TimeoutException catch (e) {
      debugPrint('PrintService: ✗ Timeout for $address: $e');
      try { socket?.destroy(); } catch (_) {}
      return false;
    } catch (e) {
      debugPrint('PrintService: ✗ Error for $address: $e');
      try { socket?.destroy(); } catch (_) {}
      return false;
    }
  }

  Future<bool> _sendRawWindows(String printerName, List<int> bytes) async {
    try {
      // COM port: write directly
      if (printerName.startsWith('COM')) {
        final comFile = File('\\\\.\\$printerName');
        await comFile.writeAsBytes(bytes);
        debugPrint('PrintService: Sent image to $printerName');
        return true;
      }

      final tempDir = Directory.systemTemp;
      final tempFile = File('${tempDir.path}\\renzo_print_${DateTime.now().millisecondsSinceEpoch}.bin');
      await tempFile.writeAsBytes(bytes);

      // Raw copy to printer share (printer must be shared with this name)
      final result = await Process.run('cmd', ['/c', 'copy', '/b', tempFile.path, '\\\\localhost\\$printerName'], runInShell: true);
      if (result.exitCode != 0) {
        // Fallback: print command (raw)
        await Process.run('print', ['/D:$printerName', tempFile.path], runInShell: true);
      }

      try { await tempFile.delete(); } catch (_) {}
      debugPrint('PrintService: Sent image to Windows printer $printerName');
      return true;
    } catch (e) {
      debugPrint('PrintService: Windows printer error ($printerName): $e');
      return false;
    }
  }

  /// Send raw text to printer
  Future<bool> _sendToPrinter(String printer, String text) async {
    try {
      // Check if it's a network printer (IP:port format)
      if (printer.contains(':') && !printer.startsWith('COM')) {
        return await _sendToNetworkPrinter(printer, text);
      }
      // Otherwise use Windows raw print
      return await _sendToWindowsPrinter(printer, text);
    } catch (e) {
      debugPrint('PrintService error: $e');
      return false;
    }
  }

  /// Send to network printer via TCP socket (most thermal printers use port 9100)
  Future<bool> _sendToNetworkPrinter(String address, String text) async {
    Socket? socket;
    try {
      final parts = address.split(':');
      if (parts.length != 2) {
        debugPrint('PrintService: Invalid printer address format: $address (expected IP:PORT)');
        return false;
      }
      final ip = parts[0].trim();
      final port = int.tryParse(parts[1].trim());
      if (ip.isEmpty || port == null) {
        debugPrint('PrintService: Invalid IP or port in address: $address');
        return false;
      }

      // Connect with timeout
      socket = await Socket.connect(ip, port, timeout: const Duration(seconds: 4));

      // ESC/POS initialization: reset printer, select Font A, normal size
      socket.add([
        0x1B, 0x40,       // ESC @ - Initialize/reset printer
        0x1B, 0x4D, 0x00, // ESC M 0 - Select Font A (normal 12x24)
        0x1B, 0x21, 0x00, // ESC ! 0 - Normal character size (no double height/width)
        0x1B, 0x61, 0x00, // ESC a 0 - Left align
      ]);

      // Send ESC/POS commands + text (UTF-8 for ₹ and special chars)
      socket.add(utf8.encode(text));
      socket.add([0x0A, 0x0A, 0x0A, 0x0A]); // Feed 4 lines for tear-off
      socket.add([0x1D, 0x56, 0x00]); // GS V 0 - Full cut

      // Flush and wait for data to be sent
      await socket.flush();
      await Future.delayed(const Duration(milliseconds: 200));
      await socket.close();

      debugPrint('PrintService: ✓ Sent to network printer $address');
      return true;
    } on SocketException catch (e) {
      debugPrint('PrintService: ✗ Network error for $address: ${e.message}');
      try { socket?.destroy(); } catch (_) {}
      return false;
    } on TimeoutException catch (e) {
      debugPrint('PrintService: ✗ Timeout connecting to $address: $e');
      try { socket?.destroy(); } catch (_) {}
      return false;
    } catch (e) {
      debugPrint('PrintService: ✗ Unknown error sending to $address: $e');
      try { socket?.destroy(); } catch (_) {}
      return false;
    }
  }

  /// Send to Windows printer using raw print via temp file
  Future<bool> _sendToWindowsPrinter(String printerName, String text) async {
    try {
      // ESC/POS initialization bytes: reset, Font A, normal size
      final initBytes = [
        0x1B, 0x40,       // ESC @ - Initialize/reset printer
        0x1B, 0x4D, 0x00, // ESC M 0 - Select Font A
        0x1B, 0x21, 0x00, // ESC ! 0 - Normal size
        0x1B, 0x61, 0x00, // ESC a 0 - Left align
      ];
      final textBytes = utf8.encode(text);
      final fullBytes = [...initBytes, ...textBytes, 0x0A, 0x0A, 0x0A, 0x0A, 0x1D, 0x56, 0x00];

      // Write to temp file
      final tempDir = Directory.systemTemp;
      final tempFile = File('${tempDir.path}\\renzo_print_${DateTime.now().millisecondsSinceEpoch}.bin');
      await tempFile.writeAsBytes(fullBytes);

      // Use Windows print command
      // For COM ports, write directly
      if (printerName.startsWith('COM')) {
        final comFile = File('\\\\.\\$printerName');
        await comFile.writeAsBytes(fullBytes);
        await tempFile.delete();
        debugPrint('PrintService: Sent to $printerName');
        return true;
      }

      // For named printers, use 'copy' to printer share
      final result = await Process.run('cmd', ['/c', 'copy', '/b', tempFile.path, '\\\\localhost\\$printerName'], runInShell: true);

      if (result.exitCode != 0) {
        // Try alternative: use 'print' command
        final result2 = await Process.run('print', ['/D:$printerName', tempFile.path], runInShell: true);
        if (result2.exitCode != 0) {
          // Last resort: use PowerShell Out-Printer
          await Process.run('powershell', ['-Command', 'Get-Content "${tempFile.path}" | Out-Printer -Name "$printerName"'], runInShell: true);
        }
      }

      // Clean up temp file
      try { await tempFile.delete(); } catch (_) {}
      debugPrint('PrintService: Sent to Windows printer $printerName');
      return true;
    } catch (e) {
      debugPrint('PrintService: Windows printer error ($printerName): $e');
      return false;
    }
  }

  /// Test print - sends a test page to verify printer connection
  Future<bool> testPrint(String printerAddress, String type) async {
    final text = StringBuffer();
    text.writeln('================================');
    text.writeln('       RENZO POS TEST PRINT     ');
    text.writeln('================================');
    text.writeln('');
    text.writeln('Printer: $printerAddress');
    text.writeln('Type: ${type == 'bill' ? 'Bill Printer' : 'KOT Printer'}');
    text.writeln('Time: ${DateTime.now()}');
    text.writeln('');
    text.writeln('If you can read this, your');
    text.writeln('printer is working correctly!');
    text.writeln('');
    text.writeln('================================');
    text.writeln('');

    return await _sendToPrinter(printerAddress, text.toString());
  }
}
