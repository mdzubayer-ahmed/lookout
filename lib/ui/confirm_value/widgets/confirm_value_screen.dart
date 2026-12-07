import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../domain/models/candidate.dart';
import '../../../routing/routes.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/watch_presentation.dart';
import '../../core/widgets/state_views.dart';
import '../confirm_copy.dart';
import '../view_models/confirm_value_view_model.dart';

/// Confirm value `/watches/new/confirm` (SPEC screen 4, wireframe 4).
class ConfirmValueScreen extends ConsumerStatefulWidget {
  const ConfirmValueScreen({super.key, this.watchId, this.boardId});

  /// Watch id when confirming the value again (`?watch=`).
  final String? watchId;

  /// Board id when confirming a board target (`?board=`).
  final String? boardId;

  static const saveKey = Key('confirm-save');
  static const pickKey = Key('confirm-pick');
  static const retryKey = Key('confirm-retry');
  static const backKey = Key('confirm-back');
  static Key optionKey(int index) => Key('confirm-option-$index');

  @override
  ConsumerState<ConfirmValueScreen> createState() => _ConfirmValueScreenState();
}

class _ConfirmValueScreenState extends ConsumerState<ConfirmValueScreen> {
  ConfirmArgs get _args => (watchId: widget.watchId, boardId: widget.boardId);

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        ref.read(confirmValueViewModelProvider(_args).notifier).load();
      }
    });
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.watches);
    }
  }

  Future<void> _pick(ConfirmValueState state) async {
    final index = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.8,
      ),
      builder: (_) => _CandidateSheet(
        candidates: state.candidates,
        selected: state.selected,
      ),
    );
    if (index != null && mounted) {
      ref.read(confirmValueViewModelProvider(_args).notifier).pick(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = confirmValueViewModelProvider(_args);
    final state = ref.watch(provider);
    final vm = ref.read(provider.notifier);

    ref.listen(provider, (prev, next) {
      if (prev?.phase != ConfirmPhase.saved &&
          next.phase == ConfirmPhase.saved) {
        if (next.mode == ConfirmMode.newWatch) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text(ConfirmCopy.watchSaved)));
          context.go(Routes.watches);
        } else if (next.mode == ConfirmMode.board) {
          // The target is saved: show it on its board, not the New target
          // form underneath.
          context.go(Routes.board(widget.boardId!));
        } else {
          _back();
        }
      }
    });

    final body = switch (state.phase) {
      ConfirmPhase.loading => const _Loading(),
      ConfirmPhase.failed => _Failed(
        text: state.errorText,
        onRetry: state.canRetry ? vm.load : null,
        onBack: _back,
      ),
      ConfirmPhase.noCandidates => _NoValues(onBack: _back),
      ConfirmPhase.ready || ConfirmPhase.saving || ConfirmPhase.saved => _Ready(
        state: state,
        onSave: vm.save,
        onPick: () => _pick(state),
      ),
    };

    return Scaffold(
      appBar: AppBar(title: const Text(ConfirmCopy.title)),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(LookoutSpacing.lg),
            child: body,
          ),
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: ConfirmCopy.loading,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: LookoutSpacing.xxl),
        child: Column(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: LookoutSpacing.lg),
            Text(
              ConfirmCopy.loading,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ],
        ),
      ),
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({
    required this.text,
    required this.onRetry,
    required this.onBack,
  });

  final String? text;
  final VoidCallback? onRetry;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Column(
            children: [
              ExcludeSemantics(
                child: Icon(
                  Icons.error_outline,
                  size: LookoutSpacing.touchTarget,
                  color: theme.colorScheme.error,
                ),
              ),
              const SizedBox(height: LookoutSpacing.lg),
              Text(
                ConfirmCopy.pageError,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              if (text != null) ...[
                const SizedBox(height: LookoutSpacing.sm),
                Text(
                  text!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: LookoutSpacing.xl),
        if (onRetry != null) ...[
          FilledButton(
            key: ConfirmValueScreen.retryKey,
            onPressed: onRetry,
            child: const Text(ConfirmCopy.tryAgain),
          ),
          const SizedBox(height: LookoutSpacing.sm),
        ],
        OutlinedButton(
          key: ConfirmValueScreen.backKey,
          onPressed: onBack,
          child: const Text(ConfirmCopy.back),
        ),
      ],
    );
  }
}

class _NoValues extends StatelessWidget {
  const _NoValues({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const EmptyState(icon: Icons.search_off, text: ConfirmCopy.noValues),
        OutlinedButton(
          key: ConfirmValueScreen.backKey,
          onPressed: onBack,
          child: const Text(ConfirmCopy.back),
        ),
      ],
    );
  }
}

String _valueText(Candidate c) {
  final v = c.value;
  if (v != null) return formatPrice(v);
  final stock = c.inStock;
  if (stock != null) {
    return stock ? ConfirmCopy.inStock : ConfirmCopy.outOfStock;
  }
  return c.context;
}

class _Ready extends StatelessWidget {
  const _Ready({
    required this.state,
    required this.onSave,
    required this.onPick,
  });

  final ConfirmValueState state;
  final VoidCallback onSave;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = lookoutPalette(context);
    final c = state.highlighted!;
    final saving = state.phase == ConfirmPhase.saving;
    final label = switch (state.mode) {
      ConfirmMode.again => ConfirmCopy.useValue,
      ConfirmMode.board => ConfirmCopy.addTarget,
      ConfirmMode.newWatch => ConfirmCopy.saveWatch,
    };
    final was = c.wasValue;
    final detail = c.detail;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            ConfirmCopy.question(state.type),
            style: theme.textTheme.titleLarge,
          ),
        ),
        const SizedBox(height: LookoutSpacing.lg),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(LookoutSpacing.lg),
          decoration: BoxDecoration(
            color: p.highlight,
            borderRadius: BorderRadius.circular(LookoutRadii.highlight),
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: p.onHighlight),
            child: Semantics(
              container: true,
              label: ConfirmCopy.highlighted([
                if (state.title.isNotEmpty) state.title,
                _valueText(c),
                if (was != null) ConfirmCopy.wasPrice(was),
                ?detail,
              ]),
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (state.title.isNotEmpty)
                    Text(state.title, style: theme.textTheme.titleMedium),
                  Text(
                    _valueText(c),
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: p.onHighlight,
                    ),
                  ),
                  if (was != null) Text(ConfirmCopy.wasPrice(was)),
                  if (detail != null) Text(detail),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: LookoutSpacing.md),
        Text(
          ConfirmCopy.foundIn(c.sourceKind),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: LookoutSpacing.xs),
        // Only a number the page really writes, in its text or its product
        // data (SPEC 2.4, SourceKind.isStructured).
        if (c.value != null)
          Row(
            children: [
              ExcludeSemantics(
                child: Icon(Icons.check_circle, color: p.success),
              ),
              const SizedBox(width: LookoutSpacing.sm),
              Expanded(
                child: Text(
                  c.inPage
                      ? ConfirmCopy.appearsInPage
                      : ConfirmCopy.inProductData,
                  style: theme.textTheme.bodyMedium?.copyWith(color: p.success),
                ),
              ),
            ],
          ),
        if (state.errorText != null) ...[
          const SizedBox(height: LookoutSpacing.md),
          Semantics(
            liveRegion: true,
            child: Text(
              state.errorText!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        ],
        const SizedBox(height: LookoutSpacing.xl),
        FilledButton(
          key: ConfirmValueScreen.saveKey,
          onPressed: saving ? null : onSave,
          child: saving
              ? Semantics(
                  label: ConfirmCopy.saving,
                  child: const SizedBox(
                    width: LookoutSpacing.lg + LookoutSpacing.xs,
                    height: LookoutSpacing.lg + LookoutSpacing.xs,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : Text(label),
        ),
        const SizedBox(height: LookoutSpacing.sm),
        OutlinedButton(
          key: ConfirmValueScreen.pickKey,
          onPressed: saving ? null : onPick,
          child: const Text(ConfirmCopy.pickAnother),
        ),
      ],
    );
  }
}

/// Bottom sheet: up to 8 numbered candidates; tapping one returns its index.
class _CandidateSheet extends StatelessWidget {
  const _CandidateSheet({required this.candidates, required this.selected});

  final List<Candidate> candidates;
  final int selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: LookoutSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: LookoutSpacing.lg,
              ),
              child: Semantics(
                header: true,
                child: Text(
                  ConfirmCopy.pickAnother,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ),
            for (var i = 0; i < candidates.length; i++)
              _OptionRow(
                index: i,
                candidate: candidates[i],
                selected: i == selected,
              ),
          ],
        ),
      ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.index,
    required this.candidate,
    required this.selected,
  });

  final int index;
  final Candidate candidate;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = lookoutPalette(context);
    final c = candidate;
    final value = _valueText(c);
    final showContext = c.value != null || c.inStock != null;
    return Semantics(
      button: true,
      selected: selected,
      // excludeSemantics drops the InkWell's own tap action, so say it here.
      onTap: () => Navigator.of(context).pop(index),
      label: ConfirmCopy.option(
        index + 1,
        value,
        showContext ? c.context : null,
      ),
      excludeSemantics: true,
      child: InkWell(
        key: ConfirmValueScreen.optionKey(index),
        onTap: () => Navigator.of(context).pop(index),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: LookoutSpacing.touchTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: LookoutSpacing.lg,
              vertical: LookoutSpacing.sm,
            ),
            child: Row(
              children: [
                Text('${index + 1}.', style: theme.textTheme.titleMedium),
                const SizedBox(width: LookoutSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(value, style: theme.textTheme.titleMedium),
                      if (showContext)
                        Text(c.context, style: theme.textTheme.bodyMedium),
                    ],
                  ),
                ),
                if (selected) Icon(Icons.check, color: p.success),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
