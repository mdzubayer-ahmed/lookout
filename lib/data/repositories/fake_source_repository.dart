import '../../domain/models/candidate.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/locator.dart';
import '../../domain/models/source_read.dart';
import '../../domain/models/watch.dart';
import 'source_repository.dart';

/// In-memory [SourceRepository]. Any URL not in [pages] gets the Sony
/// candidates of wireframe 4.
class FakeSourceRepository implements SourceRepository {
  FakeSourceRepository({
    Map<String, List<Candidate>>? pages,
    this.latency = Duration.zero,
  }) : pages = pages ?? {};

  final Map<String, List<Candidate>> pages;
  final Duration latency;

  /// When set, [candidates] fails with this reason.
  SourceFailure? failure;

  /// The URLs asked for, for tests.
  final requested = <String>[];

  /// What [read] answers by source URL; a URL not here echoes the watch's
  /// own last value.
  final reads = <String, SourceRead>{};

  /// Every watch passed to [read], for tests.
  final readWatches = <Watch>[];

  /// Wireframe 4: $129.99 from product data, was $179.99, others below.
  static const sony = <Candidate>[
    Candidate(
      number: 1,
      value: 129.99,
      currency: 'CAD',
      inStock: true,
      sourceKind: SourceKind.jsonld,
      locator: Locator(path: 'jsonld/0/offers/price'),
      context: 'Sony WH-1000XM5 Now \$129.99',
      wasValue: 179.99,
      detail: 'In stock · Ships to NL',
    ),
    Candidate(
      number: 2,
      value: 179.99,
      currency: 'CAD',
      sourceKind: SourceKind.locator,
      locator: Locator(path: 'html>body>main>p>s'),
      context: 'Was \$179.99',
    ),
    Candidate(
      number: 3,
      value: 139.0,
      currency: 'CAD',
      sourceKind: SourceKind.locator,
      locator: Locator(path: 'html>body>div>span'),
      context: 'Black, extended warranty \$139.00',
    ),
    Candidate(
      number: 4,
      value: 24.99,
      currency: 'CAD',
      sourceKind: SourceKind.locator,
      locator: Locator(path: 'html>body>footer>p'),
      context: 'Carrying case \$24.99',
    ),
  ];

  @override
  Future<SourceResult> candidates(String url, WatchType type) async {
    requested.add(url);
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    final reason = failure;
    if (reason != null) return CandidatesFailed(reason);
    final list = pages[url] ?? sony;
    if (list.isEmpty) return const CandidatesFailed(SourceFailure.noCandidates);
    return CandidatesFound(list);
  }

  @override
  Future<SourceRead> read(Watch watch) async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    readWatches.add(watch);
    return reads[watch.sourceUrl] ??
        ValueRead(value: watch.lastValue, inStock: watch.lastInStock);
  }
}
