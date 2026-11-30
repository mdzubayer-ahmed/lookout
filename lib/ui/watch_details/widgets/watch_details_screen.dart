import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../routing/routes.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/watch_presentation.dart';
import '../../core/widgets/state_views.dart';
import '../../core/widgets/status_chip.dart';
import '../check_copy.dart';
import '../view_models/watch_details_view_model.dart';
import 'edit_watch_sheet.dart';
import 'price_chart.dart';

/// Watch details `/watches/:id` (SPEC screen 5, wireframe 5).
class WatchDetailsScreen extends ConsumerWidget {
  const WatchDetailsScreen({super.key, required this.watchId});

  final String watchId;

  static const pauseKey = Key('details-pause');
  static const editKey = Key('details-edit');
  static const checkNowKey = Key('details-check-now');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = watchDetailsViewModelProvider(watchId);
    final state = ref.watch(provider);
    final vm = ref.read(provider.notifier);

    void showError(String? error) {
      if (error != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error), duration: CheckCopy.snackbarTime),
        );
      }
    }

    Future<void> edit() async {
      final watch = state.watch;
      if (watch == null) return;
      final result = await EditWatchSheet.show(context, watch);
      switch (result) {
        case EditSaved(:final title, :final kind, :final threshold):
          showError(
            await vm.edit(title: title, kind: kind, threshold: threshold),
          );
        case EditDeleted():
          final error = await vm.delete();
          if (error == null && context.mounted) {
            context.go(Routes.watches);
          }
          showError(error);
        case null:
          break;
      }
    }

    final body = switch (state.phase) {
      DetailsPhase.loading => const Padding(
        padding: EdgeInsets.all(LookoutSpacing.lg),
        child: LoadingList(),
      ),
      DetailsPhase.error => Padding(
        padding: const EdgeInsets.all(LookoutSpacing.lg),
        child: ErrorBanner(
          text: WatchCopy.detailsError,
          actionLabel: WatchCopy.retry,
          onAction: vm.retry,
        ),
      ),
      DetailsPhase.notFound => _NotFound(
        onBack: () => context.go(Routes.watches),
      ),
      DetailsPhase.ready => _Details(
        state: state,
        onConfirm: () => context.push(
          '${Routes.confirmValue}?watch=${Uri.encodeQueryComponent(watchId)}',
        ),
        onEdit: edit,
        onCheckNow: () async => showError(await vm.checkNow()),
        onTogglePause: () async =>
            showError(await (state.isPaused ? vm.resume() : vm.pause())),
      ),
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(state.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: body,
        ),
      ),
    );
  }
}

class _NotFound extends StatelessWidget {
  const _NotFound({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(LookoutSpacing.lg),
      child: Column(
        children: [
          const EmptyState(
            icon: Icons.visibility_off_outlined,
            text: WatchCopy.notFound,
          ),
          FilledButton(
            onPressed: onBack,
            child: const Text(WatchCopy.backToWatches),
          ),
        ],
      ),
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({
    required this.state,
    required this.onConfirm,
    required this.onEdit,
    required this.onCheckNow,
    required this.onTogglePause,
  });

  final WatchDetailsState state;
  final VoidCallback onConfirm;
  final VoidCallback onEdit;
  final VoidCallback onCheckNow;
  final VoidCallback onTogglePause;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = lookoutPalette(context);
    final caption = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return ListView(
      padding: const EdgeInsets.all(LookoutSpacing.lg),
      children: [
        if (state.needsAttention) ...[
          Container(
            padding: const EdgeInsets.all(LookoutSpacing.md),
            decoration: BoxDecoration(
              color: p.warningContainer,
              borderRadius: BorderRadius.circular(LookoutRadii.panel),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.error_outline, color: p.warning),
                    const SizedBox(width: LookoutSpacing.sm),
                    Expanded(
                      child: Text(
                        WatchCopy.needsAttentionBanner,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: p.warning,
                        ),
                      ),
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: onConfirm,
                    child: const Text(WatchCopy.confirmValue),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: LookoutSpacing.lg),
        ],
        Wrap(
          spacing: LookoutSpacing.md,
          runSpacing: LookoutSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              state.bigValue,
              style: theme.textTheme.displaySmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (state.status != null) StatusChip(label: state.status!),
          ],
        ),
        const SizedBox(height: LookoutSpacing.lg),
        if (state.chart != null) PriceChart(data: state.chart!),
        if (state.fewChecks)
          Text(WatchCopy.fewChecks, style: theme.textTheme.bodyLarge),
        if (state.why != null) ...[
          const SizedBox(height: LookoutSpacing.lg),
          Text(state.why!, style: theme.textTheme.titleMedium),
        ],
        const SizedBox(height: LookoutSpacing.md),
        if (state.lastChange != null) Text(state.lastChange!, style: caption),
        if (state.lastCheck != null)
          // A live region: a finished check is announced.
          Semantics(
            liveRegion: true,
            child: Text(state.lastCheck!, style: caption),
          ),
        if (state.source != null) Text(state.source!, style: caption),
        const SizedBox(height: LookoutSpacing.xl),
        Wrap(
          spacing: LookoutSpacing.sm,
          runSpacing: LookoutSpacing.sm,
          children: [
            FilledButton(
              key: WatchDetailsScreen.checkNowKey,
              onPressed: state.checking || state.isPaused ? null : onCheckNow,
              child: state.checking
                  ? const SizedBox(
                      width: LookoutSpacing.lg,
                      height: LookoutSpacing.lg,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        semanticsLabel: CheckCopy.checking,
                      ),
                    )
                  : const Text(WatchCopy.checkNow),
            ),
            OutlinedButton(
              key: WatchDetailsScreen.editKey,
              onPressed: onEdit,
              child: const Text(WatchCopy.edit),
            ),
            OutlinedButton(
              key: WatchDetailsScreen.pauseKey,
              onPressed: onTogglePause,
              child: Text(state.isPaused ? WatchCopy.resume : WatchCopy.pause),
            ),
          ],
        ),
      ],
    );
  }
}
