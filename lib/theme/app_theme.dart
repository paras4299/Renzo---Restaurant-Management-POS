import 'package:flutter/material.dart';
import 'design_system.dart' as ds;

/// Legacy aliases — old code imports `app_theme.dart` and uses AppColors,
/// AppShadows, AppRadius, AppSpacing. New code should use `design_system.dart`
/// directly. These re-exports keep existing screens compiling.
class AppColors {
  static const brand = ds.AppColors.brand;
  static const primary = ds.AppColors.brand;
  static const primaryDark = ds.AppColors.brandDark;
  static const primaryLight = ds.AppColors.brandLight;
  static const bg = ds.AppColors.bg;
  static const surface = ds.AppColors.surface;
  static const surfaceAlt = ds.AppColors.surfaceAlt;
  static const border = ds.AppColors.border;
  static const borderLight = ds.AppColors.borderLight;
  static const divider = ds.AppColors.divider;
  static const textPrimary = ds.AppColors.textPrimary;
  static const textSecondary = ds.AppColors.textSecondary;
  static const textTertiary = ds.AppColors.textTertiary;
  static const textDisabled = ds.AppColors.textDisabled;
  static const success = ds.AppColors.success;
  static const successLight = ds.AppColors.successLight;
  static const warning = ds.AppColors.warning;
  static const warningLight = ds.AppColors.warningLight;
  static const error = ds.AppColors.error;
  static const errorLight = ds.AppColors.errorLight;
  static const info = ds.AppColors.info;
  static const infoLight = ds.AppColors.infoLight;
  static const darkBg = ds.AppColors.darkBg;
  static const darkSurface = ds.AppColors.darkSurface;
  static const darkBorder = ds.AppColors.darkBorder;
  static const sidebarBg = ds.AppColors.darkSurface;
  static const sidebarHover = ds.AppColors.darkHover;
  static const sidebarActive = ds.AppColors.darkBorder;
}

class AppShadows {
  static const sm = ds.AppShadows.sm;
  static const md = ds.AppShadows.md;
  static const lg = ds.AppShadows.lg;
  static const xl = ds.AppShadows.xl;
  static const colored = ds.AppShadows.colored;
}

class AppRadius {
  static const xs = ds.AppRadius.xs;
  static const sm = ds.AppRadius.sm;
  static const md = ds.AppRadius.md;
  static const lg = ds.AppRadius.lg;
  static const xl = ds.AppRadius.xl;
  static const xxl = ds.AppRadius.xxl;
  static const full = ds.AppRadius.full;
}

class AppSpacing {
  static const xs = ds.AppSpacing.xs;
  static const sm = ds.AppSpacing.sm;
  static const md = ds.AppSpacing.md;
  static const lg = ds.AppSpacing.lg;
  static const xl = ds.AppSpacing.xl;
  static const xxl = ds.AppSpacing.xxl;
  static const xxxl = ds.AppSpacing.xxxl;
}

/// Build the global app ThemeData using design system tokens.
ThemeData buildAppTheme() {
  return ThemeData(
    useMaterial3: false,
    primarySwatch: Colors.red,
    primaryColor: AppColors.brand,
    scaffoldBackgroundColor: AppColors.bg,
    fontFamily: 'Roboto',
    fontFamilyFallback: const ['Segoe UI', 'Arial', 'sans-serif'],
    dividerColor: AppColors.divider,
    cardTheme: CardThemeData(
      color: AppColors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.xl), side: const BorderSide(color: AppColors.border)),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.brand,
        foregroundColor: Colors.white,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.textSecondary,
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surfaceAlt,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: const BorderSide(color: AppColors.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: const BorderSide(color: AppColors.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: const BorderSide(color: AppColors.brand, width: 1.5)),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      hintStyle: const TextStyle(color: AppColors.textTertiary, fontSize: 13),
      labelStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ds.AppRadius.huge)),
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
