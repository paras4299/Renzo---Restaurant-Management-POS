import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/order_model.dart';
import '../providers/order_provider.dart';
import 'billing_screen.dart';

class HoldOrdersScreen extends StatefulWidget {
  const HoldOrdersScreen({super.key});

  @override
  State<HoldOrdersScreen> createState() => _HoldOrdersScreenState();
}

class _HoldOrdersScreenState extends State<HoldOrdersScreen> {
  @override
  void initState() {
    super.initState();
    context.read<OrderProvider>().loadOrders();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      appBar: AppBar(
        backgroundColor: const Color(0xFF2B2B2B),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('Hold Orders', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Consumer<OrderProvider>(
        builder: (context, orderProvider, _) {
          final holdOrders = orderProvider.holdOrders;
          if (holdOrders.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.pause_circle_outline, size: 64, color: Colors.grey.shade300),
                  const SizedBox(height: 16),
                  const Text('No hold orders', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Color(0xFF666666))),
                  const SizedBox(height: 8),
                  const Text('Orders placed on hold will appear here', style: TextStyle(fontSize: 13, color: Color(0xFF999999))),
                ],
              ),
            );
          }
          return Container(
            margin: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 8)],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: Color(0xFFEEEEEE))),
                  ),
                  child: Row(
                    children: [
                      const Text('Hold Orders', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      const Spacer(),
                      Text('${holdOrders.length} orders on hold', style: const TextStyle(fontSize: 13, color: Color(0xFF999999))),
                    ],
                  ),
                ),
                // Orders grid
                Expanded(
                  child: GridView.builder(
                    padding: const EdgeInsets.all(16),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      childAspectRatio: 1.4,
                      crossAxisSpacing: 14,
                      mainAxisSpacing: 14,
                    ),
                    itemCount: holdOrders.length,
                    itemBuilder: (context, index) {
                      return _buildHoldOrderCard(context, holdOrders[index]);
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHoldOrderCard(BuildContext context, HoldOrder order) {
    final dateStr = DateFormat('dd MMM, hh:mm a').format(order.createdAt);
    final typeLabel = order.orderType == OrderType.dineIn ? 'Dine In' : order.orderType == OrderType.delivery ? 'Delivery' : 'Pick Up';
    final typeColor = order.orderType == OrderType.dineIn
        ? const Color(0xFFD32F2F)
        : order.orderType == OrderType.delivery
            ? const Color(0xFF424242)
            : const Color(0xFFF9A825);

    return InkWell(
      onTap: () => _resumeOrder(context, order),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0xFFE0E0E0)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: typeColor.withOpacity(0.1), borderRadius: BorderRadius.circular(4)),
                  child: Text(typeLabel, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: typeColor)),
                ),
                const Spacer(),
                const Icon(Icons.play_circle_outline, size: 20, color: Color(0xFF4CAF50)),
              ],
            ),
            const SizedBox(height: 8),
            if (order.tableLabel != null)
              Text('Table: ${order.tableLabel}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            if (order.customerName != null && order.customerName!.isNotEmpty)
              Text(order.customerName!, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('${order.items.length} items', style: const TextStyle(fontSize: 12, color: Color(0xFF666666))),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(dateStr, style: const TextStyle(fontSize: 11, color: Color(0xFF999999))),
                Text('₹${order.total.toStringAsFixed(0)}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _resumeOrder(BuildContext context, HoldOrder order) async {
    final orderProvider = context.read<OrderProvider>();
    final resumed = await orderProvider.resumeHoldOrder(order.id);
    if (resumed == null || !context.mounted) return;

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => BillingScreen(
          orderType: resumed.orderType,
          table: null,
          resumeItems: resumed.items,
        ),
      ),
    );
  }
}
