import 'package:flutter/material.dart';

/// Renzo POS Design System - Premium Enterprise Theme
class AppColors {
  // Primary
  static const primary = Color(0xFFE53935);
  static const primaryDark = Color(0xFFC62828);
  static const primaryLight = Color(0xFFFFEBEE);

  // Neutral
  static const bg = Color(0xFFF8F9FC);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceAlt = Color(0xFFF3F4F8);
  static const border = Color(0xFFE8EAF0);
  static const borderLight = Color(0xFFF0F1F5);
  static const divider = Color(0xFFEEEFF3);

  // Text
  static const textPrimary = Color(0xFF1A1D26);
  static const textSecondary = Color(0xFF5A5F72);
  static const textTertiary = Color(0xFF9CA3B4);
  static const textDisabled = Color(0xFFCDD1DC);

  // Status
  static const success = Color(0xFF2E7D32);
  static const successLight = Color(0xFFE8F5E9);
  static const warning = Color(0xFFFF8F00);
  static const warningLight = Color(0xFFFFF8E1);
  static const error = Color(0xFFD32F2F);
  static const errorLight = Color(0xFFFFEBEE);
  static const info = Color(0xFF1565C0);
  static const infoLight = Color(0xFFE3F2FD);

  // Dark surfaces
  static const darkBg = Color(0xFF1A1D26);
  static const darkSurface = Color(0xFF252836);
  static const darkBorder = Color(0xFF353849);

  // Sidebar
  static const sidebarBg = Color(0xFF1E2130);
  static const sidebarHover = Color(0xFF2A2D3E);
  static const sidebarActive = Color(0xFF353849);
}

class AppShadows {
  static const sm = [BoxShadow(color: Color(0x08000000), blurRadius: 4, offset: Offset(0, 1))];
  static const md = [BoxShadow(color: Color(0x0D000000), blurRadius: 8, offset: Offset(0, 2))];
  static const lg = [BoxShadow(color: Color(0x12000000), blurRadius: 16, offset: Offset(0, 4))];
  static const xl = [BoxShadow(color: Color(0x1A000000), blurRadius: 24, offset: Offset(0, 8))];
  static const colored = [BoxShadow(color: Color(0x20E53935), blurRadius: 12, offset: Offset(0, 4))];
}

class AppRadius {
  static const xs = 4.0;
  static const sm = 6.0;
  static const md = 8.0;
  static const lg = 12.0;
  static const xl = 16.0;
  static const xxl = 20.0;
  static const full = 100.0;
}

class AppSpacing {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const xxxl = 32.0;
}

ThemeData buildAppTheme() {
  return ThemeData(
    useMaterial3: false,
    primarySwatch: Colors.red,
    primaryColor: AppColors.primary,
    scaffoldBackgroundColor: AppColors.bg,
    fontFamily: 'Roboto',
    fontFamilyFallback: const ['Segoe UI', 'Arial', 'sans-serif'],
    dividerColor: AppColors.divider,
    cardTheme: CardThemeData(
      color: AppColors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg), side: const BorderSide(color: AppColors.border)),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.textSecondary,
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surfaceAlt,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: const BorderSide(color: AppColors.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: const BorderSide(color: AppColors.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: const BorderSide(color: AppColors.primary, width: 1.5)),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      hintStyle: const TextStyle(color: AppColors.textTertiary, fontSize: 13),
      labelStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.xl)),
      elevation: 8,
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(8))),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? AppColors.success : Colors.white),
      trackColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? AppColors.successLight : const Color(0xFFE0E0E0)),
    ),
  );
}
