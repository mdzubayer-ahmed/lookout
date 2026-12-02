/// Which data backend the app talks to.
enum Backend {
  /// In-memory repositories. The default: no network, no Firebase.
  fake,

  /// The local Firebase emulators (debug and profile builds only).
  emulator,

  /// The real Firebase project.
  firebase,
}

/// Build-time switches, read once from `--dart-define` values.
///
/// - `LOOKOUT_BACKEND=fake|emulator|firebase` (default `fake`; anything else
///   falls back to `fake`).
/// - `LOOKOUT_LIVE_SOURCES=true` lets the daily check read real pages (D28).
/// - `LOOKOUT_EMULATOR_HOST` is the emulator host (default `10.0.2.2`, the
///   Android emulator's alias for the development machine).
class AppConfig {
  const AppConfig({
    this.backend = Backend.fake,
    this.liveSources = false,
    this.emulatorHost = defaultEmulatorHost,
  });

  static const defaultEmulatorHost = '10.0.2.2';

  /// The values this build was compiled with.
  factory AppConfig.fromEnvironment() => AppConfig(
    backend: parseBackend(const String.fromEnvironment('LOOKOUT_BACKEND')),
    liveSources: const bool.fromEnvironment('LOOKOUT_LIVE_SOURCES'),
    emulatorHost: _hostOrDefault(
      const String.fromEnvironment('LOOKOUT_EMULATOR_HOST'),
    ),
  );

  /// `fake`, `emulator` or `firebase` (any case); everything else is `fake`.
  static Backend parseBackend(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'emulator':
        return Backend.emulator;
      case 'firebase':
        return Backend.firebase;
      default:
        return Backend.fake;
    }
  }

  static String _hostOrDefault(String host) =>
      host.trim().isEmpty ? defaultEmulatorHost : host.trim();

  final Backend backend;
  final bool liveSources;
  final String emulatorHost;

  bool get usesFirebase => backend != Backend.fake;
}
