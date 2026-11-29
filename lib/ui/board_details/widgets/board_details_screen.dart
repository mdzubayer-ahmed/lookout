import 'package:flutter/material.dart';

import '../../core/widgets/placeholder_screen.dart';

/// Board details `/boards/:id`. Placeholder until its slice (see PLAN.md).
class BoardDetailsScreen extends StatelessWidget {
  const BoardDetailsScreen({super.key, required this.boardId});

  final String boardId;

  @override
  Widget build(BuildContext context) {
    return PlaceholderScreen(
      title: 'Board details',
      route: '/boards/:id',
      details: ['id: $boardId'],
    );
  }
}
