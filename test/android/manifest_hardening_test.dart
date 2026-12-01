import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

const _res = 'android/app/src/main/res/xml';

void main() {
  final manifest = _read('android/app/src/main/AndroidManifest.xml');

  group('backup exclusions', () {
    test('manifest points at both rule files', () {
      expect(manifest, contains('android:allowBackup="false"'));
      expect(
        manifest,
        contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
      );
      expect(
        manifest,
        contains('android:fullBackupContent="@xml/backup_rules"'),
      );
    });

    test('Android 12+ rules exclude prefs from backup and transfer', () {
      final xml = _read('$_res/data_extraction_rules.xml');
      for (final section in ['cloud-backup', 'device-transfer']) {
        final body = RegExp(
          '<$section>(.*?)</$section>',
          dotAll: true,
        ).firstMatch(xml)?.group(1);
        expect(body, isNotNull, reason: section);
        expect(body, contains('<exclude domain="sharedpref" path="."/>'));
        expect(body, contains('<exclude domain="root" path="."/>'));
        expect(body, isNot(contains('<include')));
      }
    });

    test('Android 11 rules exclude prefs and the rest of the app data', () {
      final xml = _read('$_res/backup_rules.xml');
      expect(xml, contains('<exclude domain="sharedpref" path="."/>'));
      expect(xml, contains('<exclude domain="root" path="."/>'));
      expect(xml, isNot(contains('<include')));
    });
  });

  group('network security config', () {
    test('manifest uses it and forbids cleartext', () {
      expect(
        manifest,
        contains(
          'android:networkSecurityConfig="@xml/network_security_config"',
        ),
      );
      expect(manifest, contains('android:usesCleartextTraffic="false"'));
    });

    test('cleartext off, system CAs only', () {
      final xml = _read('$_res/network_security_config.xml');
      expect(xml, contains('cleartextTrafficPermitted="false"'));
      expect(xml, contains('<certificates src="system"/>'));
      expect(xml, isNot(contains('src="user"')));
      expect(xml, isNot(contains('cleartextTrafficPermitted="true"')));
    });

    test('debug build allows cleartext only to the emulator host', () {
      final xml = _read(
        'android/app/src/debug/res/xml/network_security_config.xml',
      );
      expect(xml, isNot(contains('src="user"')));
      expect(
        RegExp(r'<base-config cleartextTrafficPermitted="false"').hasMatch(xml),
        isTrue,
      );
      final permitted = RegExp(
        r'<domain-config cleartextTrafficPermitted="true">(.*?)</domain-config>',
        dotAll: true,
      ).allMatches(xml).toList();
      expect(permitted, hasLength(1));
      final domains = RegExp(r'<domain [^>]*>([^<]+)</domain>')
          .allMatches(permitted.single.group(1)!)
          .map((m) => m.group(1))
          .toSet();
      expect(domains, {'10.0.2.2', 'localhost'});
      expect(xml, isNot(contains('includeSubdomains="true"')));
    });
  });
}
