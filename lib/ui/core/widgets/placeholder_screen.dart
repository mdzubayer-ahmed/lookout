import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Temporary body for a route whose real screen is built in a later slice.
class PlaceholderScreen extends StatelessWidget {
  const PlaceholderScreen({
    super.key,
    required this.title,
    required this.route,
    this.details = const [],
  });

  /// App-bar title, as named in SPEC.md section 2.
  final String title;

  /// Route pattern this screen answers, shown for orientation.
  final String route;

  /// Extra lines, such as the route parameters that were received.
  final List<String> details;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Padding(
        padding: const EdgeInsets.all(LookoutSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$title placeholder', style: textTheme.titleMedium),
            const SizedBox(height: LookoutSpacing.sm),
            Text(route, style: textTheme.bodySmall),
            for (final line in details) Text(line, style: textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
