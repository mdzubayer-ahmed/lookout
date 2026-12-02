import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/watch_draft_validator.dart';
import 'package:lookout/domain/models/watch_card.dart';

void main() {
  // BUG: B72. IntentParser._requestTitle (intent_parser.dart:431) splits the
  // request on `[^a-z0-9\x27]+`, so every letter outside ASCII is a word
  // break. With the model off (Tier 0 only, the default until the model is
  // downloaded) "Pokémon cards back in stock" gives the title "Pok mon
  // cards", "Préviens-moi ..." gives "Pr viens moi ...", and a request in
  // Arabic gives no title at all. The card looks filled, so the user is not
  // asked; the mangled title is saved and shown in alerts.
  // Expected: accented and non-Latin letters stay part of their word.
  test('B72 accented letters stay in the Tier 0 title', () {
    final cases = {
      'Pokémon cards back in stock': 'Pokémon cards',
      'Tell me when the café espresso machine drops under \$200':
          'Café espresso machine',
      'Crème brûlée torch under \$30': 'Crème brûlée torch',
      'Let me know when the Montréal Canadiens tickets go on sale':
          'Montréal canadiens tickets',
    };
    for (final e in cases.entries) {
      final card = IntentParser.parse(e.key).card;
      expect(card.title, e.value, reason: e.key);
      expect(
        WatchDraftValidator.errorsOf(card).containsKey(CardField.title),
        isFalse,
        reason: e.key,
      );
    }
  });

  test('B72 a request in a non-Latin script still gives a title', () {
    final card = IntentParser.parse('سماعات سوني under \$50').card;
    expect(card.type, WatchType.price);
    expect(card.title, 'سماعات سوني');
    expect(
      WatchDraftValidator.errorsOf(card).containsKey(CardField.title),
      isFalse,
    );
  });

  test('B72 a title starting with an accented letter is capitalised', () {
    expect(
      IntentParser.parse('école supplies under \$40').card.title,
      'École supplies',
    );
  });
}
