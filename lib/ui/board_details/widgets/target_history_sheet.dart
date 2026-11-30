import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/repository_providers.dart';
import '../../boards/board_copy.dart';
import '../../core/theme/tokens.dart';
import '../../core/watch_presentation.dart';
import '../../watch_details/widgets/price_chart.dart';
import '../view_models/board_details_view_model.dart';
import 'confirm_dialog.dart';

/// "Shared history" of one target (SPEC screen 8): chart of daily values,
/// the checks, Add my check, and for the owner Delete check / Remove target.
class TargetHistorySheet extends ConsumerWidget {
  const TargetHistorySheet({
    super.key,
    required this.boardId,
    required this.targetId,
  });

  final String boardId;
  final String targetId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(boardDetailsViewModelProvider(boardId));
    final vm = ref.read(boardDetailsViewModelProvider(boardId).notifier);
    final summary = state.target(targetId);
    if (summary == null) return const SizedBox.shrink();
    final adding = ref.watch(
      boardCheckInProgressProvider((boardId: boardId, targetId: targetId)),
    );
    final theme = Theme.of(context);
    final now = ref.read(clockProvider)();
    final messenger = ScaffoldMessenger.of(context);

    void fail(String? error) {
      if (error != null) {
        messenger.showSnackBar(
          SnackBar(content: Semantics(liveRegion: true, child: Text(error))),
        );
      }
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(LookoutSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(BoardCopy.sharedHistory, style: theme.textTheme.titleMedium),
            const SizedBox(height: LookoutSpacing.xs),
            Text(summary.target.title, style: theme.textTheme.bodyLarge),
            const SizedBox(height: LookoutSpacing.lg),
            if (summary.chart != null)
              PriceChart(data: summary.chart!)
            else
              Text(
                BoardCopy.fewDays,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: LookoutSpacing.lg),
            for (final row in summary.rows)
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: LookoutSpacing.touchTarget,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: LookoutSpacing.md,
                        children: [
                          Text(
                            formatWhen(row.check.checkedAt.toLocal(), now),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          Text(row.name, style: theme.textTheme.bodyLarge),
                          Text(
                            row.valueText,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (state.isOwner)
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: BoardCopy.deleteCheckBy(row.name),
                        constraints: const BoxConstraints.tightFor(
                          width: LookoutSpacing.touchTarget,
                          height: LookoutSpacing.touchTarget,
                        ),
                        onPressed: () async {
                          final yes = await confirmAction(
                            context,
                            text: BoardCopy.deleteCheckConfirm,
                            action: BoardCopy.delete,
                          );
                          if (yes) {
                            fail(await vm.deleteCheck(targetId, row.check.id));
                          }
                        },
                      ),
                  ],
                ),
              ),
            const SizedBox(height: LookoutSpacing.lg),
            FilledButton(
              onPressed: summary.checkedToday || adding
                  ? null
                  : () async => fail(await vm.addMyCheck(targetId)),
              child: Text(
                summary.checkedToday
                    ? BoardCopy.checkedToday
                    : BoardCopy.addMyCheck,
              ),
            ),
            if (state.isOwner) ...[
              const SizedBox(height: LookoutSpacing.sm),
              OutlinedButton(
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  final yes = await confirmAction(
                    context,
                    text: BoardCopy.removeTargetConfirm,
                    action: BoardCopy.remove,
                  );
                  if (!yes) return;
                  final error = await vm.removeTarget(targetId);
                  fail(error);
                  if (error == null) navigator.pop();
                },
                child: const Text(BoardCopy.removeTarget),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
