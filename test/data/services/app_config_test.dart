import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/services/app_config.dart';

void main() {
  test('the default backend is fake and live sources are off', () {
    const config = AppConfig();
    expect(config.backend, Backend.fake);
    expect(config.liveSources, isFalse);
    expect(config.usesFirebase, isFalse);
    expect(config.emulatorHost, '10.0.2.2');
  });

  test('a build with no dart-define runs on fake data', () {
    final config = AppConfig.fromEnvironment();
    expect(config.backend, Backend.fake);
    expect(config.liveSources, isFalse);
    expect(config.emulatorHost, AppConfig.defaultEmulatorHost);
  });

  test('known values parse, anything else falls back to fake', () {
    expect(AppConfig.parseBackend('fake'), Backend.fake);
    expect(AppConfig.parseBackend('emulator'), Backend.emulator);
    expect(AppConfig.parseBackend('Firebase'), Backend.firebase);
    expect(AppConfig.parseBackend(' firebase '), Backend.firebase);
    expect(AppConfig.parseBackend('prod'), Backend.fake);
    expect(AppConfig.parseBackend(''), Backend.fake);
    expect(AppConfig.parseBackend(null), Backend.fake);
  });
}
