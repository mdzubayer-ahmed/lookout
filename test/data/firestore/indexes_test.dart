import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every Firestore query the repositories make, and the index it needs. A
/// query on one field with equality or one range needs no composite index
/// (Firestore builds single-field indexes itself). New queries must be added
/// here, so a missing index shows up in CI and not on the real project.
const queries = <String, String?>{
  // users/{uid}/watches/{wid}/checks
  'checks: checkedAt >= since, order checkedAt': null,
  'checks: order checkedAt desc limit 1 or 8': null,
  'checks: order checkedAt asc limit 1 or 8': null,
  // The implicit order on `value` follows the last orderBy direction (desc).
  'checks: value < x and checkedAt < t, order checkedAt desc limit 1':
      'checks:checkedAt DESCENDING,value DESCENDING',
  // boards
  'members collection group: uid ==':
      'fieldOverride:members.uid COLLECTION_GROUP',
  'targets/*/checks: checkedAt >= since, order checkedAt': null,
  'watches, members, targets: whole collection': null,
};

void main() {
  final json = jsonDecode(
    File('firestore.indexes.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final composite = {
    for (final i in json['indexes'] as List)
      '${i['collectionGroup']}:${(i['fields'] as List).map((f) => '${f['fieldPath']} ${f['order']}').join(',')}',
  };
  final overrides = {
    for (final o in json['fieldOverrides'] as List)
      for (final i in o['indexes'] as List)
        'fieldOverride:${o['collectionGroup']}.${o['fieldPath']} ${i['queryScope']}',
  };

  for (final e in queries.entries) {
    test('index for ${e.key}', () {
      final need = e.value;
      if (need == null) return;
      expect(composite.contains(need) || overrides.contains(need), isTrue);
    });
  }

  test('firebase.json lists the indexes file and the auth emulator', () {
    final fb = jsonDecode(
      File('firebase.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(fb['firestore']['indexes'], 'firestore.indexes.json');
    expect(fb['emulators']['auth']['port'], 9099);
    expect(fb['emulators']['firestore']['port'], 8080);
  });

  test('every collection-group or composite query in lib is in the list', () {
    final src = [
      for (final f in Directory('lib/data/repositories').listSync())
        if (f is File && f.path.contains('firestore_')) f.readAsStringSync(),
    ].join('\n');
    expect(
      RegExp(r"collectionGroup\('(\w+)'\)")
          .allMatches(src)
          .map((m) => m[1])
          .toSet(),
      {'members'},
    );
    // Two range filters on different fields need the composite index.
    expect(src, matches(RegExp(r"where\(\s*'value',\s*isLessThan")));
  });
}
