import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The launcher icon and name are Android resources that `flutter test`
/// never renders, so these guard them as files (owner request 2026-12-07:
/// a real Lookout logo instead of the default Flutter icon).
void main() {
  const res = 'android/app/src/main/res';
  String read(String path) => File(path).readAsStringSync();

  test('the app name on the home screen is "Lookout"', () {
    final manifest = read('android/app/src/main/AndroidManifest.xml');
    expect(manifest, contains('android:label="Lookout"'));
    expect(manifest, contains('android:icon="@mipmap/ic_launcher"'));
  });

  test('the launcher icon is the adaptive Lookout icon', () {
    final adaptive = read('$res/mipmap-anydpi-v26/ic_launcher.xml');
    expect(adaptive, contains('@color/ic_launcher_background'));
    expect(adaptive, contains('@drawable/ic_launcher_foreground'));
    expect(adaptive, contains('@drawable/ic_launcher_monochrome'));
    expect(read('$res/values/ic_launcher_background.xml'), contains('#1F5FBF'));
  });

  test('every icon shape stays inside the adaptive safe zone', () {
    // Masks may cut anything outside the centre 66 dp of the 108 dp canvas.
    for (final name in ['ic_launcher_foreground', 'ic_launcher_monochrome']) {
      final xml = read('$res/drawable/$name.xml');
      final numbers = RegExp(r'pathData="([^"]*)"')
          .allMatches(xml)
          .expand((m) => RegExp(r'-?\d+(?:\.\d+)?').allMatches(m.group(1)!))
          .map((m) => double.parse(m.group(0)!));
      // Coordinates only (radii 4-12 and arc flags 0/1 are small values).
      for (final n in numbers.where((n) => n > 12)) {
        expect(n, inInclusiveRange(21, 87), reason: '$name: $n');
      }
    }
  });
}
