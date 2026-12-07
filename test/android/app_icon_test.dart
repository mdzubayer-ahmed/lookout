import 'dart:io';
import 'dart:math' as math;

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

  test('every icon shape stays inside the adaptive safe circle', () {
    // Launchers mask the 108 dp canvas to a circle (or a squircle); only the
    // centre circle of radius 33 dp is always visible. The wordmark is drawn
    // in font units inside one scaled and translated <group>.
    const c = 54.0, safe = 33.0;
    double attr(String xml, String name) => double.parse(
      RegExp('android:$name="(-?[0-9.]+)"').firstMatch(xml)!.group(1)!,
    );
    for (final name in ['ic_launcher_foreground', 'ic_launcher_monochrome']) {
      final xml = read('$res/drawable/$name.xml');
      final sx = attr(xml, 'scaleX'), sy = attr(xml, 'scaleY');
      final tx = attr(xml, 'translateX'), ty = attr(xml, 'translateY');
      void inside(double x, double y, String what) {
        final dx = x * sx + tx - c, dy = y * sy + ty - c;
        expect(
          math.sqrt(dx * dx + dy * dy),
          lessThanOrEqualTo(safe),
          reason: '$name: $what',
        );
      }

      final paths = RegExp(r'android:pathData="([^"]+)"')
          .allMatches(xml)
          .map((m) => m.group(1)!)
          .toList();
      expect(paths, isNotEmpty, reason: name);
      var points = 0, ovals = 0;
      for (final d in paths) {
        // Ovals "M x,y A rx,ry 0 1,0 ...": check their bounding box corners.
        final arc = RegExp(r'M(-?[0-9.]+),(-?[0-9.]+) A([0-9.]+),([0-9.]+) ');
        for (final m in arc.allMatches(d)) {
          final rx = double.parse(m.group(3)!), ry = double.parse(m.group(4)!);
          final cx = double.parse(m.group(1)!) + rx;
          final cy = double.parse(m.group(2)!);
          for (final (x, y) in [
            (cx - rx, cy - ry),
            (cx + rx, cy - ry),
            (cx - rx, cy + ry),
            (cx + rx, cy + ry),
          ]) {
            inside(x, y, 'oval at $cx,$cy');
          }
          ovals++;
        }
        // Every other point of the letter outlines.
        final rest = d.replaceAll(
          RegExp(r'A[0-9.]+,[0-9.]+ [01] [01],[01] -?[0-9.]+,-?[0-9.]+'),
          '',
        );
        for (final m in RegExp(r'(-?[0-9.]+),(-?[0-9.]+)').allMatches(rest)) {
          inside(double.parse(m.group(1)!), double.parse(m.group(2)!), m[0]!);
          points++;
        }
      }
      expect(points, greaterThan(50), reason: '$name has the letter outlines');
      expect(ovals, 4, reason: '$name has two eyes and two pupils');
    }
  });
}
