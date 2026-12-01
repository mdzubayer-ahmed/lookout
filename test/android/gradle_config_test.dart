import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// CI has no Android SDK, so a Gradle-only failure (the AAR metadata check)
/// never shows up in `flutter test`. This guards the SDK levels the owner's
/// emulator build needs.
void main() {
  final gradle = File('android/app/build.gradle.kts').readAsStringSync();

  int level(String key) {
    final m = RegExp(
      '^\\s*$key = (\\d+)\\s*\$',
      multiLine: true,
    ).firstMatch(gradle);
    expect(m, isNotNull, reason: '$key must be a fixed number');
    return int.parse(m!.group(1)!);
  }

  test('compileSdk is at least 37 (flutter_local_notifications 23, '
      'androidx.core 1.19 AAR metadata)', () {
    expect(level('compileSdk'), greaterThanOrEqualTo(37));
  });

  test('minSdk stays 30 (LiteRT-LM, ADR-0008)', () {
    expect(level('minSdk'), 30);
  });
}
