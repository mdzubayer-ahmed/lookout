import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/fake_source_repository.dart';
import 'package:lookout/data/repositories/page_source_repository.dart';
import 'package:lookout/data/repositories/source_repository.dart';
import 'package:lookout/data/services/extraction_service.dart';
import 'package:lookout/data/services/page_fetch_service.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/source_read.dart';
import 'package:lookout/domain/models/watch.dart';

/// A repository whose "internet" is [pages] (file name by URL path).
PageSourceRepository repo(Map<String, String> pages) => PageSourceRepository(
  PageFetchService(
    resolve: (_) async => [InternetAddress('93.184.216.34')],
    fetchHop: (url, pinned, _) async {
      final html = pages[url.path];
      if (html == null) {
        return HopResponse(
          statusCode: 404,
          body: const Stream.empty(),
          close: () {},
        );
      }
      return HopResponse(
        statusCode: 200,
        contentType: 'text/html',
        body: Stream.value(utf8.encode(html)),
        close: () {},
      );
    },
  ),
  const ExtractionService(),
);

String fixture(String n) => File('test/fixtures/$n').readAsStringSync();

Watch watch(WatchType type, SourceKind kind, Locator locator) => Watch(
  id: 'w',
  type: type,
  title: 't',
  sourceUrl: 'https://shop.example/p',
  sourceKind: kind,
  locator: locator,
  condition: const Condition(kind: ConditionKind.goodDeal),
  status: WatchStatus.active,
  createdAt: DateTime(2026),
);

void main() {
  test(
    'candidates: fixture page gives numbered, verified candidates',
    () async {
      final r = await repo({'/p': fixture('jsonld_product.html')})
          .candidates('https://shop.example/p', WatchType.price);
      final found = (r as CandidatesFound).candidates;
      expect(found.map((c) => c.number), [1, 2]);
      expect(found.first.value, 129.99);
    },
  );

  test('candidates: a JSON-LD price not shown in the page ranks after the '
      'shown price (B86)', () async {
    const html = '''<script type="application/ld+json">
{"@type":"Product","offers":{"@type":"Offer","price":"5.00"}}</script>
<p>Now \$129.99</p>''';
    final r = await repo({'/p': html})
        .candidates('https://shop.example/p', WatchType.price);
    final c = (r as CandidatesFound).candidates;
    expect(c.map((c) => c.value), [129.99, 5.0]);
    expect(c.last.inPage, isFalse);
  });

  test(
    'candidates: no prices -> noCandidates; fetch errors pass through',
    () async {
      final r = repo({'/p': fixture('empty.html')});
      expect(
        ((await r.candidates(
          'https://shop.example/p',
          WatchType.price,
        )) as CandidatesFailed).reason,
        SourceFailure.noCandidates,
      );
      expect(
        ((await r.candidates(
          'http://shop.example/p',
          WatchType.price,
        )) as CandidatesFailed).reason,
        SourceFailure.notHttps,
      );
      expect(
        ((await r.candidates(
          'https://shop.example/gone',
          WatchType.price,
        )) as CandidatesFailed).reason,
        SourceFailure.httpStatus,
      );
    },
  );

  test('read: value and stock from the saved JSON-LD locator', () async {
    final w = watch(
      WatchType.price,
      SourceKind.jsonld,
      const Locator(path: 'jsonld/0/offers/price'),
    );
    final read = await repo({'/p': fixture('jsonld_product.html')}).read(w);
    expect((read as ValueRead).value, 129.99);
    expect(read.inStock, isTrue);
  });

  test('read: moved locator or failed fetch is ValueLost', () async {
    final w = watch(
      WatchType.price,
      SourceKind.jsonld,
      const Locator(path: 'jsonld/0/offers/price'),
    );
    final lost = await repo({'/p': fixture('empty.html')}).read(w);
    expect((lost as ValueLost).reason, SourceFailure.locatorMissed);
    final gone = await repo({}).read(w);
    expect((gone as ValueLost).reason, SourceFailure.httpStatus);
  });

  test(
    'read: page watch hash changes only when the section text changes',
    () async {
      final w = watch(
        WatchType.page,
        SourceKind.locator,
        const Locator(path: 'section/main'),
      );
      final a = await repo({'/p': fixture('page_section.html')}).read(w);
      final b = await repo({
        '/p': fixture('page_section.html').replaceAll('Friday', 'Monday'),
      }).read(w);
      expect((a as ValueRead).hash, hasLength(64));
      expect((b as ValueRead).hash, isNot(a.hash));
    },
  );

  test('FakeSourceRepository: Sony default, empty page, failure', () async {
    final fake = FakeSourceRepository(pages: {'https://none.example': []});
    final sony = await fake.candidates('https://x.example', WatchType.price);
    expect((sony as CandidatesFound).candidates.first.value, 129.99);
    final none = await fake.candidates('https://none.example', WatchType.price);
    expect((none as CandidatesFailed).reason, SourceFailure.noCandidates);
    fake.failure = SourceFailure.timeout;
    final bad = await fake.candidates('https://x.example', WatchType.price);
    expect((bad as CandidatesFailed).reason, SourceFailure.timeout);
  });

  group('hostile and edge pages', () {
    PageSourceRepository repoBytes(
      List<int> Function() bytes, {
      String type = 'text/html',
      ExtractionService extract = const ExtractionService(),
    }) => PageSourceRepository(
      PageFetchService(
        resolve: (_) async => [InternetAddress('93.184.216.34')],
        fetchHop: (url, pinned, _) async => HopResponse(
          statusCode: 200,
          contentType: type,
          body: Stream.value(bytes()),
          close: () {},
        ),
      ),
      extract,
    );

    PageSourceRepository repoHtml(String html) =>
        repoBytes(() => utf8.encode(html));

    test(
      'a 308-digit price returns a result, not an exception (B13)',
      () async {
        final r = await repoHtml('<p>Now \$129.99</p><p>\$${'9' * 308}</p>')
            .candidates('https://shop.example/p', WatchType.price);
        expect((r as CandidatesFound).candidates.single.value, 129.99);
      },
    );

    test('an analysis that throws becomes a typed failure', () async {
      final r = repoBytes(
        () => utf8.encode('<p>\$5</p>'),
        extract: _ThrowingExtraction(),
      );
      final c = await r.candidates('https://shop.example/p', WatchType.price);
      expect((c as CandidatesFailed).reason, SourceFailure.noCandidates);
      final read = await r.read(
        watch(
          WatchType.price,
          SourceKind.locator,
          const Locator(path: 'html>body:1>p:1'),
        ),
      );
      expect((read as ValueLost).reason, SourceFailure.locatorMissed);
    });

    test('a price split across inline elements is kept (B16)', () async {
      const html =
          '<script type="application/ld+json">'
          '{"@type":"Product","offers":{"@type":"Offer","price":"129.99"}}'
          '</script><p>Now \$129<small>.99</small></p>';
      final r = await repoHtml(html)
          .candidates('https://shop.example/p', WatchType.price);
      expect((r as CandidatesFound).candidates.first.value, 129.99);
    });

    const outOfStock =
        '<script type="application/ld+json">'
        '{"@type":"Product","offers":{"@type":"Offer",'
        '"availability":"https://schema.org/OutOfStock"}}</script>'
        '<p>Sold out</p>';

    test('stock read: no visible price is not lost (B17)', () async {
      final read = await repoHtml(outOfStock).read(
        watch(
          WatchType.stock,
          SourceKind.jsonld,
          const Locator(path: 'jsonld/0/offers/price'),
        ),
      );
      expect((read as ValueRead).inStock, isFalse);
      expect(read.value, isNull);
    });

    test(
      'stock read: a product-data price not in the text is kept (B86)',
      () async {
        const html =
            '<script type="application/ld+json">'
            '{"@type":"Product","offers":{"@type":"Offer","price":"49.00",'
            '"availability":"https://schema.org/InStock"}}</script><p>Hi</p>';
        final read = await repoHtml(html).read(
          watch(
            WatchType.stock,
            SourceKind.jsonld,
            const Locator(path: 'jsonld/0/offers/price'),
          ),
        );
        expect((read as ValueRead).inStock, isTrue);
        expect(read.value, 49.0);
      },
    );

    test('price read: the price removed is lost', () async {
      final read = await repoHtml(outOfStock).read(
        watch(
          WatchType.price,
          SourceKind.jsonld,
          const Locator(path: 'jsonld/0/offers/price'),
        ),
      );
      expect((read as ValueLost).reason, SourceFailure.locatorMissed);
    });

    test('a promo price elsewhere is never read as the watch value', () async {
      const before = '<div><span>Now \$129.99</span></div>';
      final saved = const ExtractionService()
          .extract(before, WatchType.price)
          .firstWhere((c) => c.value == 129.99)
          .locator;
      const after =
          '<p>Spend \$5 more for free shipping</p>'
          '<div><span>Now \$129.99</span></div>';
      final ok = await repoHtml(after)
          .read(watch(WatchType.price, SourceKind.locator, saved));
      expect((ok as ValueRead).value, 129.99);
      final lost = await repoHtml('<div><span>Sold out</span></div>')
          .read(watch(WatchType.price, SourceKind.locator, saved));
      expect(lost, isA<ValueLost>());
    });

    test('a split locator price is lost, not read as the whole part', () async {
      final read = await repoHtml('<p>\$129<sup>.99</sup></p>').read(
        watch(
          WatchType.price,
          SourceKind.locator,
          const Locator(path: 'html>body:1>p:1'),
        ),
      );
      expect((read as ValueLost).reason, SourceFailure.locatorMissed);
    });

    test('a windows-1252 page keeps its prices and text (B20)', () async {
      final bytes = [
        ...'<p>Prix 129.99\$ '.codeUnits,
        0x80, // the euro sign in windows-1252
        ...'</p>'.codeUnits,
      ];
      final r = await repoBytes(
        () => bytes,
        type: 'text/html; charset=windows-1252',
      ).candidates('https://shop.example/p', WatchType.price);
      final c = (r as CandidatesFound).candidates.single;
      expect(c.value, 129.99);
      expect(c.context, contains('€'));
    });
  });
}

class _ThrowingExtraction extends ExtractionService {
  @override
  Future<PageAnalysis> analyzeAsync(
    String html,
    WatchType type, {
    Duration timeout = const Duration(seconds: 20),
  }) => throw StateError('boom');

  @override
  Future<ReadAnalysis> analyzeReadAsync(
    String html,
    WatchType type,
    SourceKind kind,
    Locator locator, {
    Duration timeout = const Duration(seconds: 20),
  }) => throw StateError('boom');
}
