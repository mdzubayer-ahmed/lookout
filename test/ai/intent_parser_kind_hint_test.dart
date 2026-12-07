// Issue #67 (c): IntentParse.kindHint carries the kind the request's words
// point to, so a Tier 0 cue can win over a different model kind.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/models/enums.dart';

void main() {
  test('a typed card: the hint is the card kind (every fixture)', () {
    for (final path in [
      'test/ai/fixtures.json',
      'test/ai/eval_requests.json',
    ]) {
      final cases = jsonDecode(File(path).readAsStringSync()) as List;
      for (final c in cases.cast<Map<String, Object?>>()) {
        final p = IntentParser.parse(
          c['request']! as String,
          link: c['link'] as String?,
        );
        if (p.card.conditionKind != null) {
          expect(p.kindHint, p.card.conditionKind, reason: '${c['request']}');
        }
      }
    }
  });

  test('an untyped request with an on-sale cue hints onSale only', () {
    final p = IntentParser.parse('tell me when the new album is released');
    expect(p.card.type, isNull);
    expect(p.card.conditionKind, isNull);
    expect(p.kindHint, ConditionKind.onSale);
  });

  test('no cue: no hint', () {
    final p = IntentParser.parse('tell me when it is ready');
    expect(p.card.type, isNull);
    expect(p.kindHint, isNull);
  });

  test('the cue order of the hint', () {
    for (final (request, kind) in [
      ('back in stock', ConditionKind.backInStock),
      ('tickets go on sale', ConditionKind.onSale),
      (r'under $50', ConditionKind.belowTarget),
      ('a good deal on a desk', ConditionKind.goodDeal),
      ('new post on the club page', ConditionKind.pageChange),
    ]) {
      expect(IntentParser.parse(request).kindHint, kind, reason: request);
    }
  });
}
