import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/extraction_service.dart';
import '../services/page_fetch_service.dart';
import 'fake_source_repository.dart';
import 'source_repository.dart';

/// The safe page downloader (ADR-0006).
final pageFetchServiceProvider = Provider<PageFetchService>(
  (ref) => PageFetchService(),
);

final extractionServiceProvider = Provider<ExtractionService>(
  (ref) => const ExtractionService(),
);

/// The app's [SourceRepository]. The fake (wireframe 4 candidates) until the
/// engine is wired to the live app by the daily-checks slice; the real
/// `PageSourceRepository` is covered by fixture tests.
final sourceRepositoryProvider = Provider<SourceRepository>(
  (ref) => FakeSourceRepository(latency: const Duration(milliseconds: 400)),
);
