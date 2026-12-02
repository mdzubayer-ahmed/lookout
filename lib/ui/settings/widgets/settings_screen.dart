import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/alert_settings.dart';
import '../../../domain/models/model_status.dart';
import '../../core/theme/tokens.dart';
import '../settings_copy.dart';
import '../view_models/settings_view_model.dart';

/// Settings `/settings` (SPEC 9): Alerts, On-device AI, Sources, Account.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  static const keyRowKey = Key('settings.ticketmasterKey');
  static const keyFieldKey = Key('settings.keyField');
  static const quietRowKey = Key('settings.quietHours');
  static const repeatRowKey = Key('settings.repeat');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsViewModelProvider);
    final vm = ref.read(settingsViewModelProvider.notifier);
    final theme = Theme.of(context);
    final text = theme.textTheme;

    Widget header(String label) => Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          LookoutSpacing.lg,
          LookoutSpacing.xl,
          LookoutSpacing.lg,
          LookoutSpacing.xs,
        ),
        child: Text(
          label,
          style: text.labelMedium?.copyWith(color: theme.colorScheme.primary),
        ),
      ),
    );

    final model = s.model;
    if (!s.loaded) {
      return Scaffold(
        appBar: AppBar(title: const Text(SettingsCopy.title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text(SettingsCopy.title)),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header(SettingsCopy.alerts),
            ListTile(
              key: quietRowKey,
              title: const Text(SettingsCopy.quietHours),
              subtitle: Text(
                SettingsCopy.quietHoursValue(
                  s.alerts.quietStartMinute,
                  s.alerts.quietEndMinute,
                ),
              ),
              onTap: () => _pickQuietHours(context, s.alerts, vm),
            ),
            ListTile(
              key: repeatRowKey,
              title: const Text(SettingsCopy.repeatAfter),
              subtitle: Text(SettingsCopy.days(s.alerts.repeatAfterDays)),
              onTap: () => _pickRepeat(context, s.alerts, vm),
            ),
            header(SettingsCopy.onDeviceAi),
            ListTile(
              title: const Text(SettingsCopy.model),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(SettingsCopy.modelRow(model)),
                  if (SettingsCopy.modelNote(model) case final note?)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        note,
                        style: text.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
              trailing: switch (model.state) {
                ModelState.notInstalled => _modelButton(
                  SettingsCopy.download,
                  vm,
                ),
                ModelState.error => _modelButton(SettingsCopy.retry, vm),
                ModelState.downloading => SizedBox(
                  width: LookoutSpacing.xl,
                  height: LookoutSpacing.xl,
                  child: CircularProgressIndicator(
                    value: model.progress,
                    semanticsLabel: SettingsCopy.downloadingLabel(
                      model.progress,
                    ),
                  ),
                ),
                _ => null,
              },
            ),
            SwitchListTile(
              title: const Text(SettingsCopy.wifiOnly),
              value: s.wifiOnly,
              onChanged: vm.setWifiOnly,
            ),
            header(SettingsCopy.sources),
            ListTile(
              key: keyRowKey,
              title: const Text(SettingsCopy.ticketmasterKey),
              subtitle: Text(
                s.hasKey ? SettingsCopy.keySaved : SettingsCopy.keyNotSet,
              ),
              onTap: () => _editKey(context, vm, s.hasKey),
            ),
            header(SettingsCopy.account),
            if (s.email != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: LookoutSpacing.lg,
                ),
                child: Semantics(
                  label: 'Signed in as ${s.email}',
                  excludeSemantics: true,
                  child: Text(
                    s.email!,
                    style: text.bodyLarge,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: LookoutSpacing.sm,
                ),
                child: TextButton(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final error = await vm.signOut();
                    if (error != null) {
                      messenger.showSnackBar(SnackBar(content: Text(error)));
                    }
                  },
                  child: const Text(SettingsCopy.signOut),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _modelButton(String label, SettingsViewModel vm) => Semantics(
    label: SettingsCopy.downloadModelLabel,
    container: true,
    button: true,
    excludeSemantics: true,
    onTap: vm.downloadModel,
    child: TextButton(
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: vm.downloadModel,
      child: Text(label),
    ),
  );

  static void _snack(BuildContext context, String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _pickQuietHours(
    BuildContext context,
    AlertSettings a,
    SettingsViewModel vm,
  ) async {
    TimeOfDay of(int m) => TimeOfDay(hour: m ~/ 60, minute: m % 60);
    final start = await showTimePicker(
      context: context,
      initialTime: of(a.quietStartMinute),
      helpText: 'Quiet hours start',
    );
    if (start == null || !context.mounted) return;
    final end = await showTimePicker(
      context: context,
      initialTime: of(a.quietEndMinute),
      helpText: 'Quiet hours end',
    );
    if (end == null) return;
    final error = await vm.setQuietHours(
      start: start.hour * 60 + start.minute,
      end: end.hour * 60 + end.minute,
    );
    if (error != null && context.mounted) _snack(context, error);
  }

  Future<void> _pickRepeat(
    BuildContext context,
    AlertSettings a,
    SettingsViewModel vm,
  ) async {
    final picked = await showDialog<int>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text(SettingsCopy.repeatAfter),
        children: [
          for (final d in AlertSettings.repeatChoices)
            Semantics(
              selected: d == a.repeatAfterDays,
              child: SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, d),
                child: Row(
                  children: [
                    Expanded(child: Text(SettingsCopy.days(d))),
                    if (d == a.repeatAfterDays) const Icon(Icons.check),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
    if (picked == null) return;
    final error = await vm.setRepeatAfter(picked);
    if (error != null && context.mounted) _snack(context, error);
  }

  Future<void> _editKey(
    BuildContext context,
    SettingsViewModel vm,
    bool hasKey,
  ) => showDialog<void>(
    context: context,
    builder: (_) => _KeyDialog(vm: vm, hasKey: hasKey),
  );
}

class _KeyDialog extends StatefulWidget {
  const _KeyDialog({required this.vm, required this.hasKey});

  final SettingsViewModel vm;
  final bool hasKey;

  @override
  State<_KeyDialog> createState() => _KeyDialogState();
}

class _KeyDialogState extends State<_KeyDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// True while a save or remove runs: a second tap would run it again and
  /// pop twice, closing Settings too (B67).
  bool _busy = false;

  Future<void> _save() => _once(() => widget.vm.saveKey(_controller.text));

  Future<void> _remove() => _once(widget.vm.removeKey);

  Future<void> _once(Future<String?> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    final String? error;
    try {
      error = await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    _controller.clear();
    // The dialog stays mounted while it animates out: only pop it while it
    // is still the top route, never Settings underneath (B67).
    if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: const Text(SettingsCopy.keyDialogTitle),
      content: TextField(
        key: SettingsScreen.keyFieldKey,
        controller: _controller,
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          labelText: SettingsCopy.keyField,
          errorText: _error,
        ),
      ),
      actions: [
        TextButton(
          onPressed: widget.hasKey && !_busy ? _remove : null,
          child: const Text(SettingsCopy.removeKey),
        ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text(SettingsCopy.cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text(SettingsCopy.save),
        ),
      ],
    ),
  );
}
