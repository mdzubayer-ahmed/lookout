import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';

/// A tappable outlined card: name (2 lines), a caption line, chevron. Used
/// for boards on Boards and targets on Board details. One tap target with
/// merged screen-reader text.
class BoardCard extends StatelessWidget {
  const BoardCard({
    super.key,
    required this.title,
    required this.line,
    required this.semanticsLabel,
    required this.onTap,
    this.lineColor,
  });

  final String title;
  final String line;
  final String semanticsLabel;
  final VoidCallback onTap;

  /// Defaults to the secondary text colour.
  final Color? lineColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      label: semanticsLabel,
      excludeSemantics: true,
      child: Card.outlined(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: LookoutSpacing.touchTarget + LookoutSpacing.lg,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: LookoutSpacing.lg,
                vertical: LookoutSpacing.md,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: LookoutSpacing.xs),
                        Text(
                          line,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: lineColor ?? secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: secondary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
