import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Three static skeleton cards while a list loads (DESIGN.md).
class LoadingList extends StatelessWidget {
  const LoadingList({super.key});

  @override
  Widget build(BuildContext context) {
    final fill = Theme.of(context).colorScheme.surfaceContainerHighest;
    return Semantics(
      label: 'Loading',
      child: Column(
        children: [
          for (var i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: LookoutSpacing.sm),
              child: Container(
                height: LookoutSpacing.touchTarget + LookoutSpacing.lg,
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(LookoutRadii.card),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Centred icon and the screen's SPEC empty text.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: LookoutSpacing.xxl),
      child: Column(
        children: [
          Icon(
            icon,
            size: LookoutSpacing.touchTarget,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: LookoutSpacing.lg),
          Text(
            text,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge,
          ),
        ],
      ),
    );
  }
}

/// Error-container banner with the SPEC text and one action.
class ErrorBanner extends StatelessWidget {
  const ErrorBanner({
    super.key,
    required this.text,
    required this.actionLabel,
    required this.onAction,
    this.neutral = false,
  });

  /// A notice, not an error: neutral colours and an announced container.
  final bool neutral;

  final String text;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = neutral
        ? scheme.surfaceContainerHighest
        : scheme.errorContainer;
    final foreground = neutral ? scheme.onSurface : scheme.onErrorContainer;
    final style = Theme.of(context).textTheme.bodyLarge
        ?.copyWith(color: foreground);
    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: LookoutSpacing.lg,
          vertical: LookoutSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(LookoutRadii.panel),
        ),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                neutral
                    ? Icons.notifications_off_outlined
                    : Icons.error_outline,
                color: foreground,
              ),
            ),
            const SizedBox(width: LookoutSpacing.md),
            Expanded(child: Text(text, style: style)),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: foreground),
              onPressed: onAction,
              child: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}
