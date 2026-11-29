import 'package:flutter/material.dart';

import '../../boards/board_copy.dart';

/// "Cancel" plus a destructive text action (error colour, never a filled
/// button). True when the user confirmed.
Future<bool> confirmAction(
  BuildContext context, {
  required String text,
  required String action,
}) async {
  final scheme = Theme.of(context).colorScheme;
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      content: Text(text),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text(BoardCopy.cancel),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: scheme.error),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(action),
        ),
      ],
    ),
  );
  return yes ?? false;
}
