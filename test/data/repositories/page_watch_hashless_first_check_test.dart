// An existing page watch saved before B83 has a first check with no hash. Its
// first daily check stays the baseline: no alert, no false positive.
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/alert_center.dart';
import 'package:lookout/data/repositories/fake_check_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/fake_watch_repository.dart';
import 'package:lookout/data/repositories/source_repository.dart';
import 'package:lookout/data/repositories/watch_check_runner.dart';
import 'package:lookout/data/services/extraction_service.dart';
import 'package:lookout/domain/models/candidate.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/source_read.dart';
import 'package:lookout/domain/models/watch.dart';
import 'package:lookout/domain/models/watch_draft.dart';

const _before = '''
<html><body><main>
<h1>COMP 4768 announcements</h1>
<p>The final exam schedule will be posted here.</p>
</main></body></html>
''';

const _after = '''
<html><body><main>
<h1>COMP 4768 announcements</h1>
<p>Final exam: December 14, 9 a.m., EN-2007.</p>
</main></body></html>
''';

class _Page implements SourceRepository {
  _Page(this.html);
  String html;

  @override
  Future<SourceRead> read(Watch watch) async => ValueRead(
    hash: const ExtractionService().sectionHash(html, watch.locator),
  );

  @override
  Future<SourceResult> candidates(String url, WatchType type) =>
      throw UnimplementedError();
}

void main() {
  test('an old first check saved without a hash gives no alert', () async {
    var now = DateTime.utc(2026, 12, 1, 15);
    final checks = FakeCheckRepository();
    final watches = FakeWatchRepository(checks: checks, clock: () => now);
    final notes = FakeNotificationRepository();

    // New watch -> Confirm value -> "Yes, save watch" on the page as it is now.
    final extracted = const ExtractionService()
        .extract(_before, WatchType.page)
        .first;
    final candidate = Candidate(
      number: 1,
      value: null,
      currency: 'CAD',
      sourceKind: extracted.sourceKind,
      locator: extracted.locator,
      context: extracted.context,
    );
    final id = await watches.create(
      const WatchDraft(
        type: WatchType.page,
        title: 'COMP 4768 announcements',
        sourceUrl: 'https://example.com/comp4768',
        condition: Condition(kind: ConditionKind.pageChange),
      ),
      candidate,
    );

    // The section changes; the first daily check runs 21 hours later.
    final source = _Page(_after);
    final extraction = const ExtractionService();
    now = now.add(const Duration(hours: 21));
    final runner = WatchCheckRunner(
      watches: watches,
      checks: checks,
      source: source,
      alerts: AlertCenter(
        ownerUid: 'u1',
        currentUid: () => 'u1',
        settings: FakeSettingsRepository(),
        notifications: notes,
        clock: () => now,
      ),
      clock: () => now,
    );
    final report = await runner.runDaily();
    expect(report.saved, 1);

    // No false positive: a hashless baseline is never treated as changed.
    expect(notes.shown, isEmpty);
    expect((await watches.watchOne(id).first)!.lastChangedAt, isNull);
  });
}
