import 'package:flutter/material.dart';

import '../../core/widgets/placeholder_screen.dart';

/// New watch `/watches/new`. Placeholder until its slice (see PLAN.md).
class NewWatchScreen extends StatelessWidget {
  const NewWatchScreen({super.key, this.boardId});

  /// Board id when adding a board target (`?board=`).
  final String? boardId;

  @override
  Widget build(BuildContext context) {
    return PlaceholderScreen(
      title: 'New watch',
      route: '/watches/new',
      details: [if (boardId != null) 'board: $boardId'],
    );
  }
}
