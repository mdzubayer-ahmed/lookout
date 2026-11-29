import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../theme/tokens.dart';
import '../watch_presentation.dart';

/// Foreground and container colours of a [StatusTone] (DESIGN.md).
({Color fg, Color bg}) toneColors(BuildContext context, StatusTone tone) {
  final p = lookoutPalette(context);
  return switch (tone) {
    StatusTone.good => (fg: p.success, bg: p.successContainer),
    StatusTone.info => (fg: p.info, bg: p.infoContainer),
    StatusTone.attention => (fg: p.warning, bg: p.warningContainer),
    StatusTone.neutral => (fg: p.textSecondary, bg: p.surfaceVariant),
    StatusTone.plain => (fg: p.textSecondary, bg: p.surfaceVariant),
  };
}

/// Contained status chip on Watch details: 32 high, pill, never colour
/// alone (always the word, plus an icon for Needs attention). Not
/// interactive.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.label});

  final StatusLabel label;

  @override
  Widget build(BuildContext context) {
    final colors = toneColors(context, label.tone);
    final style = Theme.of(context).textTheme.labelMedium
        ?.copyWith(color: colors.fg);
    return Semantics(
      container: true,
      label: 'Status: ${label.text}',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: LookoutSpacing.xxl),
        padding: const EdgeInsets.symmetric(horizontal: LookoutSpacing.md),
        decoration: BoxDecoration(
          color: colors.bg,
          borderRadius: BorderRadius.circular(LookoutRadii.chip),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (label.tone == StatusTone.attention) ...[
              Icon(
                Icons.error_outline,
                size: LookoutSpacing.lg,
                color: colors.fg,
              ),
              const SizedBox(width: LookoutSpacing.xs),
            ],
            Flexible(child: Text(label.text, style: style)),
          ],
        ),
      ),
    );
  }
}
