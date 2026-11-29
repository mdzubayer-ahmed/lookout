import 'package:flutter/material.dart';

import '../../../domain/models/enums.dart';
import '../../../domain/models/watch.dart';
import '../../core/theme/tokens.dart';
import '../../core/watch_presentation.dart';
import '../view_models/watch_details_view_model.dart';

/// What the Edit sheet returns: a save, or a confirmed delete.
sealed class EditResult {
  const EditResult();
}

class EditSaved extends EditResult {
  const EditSaved(this.title, this.kind, this.threshold);

  final String title;
  final ConditionKind kind;
  final double? threshold;
}

class EditDeleted extends EditResult {
  const EditDeleted();
}

/// The card "Alert" text of a condition kind (SPEC 4.1). [target] is the
/// last valid target; before one is typed the amount shows as "…".
String alertText(ConditionKind kind, double? target) => switch (kind) {
  ConditionKind.belowTarget =>
    'at most ${target == null ? r'$…' : formatShortPrice(target)} '
        'or good deal',
  ConditionKind.goodDeal => 'good deal',
  ConditionKind.onSale => 'on sale or good deal',
  ConditionKind.backInStock => 'back in stock',
  ConditionKind.pageChange => 'page changes',
};

/// Edit bottom sheet (SPEC screen 5): title, alert kind, target value,
/// Save, and Delete watch. Type and link cannot change.
class EditWatchSheet extends StatefulWidget {
  const EditWatchSheet({super.key, required this.watch});

  final Watch watch;

  static const titleKey = Key('edit-title');
  static const targetKey = Key('edit-target');
  static const saveKey = Key('edit-save');
  static const deleteKey = Key('edit-delete');

  static Future<EditResult?> show(BuildContext context, Watch watch) =>
      showModalBottomSheet<EditResult>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => EditWatchSheet(watch: watch),
      );

  @override
  State<EditWatchSheet> createState() => _EditWatchSheetState();
}

class _EditWatchSheetState extends State<EditWatchSheet> {
  late final _title = TextEditingController(text: widget.watch.title);
  late final _target = TextEditingController(
    text: widget.watch.condition.threshold == null
        ? ''
        : formatShortPrice(widget.watch.condition.threshold!).substring(1),
  );

  /// The stored kind when the type allows it, else the first allowed kind
  /// (the one the dropdown shows).
  late ConditionKind _kind = _initialKind();

  /// The last valid target typed (or stored), kept for the Alert label.
  late double? _lastTarget = widget.watch.condition.threshold;

  ConditionKind _initialKind() {
    final allowed = widget.watch.type.allowedConditions;
    final stored = widget.watch.condition.kind;
    return allowed.contains(stored) ? stored : allowed.first;
  }

  @override
  void dispose() {
    _title.dispose();
    _target.dispose();
    super.dispose();
  }

  bool get _valid => WatchEditRules.valid(_title.text, _kind, _target.text);

  Future<void> _confirmDelete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: const Text(WatchCopy.deleteConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes == true && mounted) {
      Navigator.pop(context, const EditDeleted());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final kinds = widget.watch.type.allowedConditions;
    final target = WatchEditRules.parseTarget(_target.text);
    if (target != null) _lastTarget = target;
    return Padding(
      padding: EdgeInsets.only(
        left: LookoutSpacing.lg,
        right: LookoutSpacing.lg,
        top: LookoutSpacing.lg,
        bottom: MediaQuery.viewInsetsOf(context).bottom + LookoutSpacing.lg,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(WatchCopy.edit, style: theme.textTheme.titleLarge),
            const SizedBox(height: LookoutSpacing.lg),
            TextField(
              key: EditWatchSheet.titleKey,
              controller: _title,
              maxLength: WatchEditRules.maxTitleLength,
              decoration: const InputDecoration(labelText: 'Title'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: LookoutSpacing.md),
            DropdownButtonFormField<ConditionKind>(
              initialValue: _kind,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Alert'),
              items: [
                for (final k in kinds)
                  DropdownMenuItem(
                    value: k,
                    child: Text(
                      alertText(k, _lastTarget),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: kinds.length < 2
                  ? null
                  : (k) => setState(() => _kind = k ?? _kind),
            ),
            if (_kind == ConditionKind.belowTarget) ...[
              const SizedBox(height: LookoutSpacing.md),
              TextField(
                key: EditWatchSheet.targetKey,
                controller: _target,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Target value',
                  prefixText: r'$',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
            const SizedBox(height: LookoutSpacing.xl),
            FilledButton(
              key: EditWatchSheet.saveKey,
              onPressed: _valid
                  ? () => Navigator.pop(
                      context,
                      EditSaved(_title.text, _kind, target),
                    )
                  : null,
              child: const Text(WatchCopy.save),
            ),
            const SizedBox(height: LookoutSpacing.sm),
            TextButton(
              key: EditWatchSheet.deleteKey,
              style: TextButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
              ),
              onPressed: _confirmDelete,
              child: const Text(WatchCopy.deleteWatch),
            ),
          ],
        ),
      ),
    );
  }
}
