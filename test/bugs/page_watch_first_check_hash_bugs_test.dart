// BUG: B83. A page watch's first check (saved with the watch on "Yes, save
// watch") has no section hash: Candidate carries no hash and
// WatchRepository.create stores only value/inStock
// (lib/data/repositories/fake_watch_repository.dart:106-114,
// lib/data/repositories/firestore_watch_repository.dart:164-175). The runner
// only compares hashes when the previous check has one
// (lib/data/repositories/watch_check_runner.dart:304,
// lib/domain/alert_policy.dart:68-70), so the first daily check after saving
// silently becomes the baseline. A change made between saving the watch and
// its first check (about a day) is never alerted, and the watch shows
// "No change" for ever. The same holds after Confirm value (updateLocator).
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/alert_center.dart';
import 'package:lookout/data/repositories/fake_check_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/fake_watch_repository.dart';
import 'package:lookout/data/repositories/source_repository.dart';
import 'package:lookout/data/repositories/watch_check_runner.dart';
import 'package:lookout/data/services/extraction_service.dart';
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
  test('a page change before the first daily check is alerted', () async {
    var now = DateTime.utc(2026, 12, 1, 15);
    final checks = FakeCheckRepository();
    final watches = FakeWatchRepository(checks: checks, clock: () => now);
    final notes = FakeNotificationRepository();

    // New watch -> Confirm value -> "Yes, save watch" on the page as it is now.
    final candidate = const ExtractionService()
        .extract(_before, WatchType.page)
        .first;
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
    final hashBefore = extraction.sectionHash(_before, candidate.locator);
    final hashAfter = extraction.sectionHash(_after, candidate.locator);
    expect(hashBefore, isNotNull);
    expect(hashAfter, isNot(hashBefore));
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

    expect(notes.shown.map((n) => n.body), ['The page you watch has changed']);
    expect((await watches.watchOne(id).first)!.lastChangedAt, now);
  });

  test('the same page at the first daily check gives no notice', () async {
    var now = DateTime.utc(2026, 12, 1, 15);
    final checks = FakeCheckRepository();
    final watches = FakeWatchRepository(checks: checks, clock: () => now);
    final notes = FakeNotificationRepository();
    final candidate = const ExtractionService()
        .extract(_before, WatchType.page)
        .first;
    final id = await watches.create(
      const WatchDraft(
        type: WatchType.page,
        title: 'COMP 4768 announcements',
        sourceUrl: 'https://example.com/comp4768',
        condition: Condition(kind: ConditionKind.pageChange),
      ),
      candidate,
    );
    now = now.add(const Duration(hours: 21));
    final runner = WatchCheckRunner(
      watches: watches,
      checks: checks,
      source: _Page(_before),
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
    // The hash stored at create equals the daily-read hash end to end.
    expect(notes.shown, isEmpty);
    expect((await watches.watchOne(id).first)!.lastChangedAt, isNull);
  });
}
