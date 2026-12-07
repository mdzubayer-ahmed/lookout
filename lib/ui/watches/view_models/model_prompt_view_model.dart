import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/ai_providers.dart';
import '../../../data/repositories/check_runner_providers.dart';
import '../../../data/repositories/repository_providers.dart';
import '../../../domain/models/model_status.dart';

/// What the first-run model question shows.
class ModelPromptInfo {
  const ModelPromptInfo({this.sizeLabel});

  /// "284 MB", or null when the size is not known yet.
  final String? sizeLabel;
}

/// Asks once per sign-in to download the on-device model when none is
/// installed (owner request 2026-12-07). The state is true once the
/// question was shown for the signed-in user; a new user starts again.
class ModelPromptViewModel extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(currentUidProvider);
    return false;
  }

  /// The question to show now, or null: already asked for this sign-in, no
  /// user, or the model is ready, downloading or not available here.
  Future<ModelPromptInfo?> takePrompt() async {
    if (state || ref.read(currentUidProvider) == null) return null;
    final ModelStatus status;
    try {
      status = await ref.read(aiRepositoryProvider).modelStatus();
    } on Object {
      return null;
    }
    if (!ref.mounted || state) return null;
    final missing =
        status.state == ModelState.notInstalled ||
        status.state == ModelState.error;
    if (!missing) return null;
    state = true;
    return ModelPromptInfo(sizeLabel: status.sizeLabel);
  }

  /// Starts the download with the Settings Wi-Fi switch. Progress shows in
  /// Settings; the result is returned for a short note.
  Future<ModelStatus> download() async {
    try {
      final wifiOnly = await ref
          .read(settingsRepositoryProvider)
          .modelWifiOnly();
      return await ref
          .read(aiRepositoryProvider)
          .downloadModel(wifiOnly: wifiOnly);
    } on Object {
      return const ModelStatus(ModelState.error, issue: ModelIssue.network);
    }
  }
}

final modelPromptViewModelProvider =
    NotifierProvider<ModelPromptViewModel, bool>(ModelPromptViewModel.new);
