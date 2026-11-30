import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/link_rules.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/watch_card.dart';
import 'package:lookout/domain/watch_draft_validator.dart';

WatchCard card({String? link, String title = 'Headphones'}) => WatchCard(
  type: WatchType.stock,
  title: title,
  link: link,
  conditionKind: ConditionKind.backInStock,
);

void main() {
  group('hostile links are rejected', () {
    final bad = {
      'userinfo': 'https://bestbuy.ca@evil.com/x',
      'space': 'https://shop.example/a b',
      'NUL': 'https://shop.example/a\u0000b',
      'bidi override': 'https://shop.example/\u202Ea',
      'zero width': 'https://shop.\u200Bexample/a',
      'non-ascii host': 'https://b\u00FCcher.example/a',
      'localhost': 'https://localhost/a',
      'ipv4': 'https://192.168.1.1/a',
      'ipv6': 'https://[::1]/a',
      'no dot': 'https://intranet/a',
      '.local': 'https://printer.local/a',
      'port 0': 'https://shop.example:0/a',
      'port too big': 'https://shop.example:70000/a',
    };
    bad.forEach((name, link) {
      test(name, () {
        expect(
          WatchDraftValidator.errorsOf(card(link: link))[CardField.link],
          isNotNull,
          reason: link,
        );
      });
    });
  });

  test('the stored link and title are normalised', () {
    final check = WatchDraftValidator.validate(
      card(link: 'HTTPS://Shop.Example/Path?q=1', title: '  Sony   XM5 '),
    );
    final draft = (check as CardValid).draft;
    expect(draft.sourceUrl, 'https://shop.example/Path?q=1');
    expect(draft.title, 'Sony XM5');
  });

  test('a user title with bidi or control characters is rejected', () {
    final e = WatchDraftValidator.errorsOf(
      card(link: 'https://shop.example/a', title: 'Evil\u202Egnp.exe'),
    );
    expect(e[CardField.title], CardError.titleInvalid);
  });

  test('a model title is normalised; bidi and NUL are stripped', () {
    final r = WatchDraftValidator.screenModelOutput({
      'title': 'Sony\u202E \u0000XM5',
    });
    expect(r.kept.title, 'Sony XM5');
    expect(r.errors, isEmpty);
    final empty = WatchDraftValidator.screenModelOutput({
      'title': '\u202E\u0000',
    });
    expect(empty.errors[CardField.title], CardError.missing);
  });

  test('the model currency is used only for an asked, unnamed target', () {
    const base = WatchCard(type: WatchType.price);
    final taken = WatchDraftValidator.screenModelOutput(
      {'currency': 'USD'},
      base: base,
      ask: {CardField.threshold},
    );
    expect(taken.kept.currency, 'USD');
    final named = WatchDraftValidator.screenModelOutput(
      {'currency': 'USD'},
      base: base,
      ask: {CardField.threshold},
      currencyNamed: true,
    );
    expect(named.kept.currency, 'CAD');
    final notAsked = WatchDraftValidator.screenModelOutput(
      {'currency': 'USD'},
      base: base,
      ask: {CardField.title},
    );
    expect(notAsked.kept.currency, 'CAD');
  });

  test('displayHost shows punycode for non-ASCII hosts', () {
    expect(
      LinkRules.displayHost('https://b\u00FCcher.example/a'),
      'xn--bcher-kva.example',
    );
    expect(LinkRules.displayHost('https://www.bestbuy.ca/x'), 'bestbuy.ca');
  });

  test('a ?link= is normalised and clipped', () {
    final c = linkOf('HTTPS://WWW.BESTBUY.CA/p/1');
    expect(c, 'https://www.bestbuy.ca/p/1');
  });
}

String? linkOf(String l) => IntentParser.parse('x', link: l).card.link;
