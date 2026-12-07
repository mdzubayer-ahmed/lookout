import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/services/app_config.dart';

void main() {
  test('the constructor default is fake and live sources are off', () {
    const config = AppConfig();
    expect(config.backend, Backend.fake);
    expect(config.liveSources, isFalse);
    expect(config.usesFirebase, isFalse);
    expect(config.emulatorHost, '10.0.2.2');
  });

  test('tests with no dart-define run on fake data', () {
    final config = AppConfig.fromEnvironment();
    expect(config.backend, Backend.fake);
    expect(config.liveSources, isFalse);
    expect(config.emulatorHost, AppConfig.defaultEmulatorHost);
  });

  test(
    'the app with no dart-define runs on the real Firebase project (T12b)',
    () {
      final config = AppConfig.forApp();
      expect(config.backend, Backend.firebase);
      expect(config.usesFirebase, isTrue);
      // A real account never sees sample prices (B84).
      expect(config.liveSources, isTrue);
    },
  );

  test('known values parse, anything else falls back', () {
    expect(AppConfig.parseBackend('fake'), Backend.fake);
    expect(AppConfig.parseBackend('emulator'), Backend.emulator);
    expect(AppConfig.parseBackend('Firebase'), Backend.firebase);
    expect(AppConfig.parseBackend(' firebase '), Backend.firebase);
    expect(AppConfig.parseBackend('prod'), Backend.fake);
    expect(AppConfig.parseBackend(''), Backend.fake);
    expect(AppConfig.parseBackend(null), Backend.fake);
  });

  test('with the app fallback, only an explicit "fake" picks sample data', () {
    const fb = Backend.firebase;
    expect(AppConfig.parseBackend('fake', fallback: fb), Backend.fake);
    expect(AppConfig.parseBackend(' FAKE ', fallback: fb), Backend.fake);
    expect(AppConfig.parseBackend('emulator', fallback: fb), Backend.emulator);
    expect(AppConfig.parseBackend('', fallback: fb), Backend.firebase);
    expect(AppConfig.parseBackend(null, fallback: fb), Backend.firebase);
    expect(AppConfig.parseBackend('prod', fallback: fb), Backend.firebase);
  });

  test('main() and the background isolate both use the app config', () {
    // Both must default to Firebase; a fake background run would check
    // sample data while the user's real watches go unchecked.
    for (final path in [
      'lib/main.dart',
      'lib/data/services/background_dispatcher.dart',
    ]) {
      final src = File(path).readAsStringSync();
      expect(src, contains('AppConfig.forApp()'), reason: path);
    }
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, isNot(contains('AppConfig.fromEnvironment(')));
    final bg = File('lib/data/services/background_dispatcher.dart')
        .readAsStringSync();
    expect(
      bg,
      contains('buildBackgroundContainer(config: AppConfig.forApp())'),
    );
  });
}
