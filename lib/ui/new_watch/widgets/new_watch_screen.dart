import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../domain/link_rules.dart';
import '../../../domain/models/enums.dart';
import '../../../domain/models/watch_card.dart';
import '../../../domain/price_text.dart';
import '../../../domain/watch_draft_validator.dart';
import '../../../routing/routes.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../new_watch_copy.dart';
import '../view_models/new_watch_view_model.dart';

/// New watch `/watches/new` (SPEC screen 3, wireframe 3).
class NewWatchScreen extends ConsumerStatefulWidget {
  const NewWatchScreen({super.key, this.boardId, this.link});

  /// Board id when adding a board target (`?board=`).
  final String? boardId;

  /// Link to start with (`?link=`, from a shared link).
  final String? link;

  static const requestKey = Key('new-watch-request');
  static const linkKey = Key('new-watch-link');
  static const createKey = Key('new-watch-create');
  static const editKey = Key('new-watch-edit');
  static const nextKey = Key('new-watch-next');
  static const cardKey = Key('new-watch-card');
  static const typeKey = Key('new-watch-type');
  static const titleKey = Key('new-watch-title');
  static const cardLinkKey = Key('new-watch-card-link');
  static const kindKey = Key('new-watch-kind');
  static const targetKey = Key('new-watch-target');

  @override
  ConsumerState<NewWatchScreen> createState() => _NewWatchScreenState();
}

class _NewWatchScreenState extends ConsumerState<NewWatchScreen> {
  late final TextEditingController _link;
  final _cardAnchor = GlobalKey();

  NewWatchArgs get _args => (boardId: widget.boardId, link: widget.link);

  @override
  void initState() {
    super.initState();
    _link = TextEditingController(text: widget.link ?? '');
  }

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  void _next() {
    final draft = ref.read(newWatchViewModelProvider(_args).notifier).next();
    if (draft == null) return;
    final board = widget.boardId;
    context.push(
      board == null
          ? Routes.confirmValue
          : '${Routes.confirmValue}?board=${Uri.encodeQueryComponent(board)}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = newWatchViewModelProvider(_args);
    final state = ref.watch(provider);
    final vm = ref.read(provider.notifier);

    // The cascade can fill the link from the request text.
    ref.listen(provider.select((s) => s.link), (_, link) {
      if (link != _link.text) _link.text = link;
    });

    // After Create, bring the card into view (the keyboard may cover it).
    ref.listen(provider.select((s) => s.phase), (before, now) {
      if (before == NewWatchPhase.working && now != NewWatchPhase.working) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final ctx = _cardAnchor.currentContext;
          if (mounted && ctx != null) {
            Scrollable.ensureVisible(
              ctx,
              duration: const Duration(milliseconds: 200),
            );
          }
        });
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(
          state.isBoard ? NewWatchCopy.boardTitle : NewWatchCopy.title,
        ),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(LookoutSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: NewWatchScreen.requestKey,
                  enabled: !state.working,
                  minLines: 3,
                  maxLines: 6,
                  maxLength: 300,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: NewWatchCopy.requestLabel,
                    alignLabelWithHint: true,
                  ),
                  onChanged: vm.setRequest,
                ),
                const SizedBox(height: LookoutSpacing.md),
                TextField(
                  key: NewWatchScreen.linkKey,
                  controller: _link,
                  enabled: !state.working,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  maxLength: LinkRules.maxLength,
                  decoration: const InputDecoration(
                    labelText: NewWatchCopy.link,
                    counterText: '',
                  ),
                  onChanged: vm.setLink,
                ),
                const SizedBox(height: LookoutSpacing.lg),
                FilledButton(
                  key: NewWatchScreen.createKey,
                  onPressed: state.canCreate ? vm.create : null,
                  child: const Text(NewWatchCopy.create),
                ),
                const SizedBox(height: LookoutSpacing.lg),
                if (state.working) const _Working(),
                if (state.phase == NewWatchPhase.failed)
                  const _Notice(
                    text: NewWatchCopy.aiError,
                    tone: _NoticeTone.error,
                  ),
                if (state.quickRulesOnly && state.cardVisible)
                  const _Notice(
                    text: NewWatchCopy.quickRulesOnly,
                    tone: _NoticeTone.info,
                  ),
                if (state.cardVisible && !state.working)
                  _CardPanel(
                    key: _cardAnchor,
                    state: state,
                    vm: vm,
                    onNext: _next,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Working extends StatelessWidget {
  const _Working();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: NewWatchCopy.working,
      child: ExcludeSemantics(
        child: Row(
          children: [
            const SizedBox(
              width: LookoutSpacing.xl,
              height: LookoutSpacing.xl,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: LookoutSpacing.md),
            Expanded(
              child: Text(
                NewWatchCopy.working,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _NoticeTone { error, info }

class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.tone});

  final String text;
  final _NoticeTone tone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = lookoutPalette(context);
    final (bg, fg, icon) = switch (tone) {
      _NoticeTone.error => (
        scheme.errorContainer,
        scheme.onErrorContainer,
        Icons.error_outline,
      ),
      _NoticeTone.info => (
        palette.infoContainer,
        palette.info,
        Icons.info_outline,
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: LookoutSpacing.md),
      child: Semantics(
        container: true,
        liveRegion: tone == _NoticeTone.error,
        child: Container(
          padding: const EdgeInsets.all(LookoutSpacing.md),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(LookoutRadii.panel),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: fg),
              const SizedBox(width: LookoutSpacing.sm),
              Expanded(
                child: Text(
                  text,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Watch card (check and edit)": rows, then Edit and Next.
class _CardPanel extends StatelessWidget {
  const _CardPanel({
    super.key,
    required this.state,
    required this.vm,
    required this.onNext,
  });

  final NewWatchState state;
  final NewWatchViewModel vm;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: NewWatchScreen.cardKey,
      child: Padding(
        padding: const EdgeInsets.all(LookoutSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(NewWatchCopy.cardTitle, style: theme.textTheme.titleMedium),
            const SizedBox(height: LookoutSpacing.md),
            if (state.editing)
              _EditFields(state: state, vm: vm)
            else
              _ReadRows(state: state),
            const SizedBox(height: LookoutSpacing.lg),
            Wrap(
              spacing: LookoutSpacing.md,
              runSpacing: LookoutSpacing.sm,
              children: [
                OutlinedButton(
                  key: NewWatchScreen.editKey,
                  onPressed: vm.edit,
                  child: Text(
                    state.editing ? NewWatchCopy.done : NewWatchCopy.edit,
                  ),
                ),
                FilledButton(
                  key: NewWatchScreen.nextKey,
                  onPressed: state.canNext ? onNext : null,
                  child: const Text(NewWatchCopy.next),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadRows extends StatelessWidget {
  const _ReadRows({required this.state});

  final NewWatchState state;

  @override
  Widget build(BuildContext context) {
    final card = state.card;
    final e = state.errors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TitleLine(
          key: NewWatchScreen.titleKey,
          title: card.isBlank(CardField.title) ? null : card.title!.trim(),
          error: _err(e, CardField.title),
        ),
        _Row(
          label: NewWatchCopy.rowType,
          value: card.type == null ? null : NewWatchCopy.typeName(card.type!),
          error: _err(e, CardField.type),
        ),
        _Row(
          label: NewWatchCopy.rowSource,
          value: NewWatchCopy.sourceText(card),
          error: _err(e, CardField.link),
        ),
        _Row(
          label: NewWatchCopy.rowAlert,
          value: NewWatchCopy.alertText(card),
          error:
              _err(e, CardField.conditionKind) ?? _err(e, CardField.threshold),
        ),
        const _Row(
          label: NewWatchCopy.rowChecks,
          value: NewWatchCopy.checksValue,
        ),
      ],
    );
  }
}

/// The watch title as a plain heading line (no label).
class _TitleLine extends StatelessWidget {
  const _TitleLine({super.key, this.title, this.error});

  final String? title;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final blank = title == null;
    final extra = error != null && error != NewWatchCopy.fillThisIn
        ? error
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: LookoutSpacing.sm),
      child: Semantics(
        header: true,
        container: true,
        label:
            '${blank ? NewWatchCopy.fillThisIn : title}'
            '${extra == null ? '' : '. $extra'}',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              blank ? NewWatchCopy.fillThisIn : title!,
              style: theme.textTheme.titleLarge?.copyWith(
                color: blank ? lookoutPalette(context).warning : null,
              ),
            ),
            if (extra != null)
              Text(
                extra,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String? _err(Map<CardField, CardError> errors, CardField field) {
  final error = errors[field];
  return error == null ? null : NewWatchCopy.errorText(error, field);
}

/// A label and its value. A blank value reads "Fill this in".
class _Row extends StatelessWidget {
  const _Row({required this.label, this.value, this.error});

  final String label;
  final String? value;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = lookoutPalette(context);
    final blank = value == null;
    final shown = blank ? NewWatchCopy.fillThisIn : value!;
    // A blank value already says "Fill this in"; show other errors too.
    final extra = error != null && error != NewWatchCopy.fillThisIn
        ? error
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: LookoutSpacing.xs),
      child: Semantics(
        container: true,
        label: '$label: $shown${extra == null ? '' : '. $extra'}',
        excludeSemantics: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
              flex: 2,
              child: Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: LookoutSpacing.sm),
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    shown,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: blank ? palette.warning : null,
                    ),
                  ),
                  if (extra != null)
                    Text(
                      extra,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The card with its fields editable in place: type, title, link, alert
/// kind and target value (SPEC screen 3).
class _EditFields extends StatelessWidget {
  const _EditFields({required this.state, required this.vm});

  final NewWatchState state;
  final NewWatchViewModel vm;

  @override
  Widget build(BuildContext context) {
    final card = state.card;
    final rev = state.revision;
    final kinds = card.type?.allowedConditions ?? const <ConditionKind>[];
    const gap = SizedBox(height: LookoutSpacing.md);
    InputDecoration deco(String label, CardField field) =>
        InputDecoration(labelText: label, errorText: _err(state.errors, field));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<WatchType>(
          key: ValueKey('type-$rev-${card.type}'),
          initialValue: card.type,
          isExpanded: true,
          decoration: deco(NewWatchCopy.rowType, CardField.type),
          items: [
            for (final t in state.allowedTypes)
              DropdownMenuItem(value: t, child: Text(NewWatchCopy.typeName(t))),
          ],
          onChanged: (t) {
            if (t != null) vm.setType(t);
          },
        ),
        gap,
        TextFormField(
          key: ValueKey('title-$rev'),
          initialValue: card.title ?? '',
          decoration: deco(NewWatchCopy.fieldTitle, CardField.title),
          textCapitalization: TextCapitalization.sentences,
          onChanged: vm.setTitle,
        ),
        gap,
        TextFormField(
          key: ValueKey('link-$rev-${state.linkRevision}'),
          initialValue: card.link ?? '',
          keyboardType: TextInputType.url,
          autocorrect: false,
          maxLength: LinkRules.maxLength,
          decoration: deco(
            NewWatchCopy.link,
            CardField.link,
          ).copyWith(counterText: ''),
          onChanged: vm.setCardLink,
        ),
        gap,
        DropdownButtonFormField<ConditionKind>(
          key: ValueKey('kind-$rev-${card.type}-${card.conditionKind}'),
          initialValue: card.conditionKind,
          isExpanded: true,
          decoration: deco(NewWatchCopy.fieldAlert, CardField.conditionKind),
          items: [
            for (final k in kinds)
              DropdownMenuItem(value: k, child: Text(NewWatchCopy.kindName(k))),
          ],
          onChanged: kinds.isEmpty
              ? null
              : (k) {
                  if (k != null) vm.setConditionKind(k);
                },
        ),
        if (card.conditionKind == ConditionKind.belowTarget) ...[
          gap,
          TextFormField(
            key: ValueKey('target-$rev'),
            initialValue: card.threshold == null ? '' : _plain(card.threshold!),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: deco(NewWatchCopy.fieldTarget, CardField.threshold),
            onChanged: (text) => vm.setThreshold(_parse(text)),
          ),
        ],
      ],
    );
  }

  static String _plain(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  static double? _parse(String text) => PriceText.parseAmount(text);
}
