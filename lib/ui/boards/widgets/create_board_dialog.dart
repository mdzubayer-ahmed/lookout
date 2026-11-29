import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../board_copy.dart';
import '../view_models/boards_view_model.dart';

/// Create board (SPEC screen 7). Pops with the new board id.
class CreateBoardDialog extends ConsumerStatefulWidget {
  const CreateBoardDialog({super.key});

  @override
  ConsumerState<CreateBoardDialog> createState() => _CreateBoardDialogState();
}

class _CreateBoardDialogState extends ConsumerState<CreateBoardDialog> {
  final _board = TextEditingController();
  final _name = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _board.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() => _busy = true);
    final id = await ref
        .read(boardsViewModelProvider.notifier)
        .create(_board.text, _name.text);
    if (!mounted) return;
    if (id != null) {
      Navigator.of(context).pop(id);
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = ref.watch(boardsViewModelProvider).createError;
    return AlertDialog(
      title: const Text(BoardCopy.createTitle),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _board,
            enabled: !_busy,
            autofocus: true,
            maxLength: 60,
            buildCounter: _noCounter,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: BoardCopy.boardNameLabel,
            ),
          ),
          const SizedBox(height: LookoutSpacing.md),
          TextField(
            controller: _name,
            enabled: !_busy,
            maxLength: 30,
            buildCounter: _noCounter,
            decoration: const InputDecoration(labelText: BoardCopy.yourName),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: LookoutSpacing.md),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text(BoardCopy.cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _create,
          child: _busy
              ? const SizedBox.square(
                  dimension: LookoutSpacing.xl,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text(BoardCopy.create),
        ),
      ],
    );
  }
}

Widget? _noCounter(
  BuildContext context, {
  required int currentLength,
  required bool isFocused,
  required int? maxLength,
}) => null;
