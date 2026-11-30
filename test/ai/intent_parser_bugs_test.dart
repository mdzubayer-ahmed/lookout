import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/models/enums.dart';

void main() {
  // BUG: B22 - _before (lib/domain/intent_parser.dart:77) treats "max" and
  // "up to" in product names or quantities as a price cue and has no word
  // boundary, so the first number after it becomes the target.
  test('B22 "Pro Max 256GB under \$1,200" targets 1200, not 256', () {
    final c = IntentParser.parse('iPhone 15 Pro Max 256GB under \$1,200').card;
    expect(c.threshold, 1200);
  });
  test('B22 "Up to 4 tickets ... under \$150" targets 150, not 4', () {
    final c = IntentParser.parse('Up to 4 tickets for Hamilton under \$150')
        .card;
    expect(c.threshold, 150);
  });
  test('B22 "thunder 5" is not "under 5"', () {
    final c = IntentParser.parse('thunder 5 headphones').card;
    expect(c.threshold, isNull);
  });

  // BUG: B23 - _ticketCue (intent_parser.dart:99) matches "show" and "game",
  // so ordinary price watches become ticket watches.
  test(
    'B23 "Show me when the AirPods Pro are under \$199" is a price watch',
    () {
      final c = IntentParser.parse(
        'Show me when the AirPods Pro are under \$199',
      ).card;
      expect(c.type, WatchType.price);
    },
  );
  test('B23 a video game under \$50 is a price watch', () {
    final c = IntentParser.parse('Zelda Tears of the Kingdom game under \$50')
        .card;
    expect(c.type, WatchType.price);
  });

  // BUG: B24 - _num (intent_parser.dart:75) only knows "1,299.99"; a decimal
  // comma silently gives a wrong target.
  test('B24 "under 1.299,99 EUR" is 1299.99 (or left blank), never 1.29', () {
    final c = IntentParser.parse('Lego set under 1.299,99 €').card;
    expect(c.threshold, anyOf(1299.99, isNull));
  });
  test('B24 "under 12,50 EUR" is 12.5 (or left blank), never 12', () {
    final c = IntentParser.parse('headphones under 12,50 €').card;
    expect(c.threshold, anyOf(12.5, isNull));
  });

  // BUG: B25 - _url (intent_parser.dart:87) is case-sensitive on the original
  // text, so an uppercase scheme in the request is not picked up.
  test('B25 an uppercase HTTPS link in the request fills the link', () {
    final c = IntentParser.parse(
      'headphones under \$150 HTTPS://WWW.BESTBUY.CA/p/123',
    ).card;
    expect(c.link, isNotNull);
  });

  // BUG: B26 - _stockCue "comes? back" (intent_parser.dart:91) wins over a
  // price target, so the target is dropped and it becomes a stock watch.
  test('B26 "price comes back down under \$200" stays a price watch', () {
    final c = IntentParser.parse(
      'tell me when the price comes back down under \$200 for the tv',
    ).card;
    expect(c.type, WatchType.price);
    expect(c.threshold, 200);
  });

  test('European amounts keep their value and currency', () {
    final c = IntentParser.parse('Lego set under 1.299,99 €').card;
    expect(c.threshold, 1299.99);
    expect(c.currency, 'EUR');
    expect(IntentParser.parse('headphones under 12,50 €').card.threshold, 12.5);
  });
  test('"<= 60", "undr", "new episode", "keep me posted"', () {
    expect(IntentParser.parse('ping me when price <= 60').card.threshold, 60);
    expect(IntentParser.parse('laptop undr \$500').card.threshold, 500);
    expect(
      IntentParser.parse('notify me about a new episode').card.type,
      WatchType.page,
    );
    expect(IntentParser.parse('keep me posted').card.type, isNull);
  });
  test('an uppercase link is normalised', () {
    final c = IntentParser.parse('x under \$5 HTTPS://WWW.BESTBUY.CA/p/1').card;
    expect(c.link, 'https://www.bestbuy.ca/p/1');
  });
}
