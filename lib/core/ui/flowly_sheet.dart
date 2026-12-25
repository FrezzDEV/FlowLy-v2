import 'package:flutter/material.dart';

import '../theme/flowly_accent.dart';

Future<T?> showFlowLySheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: builder,
    );

InputDecoration flowLyInput(String hint, {String? errorText}) {
  OutlineInputBorder border(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color),
      );
  return InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: Colors.white38),
    errorText: errorText,
    counterText: '',
    filled: true,
    fillColor: const Color(0xFF22232A),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
    border: border(Colors.transparent),
    enabledBorder: border(Colors.transparent),
    disabledBorder: border(Colors.transparent),
    focusedBorder: border(FlowLyAccent.color),
  );
}

/// The app's bottom sheet: handle, title, content and two full-width actions.
class FlowLySheet extends StatelessWidget {
  const FlowLySheet({
    super.key,
    required this.title,
    required this.children,
    required this.actionLabel,
    required this.onAction,
    this.subtitle,
    this.cancelLabel = 'Отмена',
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;
  final String actionLabel;
  final VoidCallback? onAction;
  final String cancelLabel;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Material(
          color: const Color(0xFF17181D),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      subtitle!,
                      style: const TextStyle(color: Colors.white60, height: 1.35),
                    ),
                  ],
                  const SizedBox(height: 18),
                  ...children,
                  if (children.isNotEmpty) const SizedBox(height: 18),
                  FilledButton(
                    onPressed: onAction,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(actionLabel),
                  ),
                  const SizedBox(height: 4),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white70,
                      minimumSize: const Size.fromHeight(46),
                    ),
                    child: Text(cancelLabel),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class SheetOption {
  const SheetOption(
    this.label, {
    required this.onTap,
    this.description,
    this.selected = false,
  });

  final String label;
  final String? description;
  final bool selected;
  final VoidCallback onTap;
}

/// A short list of choices; picking one closes the sheet.
Future<void> showOptionsSheet(
  BuildContext context, {
  required String title,
  required List<SheetOption> options,
  String? subtitle,
}) =>
    showFlowLySheet<void>(
      context,
      (sheetContext) => Material(
        color: const Color(0xFF17181D),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            children: [
              Text(
                title,
                style:
                    const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(subtitle,
                      style: const TextStyle(color: Colors.white60)),
                ),
              const SizedBox(height: 8),
              for (final option in options)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(option.label),
                  subtitle: option.description == null
                      ? null
                      : Text(option.description!,
                          style: const TextStyle(color: Colors.white54)),
                  trailing: option.selected
                      ? Icon(Icons.check_rounded, color: FlowLyAccent.color)
                      : null,
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    option.onTap();
                  },
                ),
            ],
          ),
        ),
      ),
    );
