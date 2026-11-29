import '../../domain/models/candidate.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/source_read.dart';
import '../../domain/models/watch.dart';
import '../../domain/price_text.dart';
import '../services/extraction_service.dart';
import '../services/page_fetch_service.dart';
import 'source_repository.dart';

/// Reads real pages: [PageFetchService] downloads, [ExtractionService]
/// finds values, and only values written in the visible text are kept.
class PageSourceRepository implements SourceRepository {
  PageSourceRepository(this._fetch, this._extract);

  final PageFetchService _fetch;
  final ExtractionService _extract;

  @override
  Future<SourceResult> candidates(String url, WatchType type) async {
    final Uri uri;
    try {
      uri = Uri.parse(url);
    } on FormatException {
      return const CandidatesFailed(SourceFailure.notHttps);
    }
    final page = await _fetch.fetch(uri);
    if (page is FetchFailure) return CandidatesFailed(page.reason);
    final html = (page as FetchOk).body;
    final text = _extract.visibleText(html);
    final kept = <Candidate>[
      for (final c in _extract.extract(html, type))
        if (c.value == null || PriceText.appearsInPage(c.value!, text)) c,
    ];
    if (kept.isEmpty) return const CandidatesFailed(SourceFailure.noCandidates);
    return CandidatesFound([
      for (var i = 0; i < kept.length; i++) kept[i].copyWith(number: i + 1),
    ]);
  }

  @override
  Future<SourceRead> read(Watch watch) async {
    if (watch.sourceKind == SourceKind.ticketmaster) {
      return const ValueLost(SourceFailure.locatorMissed);
    }
    final Uri uri;
    try {
      uri = Uri.parse(watch.sourceUrl);
    } on FormatException {
      return const ValueLost(SourceFailure.notHttps);
    }
    final page = await _fetch.fetch(uri);
    if (page is FetchFailure) return ValueLost(page.reason);
    final html = (page as FetchOk).body;
    if (watch.type == WatchType.page) {
      final hash = _extract.sectionHash(html, watch.locator);
      return hash == null
          ? const ValueLost(SourceFailure.locatorMissed)
          : ValueRead(hash: hash);
    }
    final found = _extract.reread(html, watch.sourceKind, watch.locator);
    final value = found?.value;
    if (found == null ||
        value == null ||
        !PriceText.appearsInPage(value, _extract.visibleText(html))) {
      return const ValueLost(SourceFailure.locatorMissed);
    }
    return ValueRead(value: value, inStock: found.inStock);
  }
}
