import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/watch.dart';
import 'package:lookout/ui/core/watch_presentation.dart';

void main() {
  // BUG: B50. WatchPresentation.isDeal (watch_presentation.dart:139) is
  // `_active && (isGoodDeal || watch.targetMet)` and never looks at
  // lastInStock. FakeWatchRepository.recordCheck
  // (fake_watch_repository.dart:186) keeps the old lastValue when a check
  // has no value (`check.value ?? watch.lastValue`), so a tickets
  // watch that went off sale keeps lastValue 79 <= target 100: it is listed
  // under the Deals filter while its own card says "Not on sale".
  // Expected: a tickets watch that is not on sale is not a deal.
  test('B50 an off-sale tickets watch is not listed under Deals', () {
    final now = DateTime.utc(2026, 11, 29, 12);
    final w = Watch(
      id: 'w1',
      type: WatchType.tickets,
      title: 'Jazz night',
      sourceUrl: 'https://example.com/jazz',
      sourceKind: SourceKind.jsonld,
      locator: const Locator(path: 'x'),
      condition: const Condition(
        kind: ConditionKind.belowTarget,
        threshold: 100,
      ),
      status: WatchStatus.active,
      createdAt: now.subtract(const Duration(days: 30)),
      lastCheckedAt: now,
      lastValue: 79, // kept from the last on-sale check
      lastInStock: false, // today: not on sale
    );
    final p = WatchPresentation(w, now: now);
    expect(p.statusLine, WatchCopy.notOnSale);
    expect(p.isDeal, isFalse);
  }, skip: 'B50: Deals filter lists a tickets watch that is not on sale');
}
