import '../change_filter.dart';

/// Why a page could not be read.
enum SourceFailure {
  notHttps,
  blockedAddress,
  dns,
  timeout,
  tooLarge,
  tooManyRedirects,
  httpStatus,
  notHtml,
  network,
  noCandidates,
  locatorMissed,
}

/// One reading of a watched source.
sealed class SourceRead {
  const SourceRead();
}

/// The value was found again.
final class ValueRead extends SourceRead {
  const ValueRead({
    this.value,
    this.inStock,
    this.hash,
    this.pageChange,
    this.fingerprints,
  });

  final double? value;
  final bool? inStock;

  /// SHA-256 of the watched section (page watches), 64 hex chars.
  final String? hash;

  /// Page watches: whether what is new on the page is about the goal
  /// (the change filter). Null when there is nothing to compare yet.
  final PageChange? pageChange;

  /// Page watches: fingerprints of the section's blocks at this read, saved
  /// on the phone after the check is saved. Never page text.
  final Set<String>? fingerprints;
}

/// The value could not be read: the watch needs attention.
final class ValueLost extends SourceRead {
  const ValueLost(this.reason);

  final SourceFailure reason;
}
