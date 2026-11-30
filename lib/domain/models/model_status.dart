/// State of the on-device model (SPEC 5 Lifecycle).
enum ModelState { notInstalled, downloading, ready, unsupported, error }

/// Why the last download or load did not end in [ModelState.ready].
enum ModelIssue {
  /// Wi-Fi only is on and the phone is not on Wi-Fi; nothing was requested.
  needsWifi,

  /// The file's SHA-256 is not the pinned one; the file was deleted.
  checksum,

  /// The host could not be reached or the transfer stopped.
  network,

  /// The file could not be written (disk full, no app folder).
  storage,

  /// The engine could not open the downloaded file.
  engine,
}

class ModelStatus {
  const ModelStatus(
    this.state, {
    this.modelName,
    this.progress,
    this.sizeBytes,
    this.issue,
    this.pinReport,
  });

  final ModelState state;
  final String? modelName;

  /// Download progress in [0, 1] while [ModelState.downloading].
  final double? progress;

  /// Total download size for this phone, for "Download (SIZE)".
  final int? sizeBytes;

  /// Set when the last attempt failed (with [ModelState.error] or
  /// [ModelState.notInstalled] for [ModelIssue.needsWifi]).
  final ModelIssue? issue;

  /// For files the catalog has no SHA-256 for: `FILE sha256=HEX` lines
  /// the owner copies into the catalog (ADR-0008). Never shown to users.
  final String? pinReport;

  bool get isReady => state == ModelState.ready;

  /// "284 MB" for [sizeBytes], or null.
  String? get sizeLabel {
    final b = sizeBytes;
    if (b == null || b <= 0) return null;
    return '${(b / 1000000).round()} MB';
  }

  @override
  bool operator ==(Object other) =>
      other is ModelStatus &&
      other.state == state &&
      other.modelName == modelName &&
      other.progress == progress &&
      other.sizeBytes == sizeBytes &&
      other.issue == issue &&
      other.pinReport == pinReport;

  @override
  int get hashCode =>
      Object.hash(state, modelName, progress, sizeBytes, issue, pinReport);

  @override
  String toString() => 'ModelStatus(${state.name})';

  /// Copy with some fields replaced. Nullable fields take a thunk so they
  /// can be cleared: `copyWith(issue: () => null)`.
  ModelStatus copyWith({
    ModelState? state,
    String? Function()? modelName,
    double? Function()? progress,
    int? Function()? sizeBytes,
    ModelIssue? Function()? issue,
    String? Function()? pinReport,
  }) => ModelStatus(
    state ?? this.state,
    modelName: modelName == null ? this.modelName : modelName(),
    progress: progress == null ? this.progress : progress(),
    sizeBytes: sizeBytes == null ? this.sizeBytes : sizeBytes(),
    issue: issue == null ? this.issue : issue(),
    pinReport: pinReport == null ? this.pinReport : pinReport(),
  );
}
