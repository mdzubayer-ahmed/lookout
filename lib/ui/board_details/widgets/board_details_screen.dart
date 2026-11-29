import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../routing/routes.dart';
import '../../boards/board_copy.dart';
import '../../boards/widgets/board_card.dart';
import '../../core/theme/tokens.dart';
import '../../core/watch_presentation.dart';
import '../../core/widgets/state_views.dart';
import '../../core/widgets/status_chip.dart';
import '../view_models/board_details_view_model.dart';
import 'members_sheet.dart';
import 'target_history_sheet.dart';

/// Board details `/boards/:id` (SPEC screen 8, wireframe 8).
class BoardDetailsScreen extends ConsumerWidget {
  const BoardDetailsScreen({super.key, required this.boardId});

  final String boardId;

  static const addTargetKey = Key('board-add-target');
  static const shareKey = Key('board-share');

  void _back(BuildContext context) =>
      context.canPop() ? context.pop() : context.go(Routes.boards);

  Future<void> _sheet(BuildContext context, Widget Function() child) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        elevation: LookoutElevation.sheet,
        builder: (_) => child(),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(boardDetailsViewModelProvider(boardId));
    final vm = ref.read(boardDetailsViewModelProvider(boardId).notifier);
    final theme = Theme.of(context);

    Future<void> share() async {
      final copied = await vm.share();
      if (copied && context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text(BoardCopy.shareCopied)));
      }
    }

    final board = state.board;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: () => _back(context),
        ),
        title: Text(
          board?.name ?? '',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      floatingActionButton:
          state.phase == BoardDetailsPhase.ready && state.isOwner
          ? FloatingActionButton.extended(
              key: addTargetKey,
              shape: const StadiumBorder(),
              onPressed: () =>
                  context.push('${Routes.newWatch}?board=$boardId'),
              label: const Text(BoardCopy.addTarget),
            )
          : null,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: switch (state.phase) {
            BoardDetailsPhase.loading => const Padding(
              padding: EdgeInsets.all(LookoutSpacing.lg),
              child: LoadingList(),
            ),
            BoardDetailsPhase.error => Padding(
              padding: const EdgeInsets.all(LookoutSpacing.lg),
              child: ErrorBanner(
                text: BoardCopy.detailsError,
                actionLabel: BoardCopy.retry,
                onAction: () =>
                    ref.invalidate(boardDetailsViewModelProvider(boardId)),
              ),
            ),
            BoardDetailsPhase.notMember => Padding(
              padding: const EdgeInsets.all(LookoutSpacing.lg),
              child: Column(
                children: [
                  const EmptyState(
                    icon: Icons.lock_outline,
                    text: BoardCopy.notMember,
                  ),
                  FilledButton(
                    onPressed: () => context.go(Routes.boards),
                    child: const Text(BoardCopy.backToBoards),
                  ),
                ],
              ),
            ),
            BoardDetailsPhase.ready => ListView(
              padding: const EdgeInsets.fromLTRB(
                LookoutSpacing.lg,
                LookoutSpacing.lg,
                LookoutSpacing.lg,
                // Room so "+ Add target" never covers the last row.
                LookoutSpacing.xxl * 3,
              ),
              children: [
                _JoinCodeBanner(code: board!.joinCode, onShare: share),
                const SizedBox(height: LookoutSpacing.xl),
                Text(BoardCopy.targets, style: theme.textTheme.titleMedium),
                const SizedBox(height: LookoutSpacing.sm),
                if (state.targets.isEmpty)
                  EmptyState(
                    icon: Icons.visibility_outlined,
                    text: state.isOwner
                        ? BoardCopy.noTargetsOwner
                        : BoardCopy.noTargetsMember,
                  ),
                for (final t in state.targets)
                  Padding(
                    padding: const EdgeInsets.only(bottom: LookoutSpacing.sm),
                    child: BoardCard(
                      title: t.target.title,
                      line: t.line,
                      lineColor: t.tone == StatusTone.neutral
                          ? null
                          : toneColors(context, t.tone).fg,
                      semanticsLabel: t.semanticsLabel,
                      onTap: () => _sheet(
                        context,
                        () => TargetHistorySheet(
                          boardId: boardId,
                          targetId: t.target.id,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: LookoutSpacing.sm),
                Card.outlined(
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    minTileHeight:
                        LookoutSpacing.touchTarget + LookoutSpacing.sm,
                    title: Text(BoardCopy.membersRow(state.members.length)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () =>
                        _sheet(context, () => MembersSheet(boardId: boardId)),
                  ),
                ),
                if (state.isOwner) ...[
                  const SizedBox(height: LookoutSpacing.md),
                  Text(
                    BoardCopy.ownerNote,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          },
        ),
      ),
    );
  }
}

class _JoinCodeBanner extends StatelessWidget {
  const _JoinCodeBanner({required this.code, required this.onShare});

  final String code;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(LookoutSpacing.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(LookoutRadii.panel),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              container: true,
              label:
                  'Join code ${code.replaceAll('-', '').split('').join(', ')}',
              excludeSemantics: true,
              child: Text(
                '${BoardCopy.joinCodePrefix}$code',
                style: theme.textTheme.bodyLarge,
              ),
            ),
          ),
          Semantics(
            label: 'Share join code',
            button: true,
            excludeSemantics: true,
            child: TextButton.icon(
              key: BoardDetailsScreen.shareKey,
              style: TextButton.styleFrom(
                minimumSize: const Size(
                  LookoutSpacing.touchTarget,
                  LookoutSpacing.touchTarget,
                ),
              ),
              onPressed: onShare,
              icon: const Icon(Icons.share_outlined),
              label: const Text(BoardCopy.share),
            ),
          ),
        ],
      ),
    );
  }
}
