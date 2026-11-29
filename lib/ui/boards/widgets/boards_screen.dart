import 'package:flutter/material.dart';

import '../../core/widgets/placeholder_screen.dart';

/// Boards `/boards`. Placeholder until its slice (see PLAN.md).
class BoardsScreen extends StatelessWidget {
  const BoardsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PlaceholderScreen(title: 'Boards', route: '/boards');
  }
}
