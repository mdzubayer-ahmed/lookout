import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/domain/models/alert_settings.dart';
import 'package:lookout/domain/models/model_status.dart';
import 'package:lookout/ui/settings/settings_copy.dart';
import 'package:lookout/ui/settings/view_models/settings_view_model.dart';

void main() {
  final fakeKey = 'ab12' * 3;
  late FakeSettingsRepository settings;
  late FakeAiRepository ai;
  late ProviderContainer container;

  setUp(() async {
    settings = FakeSettingsRepository();
    ai = FakeAiRepository();
    container = ProviderContainer(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(settings),
        aiRepositoryProvider.overrideWithValue(ai),
        authRepositoryProvider.overrideWithValue(
          FakeAuthRepository(signedInEmail: 'ana@mun.ca'),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(settingsViewModelProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  });

  SettingsViewModel vm() => container.read(settingsViewModelProvider.notifier);
  SettingsState state() => container.read(settingsViewModelProvider);

  test('defaults: 22:00-08:00, 3 days, Wi-Fi only, no key, email', () {
    expect(state().loaded, isTrue);
    expect(state().alerts, const AlertSettings());
    expect(state().alerts.quietStartMinute, 22 * 60);
    expect(state().alerts.quietEndMinute, 8 * 60);
    expect(state().alerts.repeatAfterDays, 3);
    expect(state().wifiOnly, isTrue);
    expect(state().hasKey, isFalse);
    expect(state().email, 'ana@mun.ca');
  });

  test('quiet hours and repeat save through the repository', () async {
    await vm().setQuietHours(start: 23 * 60, end: 7 * 60 + 30);
    await vm().setRepeatAfter(5);
    final saved = await settings.alertSettings();
    expect(saved.quietStartMinute, 23 * 60);
    expect(saved.quietEndMinute, 7 * 60 + 30);
    expect(saved.repeatAfterDays, 5);
    expect(state().alerts, saved);
  });

  test('repeat accepts only 1, 2, 3, 5 and 7', () async {
    await vm().setRepeatAfter(4);
    await vm().setRepeatAfter(30);
    expect(state().alerts.repeatAfterDays, 3);
    for (final d in [1, 2, 3, 5, 7]) {
      await vm().setRepeatAfter(d);
      expect(state().alerts.repeatAfterDays, d);
    }
  });

  test('Wi-Fi switch is saved and passed to the download', () async {
    await vm().setWifiOnly(false);
    expect(await settings.modelWifiOnly(), isFalse);
    await vm().downloadModel();
    expect(ai.downloadCalls, [false]);
    await vm().setWifiOnly(true);
    await vm().downloadModel();
    expect(ai.downloadCalls, [false, true]);
  });

  test('model status follows the stream', () async {
    ai.status = const ModelStatus(
      ModelState.downloading,
      modelName: 'Qwen3 0.6B',
      progress: 0.42,
    );
    await Future<void>.delayed(Duration.zero);
    expect(SettingsCopy.modelRow(state().model), 'Qwen3 0.6B, Downloading 42%');
  });

  test('model row copy for every state', () {
    String row(ModelStatus s) => SettingsCopy.modelRow(s);
    expect(
      row(
        const ModelStatus(
          ModelState.notInstalled,
          modelName: 'FunctionGemma 270M',
          sizeBytes: 284000000,
        ),
      ),
      'FunctionGemma 270M, Download (284 MB)',
    );
    expect(
      row(const ModelStatus(ModelState.ready, modelName: 'M')),
      'M, ready',
    );
    expect(
      row(const ModelStatus(ModelState.error, modelName: 'M')),
      'M, error',
    );
    expect(
      row(const ModelStatus(ModelState.unsupported, modelName: 'M')),
      'M, not available on this phone',
    );
  });

  test('a bad key is refused and nothing is saved', () async {
    for (final bad in ['', 'short', 'has space 12345', 'bad-key-12345678']) {
      expect(await vm().saveKey(bad), SettingsCopy.keyInvalid);
    }
    expect(state().hasKey, isFalse);
    expect(await settings.hasTicketmasterKey(), isFalse);
  });

  test('the key never appears in state, toString or logs', () async {
    final logs = <String?>[];
    final old = debugPrint;
    debugPrint = (message, {wrapWidth}) => logs.add(message);
    addTearDown(() => debugPrint = old);

    expect(await vm().saveKey('  $fakeKey  '), isNull);
    expect(state().hasKey, isTrue);
    expect(state().toString(), isNot(contains(fakeKey)));
    expect(state().model.toString(), isNot(contains(fakeKey)));
    expect(await vm().saveKey('bad key'), isNot(contains(fakeKey)));
    expect(logs.join(), isNot(contains(fakeKey)));

    await vm().removeKey();
    expect(state().hasKey, isFalse);
  });

  test('the key stays after sign out (D28)', () async {
    await vm().saveKey(fakeKey);
    expect(await vm().signOut(), isNull);
    expect(await settings.hasTicketmasterKey(), isTrue);
  });

  test('a model status stream error shows error and keeps listening', () async {
    final c = StreamController<ModelStatus>.broadcast();
    final c2 = ProviderContainer(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(FakeSettingsRepository()),
        aiRepositoryProvider.overrideWithValue(_StreamAi(c.stream)),
        authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
      ],
    );
    addTearDown(() async {
      c2.dispose();
      await c.close();
    });
    c2.listen(settingsViewModelProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    c.addError(StateError('x'));
    await Future<void>.delayed(Duration.zero);
    expect(c2.read(settingsViewModelProvider).model.state, ModelState.error);
    c.add(const ModelStatus(ModelState.ready, modelName: 'M'));
    await Future<void>.delayed(Duration.zero);
    expect(c2.read(settingsViewModelProvider).model.isReady, isTrue);
  });
}

class _StreamAi extends FakeAiRepository {
  _StreamAi(this._s);
  final Stream<ModelStatus> _s;
  @override
  Stream<ModelStatus> modelStatusChanges() => _s;
}
