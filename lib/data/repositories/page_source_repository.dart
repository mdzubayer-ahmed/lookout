import 'dart:async';

import '../../domain/change_filter.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/source_read.dart';
import '../../domain/models/watch.dart';
import '../services/extraction_service.dart';
import '../services/page_fetch_service.dart';
import '../services/page_memory_service.dart';
import 'source_repository.dart';

/// Reads real pages: [PageFetchService] downloads, [ExtractionService]
/// finds values, and only values written in the visible text are kept.
class PageSourceRepository implements SourceRepository {
  PageSourceRepository(this._fetch, this._extract, {this.memory});

  final PageFetchService _fetch;
  final ExtractionService _extract;

  /// The change filter's memory; without it every page change alerts.
  final PageMemoryService? memory;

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
    try {
      final found = await _extract.analyzeAsync(html, type);
      if (found.candidates.isEmpty) {
        return const CandidatesFailed(SourceFailure.noCandidates);
      }
      return CandidatesFound(found.candidates);
    } on TimeoutException {
      // A big page on a busy phone: offer Try again, not "No values found".
      return const CandidatesFailed(SourceFailure.timeout);
    } on Object {
      // A hostile page must end in a typed failure, never an exception.
      return const CandidatesFailed(SourceFailure.noCandidates);
    }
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
    try {
      final r = await _extract.analyzeReadAsync(
        html,
        watch.type,
        watch.sourceKind,
        watch.locator,
      );
      if (watch.type == WatchType.page) {
        final hash = r.hash;
        if (hash == null) return const ValueLost(SourceFailure.locatorMissed);
        return ValueRead(
          hash: hash,
          pageChange: await _filter(watch, r.blocks),
          fingerprints: {
            for (final b in r.blocks.take(ChangeFilter.maxFingerprints))
              ChangeFilter.fingerprint(b),
          },
        );
      }
      final found = r.found;
      if (found == null) return const ValueLost(SourceFailure.locatorMissed);
      final value = found.value;
      // Product data not written in the page is trusted only while it is
      // the page's one product price (see ReadAnalysis.oneStructuredPrice).
      final structured = found.sourceKind.isStructured && r.oneStructuredPrice;
      if (watch.type == WatchType.stock) {
        // Stock: the flag is the reading. A price is returned only while it
        // is still written in the page.
        if (found.inStock == null) {
          return const ValueLost(SourceFailure.locatorMissed);
        }
        return ValueRead(
          inStock: found.inStock,
          value: value != null && (r.valueInPage || structured) ? value : null,
        );
      }
      if (value == null || !(r.valueInPage || structured)) {
        return const ValueLost(SourceFailure.locatorMissed);
      }
      return ValueRead(value: value, inStock: found.inStock);
    } on Object {
      return const ValueLost(SourceFailure.locatorMissed);
    }
  }

  /// Compares the section's blocks with the ones saved at the last saved
  /// check and judges the new ones against the watch's goal (ChangeFilter).
  /// Reading only: the check runner saves the new fingerprints once the
  /// check itself is saved, so a dropped check cannot hide a change.
  Future<PageChange?> _filter(Watch watch, List<String> blocks) async {
    final store = memory;
    if (store == null) return null;
    try {
      final before = await store.load(watch.id);
      // The first read after the filter arrived has nothing to compare.
      if (before == null) return null;
      return ChangeFilter.judge(
        watch.title,
        ChangeFilter.newBlocks(blocks, before),
        link: watch.sourceUrl,
      );
    } on Object {
      return null;
    }
  }
}
