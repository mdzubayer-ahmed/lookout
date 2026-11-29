import '../../domain/models/check.dart';
import '../../domain/models/condition.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/locator.dart';
import '../../domain/models/watch.dart';

/// The four wireframe watches and their checks (SPEC.md section 6), placed
/// relative to [now] so the numbers hold on any day.
///
/// Sony: first check 61 days ago (outside the 60-day window), 46 checks in
/// the window with median $169.00, one $127.99 check 41 whole days ago and
/// none below $129.99 since, last check today 8:12 a.m. ($129.99).
class SampleData {
  SampleData(this.now)
    : _latest = _latestSonyCheck(now),
      _day = const Duration(days: 1);

  final DateTime now;
  final DateTime _latest;
  final Duration _day;

  static const sonyId = 'sony';
  static const jazzId = 'jazz';
  static const munId = 'mun-exams';
  static const tiresId = 'winter-tires';

  /// Today 8:12 a.m., or yesterday's when [now] is earlier than that.
  static DateTime _latestSonyCheck(DateTime now) {
    final today = DateTime(now.year, now.month, now.day, 8, 12);
    return today.isAfter(now) ? today.subtract(const Duration(days: 1)) : today;
  }

  /// Sony checks in the 60-day window: (whole days before the latest, value).
  static const sonyWindow = <(int, double)>[
    (59, 179.99),
    (58, 179.99),
    (56, 179.99),
    (55, 174.99),
    (54, 179.99),
    (52, 174.99),
    (51, 179.99),
    (50, 174.99),
    (48, 179.99),
    (47, 174.99),
    (46, 179.99),
    (45, 174.99),
    (44, 179.99),
    (43, 174.99),
    (41, 127.99),
    (40, 179.99),
    (38, 179.99),
    (37, 174.99),
    (36, 174.99),
    (34, 179.99),
    (33, 169.00),
    (32, 174.99),
    (30, 169.00),
    (29, 179.99),
    (28, 174.99),
    (26, 164.99),
    (25, 164.99),
    (24, 159.99),
    (22, 159.99),
    (21, 159.99),
    (20, 154.99),
    (18, 149.99),
    (17, 149.99),
    (16, 149.99),
    (14, 149.99),
    (13, 144.99),
    (12, 144.99),
    (10, 139.99),
    (9, 139.99),
    (8, 139.99),
    (6, 134.99),
    (5, 134.99),
    (4, 134.99),
    (2, 129.99),
    (1, 129.99),
    (0, 129.99),
  ];

  List<Watch> get watches => [
    Watch(
      id: sonyId,
      type: WatchType.price,
      title: 'Sony WH-1000XM5',
      sourceUrl: 'https://www.bestbuy.ca/en-ca/product/sony-wh1000xm5',
      sourceKind: SourceKind.jsonld,
      locator: const Locator(path: 'jsonld/Product/offers/price'),
      condition: const Condition(
        kind: ConditionKind.belowTarget,
        threshold: 150,
      ),
      status: WatchStatus.active,
      createdAt: _latest.subtract(_day * 61),
      lastCheckedAt: _latest,
      lastValue: 129.99,
      lastInStock: true,
    ),
    Watch(
      id: jazzId,
      type: WatchType.tickets,
      title: 'Jazz night tickets',
      sourceUrl: 'https://www.ticketmaster.ca/event/jazz-night-st-johns',
      sourceKind: SourceKind.ticketmaster,
      locator: const Locator(path: 'ticketmaster/priceRanges/min'),
      condition: const Condition(kind: ConditionKind.onSale),
      status: WatchStatus.active,
      createdAt: _latest.subtract(_day * 62),
      lastCheckedAt: _latest.subtract(const Duration(minutes: 7)),
      lastValue: 79,
      lastInStock: true,
    ),
    Watch(
      id: munId,
      type: WatchType.page,
      title: 'MUN exam schedule page',
      sourceUrl: 'https://www.mun.ca/regoff/exam-schedule/',
      sourceKind: SourceKind.locator,
      locator: const Locator(path: 'main/section', index: 1),
      condition: const Condition(kind: ConditionKind.pageChange),
      status: WatchStatus.active,
      createdAt: _latest.subtract(_day * 70),
      lastCheckedAt: now.subtract(const Duration(hours: 6)),
      lastChangedAt: now.subtract(const Duration(days: 5, hours: 6)),
    ),
    Watch(
      id: tiresId,
      type: WatchType.price,
      title: 'Winter tires 205/55R16',
      sourceUrl: 'https://www.canadiantire.ca/en/winter-tires-205-55r16',
      sourceKind: SourceKind.microdata,
      locator: const Locator(path: 'microdata/Offer/price'),
      condition: const Condition(kind: ConditionKind.goodDeal),
      status: WatchStatus.needsAttention,
      createdAt: _latest.subtract(_day * 80),
      lastCheckedAt: _latest.subtract(_day * 2),
      lastValue: 612.00,
      lastInStock: true,
    ),
  ];

  List<Check> get checks => [
    Check(
      id: 'sony-first',
      watchId: sonyId,
      checkedAt: _latest.subtract(_day * 61),
      value: 179.99,
      inStock: true,
    ),
    for (final (days, value) in sonyWindow)
      Check(
        id: 'sony-$days',
        watchId: sonyId,
        checkedAt: _latest.subtract(_day * days),
        value: value,
        inStock: true,
      ),
    for (final (days, value, onSale) in const [
      (3, null, false),
      (2, 79.0, true),
      (1, 79.0, true),
    ])
      Check(
        id: 'jazz-$days',
        watchId: jazzId,
        checkedAt: _latest.subtract(_day * days),
        value: value,
        inStock: onSale,
      ),
    Check(
      id: 'jazz-0',
      watchId: jazzId,
      checkedAt: _latest.subtract(const Duration(minutes: 7)),
      value: 79,
      inStock: true,
    ),
    for (final days in const [7, 6, 5, 4, 3, 2, 1])
      Check(
        id: 'mun-$days',
        watchId: munId,
        checkedAt: now.subtract(_day * days + const Duration(hours: 6)),
        hash: (days > 5 ? 'a1' : 'b2') * 32,
      ),
    Check(
      id: 'mun-0',
      watchId: munId,
      checkedAt: now.subtract(const Duration(hours: 6)),
      hash: 'b2' * 32,
    ),
    for (final (days, value) in const [
      (20, 649.99),
      (18, 639.99),
      (16, 639.99),
      (14, 629.99),
      (12, 629.99),
      (10, 619.99),
      (8, 619.99),
      (6, 612.00),
      (4, 612.00),
      (2, 612.00),
    ])
      Check(
        id: 'tires-$days',
        watchId: tiresId,
        checkedAt: _latest.subtract(_day * days),
        value: value,
        inStock: true,
      ),
  ];
}
