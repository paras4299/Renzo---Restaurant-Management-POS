import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../models/table_model.dart';
import '../theme/design_system.dart';

class TableCard extends StatefulWidget {
  final TableItem table;
  final VoidCallback? onTap;
  final VoidCallback? onViewOrder;
  final VoidCallback? onPrintBill;
  final VoidCallback? onSettle;
  final double size;

  const TableCard({super.key, required this.table, this.onTap, this.onViewOrder, this.onPrintBill, this.onSettle, this.size = 95});

  @override
  State<TableCard> createState() => _TableCardState();
}

class _TableCardState extends State<TableCard> {
  bool _isHovered = false;

  // Premium status palette — Petpooja-style flat colors.
  //
  // BUGFIX: 'running' and 'runningKOT' both render as YELLOW now.
  // Previously 'running' was infoLight (light blue) and 'runningKOT'
  // was light yellow — the cashier saw a confusing colour swap every
  // time the captain / POS toggled between states. Both labels
  // ("RUNNING" / "KOT") still differ so the data layer can tell them
  // apart for filtering, but the visual is now uniform.
  ({Color bg, Color border, Color text, String label}) _palette() {
    switch (widget.table.status) {
      case TableStatus.blank:
        return (bg: const Color(0xFFE6E6E6), border: const Color(0xFFD0D5DD), text: AppColors.textPrimary, label: 'EMPTY');
      case TableStatus.running:
        return (bg: const Color(0xFFFFF59D), border: const Color(0xFFFBC02D), text: const Color(0xFF5D4037), label: 'RUNNING');
      case TableStatus.runningKOT:
        return (bg: const Color(0xFFFFF59D), border: const Color(0xFFFBC02D), text: const Color(0xFF5D4037), label: 'KOT');
      case TableStatus.printed:
        return (bg: AppColors.successLight, border: AppColors.success, text: AppColors.successDark, label: 'BILLED');
      case TableStatus.paid:
        return (bg: AppColors.border, border: const Color(0xFF9E9E9E), text: const Color(0xFF424242), label: 'PAID');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool hasOrder = widget.table.status != TableStatus.blank;
    return hasOrder ? _buildActiveCard() : _buildBlankCard();
  }

  Widget _buildBlankCard() {
    final double s = widget.size;
    final double scale = s / 95;
    return SizedBox(
      width: s, height: s + 12,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: MouseRegion(
          onEnter: (_) => setState(() => _isHovered = true),
          onExit: (_) => setState(() => _isHovered = false),
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              width: s, height: s,
              child: CustomPaint(
                painter: _DashedBorderPainter(
                  color: _isHovered ? AppColors.primary : const Color(0xFFD0D5DD),
                  radius: 16,
                  strokeWidth: 1.5,
                  dashWidth: 4,
                  dashSpace: 3,
                ),
                child: Container(
                  margin: const EdgeInsets.all(1.5),
                  decoration: BoxDecoration(
                    color: _isHovered ? AppColors.primaryLight : const Color(0xFFF0F1F3),
                    borderRadius: BorderRadius.circular(15),
                    boxShadow: [
                      BoxShadow(
                        color: _isHovered ? AppColors.primary.withValues(alpha: 0.18) : Colors.black.withValues(alpha: 0.03),
                        blurRadius: _isHovered ? 14 : 4,
                        offset: Offset(0, _isHovered ? 5 : 2),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Text(
                      widget.table.label,
                      style: TextStyle(
                        fontSize: 15 * scale,
                        fontWeight: FontWeight.w600,
                        color: _isHovered ? AppColors.primary : AppColors.textPrimary,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActiveCard() {
    final p = _palette();
    final double s = widget.size;
    final double scale = s / 95;
    return SizedBox(
      width: s,
      height: s + 12, // card + 12 for overlapping icons
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          // Main table card
          MouseRegion(
            onEnter: (_) => setState(() => _isHovered = true),
            onExit: (_) => setState(() => _isHovered = false),
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: widget.onTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                width: s, height: s,
                child: CustomPaint(
                  painter: _DashedBorderPainter(
                    color: p.border,
                    radius: 16,
                    strokeWidth: 1.5,
                    dashWidth: 4,
                    dashSpace: 3,
                  ),
                  child: Container(
                    margin: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: p.bg,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: _isHovered ? p.border.withValues(alpha: 0.25) : Colors.black.withValues(alpha: 0.04),
                          blurRadius: _isHovered ? 14 : 4,
                          offset: Offset(0, _isHovered ? 5 : 2),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(6, 8 * scale, 6, 20 * scale),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          // Minutes elapsed
                          Text(
                            '${widget.table.liveMinutes} Min',
                            style: TextStyle(
                              fontSize: 13 * scale,
                              fontWeight: FontWeight.w600,
                              color: p.text.withValues(alpha: 0.8),
                            ),
                          ),
                          // Table label - smaller, less bold
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              widget.table.label,
                              style: TextStyle(
                                fontSize: 14 * scale,
                                fontWeight: FontWeight.w600,
                                color: p.text,
                                letterSpacing: 0.3,
                                height: 1,
                              ),
                            ),
                          ),
                          // Amount - bigger
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: RupeeAmount(
                              amount: widget.table.amount.toStringAsFixed(2),
                              fontSize: 16 * scale,
                              fontWeight: FontWeight.w800,
                              color: p.text,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Overlapping action buttons at bottom
          Positioned(
            bottom: 0,
            child: widget.table.status == TableStatus.printed
                ? MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: InkWell(
                      onTap: widget.onSettle,
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF10B981), Color(0xFF059669)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF059669).withValues(alpha: 0.35),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.check_circle_outline, color: Colors.white, size: 12),
                            SizedBox(width: 4),
                            Text('Settle', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.4)),
                          ],
                        ),
                      ),
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildIconBtn(Icons.print_outlined, widget.onPrintBill, 'Print Bill', scale),
                      SizedBox(width: 6 * scale),
                      _buildIconBtn(Icons.visibility_outlined, widget.onViewOrder, 'View Order', scale),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildIconBtn(IconData icon, VoidCallback? onTap, String tooltip, [double scale = 1.0]) {
    final double btn = (34 * scale).clamp(34.0, 44.0);
    return Tooltip(
      message: tooltip,
      textStyle: const TextStyle(color: Colors.white, fontSize: 11),
      decoration: BoxDecoration(color: AppColors.darkBg, borderRadius: BorderRadius.circular(6)),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: btn, height: btn,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.textPrimary, width: 1.2),
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.10), blurRadius: 8, offset: const Offset(0, 2)),
              ],
            ),
            child: Icon(icon, size: (18 * scale).clamp(18.0, 24.0), color: AppColors.textPrimary),
          ),
        ),
      ),
    );
  }
}


class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double radius;
  final double strokeWidth;
  final double dashWidth;
  final double dashSpace;

  _DashedBorderPainter({
    required this.color,
    this.radius = 12,
    this.strokeWidth = 1.5,
    this.dashWidth = 5,
    this.dashSpace = 4,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, size.width, size.height),
        Radius.circular(radius),
      ));

    final dashPath = Path();

    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final end = distance + dashWidth;
        dashPath.addPath(
          metric.extractPath(distance, end > metric.length ? metric.length : end),
          ui.Offset.zero,
        );
        distance += dashWidth + dashSpace;
      }
    }

    canvas.drawPath(dashPath, paint);
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth;
}
