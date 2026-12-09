/// Renzo POS Design System
/// A unified token-based design system for the entire app.
/// All colors, spacing, typography, radius, elevation, and motion live here.
library;

import 'package:flutter/material.dart';

/// ────────────────────────────────────────────────────────────
/// COLOR PALETTE
/// Semantic color tokens. Use these — never hardcode hex in screens.
/// ────────────────────────────────────────────────────────────
class AppColors {
  AppColors._();

  // ── Brand ──
  static const brand = Color(0xFFE53935);
  static const brandDark = Color(0xFFC62828);
  static const brandDarker = Color(0xFFB71C1C);
  static const brandLight = Color(0xFFFFEBEE);
  static const brandLighter = Color(0xFFFFF5F5);

  // Aliases for legacy code that used "primary" naming
  static const primary = brand;
  static const primaryDark = brandDark;
  static const primaryLight = brandLight;

  // ── Neutrals ──
  static const ink = Color(0xFF0F1116);
  static const textPrimary = Color(0xFF1A1D26);
  static const textSecondary = Color(0xFF5A5F72);
  static const textTertiary = Color(0xFF9CA3B4);
  static const textDisabled = Color(0xFFCDD1DC);
  static const textInverse = Color(0xFFFFFFFF);

  // ── Surfaces ──
  static const bg = Color(0xFFF6F7FB);
  static const bgAlt = Color(0xFFEEF0F6);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceAlt = Color(0xFFFAFBFD);
  static const surfaceHover = Color(0xFFF3F4F8);
  static const overlay = Color(0x99000000);

  // ── Borders ──
  static const border = Color(0xFFE5E8EF);
  static const borderLight = Color(0xFFEEF0F5);
  static const borderStrong = Color(0xFFD3D7E0);
  static const divider = Color(0xFFEDEFF5);

  // ── Status: Success ──
  static const success = Color(0xFF2E7D32);
  static const successDark = Color(0xFF1B5E20);
  static const successLight = Color(0xFFE8F5E9);
  static const successLighter = Color(0xFFF1F8F3);

  // ── Status: Warning ──
  static const warning = Color(0xFFEF6C00);
  static const warningDark = Color(0xFFE65100);
  static const warningLight = Color(0xFFFFF3E0);
  static const warningLighter = Color(0xFFFFF8E1);

  // ── Status: Error ──
  static const error = Color(0xFFD32F2F);
  static const errorDark = Color(0xFFB71C1C);
  static const errorLight = Color(0xFFFFEBEE);
  static const errorLighter = Color(0xFFFFF5F5);

  // ── Status: Info ──
  static const info = Color(0xFF1565C0);
  static const infoDark = Color(0xFF0D47A1);
  static const infoLight = Color(0xFFE3F2FD);
  static const infoLighter = Color(0xFFF0F7FF);

  // ── Status: Accent (Purple) ──
  static const purple = Color(0xFF7B1FA2);
  static const purpleDark = Color(0xFF4A148C);
  static const purpleLight = Color(0xFFF3E5F5);
  static const purpleLighter = Color(0xFFF8EBFC);

  // ── Status: Teal ──
  static const teal = Color(0xFF00897B);
  static const tealLight = Color(0xFFE0F2F1);

  // ── Status: Pink ──
  static const pink = Color(0xFFD81B60);
  static const pinkLight = Color(0xFFFCE4EC);

  // ── Order type colors ──
  static const dineIn = Color(0xFF1565C0);
  static const delivery = Color(0xFFEF6C00);
  static const pickup = Color(0xFF6A1B9A);
  static const parcel = Color(0xFFD81B60);

  // ── Table status colors ──
  static const tableBlank = Color(0xFF2E7D32);
  static const tableRunning = Color(0xFFF9A825);
  static const tableKOT = Color(0xFFE65100);
  static const tablePrinted = Color(0xFF1976D2);
  static const tableBilled = Color(0xFF7B1FA2);
  static const tablePaid = Color(0xFF2E7D32);

  // ── Dark surfaces (sidebar, navbar dark variants) ──
  static const darkBg = Color(0xFF1A1D26);
  static const darkSurface = Color(0xFF252836);
  static const darkSurfaceAlt = Color(0xFF2A2D3E);
  static const darkBorder = Color(0xFF353849);
  static const darkHover = Color(0xFF353849);

  // ── Gradients (reusable) ──
  static const brandGradient = [Color(0xFFFF5252), Color(0xFFD32F2F)];
  static const brandGradientVertical = [Color(0xFFE53935), Color(0xFFB71C1C)];
  static const darkGradient = [Color(0xFF252836), Color(0xFF1A1D26)];
  static const infoGradient = [Color(0xFF42A5F5), Color(0xFF1565C0)];
  static const successGradient = [Color(0xFF66BB6A), Color(0xFF2E7D32)];
  static const warningGradient = [Color(0xFFFFA726), Color(0xFFEF6C00)];
  static const purpleGradient = [Color(0xFFAB47BC), Color(0xFF6A1B9A)];
  static const tealGradient = [Color(0xFF26A69A), Color(0xFF00695C)];

  // ── Get color for table status ──
  static Color tableStatus(String status) {
    switch (status) {
      case 'running':
        return tableRunning;
      case 'runningKOT':
        return tableKOT;
      case 'printed':
        return tablePrinted;
      case 'billed':
        return tableBilled;
      case 'paid':
        return tablePaid;
      default:
        return tableBlank;
    }
  }

  // ── Get color for order type ──
  static Color orderType(String type) {
    switch (type) {
      case 'delivery':
        return delivery;
      case 'pickup':
        return pickup;
      case 'parcel':
        return parcel;
      default:
        return dineIn;
    }
  }
}

/// ────────────────────────────────────────────────────────────
/// SPACING — 4px base scale
/// Use these — never hardcode EdgeInsets values.
/// ────────────────────────────────────────────────────────────
class AppSpacing {
  AppSpacing._();
  static const xxs = 2.0;
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const xxxl = 32.0;
  static const huge = 40.0;
  static const huge2 = 48.0;
  static const huge3 = 64.0;
}

/// ────────────────────────────────────────────────────────────
/// BORDER RADIUS
/// ────────────────────────────────────────────────────────────
class AppRadius {
  AppRadius._();
  static const xs = 4.0;
  static const sm = 6.0;
  static const md = 8.0;
  static const lg = 10.0;
  static const xl = 12.0;
  static const xxl = 14.0;
  static const xxxl = 16.0;
  static const huge = 20.0;
  static const massive = 28.0;
  static const full = 999.0;
}

/// ────────────────────────────────────────────────────────────
/// ELEVATION / SHADOWS
/// ────────────────────────────────────────────────────────────
class AppShadows {
  AppShadows._();
  static const none = <BoxShadow>[];

  static const xs = [BoxShadow(color: Color(0x06000000), blurRadius: 2, offset: Offset(0, 1))];
  static const sm = [BoxShadow(color: Color(0x08000000), blurRadius: 4, offset: Offset(0, 1))];
  static const md = [BoxShadow(color: Color(0x0A000000), blurRadius: 8, offset: Offset(0, 2))];
  static const lg = [BoxShadow(color: Color(0x0D000000), blurRadius: 16, offset: Offset(0, 4))];
  static const xl = [BoxShadow(color: Color(0x12000000), blurRadius: 24, offset: Offset(0, 8))];
  static const xxl = [BoxShadow(color: Color(0x18000000), blurRadius: 32, offset: Offset(0, 12))];

  static List<BoxShadow> colored(Color color, {double blur = 12, double dy = 4, double alpha = 0.32}) {
    return [BoxShadow(color: color.withValues(alpha: alpha), blurRadius: blur, offset: Offset(0, dy))];
  }

  static List<BoxShadow> focus(Color color) {
    return [BoxShadow(color: color.withValues(alpha: 0.18), blurRadius: 0, offset: Offset(0, 0))];
  }
}

/// ────────────────────────────────────────────────────────────
/// TYPOGRAPHY
/// Use these — never inline font sizes/weights in screens.
/// ────────────────────────────────────────────────────────────
class AppTypography {
  AppTypography._();

  // ── Display / Hero (for big stat numbers, KPI cards) ──
  static const display = TextStyle(
    fontSize: 32,
    fontWeight: FontWeight.w900,
    height: 1.0,
    letterSpacing: -0.8,
    color: AppColors.textPrimary,
  );
  static const displayLg = TextStyle(
    fontSize: 40,
    fontWeight: FontWeight.w900,
    height: 1.0,
    letterSpacing: -1.0,
    color: AppColors.textPrimary,
  );

  // ── Headings ──
  static const h1 = TextStyle(fontSize: 24, fontWeight: FontWeight.w800, height: 1.2, color: AppColors.textPrimary);
  static const h2 = TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.2, color: AppColors.textPrimary);
  static const h3 = TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.2, color: AppColors.textPrimary);
  static const h4 = TextStyle(fontSize: 15, fontWeight: FontWeight.w800, height: 1.3, color: AppColors.textPrimary);
  static const h5 = TextStyle(fontSize: 13, fontWeight: FontWeight.w800, height: 1.3, color: AppColors.textPrimary, letterSpacing: 0.2);

  // ── Body ──
  static const bodyLg = TextStyle(fontSize: 15, fontWeight: FontWeight.w500, height: 1.5, color: AppColors.textPrimary);
  static const body = TextStyle(fontSize: 14, fontWeight: FontWeight.w500, height: 1.5, color: AppColors.textPrimary);
  static const bodySm = TextStyle(fontSize: 13, fontWeight: FontWeight.w500, height: 1.4, color: AppColors.textPrimary);
  static const bodyXs = TextStyle(fontSize: 12, fontWeight: FontWeight.w500, height: 1.4, color: AppColors.textPrimary);

  // ── Secondary body (gray) ──
  static const bodyLgSecondary = TextStyle(fontSize: 15, fontWeight: FontWeight.w500, height: 1.5, color: AppColors.textSecondary);
  static const bodySecondary = TextStyle(fontSize: 14, fontWeight: FontWeight.w500, height: 1.5, color: AppColors.textSecondary);
  static const bodySmSecondary = TextStyle(fontSize: 13, fontWeight: FontWeight.w500, height: 1.4, color: AppColors.textSecondary);

  // ── Labels / Caption ──
  static const label = TextStyle(fontSize: 12, fontWeight: FontWeight.w700, height: 1.2, color: AppColors.textSecondary, letterSpacing: 0.3);
  static const labelSm = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, height: 1.2, color: AppColors.textSecondary, letterSpacing: 0.4);
  static const labelXs = TextStyle(fontSize: 10, fontWeight: FontWeight.w900, height: 1.2, color: AppColors.textSecondary, letterSpacing: 0.6);

  // ── Buttons ──
  static const buttonLg = TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textInverse, letterSpacing: 0.2);
  static const button = TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textInverse, letterSpacing: 0.2);
  static const buttonSm = TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textInverse, letterSpacing: 0.2);
  static const buttonXs = TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textInverse, letterSpacing: 0.3);

  // ── Code / Mono (for IDs, prices) ──
  static const mono = TextStyle(fontSize: 13, fontWeight: FontWeight.w700, fontFamily: 'monospace', color: AppColors.textPrimary);

  // ── Section labels (uppercase, tiny) ──
  static const overline = TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: AppColors.textTertiary, letterSpacing: 1.2, height: 1.0);
}

// ────────────────────────────────────────────────────────────
// RUPEE AMOUNT HELPER
// ────────────────────────────────────────────────────────────
// BUGFIX: the unicode `₹` (U+20B9) was rendering as `?` on Windows
// because the bundled monospace font (Cascadia Mono) doesn't have the
// rupee glyph in bold. Using `Icons.currency_rupee` (a real Material
// icon) works in every font / weight / DPI.
class RupeeAmount extends StatelessWidget {
  final String amount;
  final double fontSize;
  final FontWeight fontWeight;
  final Color color;
  final TextAlign textAlign;
  final double iconGap;
  /// Optional text to render before the rupee icon (e.g. `'+ '`, `'- '`,
  /// `'Paid '`). Renders in the same color/size/weight as the digits.
  final String prefix;
  /// Optional text to render after the amount (e.g. `' per person'`).
  final String suffix;

  const RupeeAmount({
    super.key,
    required this.amount,
    this.fontSize = 13,
    this.fontWeight = FontWeight.w700,
    this.color = AppColors.textPrimary,
    this.textAlign = TextAlign.left,
    this.iconGap = 2,
    this.prefix = '',
    this.suffix = '',
  });

  @override
  Widget build(BuildContext context) {
    // Icon size is matched to the text x-height (about 0.95 of font size)
    // so the rupee sits flush with the digits and doesn't look too big.
    final iconSize = fontSize * 0.95;
    final textStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: 1.0,
    );
    final children = <Widget>[
      if (prefix.isNotEmpty) Text(prefix, style: textStyle),
      Icon(Icons.currency_rupee, size: iconSize, color: color),
      Text(amount, style: textStyle),
      if (suffix.isNotEmpty) Text(suffix, style: textStyle),
    ];
    return textAlign == TextAlign.right
        ? Row(mainAxisSize: MainAxisSize.min, children: [
            const Spacer(),
            ...children,
          ])
        : Row(mainAxisSize: MainAxisSize.min, children: children);
  }
}

/// Standalone rupee icon — matches the height of the adjacent digits
/// in a RupeeAmount. Use this when the number is rendered in a custom
/// way (e.g. inside an existing Row with custom positioning) and you
/// only need the icon part.
class RupeeIcon extends StatelessWidget {
  final double size;
  final Color color;
  final EdgeInsetsGeometry padding;

  const RupeeIcon({
    super.key,
    this.size = 14,
    this.color = AppColors.textPrimary,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Icon(Icons.currency_rupee, size: size, color: color),
    );
  }
}

/// ────────────────────────────────────────────────────────────
/// MOTION / ANIMATION
/// ────────────────────────────────────────────────────────────
class AppMotion {
  AppMotion._();
  static const fast = Duration(milliseconds: 120);
  static const normal = Duration(milliseconds: 200);
  static const slow = Duration(milliseconds: 280);
  static const slower = Duration(milliseconds: 400);

  static const easeOut = Curves.easeOutCubic;
  static const easeIn = Curves.easeInCubic;
  static const easeInOut = Curves.easeInOutCubic;
  static const emphasized = Curves.easeOutBack;
}

/// ────────────────────────────────────────────────────────────
/// ICON SIZES
/// ────────────────────────────────────────────────────────────
class AppIconSize {
  AppIconSize._();
  static const xs = 12.0;
  static const sm = 14.0;
  static const md = 16.0;
  static const lg = 18.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const huge = 32.0;
  static const huge2 = 48.0;
  static const huge3 = 64.0;
}
