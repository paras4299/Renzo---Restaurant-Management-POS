import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Petpooja-style menu item card — compact button-like with side accent
class MenuItemCard extends StatefulWidget {
  final String name;
  final double price;
  final bool hasVariants;
  final Color vegColor;
  final VoidCallback onTap;

  const MenuItemCard({
    super.key,
    required this.name,
    required this.price,
    required this.hasVariants,
    required this.vegColor,
    required this.onTap,
  });

  @override
  State<MenuItemCard> createState() => _MenuItemCardState();
}

class _MenuItemCardState extends State<MenuItemCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: _hover ? AppColors.primary : const Color(0xFFE0E0E0),
              width: _hover ? 1.2 : 0.8,
            ),
            boxShadow: _hover ? [
              BoxShadow(color: AppColors.primary.withValues(alpha: 0.15), blurRadius: 6, offset: const Offset(0, 2)),
            ] : null,
          ),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              // Veg color side stripe
              Container(width: 4, color: widget.vegColor),
              // Item name + price
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        widget.name,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                          height: 1.25,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text(
                            '\u20B9${widget.price.toStringAsFixed(0)}',
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.success,
                            ),
                          ),
                          if (widget.hasVariants) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: AppColors.warningLight,
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: const Text(
                                'V',
                                style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: AppColors.warning),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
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
