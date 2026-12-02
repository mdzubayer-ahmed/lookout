// Benchmarks of the hot paths behind the ADR-0001 budgets (T14, S11).
//
// Each case warms up, takes the median of several Stopwatch runs and asserts
// it stays under a generous ceiling: about 5x (at least 50 ms for the
// sub-10 ms cases) the median measured on the cloud
// runner, never tighter (B44 was a flake from a tight limit). The medians are
// printed so docs/performance/BUDGETS.md can quote them. These are CI
// regression guards, not the on-device numbers; see BUDGETS.md.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/alert_center.dart';
import 'package:lookout/data/repositories/fake_check_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/fake_watch_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/data/repositories/watch_check_runner.dart';
import 'package:lookout/data/services/extraction_service.dart';
import 'package:lookout/domain/alert_policy.dart';
import 'package:lookout/domain/deal_score.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/models/check.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/source_read.dart';
import 'package:lookout/domain/models/watch.dart';
import 'package:lookout/ui/watches/view_models/watches_view_model.dart';

import '../helpers/check_fakes.dart' show ScriptedSource;

final _now = DateTime.utc(2026, 11, 29, 17, 0);

Watch _watch(int i, {DateTime? last, double? value}) => Watch(
  id: 'w$i',
  type: WatchType.price,
  title: 'Item $i',
  sourceUrl: 'https://example.com/$i',
  sourceKind: SourceKind.jsonld,
  locator: const Locator(path: 'x'),
  condition: const Condition(kind: ConditionKind.belowTarget, threshold: 100),
  status: WatchStatus.active,
  createdAt: DateTime.utc(2026, 1, 1),
  lastCheckedAt: last,
  lastValue: value,
);

/// 60 daily checks for [watchId], prices wobbling around 100, ending at 80.
List<Check> _history(String watchId) => [
  for (var d = 59; d >= 0; d--)
    Check(
      id: '$watchId-$d',
      watchId: watchId,
      checkedAt: _now.subtract(Duration(days: d)),
      value: d == 0 ? 80.0 : 100.0 + (d * 7 % 11),
      inStock: true,
    ),
];

/// Median wall time in ms of [runs] calls after [warmup] calls.
Future<double> _medianMs(
  Future<void> Function() body, {
  int runs = 9,
  int warmup = 2,
}) async {
  for (var i = 0; i < warmup; i++) {
    await body();
  }
  final times = <double>[];
  for (var i = 0; i < runs; i++) {
    final sw = Stopwatch()..start();
    await body();
    times.add(sw.elapsedMicroseconds / 1000);
  }
  times.sort();
  return times[times.length ~/ 2];
}

void _report(String name, double median, double limitMs) {
  // ignore: avoid_print
  print(
    'PERF $name: median ${median.toStringAsFixed(3)} ms (limit $limitMs ms)',
  );
  expect(median, lessThan(limitMs), reason: '$name median over its ceiling');
}

/// The largest HTML fixture plus filler up to about [bytes] bytes, to stand in
/// for a real product page (every fixture is under 1 KB).
String _bigPage(int bytes) {
  final files = Directory('test/fixtures')
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.html'));
  final largest = files.reduce(
    (a, b) => a.lengthSync() >= b.lengthSync() ? a : b,
  );
  final filler = StringBuffer();
  var i = 0;
  while (filler.length < bytes) {
    filler.write('<p>Item $i costs \$${10 + i % 90}.99 today</p>\n');
    i++;
  }
  return '<html><body>${largest.readAsStringSync()}\n$filler</body></html>';
}

void main() {
  test('intent parser over the fixture requests', () async {
    final fixtures = (jsonDecode(
      File('test/ai/fixtures.json').readAsStringSync(),
    ) as List).cast<Map<String, dynamic>>();
    final ms = await _medianMs(() async {
      for (final f in fixtures) {
        IntentParser.parse(f['request'] as String, link: f['link'] as String?);
      }
    });
    final perRequest = ms / fixtures.length;
    // ignore: avoid_print
    print(
      'PERF intent parse per request: ${perRequest.toStringAsFixed(4)} ms '
      'over ${fixtures.length} requests',
    );
    _report('intent parser (all fixtures)', ms, 50);
    // ADR-0001 budget: Tier 0 parse under 5 ms per request.
    expect(perRequest, lessThan(5));
  });

  test('candidate extraction from a large page', () async {
    const service = ExtractionService();
    for (final (label, bytes, limit) in [
      ('largest fixture', 0, 50.0),
      ('200 KB page', 200 * 1024, 320.0),
    ]) {
      final html = _bigPage(bytes);
      final ms = await _medianMs(() async {
        final a = service.analyze(html, WatchType.price);
        expect(a.candidates, isNotEmpty);
      }, runs: 5);
      _report('extraction, $label (${html.length} B)', ms, limit);
    }
  });

  test('deal score over 60 days of checks', () async {
    final checks = _history('a');
    final ms = await _medianMs(() async {
      for (var i = 0; i < 100; i++) {
        DealScore.from(checks, _now);
      }
    });
    _report('deal score x100', ms, 50);
  });

  test('alert policy for 200 watches', () async {
    final watches = [for (var i = 0; i < 200; i++) _watch(i)];
    final history = _history('a');
    final ms = await _medianMs(() async {
      for (final w in watches) {
        AlertPolicy.watchAlert(
          watch: w,
          latest: history.last,
          previous: history[history.length - 2],
          history: history,
          now: _now,
        );
      }
    });
    _report('alert policy x200', ms, 50);
  });

  test('watch list view model with 200 watches', () async {
    final checks = FakeCheckRepository(
      checks: [for (var i = 0; i < 200; i++) ..._history('w$i')],
    );
    final watches = FakeWatchRepository(
      checks: checks,
      watches: [for (var i = 0; i < 200; i++) _watch(i, last: _now, value: 80)],
      clock: () => _now,
    );
    final ms = await _medianMs(
      () async {
        final c = ProviderContainer(
          overrides: [
            watchRepositoryProvider.overrideWithValue(watches),
            checkRepositoryProvider.overrideWithValue(checks),
            clockProvider.overrideWithValue(() => _now),
          ],
        );
        final sub = c.listen(watchesViewModelProvider, (_, _) {});
        await c.read(watchListProvider.future);
        for (var i = 0; i < 5; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(c.read(watchesViewModelProvider).cards, hasLength(200));
        sub.close();
        c.dispose();
      },
      runs: 5,
      warmup: 1,
    );
    _report('watches view model, 200 watches (cold)', ms, 450);
  });

  test('background check runner over 50 watches', () async {
    final source = ScriptedSource()..fallback = const ValueRead(value: 90);
    final ms = await _medianMs(
      () async {
        final checks = FakeCheckRepository();
        final watches = FakeWatchRepository(
          checks: checks,
          watches: [for (var i = 0; i < 50; i++) _watch(i)],
        );
        final runner = WatchCheckRunner(
          watches: watches,
          checks: checks,
          source: source,
          alerts: AlertCenter(
            ownerUid: 'u1',
            currentUid: () => 'u1',
            settings: FakeSettingsRepository(),
            notifications: FakeNotificationRepository(),
            clock: () => _now,
          ),
          clock: () => _now,
        );
        final report = await runner.runDaily();
        expect(report.saved, 50);
      },
      runs: 5,
      warmup: 1,
    );
    _report('check runner, 50 watches', ms, 150);
  });
}
