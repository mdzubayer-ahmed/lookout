import '../../domain/models/candidate.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/source_read.dart';
import '../../domain/models/watch.dart';

/// Outcome of looking for values on a page.
sealed class SourceResult {
  const SourceResult();
}

/// One or more values, best first, numbered from 1.
final class CandidatesFound extends SourceResult {
  const CandidatesFound(this.candidates);

  final List<Candidate> candidates;
}

/// The page could not be read, or has no value ([SourceFailure.noCandidates]).
final class CandidatesFailed extends SourceResult {
  const CandidatesFailed(this.reason);

  final SourceFailure reason;
}

/// Reads watched pages. Fake in fake_source_repository.dart; the real one in
/// page_source_repository.dart. Page text never leaves the device.
abstract class SourceRepository {
  /// Values found at [url] for a watch of [type], each checked against the
  /// visible page text.
  Future<SourceResult> candidates(String url, WatchType type);

  /// The current reading of [watch]'s saved locator, or [ValueLost].
  Future<SourceRead> read(Watch watch);
}
