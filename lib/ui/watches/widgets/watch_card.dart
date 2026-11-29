import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../core/watch_presentation.dart';
import '../../core/widgets/status_chip.dart';
import '../view_models/watches_view_model.dart';

/// One watch on Watches: title, status line in the status colour, chevron.
/// The whole card is one tap target with merged semantics.
class WatchCard extends StatelessWidget {
  const WatchCard({super.key, required this.data, required this.onTap});

  final WatchCardData data;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = toneColors(context, data.tone);
    final lineStyle = theme.textTheme.bodyLarge?.copyWith(color: tone.fg);
    return Semantics(
      button: true,
      label: data.semanticsLabel,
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
                          data.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: LookoutSpacing.xs),
                        Row(
                          children: [
                            if (data.tone == StatusTone.attention) ...[
                              Icon(
                                Icons.error_outline,
                                size: LookoutSpacing.lg,
                                color: tone.fg,
                              ),
                              const SizedBox(width: LookoutSpacing.xs),
                            ],
                            Flexible(
                              child: Text(
                                data.statusLine,
                                style: lineStyle?.copyWith(
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
