import 'package:flutter/material.dart';
import '../theme/design_system.dart';

/// Petpooja-style menu item card — compact button-like with side accent
/// and a strong hover/press feedback. Designed for fast one-tap adding in a
/// 4-column grid. Shows veg/non-veg dot, name, price, variant badge, and an
/// optional "in cart" quantity pill.
class MenuItemCard extends StatefulWidget {
  final String name;
  /// Optional secondary (translated) name shown under the primary name in
  /// a smaller grey font. Used to display Gujarati / Hindi translations
  /// when the toggle is on in Settings.
  final String? secondaryName;
  final double price;
  final bool hasVariants;
  final bool isVeg;
  final bool isAvailable;
  final int inCartQuantity;
  final VoidCallback onTap;
  /// Optional font family for the item name + secondary name. Defaults
  /// to the app's body font (Poppins). Wired up by the billing screen
  /// to honour the user's Menu Font choice from Settings → Menu.
  final String? fontFamily;
  /// Optional font weight override. If null, uses 700 for the name.
  final FontWeight? nameWeight;

  const MenuItemCard({
    super.key,
    required this.name,
    this.secondaryName,
    required this.price,
    required this.hasVariants,
    required this.isVeg,
    this.isAvailable = true,
    this.inCartQuantity = 0,
    required this.onTap,
    this.fontFamily,
    this.nameWeight,
  });

  @override
  State<MenuItemCard> createState() => _MenuItemCardState();
}

class _MenuItemCardState extends State<MenuItemCard> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final vegDotColor = widget.isVeg ? AppColors.success : AppColors.brandDark;
    final available = widget.isAvailable;
    final inCart = widget.inCartQuantity > 0;

    return MouseRegion(
      cursor: available ? SystemMouseCursors.click : SystemMouseCursors.forbidden,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: available ? widget.onTap : null,
        onTapDown: available ? (_) => setState(() => _pressed = true) : null,
        onTapUp: available ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: available ? () => setState(() => _pressed = false) : null,
        child: AnimatedScale(
          scale: _pressed ? 0.97 : 1.0,
          duration: const Duration(milliseconds: 90),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: available
                  ? (_hover ? AppColors.surface : AppColors.surfaceAlt)
                  : const Color(0xFFF2F2F4),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _hover
                    ? AppColors.primary.withValues(alpha: 0.55)
                    : (inCart
                        ? AppColors.primary.withValues(alpha: 0.45)
                        : const Color(0xFFE3E5EA)),
                width: _hover ? 1.4 : (inCart ? 1.2 : 0.8),
              ),
              boxShadow: [
                BoxShadow(
                  color: _hover
                      ? AppColors.primary.withValues(alpha: 0.18)
                      : Colors.black.withValues(alpha: 0.04),
                  blurRadius: _hover ? 10 : 4,
                  offset: Offset(0, _hover ? 3 : 1),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                Row(
                  children: [
                    // Left: veg/non-veg dot + colored accent rail
                    Container(
                      width: 5,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [vegDotColor, vegDotColor.withValues(alpha: 0.7)],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                    ),
                    // Veg/non-veg indicator
                    Padding(
                      padding: const EdgeInsets.only(left: 9, right: 4),
                      child: Container(
                        width: 18,
                        height: 18,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          border: Border.all(color: vegDotColor, width: 1.8),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: vegDotColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                    // Item name + variant hint
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                widget.name,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: widget.nameWeight ?? FontWeight.w700,
                                  color: available
                                      ? AppColors.textPrimary
                                      : AppColors.textTertiary,
                                  height: 1.15,
                                  // Honour the user's Menu Font choice
                                  // (null = app default body font).
                                  fontFamily: widget.fontFamily,
                                  decoration: available
                                      ? TextDecoration.none
                                      : TextDecoration.lineThrough,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            // Translated name (Gujarati / Hindi) under the
                            // English name. Only rendered when a non-empty
                            // secondaryName is passed in — i.e. when the
                            // toggle is on AND the item has a translation.
                            if (widget.secondaryName != null && widget.secondaryName!.isNotEmpty) ...[
                              const SizedBox(height: 1),
                              Text(
                                widget.secondaryName!,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w500,
                                  color: available
                                      ? AppColors.textTertiary
                                      : AppColors.textDisabled,
                                  height: 1.1,
                                  fontFamily: widget.fontFamily,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                            if (widget.hasVariants) ...[
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: AppColors.warningLight,
                                      borderRadius: BorderRadius.circular(3),
                                      border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.tune_rounded, size: 8, color: AppColors.warning),
                                        const SizedBox(width: 2),
                                        Text(
                                          'VAR',
                                          style: TextStyle(
                                            fontSize: 8,
                                            fontWeight: FontWeight.w900,
                                            color: AppColors.warning,
                                            letterSpacing: 0.4,
                                            fontFamily: widget.fontFamily,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    // Price (right-aligned)
                    Padding(
                      padding: const EdgeInsets.only(left: 4, right: 10),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 1),
                                child: RupeeIcon(
                                  size: 11,
                                  color: available
                                      ? AppColors.success.withValues(alpha: 0.8)
                                      : AppColors.textTertiary,
                                ),
                              ),
                              Text(
                                widget.price.toStringAsFixed(0),
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  color: available
                                      ? AppColors.success
                                      : AppColors.textTertiary,
                                  height: 1.0,
                                  letterSpacing: -0.3,
                                ),
                              ),
                            ],
                          ),
                          if (available) ...[
                            const SizedBox(height: 3),
                            // Tiny + icon hint when hovered
                            AnimatedOpacity(
                              duration: const Duration(milliseconds: 120),
                              opacity: _hover ? 1.0 : 0.0,
                              child: Container(
                                width: 18,
                                height: 18,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: AppColors.primary,
                                  borderRadius: BorderRadius.circular(9),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.primary.withValues(alpha: 0.4),
                                      blurRadius: 4,
                                      offset: const Offset(0, 1),
                                    ),
                                  ],
                                ),
                                child: const Icon(Icons.add_rounded, size: 13, color: Colors.white),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                // "In cart" quantity pill in top-right corner
                if (inCart)
                  Positioned(
                    top: 4,
                    right: 6,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 22, minHeight: 18),
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [AppColors.brandDark, AppColors.brandDarker],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.brandDark.withValues(alpha: 0.45),
                            blurRadius: 5,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Center(
                        child: Text(
                          '×${widget.inCartQuantity}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            height: 1.0,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                    ),
                  ),
                // Unavailable overlay
                if (!available)
                  Positioned.fill(
                    child: Container(
                      color: Colors.white.withValues(alpha: 0.45),
                      alignment: Alignment.center,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.textSecondary,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          'OUT',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
