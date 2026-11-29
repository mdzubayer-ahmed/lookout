import 'package:flutter/material.dart';

import '../../core/widgets/placeholder_screen.dart';

/// Watch details `/watches/:id`. Placeholder until its slice (see PLAN.md).
class WatchDetailsScreen extends StatelessWidget {
  const WatchDetailsScreen({super.key, required this.watchId});

  final String watchId;

  @override
  Widget build(BuildContext context) {
    return PlaceholderScreen(
      title: 'Watch details',
      route: '/watches/:id',
      details: ['id: $watchId'],
    );
  }
}
