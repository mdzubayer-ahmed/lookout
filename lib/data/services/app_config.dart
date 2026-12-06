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
/// - `LOOKOUT_LIVE_SOURCES=true` lets Confirm value and the daily check read
///   real pages on the fake or emulator backend (D28). The `firebase` backend
///   always reads real pages, so a real account never sees sample prices (B84).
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
    liveSources: parseLiveSources(
      const String.fromEnvironment('LOOKOUT_LIVE_SOURCES'),
      parseBackend(const String.fromEnvironment('LOOKOUT_BACKEND')),
    ),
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

  /// Live pages are always on for the real Firebase backend, so a real
  /// account never sees sample prices (B84). For the fake and emulator
  /// backends `true` turns them on; anything else leaves them off.
  static bool parseLiveSources(String? raw, Backend backend) {
    if (backend == Backend.firebase) return true;
    switch (raw?.trim().toLowerCase()) {
      case 'true':
        return true;
      case 'false':
        return false;
      default:
        return backend == Backend.firebase;
    }
  }

  static String _hostOrDefault(String host) =>
      host.trim().isEmpty ? defaultEmulatorHost : host.trim();

  final Backend backend;
  final bool liveSources;
  final String emulatorHost;

  bool get usesFirebase => backend != Backend.fake;
}
