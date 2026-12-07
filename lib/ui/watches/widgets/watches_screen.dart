import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../routing/routes.dart';
import '../../core/theme/tokens.dart';
import '../../core/watch_presentation.dart';
import '../../../domain/models/model_status.dart';
import '../../core/widgets/state_views.dart';
import '../view_models/model_prompt_view_model.dart';
import '../view_models/watches_view_model.dart';
import '../watches_copy.dart';
import 'watch_card.dart';
import 'watch_filter_bar.dart';

/// Watches `/watches` (SPEC screen 2, wireframe 2).
class WatchesScreen extends ConsumerStatefulWidget {
  const WatchesScreen({super.key});

  static const askKey = Key('watches-ask');
  static const notificationsBannerKey = Key('watches-notifications-banner');
  static const modelDownloadKey = Key('watches-model-download');
  static const modelLaterKey = Key('watches-model-later');

  @override
  ConsumerState<WatchesScreen> createState() => _WatchesScreenState();
}

class _WatchesScreenState extends ConsumerState<WatchesScreen> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Back from Android's settings: the permission may have changed.
    _lifecycle = AppLifecycleListener(
      onResume: ref
          .read(watchesViewModelProvider.notifier)
          .refreshNotifications,
    );
    // First thing after sign-in: offer the on-device model if none is
    // installed (owner request 2026-12-07).
    WidgetsBinding.instance.addPostFrameCallback((_) => _askForModel());
  }

  Future<void> _askForModel() async {
    final vm = ref.read(modelPromptViewModelProvider.notifier);
    final info = await vm.takePrompt();
    if (info == null || !mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(ModelPromptCopy.title),
        content: Text(ModelPromptCopy.body(info.sizeLabel)),
        actions: [
          TextButton(
            key: WatchesScreen.modelLaterKey,
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(ModelPromptCopy.later),
          ),
          FilledButton(
            key: WatchesScreen.modelDownloadKey,
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(ModelPromptCopy.download),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(content: Text(ModelPromptCopy.started)),
    );
    final result = await vm.download();
    final note = switch (result) {
      ModelStatus(isReady: true) => ModelPromptCopy.ready,
      ModelStatus(issue: ModelIssue.needsWifi) => ModelPromptCopy.needsWifi,
      ModelStatus(state: ModelState.downloading) => null,
      _ => ModelPromptCopy.failed,
    };
    if (note == null || !mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(note)));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(watchesViewModelProvider);
    final vm = ref.read(watchesViewModelProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text(WatchCopy.watchesTitle)),
      floatingActionButton: FloatingActionButton.extended(
        key: WatchesScreen.askKey,
        onPressed: () => context.push(Routes.newWatch),
        label: const Text(WatchCopy.ask),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            children: [
              WatchFilterBar(selected: state.filter, onSelected: vm.select),
              const SizedBox(height: LookoutSpacing.sm),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    LookoutSpacing.lg,
                    0,
                    LookoutSpacing.lg,
                    // Room for "+ Ask" above the last card.
                    LookoutSpacing.xxl * 3,
                  ),
                  children: [
                    if (state.notificationsOff)
                      Padding(
                        padding: const EdgeInsets.only(
                          bottom: LookoutSpacing.sm,
                        ),
                        child: ErrorBanner(
                          key: WatchesScreen.notificationsBannerKey,
                          neutral: true,
                          text: WatchCopy.notificationsOff,
                          actionLabel: WatchCopy.turnOn,
                          onAction: vm.turnOnNotifications,
                        ),
                      ),
                    if (state.error != null)
                      Padding(
                        padding: const EdgeInsets.only(
                          bottom: LookoutSpacing.sm,
                        ),
                        child: ErrorBanner(
                          text: state.error!,
                          actionLabel: WatchCopy.retry,
                          onAction: vm.retry,
                        ),
                      ),
                    if (state.loading) const LoadingList(),
                    if (state.emptyText != null)
                      EmptyState(
                        icon: Icons.visibility_outlined,
                        text: state.emptyText!,
                      ),
                    for (final card in state.cards)
                      Padding(
                        padding: const EdgeInsets.only(
                          bottom: LookoutSpacing.sm,
                        ),
                        child: WatchCard(
                          data: card,
                          onTap: () => context.push(Routes.watch(card.id)),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
