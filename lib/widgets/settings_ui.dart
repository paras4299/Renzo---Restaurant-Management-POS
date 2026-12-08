import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Shared building blocks for the Settings screens so every page has the
/// same spacing, typography, cards and buttons.

/// White card with an icon header, used for every group of settings.
class SetCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color accent;
  final Widget? trailing;
  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;

  const SetCard({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.accent = AppColors.primary,
    this.trailing,
    this.children = const [],
    this.padding = const EdgeInsets.fromLTRB(20, 4, 20, 20),
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor ?? AppColors.border),
        boxShadow: const [BoxShadow(color: Color(0x06000000), blurRadius: 10, offset: Offset(0, 2))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 16, 14),
          child: Row(children: [
            Container(
              width: 36, height: 36,
              decoration: BoxDecoration(color: accent.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, size: 19, color: accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: const TextStyle(fontSize: 12, color: AppColors.textTertiary)),
                ],
              ]),
            ),
            if (trailing != null) trailing!,
          ]),
        ),
        if (children.isNotEmpty) ...[
          const Divider(height: 1, color: AppColors.divider),
          Padding(padding: padding.add(const EdgeInsets.only(top: 16)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children)),
        ],
      ]),
    );
  }
}

/// A row with title/subtitle on the left and a control on the right.
class SetRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget trailing;
  const SetRow({super.key, required this.title, this.subtitle, required this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
            if (subtitle != null) ...[
              const SizedBox(height: 2),
              Text(subtitle!, style: const TextStyle(fontSize: 12, color: AppColors.textTertiary)),
            ],
          ]),
        ),
        const SizedBox(width: 16),
        trailing,
      ]),
    );
  }
}

/// Labelled text field.
class SetField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final TextInputType? keyboardType;
  final int maxLines;
  final ValueChanged<String>? onChanged;
  final String? suffixText;
  const SetField({
    super.key,
    required this.label,
    required this.controller,
    this.hint = '',
    this.icon,
    this.keyboardType,
    this.maxLines = 1,
    this.onChanged,
    this.suffixText,
  });

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
      const SizedBox(height: 6),
      TextField(
        controller: controller,
        keyboardType: keyboardType,
        maxLines: maxLines,
        onChanged: onChanged,
        style: const TextStyle(fontSize: 14, color: AppColors.textPrimary),
        decoration: InputDecoration(
          hintText: hint,
          suffixText: suffixText,
          prefixIcon: icon == null ? null : Icon(icon, size: 18, color: AppColors.textTertiary),
          filled: true,
          fillColor: const Color(0xFFF9FAFC),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.primary, width: 1.5)),
        ),
      ),
    ]);
  }
}

/// Selectable option tile (used for paper width, font size, language…).
class SetOption extends StatelessWidget {
  final String label;
  final String? hint;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;
  const SetOption({super.key, required this.label, this.hint, required this.selected, required this.onTap, this.leading});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primaryLight : Colors.white,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? AppColors.primary : AppColors.border, width: selected ? 1.5 : 1),
          ),
          child: Row(children: [
            if (leading != null) ...[leading!, const SizedBox(width: 10)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: selected ? AppColors.primary : AppColors.textPrimary)),
                if (hint != null) Text(hint!, style: const TextStyle(fontSize: 11.5, color: AppColors.textTertiary)),
              ]),
            ),
            Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, size: 18, color: selected ? AppColors.primary : AppColors.textDisabled),
          ]),
        ),
      ),
    );
  }
}

/// Primary (filled) / secondary (outlined) / danger buttons.
class SetButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color color;
  final bool outlined;
  final bool dense;

  const SetButton({super.key, required this.label, this.icon, this.onTap, this.color = AppColors.primary, this.outlined = false, this.dense = false});
  const SetButton.secondary({super.key, required this.label, this.icon, this.onTap, this.color = AppColors.textSecondary, this.dense = false})
      : outlined = true;

  @override
  Widget build(BuildContext context) {
    final fg = outlined ? color : Colors.white;
    final pad = dense ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8) : const EdgeInsets.symmetric(horizontal: 16, vertical: 11);
    return Material(
      color: outlined ? Colors.white : color,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Container(
          padding: pad,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: outlined ? AppColors.border : color),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: dense ? 15 : 17, color: fg), const SizedBox(width: 7)],
            Text(label, style: TextStyle(fontSize: dense ? 12 : 13, fontWeight: FontWeight.w700, color: fg)),
          ]),
        ),
      ),
    );
  }
}

/// Small rounded status pill.
class SetPill extends StatelessWidget {
  final String text;
  final Color color;
  const SetPill(this.text, {super.key, this.color = AppColors.textSecondary});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
      );
}

/// Centered empty state used by the settings lists.
class SetEmpty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> actions;
  const SetEmpty({super.key, required this.icon, required this.title, required this.subtitle, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: const BoxDecoration(color: AppColors.primaryLight, shape: BoxShape.circle),
            child: Icon(icon, size: 40, color: AppColors.primary),
          ),
          const SizedBox(height: 16),
          Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          const SizedBox(height: 6),
          Text(subtitle, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: AppColors.textTertiary)),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 20),
            Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: actions),
          ],
        ]),
      ),
    );
  }
}

/// Toolbar shown at the top of list pages (menu, tables, captains).
class SetToolbar extends StatelessWidget {
  final String title;
  final String? count;
  final List<Widget> actions;
  final Widget? search;
  const SetToolbar({super.key, required this.title, this.count, this.actions = const [], this.search});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.divider))),
      child: Row(children: [
        Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
        if (count != null) ...[const SizedBox(width: 10), SetPill(count!)],
        const SizedBox(width: 16),
        if (search != null) SizedBox(width: 280, child: search!),
        const Spacer(),
        for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(width: 8), actions[i]],
      ]),
    );
  }
}
