import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/link_rules.dart';

/// D56 (owner, #67): a link typed without "https://" or "www." is still a
/// link.
void main() {
  test('finds links with and without a scheme or www', () {
    for (final (text, link) in [
      ('here: https://costco.ca/p/1.', 'https://costco.ca/p/1'),
      ('www.bestbuy.ca/en-ca/product/x', 'www.bestbuy.ca/en-ca/product/x'),
      (
        'kijiji.ca/b-desktop-computers/st-johns/mac-mini/k0',
        'kijiji.ca/b-desktop-computers/st-johns/mac-mini/k0',
      ),
      ('it is costco.ca', 'costco.ca'),
      ('Amazon.ca/dp/B0C1?ref=x, thanks', 'Amazon.ca/dp/B0C1?ref=x'),
      ('the page is mun.ca/events!', 'mun.ca/events'),
      ('try ticketmaster.ca/event/123)', 'ticketmaster.ca/event/123'),
    ]) {
      expect(LinkRules.findInText(text), link, reason: text);
      expect(
        LinkRules.problem(LinkRules.withScheme(link)),
        isNull,
        reason: text,
      );
    }
  });

  test('e-mails, numbers, file names and "St. John\'s" are not links', () {
    for (final text in [
      'mail me at sam@gmail.com',
      'under 3.5 dollars',
      'version 1.2.3',
      'in St. John\'s next week',
      'see the notes.txt file',
      'e.g. the blue one',
      'i.e. cheaper',
    ]) {
      expect(LinkRules.findInText(text), isNull, reason: text);
    }
  });

  test('the quick rules read a bare link from the request', () {
    final p = IntentParser.parse(
      'tell me when costco.ca/galaxy-watch9.html drops below \$400',
    );
    expect(p.card.link, 'https://costco.ca/galaxy-watch9.html');
    expect(p.card.threshold, 400);
    expect(p.card.title, isNot(contains('costco.ca')));
  });
}
