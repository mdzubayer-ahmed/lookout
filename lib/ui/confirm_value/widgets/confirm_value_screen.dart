import 'package:flutter/material.dart';

import '../../core/widgets/placeholder_screen.dart';

/// Confirm value `/watches/new/confirm`. Placeholder until its slice (see PLAN.md).
class ConfirmValueScreen extends StatelessWidget {
  const ConfirmValueScreen({super.key, this.watchId, this.boardId});

  /// Watch id when confirming the value again (`?watch=`).
  final String? watchId;

  /// Board id when confirming a board target (`?board=`).
  final String? boardId;

  @override
  Widget build(BuildContext context) {
    return PlaceholderScreen(
      title: 'Confirm value',
      route: '/watches/new/confirm',
      details: [
        if (watchId != null) 'watch: $watchId',
        if (boardId != null) 'board: $boardId',
      ],
    );
  }
}
