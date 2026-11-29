import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../view_models/settings_view_model.dart';

/// Settings `/settings`. Placeholder until its slice (T11), apart from the
/// Account section: the signed-in email and "Sign out".
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final email = ref.watch(settingsViewModelProvider);
    final theme = Theme.of(context);
    final text = theme.textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(LookoutSpacing.lg),
        children: [
          Text('Settings placeholder', style: text.titleMedium),
          const SizedBox(height: LookoutSpacing.sm),
          Text('/settings', style: text.bodySmall),
          const SizedBox(height: LookoutSpacing.xl),
          Text(
            'Account',
            style: text.labelMedium?.copyWith(color: theme.colorScheme.primary),
          ),
          const SizedBox(height: LookoutSpacing.sm),
          if (email != null) Text(email, style: text.bodyLarge),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final error = await ref
                    .read(settingsViewModelProvider.notifier)
                    .signOut();
                if (error != null) {
                  messenger.showSnackBar(SnackBar(content: Text(error)));
                }
              },
              child: const Text('Sign out'),
            ),
          ),
        ],
      ),
    );
  }
}
