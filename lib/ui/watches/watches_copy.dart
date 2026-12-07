/// Text for the first-run model download prompt (owner request 2026-12-07).
abstract final class ModelPromptCopy {
  static const title = 'Set up on-device AI';
  static String body(String? size) =>
      'Lookout understands your requests with an AI model that runs on this '
      'phone. Nothing you type is sent anywhere. Download the model '
      '${size == null ? '' : '($size) '}now? Without it, Lookout uses quick '
      'rules only.';
  static const download = 'Download now';
  static const later = 'Not now';
  static const started =
      'Downloading the AI model. You can follow it in Settings.';
  static const needsWifi =
      'Connect to Wi-Fi to download the model, or allow mobile data in '
      'Settings.';
  static const failed =
      'The model could not be downloaded. Try again in Settings.';
  static const ready = 'The AI model is ready.';
}
