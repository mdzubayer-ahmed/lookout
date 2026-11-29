import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../view_models/watches_view_model.dart';

/// All / Deals / Needs attention, single select. Scrolls sideways at large
/// text sizes.
class WatchFilterBar extends StatelessWidget {
  const WatchFilterBar({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final WatchFilter selected;
  final ValueChanged<WatchFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final p = lookoutPalette(context);
    ({Color fg, Color border, Color fill}) colors(WatchFilter f) => switch (f) {
      WatchFilter.all => (
        fg: p.text,
        border: p.outline,
        fill: p.surfaceVariant,
      ),
      WatchFilter.deals => (
        fg: p.success,
        border: p.success,
        fill: p.successContainer,
      ),
      WatchFilter.needsAttention => (
        fg: p.warning,
        border: p.warning,
        fill: p.warningContainer,
      ),
    };

    return Semantics(
      container: true,
      label: 'Filter watches',
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: LookoutSpacing.lg),
        child: Row(
          children: [
            for (final f in WatchFilter.values) ...[
              Semantics(
                label: 'Filter: ${f.label}',
                button: true,
                selected: f == selected,
                onTap: () => onSelected(f),
                excludeSemantics: true,
                child: FilterChip(
                  label: Text(f.label),
                  selected: f == selected,
                  onSelected: (_) => onSelected(f),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  labelStyle: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(color: colors(f).fg),
                  checkmarkColor: colors(f).fg,
                  selectedColor: colors(f).fill,
                  backgroundColor: p.surface,
                  side: BorderSide(color: colors(f).border),
                ),
              ),
              const SizedBox(width: LookoutSpacing.sm),
            ],
          ],
        ),
      ),
    );
  }
}
