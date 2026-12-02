import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/ai_providers.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../data/repositories/check_runner_providers.dart';
import '../../../data/repositories/notice_cleaner.dart';
import '../../../data/repositories/repository_providers.dart';
import '../../../domain/models/alert_settings.dart';
import '../../../domain/models/model_status.dart';
import '../../../domain/ticketmaster_key.dart';
import '../../core/common_copy.dart';
import '../settings_copy.dart';

/// What Settings shows. It holds only whether a key is saved, never the key.
class SettingsState {
  const SettingsState({
    this.email,
    this.alerts = const AlertSettings(),
    this.wifiOnly = true,
    this.hasKey = false,
    this.model = const ModelStatus(ModelState.notInstalled),
    this.loaded = false,
  });

  final String? email;
  final AlertSettings alerts;
  final bool wifiOnly;
  final bool hasKey;
  final ModelStatus model;
  final bool loaded;

  SettingsState copyWith({
    String? email,
    AlertSettings? alerts,
    bool? wifiOnly,
    bool? hasKey,
    ModelStatus? model,
    bool? loaded,
  }) => SettingsState(
    email: email ?? this.email,
    alerts: alerts ?? this.alerts,
    wifiOnly: wifiOnly ?? this.wifiOnly,
    hasKey: hasKey ?? this.hasKey,
    model: model ?? this.model,
    loaded: loaded ?? this.loaded,
  );

  @override
  String toString() =>
      'SettingsState($alerts, wifiOnly: $wifiOnly, hasKey: $hasKey, '
      '$model, loaded: $loaded)';
}

/// Settings view model (SPEC 9). Everything stays on the phone.
class SettingsViewModel extends Notifier<SettingsState> {
  @override
  SettingsState build() {
    final email = ref.watch(authStateProvider).value?.email;
    final ai = ref.read(aiRepositoryProvider);
    final sub = ai.modelStatusChanges().listen(
      (s) => state = state.copyWith(model: s),
      onError: (Object _) => state = state.copyWith(
        model: ModelStatus(ModelState.error, modelName: state.model.modelName),
      ),
    );
    ref.onDispose(sub.cancel);
    unawaited(_load());
    return SettingsState(email: email);
  }

  Future<void> _load() async {
    final repo = ref.read(settingsRepositoryProvider);
    AlertSettings? alerts;
    bool? wifi;
    bool? key;
    // Each read on its own: a failing one keeps its default only.
    Future<T?> read<T>(Future<T> Function() f) async {
      try {
        return await f();
      } on Object {
        return null;
      }
    }

    alerts = await read(repo.alertSettings);
    wifi = await read(repo.modelWifiOnly);
    key = await read(repo.hasTicketmasterKey);
    state = state.copyWith(
      alerts: alerts,
      wifiOnly: wifi,
      hasKey: key,
      loaded: true,
    );
  }

  /// Saves quiet hours. Returns the error text when saving failed (the old
  /// values stay), or null.
  Future<String?> setQuietHours({int? start, int? end}) => _saveAlerts(
    state.alerts.copyWith(quietStartMinute: start, quietEndMinute: end),
  );

  /// Only 1, 2, 3, 5 or 7 days are accepted. Returns an error text or null.
  Future<String?> setRepeatAfter(int days) async {
    if (!AlertSettings.repeatChoices.contains(days)) return null;
    return _saveAlerts(state.alerts.copyWith(repeatAfterDays: days));
  }

  Future<String?> _saveAlerts(AlertSettings next) async {
    final repo = ref.read(settingsRepositoryProvider);
    try {
      await repo.saveAlertSettings(next);
      state = state.copyWith(alerts: await repo.alertSettings());
      return null;
    } on Object {
      return SettingsCopy.saveFailed;
    }
  }

  Future<void> setWifiOnly(bool value) async {
    try {
      await ref.read(settingsRepositoryProvider).setModelWifiOnly(value);
      state = state.copyWith(wifiOnly: value);
    } on Object {
      // The switch keeps its old value.
    }
  }

  /// Starts the model download with the switch value; progress comes through
  /// the status stream.
  Future<void> downloadModel() async {
    final wifiOnly = state.wifiOnly;
    try {
      final result = await ref
          .read(aiRepositoryProvider)
          .downloadModel(wifiOnly: wifiOnly);
      state = state.copyWith(model: result);
    } on Object {
      state = state.copyWith(
        model: ModelStatus(ModelState.error, modelName: state.model.modelName),
      );
    }
  }

  /// Saves the key. Returns an error text (bad key or storage failure), or
  /// null when saved. The key is never logged or put in an error.
  Future<String?> saveKey(String raw) async {
    if (!TicketmasterKey.isValid(raw)) return SettingsCopy.keyInvalid;
    try {
      await ref.read(settingsRepositoryProvider).setTicketmasterKey(raw);
    } on Object {
      return SettingsCopy.saveFailed;
    }
    state = state.copyWith(hasKey: true);
    return null;
  }

  /// Removes the key. Returns an error text when that failed, or null.
  Future<String?> removeKey() async {
    try {
      await ref.read(settingsRepositoryProvider).clearTicketmasterKey();
    } on Object {
      return SettingsCopy.saveFailed;
    }
    state = state.copyWith(hasKey: false);
    return null;
  }

  /// Signs out; the auth gate then shows Sign in. Returns the SPEC error
  /// text when sign out fails (the user stays signed in), or null. The key
  /// stays on the phone (D28).
  Future<String?> signOut() async {
    // Sign out first: a failed sign-out keeps the user signed in, so their
    // held quiet-hours alert must stay (B75). The auth listener
    // (noticeCleanupProvider) cancels on every signed-in -> signed-out change;
    // the cancel here covers a Settings sign-out without that listener and
    // never throws.
    // The cancel is marked as owed first, so a process death between the
    // sign-out and the cancel still gets the held alarm cancelled later.
    final cleaner = ref.read(noticeCleanerProvider);
    final undo = await cleaner.beginSignOut();
    try {
      await ref.read(authRepositoryProvider).signOut();
    } on AuthFailure {
      // The native sign-out may have succeeded although signOut() threw; then
      // the cancel stays owed.
      if (ref.read(authRepositoryProvider).currentUser != null) await undo();
      return CommonCopy.noConnection;
    }
    await cleaner.cancel();
    return null;
  }
}

final settingsViewModelProvider =
    NotifierProvider<SettingsViewModel, SettingsState>(SettingsViewModel.new);
