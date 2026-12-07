/// Which data backend the app talks to.
enum Backend {
  /// In-memory sample data: no network, no Firebase. The default for tests
  /// and for `--dart-define=LOOKOUT_BACKEND=fake` builds.
  fake,

  /// The local Firebase emulators (debug and profile builds only).
  emulator,

  /// The real Firebase project.
  firebase,
}

/// Build-time switches, read once from `--dart-define` values.
///
/// - `LOOKOUT_BACKEND=fake|emulator|firebase`. The app ([AppConfig.forApp],
///   used by `main()` and the background isolate) defaults to `firebase`
///   (T12b, owner decision 2026-12-07), so the release APK and a plain
///   `flutter run` use the real project. `fake` gives in-memory sample data.
///   [AppConfig.fromEnvironment] and the constructor default to `fake`, so
///   tests never reach Firebase.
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

  /// What the app runs on: the build's values, with the real Firebase
  /// project when `LOOKOUT_BACKEND` is not set (or not a known value).
  factory AppConfig.forApp() =>
      AppConfig.fromEnvironment(fallback: Backend.firebase);

  /// The values this build was compiled with; [fallback] when
  /// `LOOKOUT_BACKEND` is not set or not a known value.
  factory AppConfig.fromEnvironment({Backend fallback = Backend.fake}) {
    final backend = parseBackend(
      const String.fromEnvironment('LOOKOUT_BACKEND'),
      fallback: fallback,
    );
    return AppConfig(
      backend: backend,
      liveSources: parseLiveSources(
        const String.fromEnvironment('LOOKOUT_LIVE_SOURCES'),
        backend,
      ),
      emulatorHost: _hostOrDefault(
        const String.fromEnvironment('LOOKOUT_EMULATOR_HOST'),
      ),
    );
  }

  /// `fake`, `emulator` or `firebase` (any case); everything else is
  /// [fallback].
  static Backend parseBackend(String? raw, {Backend fallback = Backend.fake}) {
    switch (raw?.trim().toLowerCase()) {
      case 'fake':
        return Backend.fake;
      case 'emulator':
        return Backend.emulator;
      case 'firebase':
        return Backend.firebase;
      default:
        return fallback;
    }
  }

  /// Live pages are always on for the real Firebase backend, so a real
  /// account never sees sample prices (B84). For the fake and emulator
  /// backends `true` turns them on; anything else leaves them off.
  static bool parseLiveSources(String? raw, Backend backend) {
    if (backend == Backend.firebase) return true;
    return raw?.trim().toLowerCase() == 'true';
  }

  static String _hostOrDefault(String host) =>
      host.trim().isEmpty ? defaultEmulatorHost : host.trim();

  final Backend backend;
  final bool liveSources;
  final String emulatorHost;

  bool get usesFirebase => backend != Backend.fake;
}
