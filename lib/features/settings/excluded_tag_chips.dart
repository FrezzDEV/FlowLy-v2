import 'package:flutter/material.dart';

import '../../core/theme/flowly_accent.dart';

/// Compact on/off chips for the categories kept out of recommendations.
class ExcludedTagChips extends StatelessWidget {
  const ExcludedTagChips({
    super.key,
    required this.labels,
    required this.excluded,
    required this.onChanged,
  });

  final Map<String, String> labels;
  final Set<String> excluded;
  final void Function(String tag, bool excluded) onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final entry in labels.entries)
            _chip(entry.key, entry.value, excluded.contains(entry.key)),
        ],
      );

  Widget _chip(String tag, String label, bool on) => Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          onTap: () => onChanged(tag, !on),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            decoration: BoxDecoration(
              color: on
                  ? FlowLyAccent.color.withValues(alpha: .16)
                  : const Color(0xFF17191D),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: on ? FlowLyAccent.color : Colors.white12,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (on) ...[
                  Icon(Icons.block_rounded,
                      size: 14, color: FlowLyAccent.color),
                  const SizedBox(width: 5),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: on ? Colors.white : Colors.white70,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
