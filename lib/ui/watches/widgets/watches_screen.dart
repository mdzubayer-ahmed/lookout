import 'package:flutter/material.dart';

import '../../core/widgets/placeholder_screen.dart';

/// Watches `/watches`. Placeholder until its slice (see PLAN.md).
class WatchesScreen extends StatelessWidget {
  const WatchesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PlaceholderScreen(title: 'Watches', route: '/watches');
  }
}
