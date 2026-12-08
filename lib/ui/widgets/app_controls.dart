import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';

/// Filled or outlined pill button.
class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    required this.onTap,
    this.color = AppColors.ink,
    this.foreground = AppColors.white,
    this.outlined = false,
    this.icon,
    this.busy = false,
    this.dense = false,
  });

  final String label;
  final VoidCallback? onTap;
  final Color color;
  final Color foreground;
  final bool outlined;
  final IconData? icon;
  final bool busy;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null && !busy;
    final fg = outlined ? color : foreground;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Material(
        color: outlined ? Colors.transparent : color,
        shape: StadiumBorder(side: outlined ? BorderSide(color: color, width: 1.5) : BorderSide.none),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: dense ? 14 : 20, vertical: dense ? 9 : 13),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (busy)
                  SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
                else if (icon != null)
                  Icon(icon, size: 18, color: fg),
                if (busy || icon != null) const SizedBox(width: 8),
                Flexible(child: Text(label, style: AppText.body(dense ? 13 : 14, weight: FontWeight.w700, color: fg, height: 1.1), overflow: TextOverflow.ellipsis)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class RoundIconButton extends StatelessWidget {
  const RoundIconButton({super.key, required this.icon, required this.onTap, this.color = AppColors.white, this.iconColor = AppColors.ink, this.size = 40, this.tooltip});
  final IconData icon;
  final VoidCallback? onTap;
  final Color color;
  final Color iconColor;
  final double size;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final btn = Material(
      color: color,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(width: size, height: size, child: Icon(icon, size: size * 0.5, color: iconColor)),
      ),
    );
    return tooltip == null ? btn : Tooltip(message: tooltip!, child: btn);
  }
}

class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    required this.controller,
    this.hint = '',
    this.onSubmitted,
    this.maxLines = 1,
    this.minLines,
    this.obscure = false,
    this.keyboard,
    this.prefix,
    this.suffix,
    this.textInputAction,
    this.fill = AppColors.tile,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onSubmitted;
  final int maxLines;
  final int? minLines;
  final bool obscure;
  final TextInputType? keyboard;
  final Widget? prefix;
  final Widget? suffix;
  final TextInputAction? textInputAction;
  final Color fill;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onSubmitted: onSubmitted,
      maxLines: obscure ? 1 : maxLines,
      minLines: minLines,
      obscureText: obscure,
      keyboardType: keyboard,
      autofocus: autofocus,
      textInputAction: textInputAction,
      cursorColor: AppColors.ink,
      style: AppText.body(15),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: AppText.body(15, color: AppColors.mute),
        filled: true,
        fillColor: fill,
        prefixIcon: prefix,
        suffixIcon: suffix,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: const BorderSide(color: AppColors.ink, width: 1.5)),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing, this.padding = const EdgeInsets.fromLTRB(4, 22, 4, 10)});
  final String title;
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(child: Text(title.toUpperCase(), style: AppText.label(12))),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.title, required this.message, this.actions = const [], this.icon = Icons.bubble_chart_rounded});
  final String title;
  final String message;
  final List<Widget> actions;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(24)),
              child: Icon(icon, size: 34, color: AppColors.coral),
            ),
            const SizedBox(height: 18),
            Text(title, textAlign: TextAlign.center, style: AppText.display(20)),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center, style: AppText.body(14, color: AppColors.body)),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 20),
              Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: actions),
            ],
          ],
        ),
      ),
    );
  }
}

/// Opens a rounded bottom sheet on the shared styling.
Future<T?> showAppSheet<T>(BuildContext context, WidgetBuilder builder, {bool full = false}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.sheet,
    showDragHandle: true,
    constraints: full ? null : BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: builder(ctx),
    ),
  );
}

void showToast(BuildContext context, String message) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    content: Text(message, style: AppText.body(13, color: AppColors.white)),
    backgroundColor: AppColors.ink,
    behavior: SnackBarBehavior.floating,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    margin: const EdgeInsets.fromLTRB(16, 0, 16, 110),
  ));
}


/// A switch drawn with the design palette. Uses state-property colours so it compiles on every
/// Flutter version (the `activeColor` family of properties changed between releases).
class AppSwitch extends StatelessWidget {
  const AppSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Switch(
      value: value,
      onChanged: onChanged,
      thumbColor: WidgetStateProperty.all<Color>(AppColors.white),
      trackColor: WidgetStateProperty.resolveWith<Color>((states) => states.contains(WidgetState.selected) ? AppColors.teal : AppColors.line),
      trackOutlineColor: WidgetStateProperty.all<Color>(Colors.transparent),
    );
  }
}
