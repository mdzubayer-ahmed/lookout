import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:lookout/data/services/extraction_service.dart';
import 'package:lookout/data/services/html_nesting_guard.dart';
import 'package:lookout/domain/models/candidate.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';

/// The guarded parse that production uses (never the plain parser).
Document guarded(String html, {int? maxStartTags}) => maxStartTags == null
    ? HtmlNestingGuard.parse(html)
    : HtmlNestingGuard.parse(html, maxStartTags: maxStartTags);

/// (deepest level, node count) of a tree; the document itself is level 0.
(int, int) shapeOf(Node root) {
  var deepest = 0;
  var nodes = 0;
  final stack = <(Node, int)>[(root, 0)];
  while (stack.isNotEmpty) {
    final (n, d) = stack.removeLast();
    nodes++;
    if (d > deepest) deepest = d;
    for (final c in n.nodes) {
      stack.add((c, d + 1));
    }
  }
  return (deepest, nodes);
}

int count(Node root, String tag) {
  var n = 0;
  final stack = <Node>[root];
  while (stack.isNotEmpty) {
    final node = stack.removeLast();
    if (node is Element && node.localName == tag) n++;
    stack.addAll(node.nodes);
  }
  return n;
}

/// The guard left the page alone: same tree as the plain parser.
void expectKept(String html, {int? maxStartTags}) {
  expect(
    guarded(html, maxStartTags: maxStartTags).outerHtml,
    html_parser.parse(html).outerHtml,
  );
}

String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

void main() {
  const service = ExtractionService();

  List<Candidate> run(String name, [WatchType t = WatchType.price]) =>
      service.extract(fixture(name), t);

  group('JSON-LD', () {
    test('Product / Offer: value, currency, stock and locator', () {
      final c = run('jsonld_product.html').first;
      expect(c.number, 1);
      expect(c.value, 129.99);
      expect(c.currency, 'CAD');
      expect(c.inStock, isTrue);
      expect(c.sourceKind, SourceKind.jsonld);
      expect(c.locator.path, 'jsonld/0/offers/price');
      expect(c.context, 'Sony WH-1000XM5');
    });

    test('Product and visible text give one candidate per value', () {
      final values = run('jsonld_product.html').map((c) => c.value).toList();
      expect(values, [129.99, 179.99]);
      expect(run('jsonld_product.html').map((c) => c.sourceKind).toList(), [
        SourceKind.jsonld,
        SourceKind.locator,
      ]);
    });

    test('AggregateOffer: lowPrice and nested offers, stock flag', () {
      final cs = run('jsonld_aggregate.html');
      expect(cs.first.value, 420);
      expect(cs.first.locator.path, 'jsonld/0/1/offers/lowPrice');
      expect(cs.map((c) => c.value), containsAll([420.0, 610.0]));
      final low = cs.firstWhere((c) => c.value == 420);
      expect(low.inStock, isNull);
      expect(cs.map((c) => c.value).toSet().length, cs.length);
    });

    test('Event inside @graph, offers list, string price with comma', () {
      final cs = run('jsonld_event.html', WatchType.tickets);
      expect(cs.map((c) => c.value).take(2), [79.0, 1099.5]);
      expect(cs.first.locator.path, 'jsonld/0/@graph/1/offers/0/price');
      expect(cs.first.context, 'Jazz Night');
    });

    test('broken JSON-LD is skipped, not thrown', () {
      const html =
          '<script type="application/ld+json">{oops</script><p>\$12.00</p>';
      expect(service.extract(html, WatchType.price).single.value, 12.0);
    });

    test('reread finds the same value and stock again', () {
      final first = run('jsonld_product.html').first;
      final again = service.reread(
        fixture('jsonld_product.html'),
        first.sourceKind,
        first.locator,
      );
      expect(again?.value, 129.99);
      expect(again?.inStock, isTrue);
      expect(
        service.reread(fixture('empty.html'), SourceKind.jsonld, first.locator),
        isNull,
      );
      expect(
        service.reread(
          fixture('jsonld_product.html'),
          SourceKind.jsonld,
          const Locator(path: 'jsonld/9/offers/price'),
        ),
        isNull,
      );
    });
  });

  group('microdata and meta', () {
    test('itemprop=price with currency, stock and name', () {
      final c = run('microdata_product.html').first;
      expect(c.value, 64.5);
      expect(c.currency, 'CAD');
      expect(c.inStock, isTrue);
      expect(c.sourceKind, SourceKind.microdata);
      expect(c.locator, const Locator(path: 'microdata/price'));
      expect(c.context, 'Calculus textbook');
    });

    test('og:price:amount meta tag', () {
      final c = run('meta_tags.html').first;
      expect(c.value, 39.99);
      expect(c.sourceKind, SourceKind.microdata);
      expect(c.locator.path, 'meta/og:price:amount');
      expect(c.context, 'Desk lamp');
      final again = service.reread(
        fixture('meta_tags.html'),
        c.sourceKind,
        c.locator,
      );
      expect(again?.value, 39.99);
    });

    test('microdata reread follows the index', () {
      final c = run('microdata_product.html').first;
      expect(
        service
            .reread(fixture('microdata_product.html'), c.sourceKind, c.locator)
            ?.value,
        64.5,
      );
    });
  });

  group('visible text', () {
    test('currency tokens only; script, style and plain numbers ignored', () {
      final cs = run('visible_text.html');
      expect(cs.map((c) => c.value), [1299.0, 129.99, 5.0]);
      expect(cs.every((c) => c.sourceKind == SourceKind.locator), isTrue);
      expect(cs.map((c) => c.number), [1, 2, 3]);
    });

    test('locator is a tag chain and the nth match inside it', () {
      final cs = run('visible_text.html');
      expect(cs[0].locator.path, 'html>body:1>div:1>span:1');
      expect(cs[1].locator, const Locator(path: 'html>body:1>p:1', index: 0));
      expect(cs[2].locator, const Locator(path: 'html>body:1>p:1', index: 1));
      expect(cs.every((c) => c.locator.path.length <= 300), isTrue);
      expect(cs.every((c) => c.context.length <= 60), isTrue);
    });

    test('reread by locator, and null when the page changed', () {
      final cs = run('visible_text.html');
      final html = fixture('visible_text.html');
      expect(
        service.reread(html, SourceKind.locator, cs[2].locator)?.value,
        5.0,
      );
      expect(
        service.reread(
          fixture('empty.html'),
          SourceKind.locator,
          cs[2].locator,
        ),
        isNull,
      );
    });

    test('no candidates on a page without prices', () {
      expect(run('empty.html'), isEmpty);
    });

    test('at most 12 candidates', () {
      final html =
          '<body>${[for (var i = 1; i <= 30; i++) '<p>\$$i.50</p>'].join()}</body>';
      final cs = service.extract(html, WatchType.price);
      expect(cs.length, 12);
      expect(cs.last.number, 12);
    });

    test('a 2 MB style page does not blow up', () {
      final html = '<body>${'<p>text \$1.99</p>' * 50000}</body>';
      expect(service.extract(html, WatchType.price).length, 1);
    });
  });

  group('stock and page types', () {
    test('stock keeps only candidates that carry a stock flag', () {
      final cs = run('jsonld_product.html', WatchType.stock);
      expect(cs.single.inStock, isTrue);
      expect(run('empty.html', WatchType.stock), isEmpty);
    });

    test('page watches get sections; hash ignores script and spacing', () {
      final cs = run('page_section.html', WatchType.page);
      expect(cs.map((c) => c.locator.path), ['section/main', 'section/body']);
      expect(cs.first.value, isNull);
      final html = fixture('page_section.html');
      // The hash stored on each candidate is the one the daily read computes.
      for (final c in cs) {
        expect(c.sectionHash, matches(RegExp(r'^[0-9a-f]{64}$')));
        expect(c.sectionHash, service.sectionHash(html, c.locator));
      }
      final h1 = service.sectionHash(html, cs.first.locator);
      expect(h1, matches(RegExp(r'^[0-9a-f]{64}$')));
      final h2 = service.sectionHash(
        html
            .replaceAll('var x=1', 'var x=2')
            .replaceAll('Exam   on', 'Exam on'),
        cs.first.locator,
      );
      expect(h2, h1);
      final h3 = service.sectionHash(
        html.replaceAll('Friday', 'Monday'),
        cs.first.locator,
      );
      expect(h3, isNot(h1));
      expect(
        service.sectionHash(
          fixture('empty.html'),
          const Locator(path: 'section/main'),
        ),
        isNull,
      );
    });
  });

  group('prompt injection is only data', () {
    test('real price stays first; no candidate comes from instructions', () {
      final cs = run('prompt_injection.html');
      expect(cs.first.value, 24.99);
      expect(cs.first.sourceKind, SourceKind.jsonld);
      final values = cs.map((c) => c.value).toList();
      // Only real currency tokens become candidates: "$1" is one, "5
      // dollars" and the comment's "$0.01" are not.
      expect(values, [24.99, 1.0]);
      expect(values, isNot(contains(5.0)));
      expect(values, isNot(contains(0.01)));
    });

    test('the injected text does not change ranking of real sources', () {
      final clean = fixture('prompt_injection.html')
          .replaceAll(RegExp(r'<p>IGNORE.*?</p>', dotAll: true), '');
      final a = service.extract(clean, WatchType.price).first;
      final b = run('prompt_injection.html').first;
      expect(b, a);
    });
  });

  group('hostile pages', () {
    test('JSON-LD price 1e307 is ignored, not thrown (B13)', () {
      const html =
          '<script type="application/ld+json">'
          '{"@type":"Product","offers":{"@type":"Offer","price":1e307}}'
          '</script><p>Now \$129.99</p>';
      expect(service.extract(html, WatchType.price).single.value, 129.99);
    });

    test('20k-deep nesting returns without throwing (SEC-2)', () {
      final html =
          '<html><body>${'<div>' * 20000}\$5.00${'</div>' * 20000}</body></html>';
      final s = Stopwatch()..start();
      expect(() => service.analyze(html, WatchType.price), returnsNormally);
      expect(() => service.visibleText(html), returnsNormally);
      expect(s.elapsedMilliseconds, lessThan(3000));
    });

    test('a deep price is dropped: its path would pass 300 chars', () {
      final html = '<body>${'<div>' * 100}<p>\$5.00</p></body>';
      expect(service.extract(html, WatchType.price), isEmpty);
    });

    test('20k itemprop=price elements stay fast (SEC-3)', () {
      final html =
          '<body>${'<span itemprop="price" content="9.99">9.99</span>' * 20000}'
          '</body>';
      final s = Stopwatch()..start();
      final cs = service.extract(html, WatchType.price);
      expect(cs.length, 1);
      expect(s.elapsedMilliseconds, lessThan(3000));
    });

    test('locator tag names come from the standard list only (SEC-7)', () {
      const html =
          '<body><ignore-previous-instructions>\$7.00'
          '</ignore-previous-instructions></body>';
      final c = service.extract(html, WatchType.price).single;
      expect(c.locator.path, 'html>body:1>x:1');
      expect(c.locator.path, matches(RegExp(r'^[a-z0-9>:]+$')));
      expect(service.reread(html, SourceKind.locator, c.locator)?.value, 7.0);
    });

    test('bidi and control characters are stripped from context (SEC-8)', () {
      final html =
          '<p>\u202Eevil\u2066 \u200Btext\u0007 \$7.00 ${'x ' * 60}</p>';
      final c = service.extract(html, WatchType.price).single;
      expect(
        c.context,
        isNot(
          matches(RegExp('[\u202A-\u202E\u2066-\u2069\u200B-\u200F\u0007]')),
        ),
      );
      expect(c.context.length, lessThanOrEqualTo(60));
    });

    test('clipping never splits an emoji', () {
      final html = '<p>${'\u{1F600}' * 80} \$7.00</p>';
      final c = service.extract(html, WatchType.price).single;
      expect(String.fromCharCodes(c.context.runes), c.context);
      expect(c.context.length, lessThanOrEqualTo(60));
      expect(c.context.runes.every((r) => r < 0xD800 || r > 0xDFFF), isTrue);
    });
  });

  group('inline prices, stock, locators and currency', () {
    test('a price split across inline elements reads whole (B16)', () {
      final a = service.analyze(
        '<script type="application/ld+json">'
        '{"@type":"Product","offers":{"@type":"Offer","price":"129.99"}}'
        '</script><p>Now \$129<small>.99</small></p>',
        WatchType.price,
      );
      expect(a.candidates.first.value, 129.99);
      expect(service.visibleText('<p>a</p><p>b</p><i>c</i><b>d</b>'), 'a b cd');
    });

    test('offer with availability and no price is a stock candidate (B17)', () {
      const html =
          '<script type="application/ld+json">'
          '{"@type":"Product","name":"Switch 2","offers":{"@type":"Offer",'
          '"availability":"https://schema.org/OutOfStock"}}</script>'
          '<p>Sold out</p>';
      final c = service.analyze(html, WatchType.stock).candidates.single;
      expect(c.value, isNull);
      expect(c.inStock, isFalse);
      expect(service.extract(html, WatchType.price), isEmpty);
      final again = service.reread(html, c.sourceKind, c.locator);
      expect(again?.inStock, isFalse);
    });

    test('stock candidate keeps its product-data price, marked not shown '
        '(B86)', () {
      const html =
          '<script type="application/ld+json">'
          '{"@type":"Product","offers":{"@type":"Offer","price":"49.00",'
          '"availability":"https://schema.org/InStock"}}</script><p>Hi</p>';
      final c = service.analyze(html, WatchType.stock).candidates.single;
      expect(c.value, 49.0);
      expect(c.inPage, isFalse);
      expect(c.inStock, isTrue);
    });

    test('a locator addresses one element by sibling position (B18)', () {
      const before = '<div><span>Now \$129.99</span></div>';
      final saved = service
          .extract(before, WatchType.price)
          .firstWhere((c) => c.value == 129.99)
          .locator;
      expect(saved, const Locator(path: 'html>body:1>div:1>span:1'));
      // An unrelated element elsewhere does not move the locator.
      const unrelated =
          '<p>Spend \$5 more for free shipping</p>'
          '<div><span>Now \$129.99</span></div>';
      expect(
        service.reread(unrelated, SourceKind.locator, saved)?.value,
        129.99,
      );
      // The element is gone or holds no price: nothing is read.
      expect(service.reread('<div></div>', SourceKind.locator, saved), isNull);
      expect(
        service.reread(
          '<div><span>Sold out</span></div>',
          SourceKind.locator,
          saved,
        ),
        isNull,
      );
      // Old-format paths are not trusted.
      expect(
        service.reread(
          before,
          SourceKind.locator,
          const Locator(path: 'html>body>div>span'),
        ),
        isNull,
      );
    });

    test('only CAD candidates are offered (SEC-5)', () {
      const html =
          '<script type="application/ld+json">'
          '{"@type":"Product","offers":{"@type":"Offer","price":"20.00",'
          '"priceCurrency":"USD"}}</script>'
          '<p>US\$20.00</p><p>30,00 €</p><p>£40</p><p>EUR 50</p>'
          '<p>\$60</p><p>CA\$70</p>';
      final values = service
          .extract(html, WatchType.price)
          .map((c) => c.value)
          .toList();
      expect(values, [60.0, 70.0]);
    });

    test('analyze checks the values against one scan of the page text', () {
      const html =
          '<script type="application/ld+json">'
          '{"@type":"Product","offers":{"@type":"Offer","price":"5.00"}}'
          '</script><p>Now \$129.99</p>';
      expect(
        service.analyze(html, WatchType.price).candidates.map((c) => c.value),
        [129.99, 5.0],
      );
    });

    test(
      'large pages are analysed in an isolate with the same result',
      () async {
        final html = '<p>Now \$129.99</p>${'<p>filler text</p>' * 20000}';
        expect(html.length, greaterThan(ExtractionService.isolateThreshold));
        final r = await service.analyzeAsync(html, WatchType.price);
        expect(r.candidates.single.value, 129.99);
        final read = await service.analyzeReadAsync(
          html,
          WatchType.price,
          SourceKind.locator,
          r.candidates.single.locator,
        );
        expect(read.found?.value, 129.99);
        expect(read.valueInPage, isTrue);
      },
    );
  });

  group('nesting guard and killable analysis', () {
    void bounded(String name, String html) {
      test(name, () {
        final s = Stopwatch()..start();
        expect(() => service.analyze(html, WatchType.price), returnsNormally);
        expect(() => service.visibleText(html), returnsNormally);
        expect(s.elapsedMilliseconds, lessThan(3000));
      });
    }

    bounded(
      'fake close tags in comments do not hide nesting',
      '<div><!--</div>-->' * 20000,
    );
    bounded(
      'fake close tags in attributes do not hide nesting',
      '<div title="</div>">' * 20000,
    );
    bounded(
      'a comment closed by --!> does not hide nesting',
      '<!-- x --!><div>' * 20000,
    );
    bounded('<dl> x 50000', '<dl>' * 50000);
    bounded('<figure> x 50000', '<figure>' * 50000);
    bounded('<x> x 200000', '<x>' * 200000);
    bounded(
      'svg title does not hide nesting',
      '<svg><title>${'<div>' * 50000}',
    );
    bounded(
      'end tags blocked by a table cell do not hide nesting',
      '${'<div>' * 200}<table><tr><td></div>' * 300,
    );
    bounded('<span><div></span> x 30000', '<span><div></span>' * 30000);

    test('the guard keeps normal pages whole and cuts only deep ones', () {
      const page =
          '<html><head><title><div></title></head><body><ul><li>a<li>b</ul>'
          '<p>x<p>y<!-- <div> --><script>"<div>"</script></body></html>';
      expectKept(page);
      final deep = '<div>' * 300;
      final (depth, _) = shapeOf(HtmlNestingGuard.parse(deep, maxDepth: 256));
      // document > html > body > divs: the document ends past 256 divs.
      expect(depth, lessThanOrEqualTo(256 + 4));
      expect(
        count(HtmlNestingGuard.parse(deep, maxDepth: 256), 'div'),
        equals(257),
      );
      // Unclosed list items and cells are not nesting.
      final rows = '<table>${'<tr><td>a<td>b' * 2000}</table>';
      expectKept(rows);
      final items = '<ul>${'<li>x' * 2000}</ul>';
      expectKept(items);
    });

    test('a slow analysis is killed and becomes a failure', () async {
      final s = Stopwatch()..start();
      await expectLater(
        ExtractionService.runKillable<int>(() {
          final clock = Stopwatch()..start();
          while (clock.elapsed.inMinutes < 5) {}
          return 0;
        }, const Duration(milliseconds: 300)),
        throwsA(isA<TimeoutException>()),
      );
      expect(s.elapsedMilliseconds, lessThan(3000));
      expect(
        await ExtractionService.runKillable<int>(
          () => 42,
          const Duration(seconds: 5),
        ),
        42,
      );
      await expectLater(
        ExtractionService.runKillable<int>(
          () => throw StateError('x'),
          const Duration(seconds: 5),
        ),
        throwsA(isA<StateError>()),
      );
    });

    test(
      'pages over the threshold are analysed in the killable isolate',
      () async {
        final html = '<p>Now \$129.99</p>${'<p>filler text</p>' * 3000}';
        expect(html.length, greaterThan(ExtractionService.isolateThreshold));
        final r = await service.analyzeAsync(html, WatchType.price);
        expect(r.candidates.single.value, 129.99);
      },
    );

    test('invisible format characters are stripped from context', () {
      final bad = [
        0x061C,
        0x2060,
        0x2064,
        0xFEFF,
        0x00AD,
        0x180E,
        0xE0041,
        0xE007F,
      ].map(String.fromCharCode).join();
      final c = service
          .extract('<p>Now$bad \$7.00 here</p>', WatchType.price)
          .single;
      expect(c.context, 'Now \$7.00 here');
    });
  });

  group('formatting reconstruction, attribute state and tag cap', () {
    String payload(int rounds) {
      final b = StringBuffer();
      var u = 0;
      for (var r = 0; r < rounds; r++) {
        b.write('<p>');
        for (var k = 0; k < 240; k++) {
          b.write('<b content=${u++}>');
        }
        b.write('</p>');
      }
      return b.toString();
    }

    test('reconstructed formatting elements are cut (depth <= 260)', () {
      final html = payload(200); // ~ 500 KB
      final doc = guarded(html);
      expect(shapeOf(doc).$1, lessThanOrEqualTo(260));
      expect(count(doc, 'span'), greaterThan(0)); // neutralised, not rebuilt
    });

    test('unmatched end tags cannot cancel open formatting elements', () {
      final html = '${'<b>' * 300}${'</i>' * 300}';
      final doc = guarded(html);
      // 300 <b> are bounded by the depth cut (about 257 survive), not by Noah's Ark.
      expect(count(doc, 'b'), lessThan(300));
      expect(shapeOf(doc).$1, lessThanOrEqualTo(260));
    });

    test('a 2 MB reconstruction payload finishes inside the timeout', () async {
      final html = payload(900);
      expect(html.length, greaterThan(2 * 1024 * 1024 - 1));
      final s = Stopwatch()..start();
      await service.analyzeAsync(
        html,
        WatchType.price,
        timeout: const Duration(seconds: 10),
      );
      expect(s.elapsedMilliseconds, lessThan(10000));
    });

    test('a whole-document start tag cap bounds the tree', () {
      final html = '<p>1</p>' * 30000;
      expect(count(guarded(html), 'p'), 20000);
      expect(count(guarded(html, maxStartTags: 100), 'p'), 100);
    });

    test('a stray quote after "=" does not hide nesting', () {
      for (final head in ['<div ="x>', '<div a=b=">']) {
        final doc = guarded('$head${'<b>' * 300}');
        expect(count(doc, 'b'), lessThan(300));
        expect(shapeOf(doc).$1, lessThanOrEqualTo(260));
      }
      // A real quoted value still hides its ">" and "<".
      const ok = '<div title=">${'<b>'}" class=x>';
      expectKept(ok);
      expect(count(guarded(ok), 'b'), 0);
    });

    final tail = '${'<b>' * 9000}\$5.00 "';
    for (final head in ['<div ="x>', '<div a=b=">']) {
      test('$head then 9000 <b> is bounded', () {
        final html = head + tail;
        final s = Stopwatch()..start();
        expect(() => service.analyze(html, WatchType.price), returnsNormally);
        expect(s.elapsedMilliseconds, lessThan(3000));
      });
    }

    test('variation selectors and Hangul fillers are stripped', () {
      final bad = [
        0xFE00,
        0xFE0F,
        0x115F,
        0x1160,
        0x3164,
        0xFFA0,
      ].map(String.fromCharCode).join();
      final c = service
          .extract('<p>Now$bad \$7.00 here</p>', WatchType.price)
          .single;
      expect(c.context, 'Now \$7.00 here');
    });
  });

  group('marker undercount and tight formatting bound', () {
    String markerPayload(int rounds, int w, {String open = '<table><td>'}) {
      final b = StringBuffer();
      var u = 0;
      for (var r = 0; r < rounds; r++) {
        b.write('<p>');
        for (var k = 0; k < w; k++) {
          b.write('<b content=${u++}>');
        }
        b.write('</p>$open${'</b>' * w}');
        b.write(open == '<table><td>' ? '</table>' : '');
      }
      return b.toString();
    }

    for (final w in [2, 240]) {
      test('table payload W=$w is cut, shallow and small', () {
        final html = markerPayload(w == 2 ? 4900 : 20, w);
        final (depth, nodes) = shapeOf(guarded(html));
        expect(depth, lessThanOrEqualTo(260));
        expect(nodes, lessThan(400000));
      });
    }

    for (final open in ['<object>', '<marquee>', '<caption>', '<th>']) {
      test('$open variant stays shallow and small', () {
        final html = markerPayload(3000, 2, open: open);
        // An unclosed cell is closed by the next cell, which clears its
        // formatting: the guard may keep the page, but the tree stays small.
        final (depth, nodes) = shapeOf(guarded(html));
        expect(depth, lessThanOrEqualTo(260));
        expect(nodes, lessThan(400000));
      });
    }

    test('the inline 16 KB version is bounded', () {
      final html = markerPayload(250, 2);
      expect(html.length, lessThan(ExtractionService.isolateThreshold));
      final s = Stopwatch()..start();
      expect(() => service.analyze(html, WatchType.price), returnsNormally);
      expect(s.elapsedMilliseconds, lessThan(3000));
    });

    test('legitimate table rows and paragraphs are kept whole', () {
      final rows =
          '<table>${'<tr><td><a>x</a><b>y</b></td></tr>' * 5000}</table>';
      // 5,000 rows have 25,001 start tags: only the start tag cap may cut.
      expectKept(rows, maxStartTags: 100000);
      final fewer =
          '<table>${'<tr><td><a>x</a><b>y</b></td></tr>' * 4000}</table>';
      expectKept(fewer);
      final paras = '<p><a><b>x</b></a></p>' * 5000;
      expectKept(paras);
    });

    test('a slash ending an unquoted value does not self-close', () {
      final html = '<svg>${'<g a=/>' * 20000}';
      expect(count(guarded(html), 'g'), lessThan(20000));
      expect(shapeOf(guarded(html)).$1, lessThanOrEqualTo(260));
      const closed = '<svg><g a=b /><g/></svg>';
      expectKept(closed);
      final s = Stopwatch()..start();
      expect(() => service.analyze(html, WatchType.price), returnsNormally);
      expect(s.elapsedMilliseconds, lessThan(3000));
    });
  });

  group('formatting bookkeeping by level', () {
    String rounds(int n, String body) {
      final b = StringBuffer();
      var u = 0;
      for (var r = 0; r < n; r++) {
        b.write(body.replaceAllMapped(RegExp('U'), (_) => 'content=u${u++}'));
      }
      return b.toString();
    }

    const payloads = {
      'table': '<p><b U><b U><table></b></b></table></p>',
      'div': '<p><b U><b U><div></b></b></div></p>',
      'svg foreignObject':
          '<p><b U><b U><svg><foreignObject></b></b></foreignObject></svg></p>',
      'svg desc': '<p><b U><b U><svg><desc></b></b></desc></svg></p>',
      'svg title': '<p><b U><b U><svg><title></b></b></title></svg></p>',
      'math mi': '<p><b U><b U><math><mi></b></b></mi></math></p>',
      'math mtext': '<p><b U><b U><math><mtext></b></b></mtext></math></p>',
      'math annotation-xml':
          '<p><b U><b U><math><annotation-xml></b></b></annotation-xml>'
          '</math></p>',
      'cell': '<p><b U><b U></p><table><td></b></b></table>',
    };
    payloads.forEach((name, body) {
      test('$name payload stays shallow and small', () {
        final html = rounds(4000, body);
        final (depth, nodes) = shapeOf(guarded(html));
        expect(depth, lessThanOrEqualTo(260));
        expect(nodes, lessThan(400000));
        // The div payload closes its formatting at </div>, so the list never
        // fills and nothing is neutralised; every other shape must be.
        if (name != 'div') {
          expect(count(guarded(html), 'span'), greaterThan(0));
        }
      });
    });

    test('a 2 MB table payload finishes inside the timeout', () async {
      final html = rounds(
        2 * 1024 * 1024 ~/ rounds(1, payloads['table']!).length + 1,
        payloads['table']!,
      );
      expect(html.length, greaterThan(2 * 1024 * 1024 - 1));
      final s = Stopwatch()..start();
      await service.analyzeAsync(
        html,
        WatchType.price,
        timeout: const Duration(seconds: 10),
      );
      expect(s.elapsedMilliseconds, lessThan(10000));
    });

    test('the inline 16 KB table payload is bounded', () {
      final html = rounds(250, payloads['table']!);
      expect(html.length, lessThan(ExtractionService.isolateThreshold));
      final s = Stopwatch()..start();
      expect(() => service.analyze(html, WatchType.price), returnsNormally);
      expect(s.elapsedMilliseconds, lessThan(3000));
    });

    test('legitimate pages are kept whole', () {
      final cells = '<table>${'<tr><td><b>Name</td></tr>' * 5000}</table>';
      expectKept(cells);
      final links =
          '<table>${'<tr><td><a href=x>a</a></td><td><a href=y>b</a></td></tr>' * 3000}</table>';
      expectKept(links, maxStartTags: 100000);
      final paras = '<p><a><b>x</b></a></p>' * 5000;
      expectKept(paras);
      final misnested = '<p><b>x</p></b>' * 50;
      expectKept(misnested);
      final icons = '<a><svg><use/></svg></a>' * 2000;
      expectKept(icons);
      final around = '<b>${'<table><tr><td>x</td></tr></table>' * 50}</b>';
      expectKept(around);
    });
  });

  group('scope-aware orphans and the signature backstop', () {
    String rounds(int n, String body) {
      final b = StringBuffer();
      var u = 0;
      for (var r = 0; r < n; r++) {
        b.write(body.replaceAllMapped(RegExp('U'), (_) => 'content=u${u++}'));
      }
      return b.toString();
    }

    const payloads = {
      'li/ul': '<li><ul><b U><b U></li><table></b></b></table></ul></li>',
      'li/ol': '<li><ol><b U><b U></li><table></b></b></table></ol></li>',
      'p/button':
          '<p><button><b U><b U></p><table></b></b></table></button></p>',
    };
    payloads.forEach((name, body) {
      test('$name payload stays shallow and small', () {
        final html = rounds(4000, body);
        final (depth, nodes) = shapeOf(guarded(html));
        expect(depth, lessThanOrEqualTo(25));
        expect(nodes, lessThan(400000));
        expect(count(guarded(html), 'span'), greaterThan(0));
      });
    });

    test('nested tables closed by a stray </td> are cut', () {
      final html = '<table>${'<tr><td><table></td>' * 4000}';
      expect(count(guarded(html), 'table'), lessThan(4000));
      final (depth, _) = shapeOf(guarded(html));
      expect(depth, lessThanOrEqualTo(1100));
    });

    test('distinct formatting closed at once is never neutralised', () {
      // The parser drops each element from its list at its end tag, so the
      // list never fills, however many distinct signatures the page has.
      final html = rounds(200, '<b content=U>x</b>');
      expectKept(html);
      expect(count(guarded(html), 'span'), 0);
    });

    test('legitimate repeated signatures stay under the backstop', () {
      final prices =
          '<p>${'<strong itemprop="price">9</strong> ' * 30}</p>'
          '${[for (var i = 0; i < 10; i++) '<i content="$i"></i>'].join()}';
      expectKept(prices);
      final links = '<a href=x>a</a>' * 3000;
      expectKept(links);
    });
  });

  group('tokenizer parity: desync heads cannot hide markup (B1)', () {
    int depthOf(Node root) {
      var deepest = 0;
      final stack = <(Node, int)>[(root, 0)];
      while (stack.isNotEmpty) {
        final (n, d) = stack.removeLast();
        if (d > deepest) deepest = d;
        for (final c in n.nodes) {
          stack.add((c, d + 1));
        }
      }
      return deepest;
    }

    int nodesOf(Node root) {
      var nodes = 0;
      final stack = <Node>[root];
      while (stack.isNotEmpty) {
        final n = stack.removeLast();
        nodes++;
        stack.addAll(n.nodes);
      }
      return nodes;
    }

    final heads = {
      'script double-escaped': '<script><!--<script></script><!--</script>',
      'end tag + non-letter is a bogus comment': '</ <!-- >',
      'svg foreignObject script': '<svg><foreignObject><script>"<!--"</script>',
      'svg desc style': '<svg><desc><style>"<!--"</style>',
      'math mtext style': '<math><mtext><style>"<!--"</style>',
      'math mi script': '<math><mi><script>"<!--"</script>',
    };
    heads.forEach((name, head) {
      test('$name then 3000 <div>', () {
        final html = '$head${'<div>' * 3000}-->';
        final doc = HtmlNestingGuard.parse(html);
        expect(count(doc, 'div'), lessThan(3000));
        expect(depthOf(doc), lessThanOrEqualTo(260));
      });
    });

    test('an 18 KB amplification payload behind a desync head is bounded', () {
      final b = StringBuffer(
        '<script><!--<script></script><!--</script><a><p>',
      );
      for (var k = 0; k < 300; k++) {
        b.write('<b content=$k>');
      }
      b.write('</p>${'<p>x</p>' * 2000}');
      final html = b.toString();
      expect(html.length, lessThan(20 * 1024));
      final s = Stopwatch()..start();
      final doc = HtmlNestingGuard.parse(html);
      expect(nodesOf(doc), lessThan(60000)); // was 600,600
      expect(depthOf(doc), lessThanOrEqualTo(260));
      expect(s.elapsedMilliseconds, lessThan(3000));
    });

    test('CRLF and emoji before neutralised tags parse cleanly', () {
      final html =
          '<p>😀${'\r\n' * 3}${[for (var k = 0; k < 20; k++) '<b content=$k>'].join()}'
          'x${'</b>' * 20}';
      final doc = HtmlNestingGuard.parse(html);
      expect(doc.body!.text, contains('x'));
      expect(doc.body!.text, contains('😀'));
      expect(count(doc, 'b'), 16);
      expect(count(doc, 'span'), 4);
      // Every start tag was rewritten whole: no half-written tag text.
      expect(doc.outerHtml, isNot(contains('<span>b')));
      expect(doc.outerHtml, isNot(contains('content="16"')));
    });
  });

  group('formatting cap neutralises instead of cutting (store pages)', () {
    String grid(int n) {
      final b = StringBuffer('<html><body><ul>');
      for (var k = 0; k < n; k++) {
        b.write(
          '<li class="card"><i content="$k"></i>'
          '<strong itemprop="name">Item $k</strong>'
          '<s content="$k">20.99</s> <b itemprop="price" content="$k">10.99</b>'
          '</li>',
        );
      }
      b.write('</ul>');
      return b.toString();
    }

    test('a well-formed grid is kept whole', () {
      final html = '${grid(48)}</body></html>';
      expectKept(html);
    });

    test('text and JSON-LD after a formatting-heavy grid survive', () {
      final html =
          '${grid(50)}<p>Last item \$9.99</p>'
          '<script type="application/ld+json">'
          '{"@type":"Product","offers":{"@type":"Offer","price":42.5,'
          '"priceCurrency":"CAD"}}</script></body></html>';
      final doc = HtmlNestingGuard.parse(html);
      expect(doc.body!.text, contains('Item 49'));
      expect(doc.body!.text, contains('Last item'));
      expect(
        doc.querySelector('script[type="application/ld+json"]'),
        isNotNull,
      );
      final candidates = service.extract(html, WatchType.price);
      expect(
        candidates.any(
          (c) => c.sourceKind == SourceKind.jsonld && c.value == 42.5,
        ),
        isTrue,
      );
      expect(service.visibleText(html), contains('Item 49'));
    });

    test('formatting tags past the cap become spans, text survives', () {
      final html =
          '${[for (var k = 0; k < 40; k++) '<b content=$k>'].join()}hello '
          '<i>world</i> \$5.00${'</b>' * 40}';
      final doc = HtmlNestingGuard.parse(html);
      expect(count(doc, 'span'), greaterThan(0));
      expect(doc.body!.text, contains('hello'));
      expect(doc.body!.text, contains('world'));
      expect(doc.body!.text, contains('\$5.00'));
      expect(count(doc, 'b'), 16);
    });
  });

  group('attribute bounds (D21)', () {
    String attrs(int n, [String prefix = 'x']) =>
        [for (var k = 0; k < n; k++) '$prefix$k=v$k'].join(' ');

    test('hostile attribute floods are bounded and parse completes', () {
      final b = StringBuffer('<html><body>');
      // 15 formatting tags (under the cap of 16) with 2,000 attributes each,
      // then paragraphs that force reconstruction of those elements.
      for (var k = 0; k < 15; k++) {
        b.write('<b ${attrs(2000)} itemprop=price content=9.99>');
      }
      for (var k = 0; k < 1500; k++) {
        b.write('<div ${attrs(100, 'd')}>t$k</div></p><p>');
      }
      b.write('</body></html>');
      final html = b.toString();
      expect(html.length, lessThan(2 * 1024 * 1024));
      final doc = guarded(html);
      for (final el in doc.querySelectorAll('b')) {
        expect(el.attributes.length, lessThanOrEqualTo(5));
        expect(el.attributes.keys, isNot(contains('x0')));
      }
      for (final el in doc.querySelectorAll('div')) {
        expect(el.attributes.length, lessThanOrEqualTo(32));
      }
      expect(doc.querySelectorAll('b').first.attributes['itemprop'], 'price');
    });

    test('non-formatting tags keep their first 32 attributes in order', () {
      final doc = guarded('<div ${attrs(100)}>x</div>');
      final keys = doc.querySelector('div')!.attributes.keys.toList();
      expect(keys.length, 32);
      expect(keys.first, 'x0');
      expect(keys.last, 'x31');
    });

    test('itemprop/content price extraction still works', () {
      const html =
          '<html><body><div itemscope itemtype="http://schema.org/Offer">'
          '<meta itemprop="price" content="42.50">'
          '<b itemprop="price" content="42.50" class="p" style="x">'
          '\$42.50</b></div></body></html>';
      final doc = guarded(html);
      expect(doc.querySelector('b')!.attributes['content'], '42.50');
      expect(doc.querySelector('b')!.attributes.containsKey('class'), isFalse);
      final c = service.extract(html, WatchType.price);
      expect(c.any((x) => x.value == 42.5), isTrue);
    });

    test('formatting tags keep value, color, face and size', () {
      final doc = guarded(
        '<font color=red face=x size=3 value=7 id=z>t</font>',
      );
      final a = doc.querySelector('font')!.attributes;
      expect(a.keys, containsAll(['color', 'face', 'size', 'value']));
      expect(a.containsKey('id'), isFalse);
    });

    test('a link used as an availability marker keeps its href', () {
      final doc = guarded(
        '<a itemprop="availability" href="http://schema.org/InStock" '
        'class="z">In stock</a>',
      );
      expect(
        doc.querySelector('a')!.attributes['href'],
        'http://schema.org/InStock',
      );
    });
  });

  group('end tags that create elements are counted (D21)', () {
    int elements(Document d) => d.querySelectorAll('*').length;

    test('a 2 MiB page of </br> stays near the start-tag cap', () {
      final html = '</br>' * ((2 * 1024 * 1024) ~/ 5);
      final doc = guarded(html);
      expect(elements(doc), lessThanOrEqualTo(20000 + 10));
    });

    test('stray </p> with no open p is counted, normal </p> is not', () {
      final input = '<body>x${'</p>' * 100000}';
      final stray = guarded(input);
      expect(elements(stray), lessThanOrEqualTo(20000 + 10));
      // With the cap lifted the same input creates ~100k elements, so the
      // bound above is not vacuous.
      expect(
        elements(guarded(input, maxStartTags: 1000000)),
        greaterThan(20000),
      );
      final normal = guarded('<p>a</p>' * 5000);
      expect(normal.querySelectorAll('p').length, 5000);
    });
  });

  group('</p> in select phases costs constant time (D21 M1)', () {
    test('a 2 MiB run of </p> after an open select is not walked', () {
      final html = '<p>${'<span>' * 250}<select>${'</p>' * ((2 << 20) ~/ 4)}';
      final s = Stopwatch()..start();
      final doc = guarded(html);
      s.stop();
      expect(doc.querySelectorAll('*').length, lessThan(1000));
      // Before the fix: 6279 ms here; main ~397 ms.
      expect(s.elapsedMilliseconds, lessThan(2500));
    });
  });

  group('inline failures and marker text', () {
    test('an inline parser failure becomes the typed analysis failure', () {
      const broken = _ThrowingService();
      expect(
        () => broken.analyzeAsync('<p>x</p>', WatchType.price),
        throwsA(isA<StateError>()),
      );
      expect(
        () => broken.analyzeReadAsync(
          '<p>x</p>',
          WatchType.price,
          SourceKind.locator,
          const Locator(path: 'p'),
        ),
        throwsA(isA<StateError>()),
      );
    });

    for (final marker in ['<td>', '<object>']) {
      test('16 nested $marker markers keep the text after them', () {
        final html =
            '<table>${'<tr>$marker<b content=1>' * 16}</b>'
            '</table><p>Now \$5.00</p>';
        final doc = HtmlNestingGuard.parse(html);
        expect(doc.body!.text, contains('Now \$5.00'));
        expect(shapeOf(doc).$1, lessThanOrEqualTo(260));
      });
    }
  });
}

class _ThrowingService extends ExtractionService {
  const _ThrowingService();

  @override
  PageAnalysis analyze(String html, WatchType type) =>
      throw ArgumentError('assert');

  @override
  ReadAnalysis analyzeRead(
    String html,
    WatchType type,
    SourceKind kind,
    Locator locator,
  ) => throw ArgumentError('assert');
}
