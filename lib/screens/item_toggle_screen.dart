import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/menu_provider.dart';

class ItemToggleScreen extends StatelessWidget {
  const ItemToggleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF333333),
        elevation: 0,
        title: const Text('Item On/Off', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.pop(context)),
      ),
      body: Consumer<MenuProvider>(
        builder: (context, menuProvider, _) {
          final categories = menuProvider.categories;
          if (categories.isEmpty) {
            return const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.restaurant_menu_outlined, size: 48, color: Color(0xFFBDBDBD)),
                  SizedBox(height: 12),
                  Text('No Menu Items', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF333333))),
                  SizedBox(height: 6),
                  Text('Add items in Settings → Menu first', style: TextStyle(fontSize: 12, color: Color(0xFF888888))),
                ],
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: categories.length,
            itemBuilder: (context, catIndex) {
              final cat = categories[catIndex];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(cat.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF333333))),
                  ),
                  ...cat.items.map((item) => Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFEEEEEE)),
                    ),
                    child: Row(
                      children: [
                        Expanded(child: Text(item.name, style: const TextStyle(fontSize: 13))),
                        Text('\u20B9${item.price.toStringAsFixed(0)}', style: const TextStyle(fontSize: 13, color: Color(0xFF666666))),
                        const SizedBox(width: 16),
                        Switch(
                          value: true, // All loaded items are available
                          onChanged: (val) {
                            menuProvider.toggleItemAvailability(item.id, val);
                          },
                          activeColor: const Color(0xFF4CAF50),
                        ),
                      ],
                    ),
                  )),
                  const SizedBox(height: 8),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
