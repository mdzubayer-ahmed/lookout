import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/extraction_service.dart';
import '../services/page_fetch_service.dart';
import '../services/ticketmaster_service.dart';
import 'check_runner_providers.dart' show settingsRepositoryProvider;
import 'fake_source_repository.dart';
import 'page_source_repository.dart';
import 'repository_providers.dart';
import 'source_repository.dart';
import 'ticketmaster_source_repository.dart';

/// The safe page downloader (ADR-0006).
final pageFetchServiceProvider = Provider<PageFetchService>(
  (ref) => PageFetchService(),
);

final extractionServiceProvider = Provider<ExtractionService>(
  (ref) => const ExtractionService(),
);

/// The [SourceRepository] Confirm value reads candidates with.
///
/// With live sources (on by default for the Firebase backend, D44) it is the
/// same chain the daily check uses: Ticketmaster for event links when a key
/// is saved, then the safe page fetch and extraction (ADR-0006). The sample
/// candidates (wireframe 4) are only for the fake backend and tests, so a
/// real watch is never created from a made-up price.
final sourceRepositoryProvider = Provider<SourceRepository>((ref) {
  if (!ref.watch(appConfigProvider).liveSources) {
    return FakeSourceRepository(latency: const Duration(milliseconds: 400));
  }
  return TicketmasterSourceRepository(
    inner: PageSourceRepository(
      ref.watch(pageFetchServiceProvider),
      ref.watch(extractionServiceProvider),
    ),
    settings: ref.watch(settingsRepositoryProvider),
    service: TicketmasterService(),
  );
});
