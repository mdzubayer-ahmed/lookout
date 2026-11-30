import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/intent_parser.dart';

// Held-out requests written independently of the parser and of
// test/ai/fixtures.json. Same exactness as the main fixtures test: type,
// condition kind, threshold, currency and link (title excluded, D15).
void main() {
  test('held-out requests: at least 75% give the exact card', () {
    final fixtures = (jsonDecode(
      File('test/ai/fixtures_holdout.json').readAsStringSync(),
    ) as List).cast<Map<String, dynamic>>();
    expect(fixtures.length, greaterThanOrEqualTo(40));
    final misses = <String>[];
    for (final f in fixtures) {
      final c = IntentParser.parse(
        f['request'] as String,
        link: f['link'] as String?,
      ).card;
      final ok =
          c.type?.name == f['type'] &&
          c.conditionKind?.name == f['kind'] &&
          c.threshold == (f['threshold'] as num?)?.toDouble() &&
          c.currency == f['currency'] &&
          c.link == f['expectLink'];
      if (!ok) {
        misses.add(
          '"${f['request']}" want ${f['type']}/${f['kind']}/${f['threshold']}'
          '/${f['currency']} got ${c.type?.name}/${c.conditionKind?.name}'
          '/${c.threshold}/${c.currency}',
        );
      }
    }
    final accuracy = 1 - misses.length / fixtures.length;
    // ignore: avoid_print
    print(
      'Holdout exact: ${fixtures.length - misses.length}/${fixtures.length}'
      ' (${(accuracy * 100).toStringAsFixed(1)}%)',
    );
    for (final m in misses) {
      // ignore: avoid_print
      print('  miss: $m');
    }
    expect(accuracy, greaterThanOrEqualTo(0.75), reason: misses.join('\n'));
  });
}
