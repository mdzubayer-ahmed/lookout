import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/services/extraction_service.dart';
import 'package:lookout/domain/models/candidate.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';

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
      expect(cs[0].locator.path, 'html>body>div>span');
      expect(cs[1].locator, const Locator(path: 'html>body>p', index: 0));
      expect(cs[2].locator, const Locator(path: 'html>body>p', index: 1));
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
}
