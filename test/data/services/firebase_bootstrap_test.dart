import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/services/app_config.dart';
import 'package:lookout/data/services/firebase_bootstrap.dart';

class _Platform extends FirebasePlatform {
  _Platform({this.release = false, this.fail = false});

  final bool release;
  final bool fail;
  final started = <({FirebaseOptions options, String? host})>[];

  @override
  bool get isReleaseMode => release;

  @override
  Future<FirebaseHandles> start(
    FirebaseOptions options, {
    String? emulatorHost,
  }) async {
    if (fail) throw StateError('[core/duplicate-app] secret internals');
    started.add((options: options, host: emulatorHost));
    return const _Handles();
  }
}

class _Handles implements FirebaseHandles {
  const _Handles();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  test('fake starts nothing', () async {
    final platform = _Platform();
    expect(
      await bootstrapFirebase(const AppConfig(), platform: platform),
      isNull,
    );
    expect(platform.started, isEmpty);
  });

  test('emulator uses the demo project and the configured host', () async {
    final platform = _Platform();
    await bootstrapFirebase(
      const AppConfig(backend: Backend.emulator, emulatorHost: '192.168.1.5'),
      platform: platform,
    );
    expect(platform.started.single.options.projectId, 'demo-lookout');
    expect(platform.started.single.options.apiKey, isNot(startsWith('AIza')));
    expect(platform.started.single.host, '192.168.1.5');
  });

  test('emulator is refused in a release build', () async {
    final platform = _Platform(release: true);
    await expectLater(
      bootstrapFirebase(
        const AppConfig(backend: Backend.emulator),
        platform: platform,
      ),
      throwsA(isA<BootstrapException>()),
    );
    expect(platform.started, isEmpty);
  });

  test('firebase without options is a plain startup error', () async {
    final platform = _Platform();
    await expectLater(
      bootstrapFirebase(
        const AppConfig(backend: Backend.firebase),
        platform: platform,
        liveOptions: () => null,
      ),
      throwsA(
        isA<BootstrapException>().having(
          (e) => e.message,
          'message',
          allOf(isNot(contains('Firebase')), isNot(contains('firebase'))),
        ),
      ),
    );
  });

  test('firebase with options starts with them and no emulator', () async {
    final platform = _Platform();
    await bootstrapFirebase(
      const AppConfig(backend: Backend.firebase),
      platform: platform,
      liveOptions: () => emulatorFirebaseOptions,
    );
    expect(platform.started.single.host, isNull);
  });

  test('an SDK failure never leaks its message', () async {
    await expectLater(
      bootstrapFirebase(
        const AppConfig(backend: Backend.firebase),
        platform: _Platform(fail: true),
        liveOptions: () => emulatorFirebaseOptions,
      ),
      throwsA(
        isA<BootstrapException>().having(
          (e) => e.message,
          'message',
          isNot(contains('internals')),
        ),
      ),
    );
  });

  test('the live options are the generated ones on Android', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(liveFirebaseOptions()?.projectId, 'your-firebase-project');
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(liveFirebaseOptions(), isNull);
  });

  test('offline persistence is on with a bounded cache', () {
    expect(firestoreSettings.persistenceEnabled, isTrue);
    expect(firestoreSettings.cacheSizeBytes, greaterThan(1024 * 1024));
    expect(
      firestoreSettings.cacheSizeBytes,
      lessThanOrEqualTo(256 * 1024 * 1024),
    );
  });
}
