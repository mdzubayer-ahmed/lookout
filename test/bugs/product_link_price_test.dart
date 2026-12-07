import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/watch_draft_validator.dart';

/// Owner bug 2026-12-07: "Pixel 11" with the Google Store product link left
/// Type and Alert as "Fill this in" with quick rules only.
void main() {
  test('a product name with a shop product link is a price watch', () {
    for (final link in [
      'https://store.google.com/ca/product/pixel_11',
      'https://www.amazon.ca/dp/B0D1XD1ZV3',
      'https://www.walmart.ca/en/ip/lego-set/6000206',
      'https://www.bestbuy.ca/en-ca/product/sony-wh1000xm5/17110555',
      'https://www.bestbuy.ca/en-ca/product/17110555.aspx',
    ]) {
      final p = IntentParser.parse('Pixel 11', link: link);
      expect(p.card.type, WatchType.price, reason: link);
      expect(p.card.conditionKind, ConditionKind.goodDeal, reason: link);
      expect(
        WatchDraftValidator.errorsOf(p.card, board: true),
        isEmpty,
        reason: link,
      );
    }
    expect(
      IntentParser.parse(
        'Pixel 11',
        link: 'https://store.google.com/ca/product/pixel_11',
      ).card.title,
      'Pixel 11',
    );
  });

  test('a plain page link without cues still waits for the model', () {
    final p = IntentParser.parse(
      'tell me when it is ready',
      link: 'https://shop.example/items/lamp',
    );
    expect(p.card.type, isNull);
  });
}
