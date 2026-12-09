import 'package:flutter/material.dart';
import '../theme/design_system.dart';

/// ────────────────────────────────────────────────────────────
/// DSButton — Standardized button with variants, sizes, states
/// ────────────────────────────────────────────────────────────
enum DSButtonVariant { primary, secondary, ghost, danger, success, outline }
enum DSButtonSize { xs, sm, md, lg, xl }

class DSButton extends StatefulWidget {
  final String? label;
  final Widget? child;
  final IconData? icon;
  final IconData? trailingIcon;
  final DSButtonVariant variant;
  final DSButtonSize size;
  final VoidCallback? onPressed;
  final bool loading;
  final bool block;
  final bool rounded;
  final Gradient? gradient;
  final Color? customColor;

  const DSButton({
    super.key,
    this.label,
    this.child,
    this.icon,
    this.trailingIcon,
    this.variant = DSButtonVariant.primary,
    this.size = DSButtonSize.md,
    this.onPressed,
    this.loading = false,
    this.block = false,
    this.rounded = false,
    this.gradient,
    this.customColor,
  });

  @override
  State<DSButton> createState() => _DSButtonState();
}

class _DSButtonState extends State<DSButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final disabled = widget.onPressed == null || widget.loading;
    final color = widget.customColor ?? _getBgColor();
    final fg = _getFgColor();
    final padding = _getPadding();
    final iconSize = _getIconSize();
    final fontSize = _getFontSize();

    final gradient = widget.gradient ?? (widget.variant == DSButtonVariant.primary ? const LinearGradient(colors: AppColors.brandGradient, begin: Alignment.topLeft, end: Alignment.bottomRight) : null);

    final borderRadius = widget.rounded ? BorderRadius.circular(AppRadius.full) : BorderRadius.circular(AppRadius.md);

    Widget content = AnimatedContainer(
      duration: AppMotion.fast,
      curve: AppMotion.easeOut,
      width: widget.block ? double.infinity : null,
      padding: padding,
      decoration: BoxDecoration(
        color: gradient == null ? color : null,
        gradient: gradient,
        borderRadius: borderRadius,
        border: widget.variant == DSButtonVariant.outline || widget.variant == DSButtonVariant.ghost
            ? Border.all(color: _hover && !disabled ? color : (widget.variant == DSButtonVariant.outline ? color.withValues(alpha: 0.4) : Colors.transparent), width: 1.2)
            : null,
        boxShadow: disabled || gradient == null && widget.variant == DSButtonVariant.ghost || widget.variant == DSButtonVariant.outline
            ? AppShadows.none
            : (_hover ? AppShadows.colored(color, blur: 14, dy: 4, alpha: 0.35) : AppShadows.colored(color, blur: 8, dy: 2, alpha: 0.2)),
      ),
      transform: _pressed && !disabled ? (Matrix4.identity()..scale(0.97)) : null,
      transformAlignment: Alignment.center,
      child: Row(
        mainAxisSize: widget.block ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (widget.loading)
            SizedBox(width: iconSize, height: iconSize, child: CircularProgressIndicator(strokeWidth: 2.2, valueColor: AlwaysStoppedAnimation<Color>(fg)))
          else if (widget.icon != null) ...[
            Icon(widget.icon, color: fg, size: iconSize),
            if (widget.label != null) const SizedBox(width: AppSpacing.sm),
          ],
          if (widget.label != null)
            Text(widget.label!, style: TextStyle(color: fg, fontSize: fontSize, fontWeight: FontWeight.w700, letterSpacing: 0.2))
          else if (widget.child != null)
            widget.child!,
          if (widget.trailingIcon != null) ...[
            if (widget.label != null) const SizedBox(width: AppSpacing.sm),
            Icon(widget.trailingIcon, color: fg, size: iconSize),
          ],
        ],
      ),
    );

    return MouseRegion(
      cursor: disabled ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTapDown: disabled ? null : (_) => setState(() => _pressed = true),
        onTapUp: disabled ? null : (_) => setState(() => _pressed = false),
        onTapCancel: disabled ? null : () => setState(() => _pressed = false),
        onTap: disabled ? null : widget.onPressed,
        child: AnimatedOpacity(duration: AppMotion.fast, opacity: disabled ? 0.5 : 1.0, child: content),
      ),
    );
  }

  Color _getBgColor() {
    switch (widget.variant) {
      case DSButtonVariant.primary:
        return AppColors.brand;
      case DSButtonVariant.secondary:
        return AppColors.surface;
      case DSButtonVariant.ghost:
        return Colors.transparent;
      case DSButtonVariant.danger:
        return AppColors.error;
      case DSButtonVariant.success:
        return AppColors.success;
      case DSButtonVariant.outline:
        return AppColors.surface;
    }
  }

  Color _getFgColor() {
    switch (widget.variant) {
      case DSButtonVariant.primary:
      case DSButtonVariant.danger:
      case DSButtonVariant.success:
        return Colors.white;
      case DSButtonVariant.secondary:
      case DSButtonVariant.outline:
        return widget.customColor ?? AppColors.brand;
      case DSButtonVariant.ghost:
        return widget.customColor ?? AppColors.textSecondary;
    }
  }

  EdgeInsets _getPadding() {
    switch (widget.size) {
      case DSButtonSize.xs:
        return const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 4);
      case DSButtonSize.sm:
        return const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm - 2);
      case DSButtonSize.md:
        return const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md - 2);
      case DSButtonSize.lg:
        return const EdgeInsets.symmetric(horizontal: AppSpacing.xl, vertical: AppSpacing.md);
      case DSButtonSize.xl:
        return const EdgeInsets.symmetric(horizontal: AppSpacing.xxl, vertical: AppSpacing.md + 2);
    }
  }

  double _getIconSize() {
    switch (widget.size) {
      case DSButtonSize.xs:
        return AppIconSize.xs;
      case DSButtonSize.sm:
        return AppIconSize.sm;
      case DSButtonSize.md:
        return AppIconSize.md;
      case DSButtonSize.lg:
        return AppIconSize.lg;
      case DSButtonSize.xl:
        return AppIconSize.xl;
    }
  }

  double _getFontSize() {
    switch (widget.size) {
      case DSButtonSize.xs:
        return 11;
      case DSButtonSize.sm:
        return 12;
      case DSButtonSize.md:
        return 13;
      case DSButtonSize.lg:
        return 14;
      case DSButtonSize.xl:
        return 15;
    }
  }
}

/// ────────────────────────────────────────────────────────────
/// DSCard — Standardized card
/// ────────────────────────────────────────────────────────────
enum DSCardVariant { flat, outlined, elevated, filled }

class DSCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final DSCardVariant variant;
  final Color? customColor;
  final Color? customBorderColor;
  final bool hoverable;
  final VoidCallback? onTap;
  final Gradient? gradient;
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;
  final List<BoxShadow>? shadow;

  const DSCard({
    super.key,
    required this.child,
    this.padding,
    this.variant = DSCardVariant.elevated,
    this.customColor,
    this.customBorderColor,
    this.hoverable = false,
    this.onTap,
    this.gradient,
    this.width,
    this.height,
    this.borderRadius,
    this.shadow,
  });

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? BorderRadius.circular(AppRadius.xl);

    final defaultColor = () {
      switch (variant) {
        case DSCardVariant.flat:
          return Colors.transparent;
        case DSCardVariant.filled:
          return AppColors.bgAlt;
        default:
          return AppColors.surface;
      }
    }();

    final defaultBorderColor = customBorderColor ?? (variant == DSCardVariant.outlined ? AppColors.border : Colors.transparent);

    final defaultShadow = shadow ??
        () {
          switch (variant) {
            case DSCardVariant.flat:
            case DSCardVariant.filled:
              return AppShadows.none;
            case DSCardVariant.outlined:
              return AppShadows.xs;
            case DSCardVariant.elevated:
              return AppShadows.sm;
          }
        }();

    Widget content = Container(
      width: width,
      height: height,
      padding: padding ?? const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: customColor ?? defaultColor,
        gradient: gradient,
        borderRadius: radius,
        border: variant == DSCardVariant.outlined || customBorderColor != null ? Border.all(color: defaultBorderColor) : null,
        boxShadow: defaultShadow,
      ),
      child: child,
    );

    if (hoverable) {
      return _HoverableCard(content: content, onTap: onTap);
    }

    if (onTap != null) {
      return Material(color: Colors.transparent, child: InkWell(onTap: onTap, borderRadius: radius, child: content));
    }

    return content;
  }
}

class _HoverableCard extends StatefulWidget {
  final Widget content;
  final VoidCallback? onTap;
  const _HoverableCard({required this.content, this.onTap});
  @override
  State<_HoverableCard> createState() => _HoverableCardState();
}

class _HoverableCardState extends State<_HoverableCard> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: AnimatedContainer(
        duration: AppMotion.normal,
        curve: AppMotion.easeOut,
        transform: _hover ? (Matrix4.identity()..translate(0, -2, 0)) : null,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(AppRadius.xl),
            child: widget.content,
          ),
        ),
      ),
    );
  }
}

/// ────────────────────────────────────────────────────────────
/// DSBadge — Status badge with consistent styling
/// ────────────────────────────────────────────────────────────
enum DSBadgeVariant { solid, subtle, outline }

class DSBadge extends StatelessWidget {
  final String label;
  final Color color;
  final DSBadgeVariant variant;
  final IconData? icon;
  final bool dot;
  final DSButtonSize size;

  const DSBadge({
    super.key,
    required this.label,
    required this.color,
    this.variant = DSBadgeVariant.subtle,
    this.icon,
    this.dot = false,
    this.size = DSButtonSize.sm,
  });

  @override
  Widget build(BuildContext context) {
    final (bg, fg, border) = _getColors();

    final fontSize = size == DSButtonSize.xs ? 9.5 : (size == DSButtonSize.sm ? 10.5 : 12.0);
    final padH = size == DSButtonSize.xs ? 6.0 : 8.0;
    final padV = size == DSButtonSize.xs ? 1.0 : 2.0;
    final iconSize = fontSize + 1.5;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.full),
        border: variant == DSBadgeVariant.outline ? Border.all(color: border, width: 1) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle, boxShadow: [BoxShadow(color: fg.withValues(alpha: 0.4), blurRadius: 3)]),
            ),
            const SizedBox(width: 5),
          ] else if (icon != null) ...[
            Icon(icon, size: iconSize, color: fg),
            const SizedBox(width: 3),
          ],
          Text(label.toUpperCase(), style: TextStyle(color: fg, fontSize: fontSize, fontWeight: FontWeight.w900, letterSpacing: 0.5)),
        ],
      ),
    );
  }

  (Color, Color, Color) _getColors() {
    switch (variant) {
      case DSBadgeVariant.solid:
        return (color, Colors.white, color);
      case DSBadgeVariant.outline:
        return (Colors.transparent, color, color.withValues(alpha: 0.4));
      case DSBadgeVariant.subtle:
        return (color.withValues(alpha: 0.1), color, color.withValues(alpha: 0.3));
    }
  }
}

/// ────────────────────────────────────────────────────────────
/// DSChip — Filter / action chip
/// ────────────────────────────────────────────────────────────
class DSChip extends StatefulWidget {
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback? onTap;
  final Color? color;
  final bool removable;
  final VoidCallback? onRemove;

  const DSChip({
    super.key,
    required this.label,
    this.icon,
    this.selected = false,
    this.onTap,
    this.color,
    this.removable = false,
    this.onRemove,
  });

  @override
  State<DSChip> createState() => _DSChipState();
}

class _DSChipState extends State<DSChip> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.color ?? AppColors.brand;
    final selected = widget.selected;
    final hover = _hover && !selected;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: AppMotion.fast,
        curve: AppMotion.easeOut,
        decoration: BoxDecoration(
          color: selected ? c : (hover ? c.withValues(alpha: 0.08) : AppColors.surface),
          border: Border.all(color: selected ? c : (hover ? c.withValues(alpha: 0.4) : AppColors.border), width: 1.2),
          borderRadius: BorderRadius.circular(AppRadius.full),
          boxShadow: selected ? AppShadows.colored(c, blur: 8, dy: 2, alpha: 0.3) : AppShadows.none,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(AppRadius.full),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.icon != null) ...[
                    Icon(widget.icon, size: AppIconSize.sm, color: selected ? Colors.white : c),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    widget.label,
                    style: TextStyle(
                      color: selected ? Colors.white : c,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                  ),
                  if (widget.removable) ...[
                    const SizedBox(width: 4),
                    GestureDetector(
                      onTap: widget.onRemove,
                      child: Icon(Icons.close_rounded, size: AppIconSize.sm, color: selected ? Colors.white : c),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// ────────────────────────────────────────────────────────────
/// DSInput — Standardized text input
/// ────────────────────────────────────────────────────────────
class DSInput extends StatelessWidget {
  final TextEditingController? controller;
  final String? label;
  final String? hint;
  final String? helper;
  final String? error;
  final IconData? prefixIcon;
  final Widget? suffix;
  final bool obscureText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onSubmitted;
  final bool required;
  final bool autofocus;
  final int? maxLines;
  final bool dense;
  final bool enabled;
  final FocusNode? focusNode;
  final String? Function(String?)? validator;

  const DSInput({
    super.key,
    this.controller,
    this.label,
    this.hint,
    this.helper,
    this.error,
    this.prefixIcon,
    this.suffix,
    this.obscureText = false,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.required = false,
    this.autofocus = false,
    this.maxLines = 1,
    this.dense = false,
    this.enabled = true,
    this.focusNode,
    this.validator,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null) ...[
          Row(
            children: [
              Text(label!, style: AppTypography.label),
              if (required) ...[
                const SizedBox(width: 3),
                const Text('*', style: TextStyle(color: AppColors.error, fontSize: 12, fontWeight: FontWeight.w900)),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.xs + 2),
        ],
        TextField(
          controller: controller,
          focusNode: focusNode,
          obscureText: obscureText,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          onChanged: onChanged,
          onSubmitted: (_) => onSubmitted?.call(),
          autofocus: autofocus,
          maxLines: obscureText ? 1 : maxLines,
          enabled: enabled,
          style: AppTypography.body,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: AppTypography.bodySecondary.copyWith(color: AppColors.textTertiary),
            prefixIcon: prefixIcon != null
                ? Padding(padding: const EdgeInsets.only(left: 12, right: 8), child: Icon(prefixIcon, size: AppIconSize.md, color: AppColors.textTertiary))
                : null,
            prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
            suffixIcon: suffix,
            filled: true,
            fillColor: enabled ? AppColors.surface : AppColors.bgAlt,
            isDense: dense,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: const BorderSide(color: AppColors.border)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: const BorderSide(color: AppColors.border)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: const BorderSide(color: AppColors.brand, width: 1.5)),
            errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: const BorderSide(color: AppColors.error, width: 1.2)),
            focusedErrorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: const BorderSide(color: AppColors.error, width: 1.5)),
            errorText: error,
            errorStyle: const TextStyle(color: AppColors.error, fontSize: 11, fontWeight: FontWeight.w600),
          ),
        ),
        if (helper != null && error == null) ...[
          const SizedBox(height: 4),
          Text(helper!, style: AppTypography.bodyXs.copyWith(color: AppColors.textTertiary)),
        ],
      ],
    );
  }
}

/// ────────────────────────────────────────────────────────────
/// DSSearchBar — Standardized search
/// ────────────────────────────────────────────────────────────
class DSSearchBar extends StatefulWidget {
  final TextEditingController? controller;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onClear;
  final double? width;
  final bool autofocus;

  const DSSearchBar({super.key, this.controller, this.hint, this.onChanged, this.onClear, this.width, this.autofocus = false});

  @override
  State<DSSearchBar> createState() => _DSSearchBarState();
}

class _DSSearchBarState extends State<DSSearchBar> {
  late final TextEditingController _ctrl = widget.controller ?? TextEditingController();
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(() => setState(() => _hasText = _ctrl.text.isNotEmpty));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: widget.width,
      height: 38,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          const SizedBox(width: 12),
          const Icon(Icons.search_rounded, size: AppIconSize.md, color: AppColors.textTertiary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: TextField(
              controller: _ctrl,
              autofocus: widget.autofocus,
              onChanged: (v) => widget.onChanged?.call(v),
              style: AppTypography.body,
              decoration: InputDecoration(
                hintText: widget.hint ?? 'Search…',
                hintStyle: AppTypography.bodySecondary.copyWith(color: AppColors.textTertiary),
                border: InputBorder.none,
                focusedBorder: InputBorder.none,
                enabledBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                isCollapsed: true,
              ),
            ),
          ),
          if (_hasText)
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () {
                  _ctrl.clear();
                  widget.onClear?.call();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(Icons.close_rounded, size: AppIconSize.md, color: AppColors.textTertiary),
                ),
              ),
            ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

/// ────────────────────────────────────────────────────────────
/// DSToast — Standardized toast notification
/// ────────────────────────────────────────────────────────────
enum DSToastType { success, error, warning, info }

class DSToast {
  static void show(BuildContext context, {required String message, DSToastType type = DSToastType.info, IconData? icon, String? actionLabel, VoidCallback? onAction, Duration? duration}) {
    final messenger = ScaffoldMessenger.of(context);
    final colors = _getColors(type);
    final ic = icon ?? _getDefaultIcon(type);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(AppSpacing.lg),
        padding: EdgeInsets.zero,
        duration: duration ?? const Duration(seconds: 3),
        content: Container(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.ink,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            boxShadow: AppShadows.lg,
            border: Border.all(color: colors.accent.withValues(alpha: 0.3), width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(color: colors.accent, borderRadius: BorderRadius.circular(AppRadius.sm)),
                child: Icon(ic, color: Colors.white, size: AppIconSize.md),
              ),
              const SizedBox(width: AppSpacing.md),
              Flexible(child: Text(message, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600))),
              if (actionLabel != null) ...[
                const SizedBox(width: AppSpacing.md),
                TextButton(
                  onPressed: () {
                    onAction?.call();
                    messenger.hideCurrentSnackBar();
                  },
                  style: TextButton.styleFrom(foregroundColor: colors.accent, padding: const EdgeInsets.symmetric(horizontal: 8)),
                  child: Text(actionLabel, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12, letterSpacing: 0.4)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static ({Color accent, Color bg}) _getColors(DSToastType type) {
    switch (type) {
      case DSToastType.success:
        return (accent: AppColors.success, bg: AppColors.successLight);
      case DSToastType.error:
        return (accent: AppColors.error, bg: AppColors.errorLight);
      case DSToastType.warning:
        return (accent: AppColors.warning, bg: AppColors.warningLight);
      case DSToastType.info:
        return (accent: AppColors.info, bg: AppColors.infoLight);
    }
  }

  static IconData _getDefaultIcon(DSToastType type) {
    switch (type) {
      case DSToastType.success:
        return Icons.check_circle_rounded;
      case DSToastType.error:
        return Icons.error_rounded;
      case DSToastType.warning:
        return Icons.warning_amber_rounded;
      case DSToastType.info:
        return Icons.info_rounded;
    }
  }
}

/// ────────────────────────────────────────────────────────────
/// DSConfirmDialog — Standardized confirmation
/// ────────────────────────────────────────────────────────────
class DSConfirmDialog extends StatelessWidget {
  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final DSButtonVariant confirmVariant;
  final IconData? icon;
  final Color? iconColor;

  const DSConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    this.confirmLabel = 'Confirm',
    this.cancelLabel = 'Cancel',
    this.confirmVariant = DSButtonVariant.danger,
    this.icon,
    this.iconColor,
  });

  static Future<bool> show(BuildContext context, {required String title, required String message, String confirmLabel = 'Confirm', String cancelLabel = 'Cancel', DSButtonVariant confirmVariant = DSButtonVariant.danger, IconData? icon, Color? iconColor}) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => DSConfirmDialog(title: title, message: message, confirmLabel: confirmLabel, cancelLabel: cancelLabel, confirmVariant: confirmVariant, icon: icon, iconColor: iconColor),
    );
    return res ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final c = iconColor ?? (confirmVariant == DSButtonVariant.danger ? AppColors.error : AppColors.warning);
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.huge)),
      backgroundColor: AppColors.surface,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      border: Border.all(color: c.withValues(alpha: 0.2)),
                    ),
                    child: Icon(icon ?? Icons.help_outline_rounded, color: c, size: AppIconSize.xxl),
                  ),
                  const SizedBox(width: AppSpacing.lg),
                  Expanded(
                    child: Text(title, style: AppTypography.h3),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(message, style: AppTypography.bodySecondary),
              const SizedBox(height: AppSpacing.xxl),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  DSButton(label: cancelLabel, variant: DSButtonVariant.ghost, onPressed: () => Navigator.pop(context, false)),
                  const SizedBox(width: AppSpacing.sm),
                  DSButton(label: confirmLabel, variant: confirmVariant, onPressed: () => Navigator.pop(context, true)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// ────────────────────────────────────────────────────────────
/// DSEmptyState — Standardized empty state
/// ────────────────────────────────────────────────────────────
class DSEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final Color color;

  const DSEmptyState({super.key, required this.icon, required this.title, this.message, this.actionLabel, this.actionIcon, this.onAction, this.color = AppColors.brand});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.huge2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 88,
                height: 88,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [color.withValues(alpha: 0.12), color.withValues(alpha: 0.04)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                  shape: BoxShape.circle,
                  border: Border.all(color: color.withValues(alpha: 0.2), width: 1.5),
                  boxShadow: AppShadows.colored(color, blur: 24, dy: 8, alpha: 0.18),
                ),
                child: Icon(icon, size: 44, color: color),
              ),
              const SizedBox(height: AppSpacing.xl),
              Text(title, style: AppTypography.h2, textAlign: TextAlign.center),
              if (message != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(message!, style: AppTypography.bodySecondary, textAlign: TextAlign.center),
              ],
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: AppSpacing.xl),
                DSButton(label: actionLabel, icon: actionIcon, onPressed: onAction),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// ────────────────────────────────────────────────────────────
/// DSSkeleton — Loading placeholder
/// ────────────────────────────────────────────────────────────
class DSSkeleton extends StatefulWidget {
  final double? width;
  final double height;
  final double radius;
  const DSSkeleton({super.key, this.width, this.height = 16, this.radius = 8});

  @override
  State<DSSkeleton> createState() => _DSSkeletonState();
}

class _DSSkeletonState extends State<DSSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              colors: const [AppColors.bgAlt, AppColors.borderLight, AppColors.bgAlt],
              stops: [_ctrl.value - 0.3, _ctrl.value, _ctrl.value + 0.3].map((s) => s.clamp(0.0, 1.0)).toList(),
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        );
      },
    );
  }
}

/// ────────────────────────────────────────────────────────────
/// DSSectionHeader — Standardized page/section header
/// ────────────────────────────────────────────────────────────
class DSSectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? action;
  final IconData? icon;
  final Color color;
  final bool showDivider;

  const DSSectionHeader({super.key, required this.title, this.subtitle, this.action, this.icon, this.color = AppColors.brand, this.showDivider = true});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (icon != null) ...[
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: color.withValues(alpha: 0.2)),
                ),
                child: Icon(icon, size: AppIconSize.md, color: color),
              ),
              const SizedBox(width: AppSpacing.md),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: AppTypography.h3),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!, style: AppTypography.bodySmSecondary),
                  ],
                ],
              ),
            ),
            if (action != null) action!,
          ],
        ),
        if (showDivider) ...[
          const SizedBox(height: AppSpacing.md),
          Divider(color: AppColors.divider, height: 1),
        ],
      ],
    );
  }
}

/// ────────────────────────────────────────────────────────────
/// DSStatPill — Reusable status pill (for table management etc.)
/// ────────────────────────────────────────────────────────────
class DSStatPill extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final bool highlight;
  final bool invert;

  const DSStatPill({super.key, required this.label, required this.value, required this.color, this.highlight = false, this.invert = false});

  @override
  Widget build(BuildContext context) {
    final bg = invert ? Colors.white : (highlight ? color : color.withValues(alpha: 0.15));
    final fg = invert ? color : (highlight ? Colors.white : color);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: color.withValues(alpha: invert ? 0.3 : 0.3), width: 1),
        boxShadow: highlight ? AppShadows.colored(color, blur: 6, dy: 2, alpha: 0.3) : null,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label.toUpperCase(), style: TextStyle(color: fg.withValues(alpha: invert ? 0.8 : 0.9), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 0.8)),
          const SizedBox(height: 1),
          Text(value, style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w900)),
        ],
      ),
    );
  }
}

/// ────────────────────────────────────────────────────────────
/// DSPageContainer — Standardized page wrapper with padding
/// ────────────────────────────────────────────────────────────
class DSPageContainer extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double maxWidth;

  const DSPageContainer({super.key, required this.child, this.padding = const EdgeInsets.all(AppSpacing.xl), this.maxWidth = 1400});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// ────────────────────────────────────────────────────────────
/// DSTable — Standardized data table
/// ────────────────────────────────────────────────────────────
class DSTable extends StatelessWidget {
  final List<String> columns;
  final List<List<Widget>> rows;
  final List<double>? columnWidths;
  final List<Widget Function(int rowIdx)>? rowActions;
  final bool striped;
  final bool stickyHeader;
  final double rowHeight;
  final VoidCallback? onHeaderTap;

  const DSTable({
    super.key,
    required this.columns,
    required this.rows,
    this.columnWidths,
    this.rowActions,
    this.striped = true,
    this.stickyHeader = true,
    this.rowHeight = 52,
    this.onHeaderTap,
  });

  @override
  Widget build(BuildContext context) {
    return DSCard(
      variant: DSCardVariant.elevated,
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          // Header
          if (stickyHeader)
            Container(
              height: 44,
              decoration: const BoxDecoration(
                color: AppColors.surfaceAlt,
                border: Border(bottom: BorderSide(color: AppColors.border)),
                borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
              ),
              child: Row(
                children: [
                  for (int i = 0; i < columns.length; i++)
                    Expanded(
                      flex: columnWidths != null ? ((columnWidths![i] * 1000).toInt()) : 1,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                        child: Text(columns[i].toUpperCase(), style: AppTypography.labelXs),
                      ),
                    ),
                  if (rowActions != null)
                    SizedBox(width: 80, child: Text('ACTIONS', style: AppTypography.labelXs, textAlign: TextAlign.center)),
                ],
              ),
            ),
          // Rows
          for (int i = 0; i < rows.length; i++)
            Container(
              height: rowHeight,
              decoration: BoxDecoration(
                color: striped && i.isOdd ? AppColors.surfaceAlt : AppColors.surface,
                border: const Border(bottom: BorderSide(color: AppColors.borderLight)),
              ),
              child: Row(
                children: [
                  for (int j = 0; j < rows[i].length; j++)
                    Expanded(
                      flex: columnWidths != null ? ((columnWidths![j] * 1000).toInt()) : 1,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                        child: Align(alignment: Alignment.centerLeft, child: rows[i][j]),
                      ),
                    ),
                  if (rowActions != null)
                    SizedBox(width: 80, child: Center(child: rowActions![0](i))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
