import '../../domain/models/model_status.dart';

/// Text on Settings: SPEC screen 9 word for word, plus the lines D27 adds.
abstract final class SettingsCopy {
  static const title = 'Settings';
  static const alerts = 'Alerts';
  static const quietHours = 'Quiet hours';
  static const repeatAfter = 'Repeat alert after';
  static const onDeviceAi = 'On-device AI';
  static const model = 'Model';
  static const wifiOnly = 'Download on Wi-Fi only';
  static const sources = 'Sources';
  static const ticketmasterKey = 'Ticketmaster key';
  static const keySaved = 'Saved securely';
  static const keyNotSet = 'Not set';
  static const account = 'Account';
  static const signOut = 'Sign out';
  static const download = 'Download';
  static const downloadModelLabel = 'Download model';
  static const retry = 'Retry';
  static const save = 'Save';
  static const removeKey = 'Remove key';
  static const cancel = 'Cancel';

  // D27: copy the spec does not give.
  static const keyDialogTitle = 'Ticketmaster key';
  static const keyField = 'API key';
  static const keyInvalid = 'That key does not look right.';
  static const wifiRefused =
      'Connect to Wi-Fi to download, or turn off Wi-Fi only.';
  static const saveFailed = 'Could not save that. Try again.';
  static const defaultModelName = 'On-device model';

  /// "10 p.m." or "10:30 p.m.".
  static String time(int minuteOfDay) {
    final h = minuteOfDay ~/ 60;
    final m = minuteOfDay % 60;
    final h12 = h % 12 == 0 ? 12 : h % 12;
    final suffix = h < 12 ? 'a.m.' : 'p.m.';
    final mm = m == 0 ? '' : ':${m.toString().padLeft(2, '0')}';
    return '$h12$mm $suffix';
  }

  static String quietHoursValue(int start, int end) =>
      start == end ? 'Off' : '${time(start)} to ${time(end)}';

  static String days(int n) => n == 1 ? '1 day' : '$n days';

  /// "model, state" for the Model row.
  static String modelRow(ModelStatus s) {
    final name = s.modelName ?? defaultModelName;
    switch (s.state) {
      case ModelState.notInstalled:
        final size = s.sizeLabel;
        return size == null ? '$name, Download' : '$name, Download ($size)';
      case ModelState.downloading:
        final pct = ((s.progress ?? 0) * 100).round().clamp(0, 100);
        return '$name, Downloading $pct%';
      case ModelState.ready:
        return '$name, ready';
      case ModelState.unsupported:
        return '$name, not available on this phone';
      case ModelState.error:
        return '$name, error';
    }
  }

  static String downloadingLabel(double? progress) =>
      'Downloading ${((progress ?? 0) * 100).round().clamp(0, 100)}%';

  /// Extra line under the Model row: the D27 Wi-Fi refusal, else null.
  static String? modelNote(ModelStatus s) =>
      s.issue == ModelIssue.needsWifi ? wifiRefused : null;
}
