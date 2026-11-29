import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../routing/routes.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/state_views.dart';
import '../board_copy.dart';
import '../view_models/boards_view_model.dart';
import 'board_card.dart';
import 'create_board_dialog.dart';
import 'join_board_dialog.dart';

/// Boards `/boards` (SPEC screen 7, wireframe 7).
class BoardsScreen extends ConsumerWidget {
  const BoardsScreen({super.key});

  static const joinKey = Key('boards-join');
  static const createKey = Key('boards-create');

  Future<void> _join(BuildContext context, WidgetRef ref) async {
    ref.read(boardsViewModelProvider.notifier).clearErrors();
    final id = await showDialog<String>(
      context: context,
      builder: (_) => const JoinBoardDialog(),
    );
    if (id == null || !context.mounted) return;
    // "You are already on this board." still opens the board.
    final notice = ref.read(boardsViewModelProvider).joinError;
    if (notice != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(notice)));
    }
    context.push(Routes.board(id));
  }

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    ref.read(boardsViewModelProvider.notifier).clearErrors();
    final id = await showDialog<String>(
      context: context,
      builder: (_) => const CreateBoardDialog(),
    );
    if (id == null || !context.mounted) return;
    context.push(Routes.board(id));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(boardsViewModelProvider);
    final vm = ref.read(boardsViewModelProvider.notifier);
    final theme = Theme.of(context);
    final stack =
        MediaQuery.textScalerOf(context).scale(1) > 1.15 ||
        MediaQuery.sizeOf(context).width < 360;

    final footnote = Text(
      BoardCopy.footnote,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    final join = OutlinedButton(
      key: joinKey,
      onPressed: () => _join(context, ref),
      child: const Text(BoardCopy.joinWithCode),
    );
    final create = FilledButton(
      key: createKey,
      onPressed: () => _create(context, ref),
      child: const Text(BoardCopy.createBoard),
    );

    return Scaffold(
      appBar: AppBar(title: const Text(BoardCopy.boardsTitle)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            padding: const EdgeInsets.all(LookoutSpacing.lg),
            children: [
              if (stack) ...[
                join,
                const SizedBox(height: LookoutSpacing.sm),
                create,
              ] else
                Row(
                  children: [
                    Expanded(child: join),
                    const SizedBox(width: LookoutSpacing.sm),
                    Expanded(child: create),
                  ],
                ),
              const SizedBox(height: LookoutSpacing.lg),
              switch (state.phase) {
                BoardsPhase.loading => const LoadingList(),
                BoardsPhase.error => ErrorBanner(
                  text: BoardCopy.loadError,
                  actionLabel: BoardCopy.retry,
                  onAction: vm.retry,
                ),
                BoardsPhase.ready when state.cards.isEmpty => Column(
                  children: [
                    const EmptyState(
                      icon: Icons.groups_outlined,
                      text: BoardCopy.empty,
                    ),
                    const SizedBox(height: LookoutSpacing.sm),
                    footnote,
                  ],
                ),
                BoardsPhase.ready => Column(
                  children: [
                    for (final card in state.cards)
                      Padding(
                        padding: const EdgeInsets.only(
                          bottom: LookoutSpacing.sm,
                        ),
                        child: BoardCard(
                          title: card.name,
                          line: card.subtitle,
                          semanticsLabel: card.semanticsLabel,
                          onTap: () => context.push(Routes.board(card.id)),
                        ),
                      ),
                    const SizedBox(height: LookoutSpacing.sm),
                    footnote,
                  ],
                ),
              },
            ],
          ),
        ),
      ),
    );
  }
}
