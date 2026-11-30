/// State of the on-device model (SPEC 5 Lifecycle).
enum ModelState { notInstalled, downloading, ready, unsupported, error }

class ModelStatus {
  const ModelStatus(this.state, {this.modelName, this.progress});

  final ModelState state;
  final String? modelName;

  /// Download progress in [0, 1] while [ModelState.downloading].
  final double? progress;

  bool get isReady => state == ModelState.ready;

  @override
  bool operator ==(Object other) =>
      other is ModelStatus &&
      other.state == state &&
      other.modelName == modelName &&
      other.progress == progress;

  @override
  int get hashCode => Object.hash(state, modelName, progress);

  @override
  String toString() => 'ModelStatus(${state.name})';
}
