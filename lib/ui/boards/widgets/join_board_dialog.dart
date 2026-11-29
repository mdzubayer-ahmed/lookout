import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/join_code.dart';
import '../../core/theme/tokens.dart';
import '../board_copy.dart';
import '../view_models/boards_view_model.dart';

/// Upper-cases the code as it is typed and adds the dash after three.
class JoinCodeFormatter extends TextInputFormatter {
  const JoinCodeFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = JoinCode.format(newValue.text);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Join with code (SPEC screen 7). Pops with the board id on success.
class JoinBoardDialog extends ConsumerStatefulWidget {
  const JoinBoardDialog({super.key});

  @override
  ConsumerState<JoinBoardDialog> createState() => _JoinBoardDialogState();
}

class _JoinBoardDialogState extends ConsumerState<JoinBoardDialog> {
  final _code = TextEditingController();
  final _name = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    setState(() => _busy = true);
    final id = await ref
        .read(boardsViewModelProvider.notifier)
        .join(_code.text, _name.text);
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
    final error = ref.watch(boardsViewModelProvider).joinError;
    return AlertDialog(
      title: const Text(BoardCopy.joinTitle),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _code,
            enabled: !_busy,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: const [JoinCodeFormatter()],
            decoration: const InputDecoration(
              labelText: BoardCopy.codeLabel,
              hintText: BoardCopy.codeHint,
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
          onPressed: _busy ? null : _join,
          child: _busy
              ? const SizedBox.square(
                  dimension: LookoutSpacing.xl,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text(BoardCopy.join),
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
