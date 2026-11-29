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
    fetchHop: (url, pinned) async {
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

  test(
    'candidates: a JSON-LD price not shown in the page is dropped',
    () async {
      const html = '''<script type="application/ld+json">
{"@type":"Product","offers":{"@type":"Offer","price":"5.00"}}</script>
<p>Now \$129.99</p>''';
      final r = await repo({'/p': html})
          .candidates('https://shop.example/p', WatchType.price);
      expect((r as CandidatesFound).candidates.map((c) => c.value), [129.99]);
    },
  );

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
}
