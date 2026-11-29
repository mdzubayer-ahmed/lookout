import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../routing/routes.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../boards/board_copy.dart';
import '../view_models/board_details_view_model.dart';
import 'confirm_dialog.dart';

/// "Members (8)": names with an Owner tag; the owner can Remove, a member can
/// Leave board (SPEC screen 8).
class MembersSheet extends ConsumerWidget {
  const MembersSheet({super.key, required this.boardId});

  final String boardId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(boardDetailsViewModelProvider(boardId));
    final vm = ref.read(boardDetailsViewModelProvider(boardId).notifier);
    final theme = Theme.of(context);
    final palette = lookoutPalette(context);
    final messenger = ScaffoldMessenger.of(context);

    void fail(String? error) {
      if (error != null) {
        messenger.showSnackBar(SnackBar(content: Text(error)));
      }
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(LookoutSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              BoardCopy.membersRow(state.members.length),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: LookoutSpacing.sm),
            for (final m in state.members)
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: LookoutSpacing.touchTarget,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: LookoutSpacing.sm,
                        children: [
                          Text(m.name, style: theme.textTheme.bodyLarge),
                          if (m.isOwner)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: LookoutSpacing.sm,
                                vertical: LookoutSpacing.xs,
                              ),
                              decoration: BoxDecoration(
                                color: palette.infoContainer,
                                borderRadius: BorderRadius.circular(
                                  LookoutRadii.chip,
                                ),
                              ),
                              child: Text(
                                BoardCopy.owner,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: palette.info,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (state.isOwner && !m.isOwner)
                      Semantics(
                        label: 'Remove ${m.name}',
                        excludeSemantics: true,
                        button: true,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: theme.colorScheme.error,
                            minimumSize: const Size(
                              LookoutSpacing.touchTarget,
                              LookoutSpacing.touchTarget,
                            ),
                          ),
                          onPressed: () async {
                            final yes = await confirmAction(
                              context,
                              text: BoardCopy.removeMemberConfirm(m.name),
                              action: BoardCopy.remove,
                            );
                            if (yes) fail(await vm.removeMember(m.uid));
                          },
                          child: const Text(BoardCopy.remove),
                        ),
                      ),
                  ],
                ),
              ),
            if (!state.isOwner) ...[
              const SizedBox(height: LookoutSpacing.lg),
              OutlinedButton(
                onPressed: () async {
                  final router = GoRouter.of(context);
                  final navigator = Navigator.of(context);
                  final yes = await confirmAction(
                    context,
                    text: BoardCopy.leaveConfirm,
                    action: BoardCopy.leaveBoard,
                  );
                  if (!yes) return;
                  final error = await vm.leave();
                  fail(error);
                  if (error == null) {
                    navigator.pop();
                    router.go(Routes.boards);
                  }
                },
                child: const Text(BoardCopy.leaveBoard),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
