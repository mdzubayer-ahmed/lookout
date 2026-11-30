import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/source_repository.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/source_read.dart';
import 'package:lookout/domain/models/watch.dart';

import 'watch_fakes.dart';

/// A runner source whose readings a test scripts per watch id.
class ScriptedSource implements SourceRepository {
  final reads = <String, SourceRead>{};
  SourceRead fallback = const ValueRead(value: 120);

  /// When set, reads wait for it (to show the spinner).
  Completer<void>? gate;

  @override
  Future<SourceRead> read(Watch watch) async {
    await gate?.future;
    return reads[watch.id] ?? fallback;
  }

  @override
  Future<SourceResult> candidates(String url, WatchType type) =>
      throw UnimplementedError();
}

/// [WatchFakes] plus the daily-check fakes.
class CheckFakes extends WatchFakes {
  CheckFakes({super.now, super.seeded});

  final notifications = FakeNotificationRepository();
  final settings = FakeSettingsRepository();
  final source = ScriptedSource();

  @override
  List<Override> get overrides => [
    ...super.overrides,
    notificationRepositoryProvider.overrideWithValue(notifications),
    settingsRepositoryProvider.overrideWithValue(settings),
    runnerSourceProvider.overrideWithValue(source),
  ];
}
