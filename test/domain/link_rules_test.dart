import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/link_rules.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/price_text.dart';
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

  group('host rules (round 2)', () {
    final bad = [
      'https://localhost./x',
      'https://x.local./',
      'https://metadata.google.internal./',
      'https://a.com%2e/',
      'https://0x7f.1/',
      'https://0x7f.0.0.1/',
      'https://shop.example.123/',
      'https://${'a' * 64}.example/',
      'https://${List.filled(30, 'abcdefgh').join('.')}.example/',
    ];
    for (final link in bad) {
      test('rejects $link', () {
        expect(LinkRules.problem(link), isNotNull);
      });
    }
    test('displayHost is null for an invalid link', () {
      expect(LinkRules.displayHost('https://a%00.com/'), isNull);
    });
    test('a good host passes', () {
      expect(LinkRules.problem('https://${'a' * 63}.example/'), isNull);
    });
    test('one dot and 3 digits is a thousands separator in both parsers', () {
      expect(PriceText.parseAmount('1.299'), 1299);
      expect(IntentParser.parse('Lego under 1.299 €').card.threshold, 1299);
      expect(PriceText.parseAmount('12.5'), 12.5);
    });
  });

  group('findLink', () {
    final found = {
      'bestbuy.ca/site/sony/123': 'https://bestbuy.ca/site/sony/123',
      'costco.ca': 'https://costco.ca',
      'here it is: costco.ca.': 'https://costco.ca',
      'www.costco.ca': 'https://www.costco.ca',
      'https://x.ca/p': 'https://x.ca/p',
      '(costco.ca)': 'https://costco.ca',
      'see "costco.ca/a?b=1", ok': 'https://costco.ca/a?b=1',
    };
    found.forEach((text, link) {
      test('finds $text', () => expect(LinkRules.findLink(text)?.link, link));
    });

    test('raw is the span as typed', () {
      expect(LinkRules.findLink('here it is: costco.ca.')?.raw, 'costco.ca');
      expect(LinkRules.findLink('(Costco.CA)')?.raw, 'Costco.CA');
    });

    for (final text in [
      r'$5.99',
      'e.g. the sale one',
      'it costs 3.50',
      'i.e.',
      'Thanks.',
      'ok sure.',
      'me@gmail.com',
      'a@b.ca',
      'U.S.',
      'notes.txt',
      '3.5mm jack',
      '1.2.3.4',
      '10.0.2.2',
      'localhost/x',
      '10.0.0.1/x',
      'foo.local/x',
    ]) {
      test(
        'does not find $text',
        () => expect(LinkRules.findLink(text), isNull),
      );
    }
  });

  group('findLink adversarial', () {
    test('uppercase host keeps raw and finds', () {
      expect(LinkRules.findLink('COSTCO.CA')?.raw, 'COSTCO.CA');
      expect(LinkRules.findLink('COSTCO.CA')?.link, 'https://COSTCO.CA');
    });
    test('mixed case path and query kept', () {
      expect(
        LinkRules.findLink('Costco.ca/Item?x=1')?.link,
        'https://Costco.ca/Item?x=1',
      );
    });
    test('comma mid sentence', () {
      expect(LinkRules.findLink('try costco.ca, then')?.raw, 'costco.ca');
    });
    test('first of two links wins', () {
      expect(LinkRules.findLink('a.ca and b.ca')?.raw, 'a.ca');
    });
    test('trailing paren stripped', () {
      expect(LinkRules.findLink('(see costco.ca/p)')?.raw, 'costco.ca/p');
    });
    test('skips a non-link word before the link', () {
      expect(LinkRules.findLink(r'$5.99 at costco.ca')?.raw, 'costco.ca');
    });
    test('a typed https word is returned and problem() flags a bad host', () {
      final f = LinkRules.findLink('https://localhost/x');
      expect(f?.link, 'https://localhost/x');
      expect(
        WatchDraftValidator.errorsOf(WatchCard(link: f!.link))[CardField.link],
        isNotNull,
      );
    });
    test('HTTPS://a@b.ca is returned and problem() refuses it', () {
      final f = LinkRules.findLink('HTTPS://a@b.ca');
      expect(f?.link, 'HTTPS://a@b.ca');
      expect(LinkRules.problem(f!.link), isNotNull);
    });
    test('a link glued to a label or wrapped in <> is found', () {
      expect(LinkRules.findLink('link:https://x.ca/p')?.link, 'https://x.ca/p');
      expect(LinkRules.findLink('link:https://x.ca/p')?.raw, 'https://x.ca/p');
      expect(LinkRules.findLink('here:https://x.ca/p')?.link, 'https://x.ca/p');
      expect(LinkRules.findLink('<https://x.ca/p>')?.link, 'https://x.ca/p');
      expect(LinkRules.findLink('<costco.ca>')?.link, 'https://costco.ca');
    });
    test('common TLDs are found', () {
      expect(LinkRules.findLink('amazon.com/x')?.link, 'https://amazon.com/x');
      expect(LinkRules.findLink('a.ca b.ca')?.raw, 'a.ca');
    });
    for (final t in [
      'Thanks.See you',
      'ok.thanks',
      'node.js',
      '0x7f.1',
      '127.1',
      '[::1]',
      '[::1]/x',
      'example.com:8080/x',
      'metadata.google.internal/x',
      'foo.localhost',
      'cost\u200bco.ca',
    ]) {
      test('does not find ${t.replaceAll('\u200b', '<ZWSP>')}', () {
        expect(LinkRules.findLink(t), isNull);
      });
    }
    test('unicode host is not found as a bare link', () {
      expect(LinkRules.findLink('bücher.ca'), isNull);
    });
    for (final t in [
      '10.0.0.1',
      '192.168.1.1/x',
      'a..ca',
      '.ca',
      'x.c',
      'v1.2',
    ]) {
      test('does not find $t', () => expect(LinkRules.findLink(t), isNull));
    }
  });
}

String? linkOf(String l) => IntentParser.parse('x', link: l).card.link;
