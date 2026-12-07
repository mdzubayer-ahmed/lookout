// B86 (owner, 2026-12-07): a Costco Galaxy Watch9 page offered "$50.00" (from
// "and save $50") instead of the real $518.99. The real price sits only in the
// page's JSON-LD because the shop draws it with JavaScript, so the visible-
// text rule dropped it. Owner decision: the shop's own product data counts as
// in the page; saving amounts and old prices rank after real prices.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/page_source_repository.dart';
import 'package:lookout/data/repositories/source_repository.dart';
import 'package:lookout/data/services/extraction_service.dart';
import 'package:lookout/data/services/page_fetch_service.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/source_read.dart';
import 'package:lookout/domain/models/watch.dart';

const costcoLike =
    '<html><head><script type="application/ld+json">'
    '{"@type":"Product","name":"Samsung Galaxy Watch9 40mm",'
    '"offers":{"@type":"Offer","priceCurrency":"CAD","price":518.99,'
    '"availability":"https://schema.org/InStock"}}</script></head>'
    '<body><h1>Samsung Galaxy Watch9 40mm</h1>'
    '<ul><li><strong>Purchase with a Galaxy phone and save \$50</strong></li>'
    '<li>Get \$56 off the band</li><li>Was \$95 now included</li></ul>'
    '<div id="price"></div></body></html>';

PageSourceRepository repoHtml(String html) => PageSourceRepository(
  PageFetchService(
    resolve: (_) async => [InternetAddress('93.184.216.34')],
    fetchHop: (url, pinned, _) async => HopResponse(
      statusCode: 200,
      contentType: 'text/html',
      body: Stream.value(utf8.encode(html)),
      close: () {},
    ),
  ),
  const ExtractionService(),
);

void main() {
  test('B86: JavaScript-drawn product price is offered first', () {
    final c = const ExtractionService()
        .analyze(costcoLike, WatchType.price)
        .candidates;
    expect(c.first.value, 518.99);
    expect(c.first.sourceKind, SourceKind.jsonld);
    expect(c.first.inPage, isFalse);
    expect(c.first.number, 1);
  });

  test('B86: saving amounts and old prices rank after real text prices', () {
    const html =
        '<body><p>and save \$50</p><p>\$56 off</p><p>was \$95</p>'
        '<p>Reg. \$99.99</p><p>Price \$518.99</p></body>';
    final c = const ExtractionService()
        .analyze(html, WatchType.price)
        .candidates;
    expect(c.first.value, 518.99);
    expect(c.map((x) => x.value), containsAll(<double>[50, 56, 95, 99.99]));
  });

  test('B86: a plain text price next to "Price" is not a promo', () {
    final c = const ExtractionService()
        .analyze('<p>Price: \$149.99</p><p>Save \$20</p>', WatchType.price)
        .candidates;
    expect(c.map((x) => x.value).toList(), [149.99, 20]);
  });

  test('B86: Confirm value candidates from a live page keep the JSON-LD '
      'price', () async {
    final r = await repoHtml(costcoLike)
        .candidates('https://shop.example/p', WatchType.price);
    expect((r as CandidatesFound).candidates.first.value, 518.99);
  });

  test('B86: the daily read keeps a JSON-LD price not in the text', () async {
    final read = await repoHtml(costcoLike).read(
      Watch(
        id: 'w',
        type: WatchType.price,
        title: 't',
        sourceUrl: 'https://shop.example/p',
        sourceKind: SourceKind.jsonld,
        locator: const Locator(path: 'jsonld/0/offers/price'),
        condition: const Condition(kind: ConditionKind.goodDeal),
        status: WatchStatus.active,
        createdAt: DateTime(2026),
      ),
    );
    expect((read as ValueRead).value, 518.99);
  });

  test('B86: a text price not in the visible text is still never read', () {
    // Only product data is trusted that way; a script-only number that is
    // not product data is not a candidate at all.
    final c = const ExtractionService()
        .analyze('<script>var p="\$9.99"</script><p>Hi</p>', WatchType.price)
        .candidates;
    expect(c, isEmpty);
  });
}
