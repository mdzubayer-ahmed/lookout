import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/page_source_repository.dart';
import 'package:lookout/data/services/extraction_service.dart';
import 'package:lookout/data/services/page_fetch_service.dart';
import 'package:lookout/data/services/page_memory_service.dart';
import 'package:lookout/domain/alert_policy.dart';
import 'package:lookout/domain/change_filter.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/models/check.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/source_read.dart';
import 'package:lookout/domain/models/watch.dart';

/// Optional feature 1 (owner go 2026-12-07): a page watch alerts only when
/// what is new on the page is about the watch's goal.
void main() {
  String page(List<String> posts) =>
      '<html><body><main><h1>Desktops in St. John\'s</h1><ul>'
      '${posts.map((p) => '<li>$p</li>').join()}'
      '</ul><p>Updated just now</p></main></body></html>';

  Watch pageWatch(String title, {String url = 'https://kijiji.example/b'}) =>
      Watch(
        id: 'w1',
        type: WatchType.page,
        title: title,
        sourceUrl: url,
        sourceKind: SourceKind.locator,
        locator: const Locator(path: 'section/main'),
        condition: const Condition(kind: ConditionKind.pageChange),
        status: WatchStatus.active,
        createdAt: DateTime(2026),
      );

  late String html;
  PageSourceRepository repo(PageMemoryService memory) => PageSourceRepository(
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
    memory: memory,
  );

  group('ChangeFilter', () {
    test('goal words skip how-to-watch words and fold plurals', () {
      expect(ChangeFilter.goalWords('New Mac mini posts'), {'mac', 'mini'});
      expect(ChangeFilter.goalWords('Exam hours'), {'exam', 'hour'});
      expect(
        ChangeFilter.judge('Exam hours', ['Exam hours for April']).matched,
        'exam hours',
      );
      expect(ChangeFilter.goalWords('City events page'), isEmpty);
    });

    test('a new block about the goal is relevant, others are not', () {
      final hit = ChangeFilter.judge('Mac mini', [
        'Gaming PC, RTX 3060',
        'Mac Mini M2 16GB, like new - \$650',
      ]);
      expect(hit.relevant, isTrue);
      expect(hit.matched, 'mac mini');
      final miss = ChangeFilter.judge('Mac mini', [
        'Gaming PC, RTX 3060',
        'Updated 2 minutes ago',
      ]);
      expect(miss.relevant, isFalse);
      // "mini" alone is not the goal "mac mini".
      expect(ChangeFilter.judge('Mac mini', ['Mini fridge']).relevant, isFalse);
    });

    test('no goal words, or words the link names: every change counts', () {
      expect(ChangeFilter.judge('Events', ['Anything']).relevant, isTrue);
      expect(
        ChangeFilter.judge('Mac mini', [
          'Used desktop',
        ], link: 'https://kijiji.ca/b-desktop/mac-mini/k0').relevant,
        isTrue,
      );
    });

    test('a page request is named after its topic (the goal)', () {
      for (final (request, title) in [
        (
          'tell me when there is a new post about mac mini on '
              'kijiji.ca/b-desktop-computers/st-johns/k0c772',
          'Mac mini',
        ),
        ('New Mac mini listings on kijiji.ca/b-desktop', 'Mac mini'),
        (
          'let me know when the library page posts about exam hours '
              'https://www.library.mun.ca/news/',
          'Exam hours',
        ),
      ]) {
        final card = IntentParser.parse(request).card;
        expect(card.type, WatchType.page, reason: request);
        expect(card.title, title, reason: request);
      }
    });
  });

  group('page reads with the filter', () {
    test('reads only compare; the goal posts count, others do not', () async {
      final memory = MemoryPageMemoryService();
      final w = pageWatch('Mac mini');
      html = page(['Gaming PC', 'Dell monitor']);
      final first = await repo(memory).read(w) as ValueRead;
      expect(first.pageChange, isNull);
      // The read never saves; the runner saves after the check is saved.
      expect(memory.saved, isEmpty);
      memory.saved['w1'] = first.fingerprints!;
      // Page text is never saved, only 16-hex fingerprints.
      expect(memory.saved['w1']!.every((f) => f.length == 16), isTrue);

      html = page(['Gaming PC', 'Dell monitor', 'Office chair']);
      final other = await repo(memory).read(w) as ValueRead;
      expect(other.hash, isNot(first.hash));
      expect(other.pageChange!.relevant, isFalse);
      memory.saved['w1'] = other.fingerprints!;

      html = page(['Gaming PC', 'Mac mini M2, 16 GB', 'Office chair']);
      final hit = await repo(memory).read(w) as ValueRead;
      expect(hit.pageChange!.relevant, isTrue);
      expect(hit.pageChange!.matched, 'mac mini');
    });

    test('without a memory every change counts, as before', () async {
      html = page(['A']);
      final r = await PageSourceRepository(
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
      ).read(pageWatch('Mac mini')) as ValueRead;
      expect(r.pageChange, isNull);
    });
  });

  group('alerts', () {
    final w = pageWatch('Mac mini');
    final now = DateTime(2026, 12, 7, 12);
    Check check(String id, String hash) =>
        Check(id: id, watchId: 'w1', checkedAt: now, hash: hash);
    final before = check('a', 'a' * 64);
    final after = check('b', 'b' * 64);

    test('an unrelated change does not alert; a goal change does', () {
      expect(
        AlertPolicy.watchAlert(
          watch: w,
          latest: after,
          previous: before,
          history: [before, after],
          now: now,
          pageChange: const PageChange(relevant: false),
        ),
        isNull,
      );
      final hit = AlertPolicy.watchAlert(
        watch: w,
        latest: after,
        previous: before,
        history: [before, after],
        now: now,
        pageChange: const PageChange(relevant: true, matched: 'mac mini'),
      )!;
      expect(hit.title, 'Mac mini: new match');
      expect(hit.body, 'New on the page: mac mini');
    });

    test('no judgement keeps the old page-changed alert', () {
      final n = AlertPolicy.watchAlert(
        watch: w,
        latest: after,
        previous: before,
        history: [before, after],
        now: now,
      )!;
      expect(n.body, 'The page you watch has changed');
    });
  });
}
