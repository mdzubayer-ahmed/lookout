import 'dart:async';

import '../../domain/models/model_status.dart';
import '../../domain/models/watch_card.dart';
import 'llm_engine.dart';
import 'llm_prompts.dart';
import 'llm_service.dart';
import 'model_catalog.dart';
import 'model_downloader.dart';
import 'tool_call_parser.dart';

/// One log line: tier, operation, milliseconds and outcome only. Request
/// text, candidates and model output are never logged (ADR-0003).
typedef LlmLog = void Function(String line);

/// The real [LlmService] (ADR-0001, ADR-0008): model files from
/// [ModelDownloader], inference through an [LlmEngine]. It runs on the UI
/// isolate only (never in the WorkManager isolate). Calls are serialized,
/// one model is resident at a time, and the model is closed after [idle]
/// without use. Every engine call has a timeout and nothing here throws.
class EdgeLlmService implements LlmService {
  EdgeLlmService({
    required this.catalog,
    required ModelDownloader downloader,
    required LlmEngine engine,
    this.idle = const Duration(seconds: 60),
    this.loadTimeout = const Duration(seconds: 20),
    Duration? generateTimeout,
    LlmLog? log,
    Stopwatch Function()? stopwatch,
    Timer Function(Duration, void Function())? timer,
  }) : _downloader = downloader,
       _engine = engine,
       generateTimeout =
           generateTimeout ??
           // x86_64 emulator CPU is slow; arm64 phones answer faster.
           (catalog.files.length > 1
               ? const Duration(seconds: 5)
               : const Duration(seconds: 8)),
       _log = log ?? ((_) {}),
       _stopwatch = stopwatch ?? Stopwatch.new,
       _timer = timer ?? Timer.new;

  final ModelCatalog catalog;
  final ModelDownloader _downloader;
  final LlmEngine _engine;
  final Duration idle;
  final Duration loadTimeout;
  final Duration generateTimeout;
  final LlmLog _log;
  final Stopwatch Function() _stopwatch;
  final Timer Function(Duration, void Function()) _timer;

  final _changes = StreamController<ModelStatus>.broadcast();
  Future<void> _queue = Future.value();
  Timer? _idleTimer;
  Future<ModelStatus>? _download;
  double? _progress;
  ModelIssue? _issue;
  ModelStatus? _last;

  @override
  Set<ModelTier> get tiers => {for (final f in catalog.files) f.tier};

  @override
  Future<ModelStatus> status() async {
    try {
      return await _compute();
    } on Object {
      return ModelStatus(ModelState.error, modelName: catalog.displayName);
    }
  }

  Future<ModelStatus> _compute() async {
    final name = catalog.displayName;
    if (!catalog.isSupported) {
      return ModelStatus(ModelState.unsupported, modelName: name);
    }
    final size = catalog.totalBytes;
    final p = _progress;
    if (_download != null && p != null) {
      return ModelStatus(
        ModelState.downloading,
        modelName: name,
        progress: p,
        sizeBytes: size,
      );
    }
    final local = await _downloader.inspect(catalog.files);
    if (local.hasAll(catalog.files)) {
      return _issue == ModelIssue.engine
          ? ModelStatus(
              ModelState.error,
              modelName: name,
              sizeBytes: size,
              issue: ModelIssue.engine,
              pinReport: local.pinReport,
            )
          : ModelStatus(
              ModelState.ready,
              modelName: name,
              sizeBytes: size,
              pinReport: local.pinReport,
            );
    }
    final issue = _issue;
    if (issue != null && issue != ModelIssue.needsWifi) {
      return ModelStatus(
        ModelState.error,
        modelName: name,
        sizeBytes: size,
        issue: issue,
      );
    }
    return ModelStatus(
      ModelState.notInstalled,
      modelName: name,
      sizeBytes: size,
      issue: issue,
    );
  }

  Future<void> _emit() async {
    final s = await status();
    if (s == _last) return;
    _last = s;
    _changes.add(s);
  }

  @override
  Stream<ModelStatus> statusChanges() async* {
    final now = await status();
    _last = now;
    yield now;
    yield* _changes.stream;
  }

  @override
  Future<ModelStatus> download({required bool wifiOnly}) {
    if (!catalog.isSupported) return status();
    return _download ??= _runDownload(wifiOnly).whenComplete(() {
      _download = null;
    });
  }

  Future<ModelStatus> _runDownload(bool wifiOnly) async {
    final watch = _stopwatch()..start();
    _issue = null;
    _progress = 0;
    await _emit();
    final r = await _downloader.download(
      catalog.files,
      wifiOnly: wifiOnly,
      onProgress: (p) {
        _progress = p;
        unawaited(_emit());
      },
    );
    _progress = null;
    _issue = switch (r.result) {
      DownloadResult.ready => null,
      DownloadResult.needsWifi => ModelIssue.needsWifi,
      DownloadResult.checksum => ModelIssue.checksum,
      DownloadResult.network => ModelIssue.network,
      DownloadResult.storage => ModelIssue.storage,
    };
    _log(
      'llm op=download ms=${watch.elapsedMilliseconds} '
      'outcome=${r.result.name}',
    );
    // Not through _emit: the caller and listeners see the same final value.
    final end = await status();
    _last = end;
    _changes.add(end);
    return end;
  }

  @override
  Future<Map<String, Object?>?> fillWatchCard({
    required String request,
    String? link,
    required Set<CardField> ask,
    String? previousError,
    WatchCard? known,
    ModelTier tier = ModelTier.tier1,
  }) async {
    final ask0 = {...ask}..remove(CardField.link);
    if (ask0.isEmpty) return null;
    final reply = await _run(
      tier,
      'fill',
      LlmPrompts.fill(
        request: request,
        ask: ask0,
        linkHost: _host(link),
        known: known,
        previousError: previousError,
      ),
    );
    return ToolCallParser.fill(reply, ask: ask0, request: request);
  }

  @override
  Future<int?> pickCandidate({
    required List<CandidateOption> options,
    required String oldTitle,
    double? oldValue,
    String oldCurrency = 'CAD',
  }) async {
    if (options.isEmpty) return null;
    final shown = options.take(LlmPrompts.maxOptions).toList();
    final reply = await _run(
      ModelTier.tier1,
      'refind',
      LlmPrompts.pick(
        options: shown,
        oldTitle: oldTitle,
        oldValue: oldValue,
        oldCurrency: oldCurrency,
      ),
    );
    final n = ToolCallParser.pick(reply, count: shown.length);
    if (n == null) return null;
    // The number must be one that was offered.
    return shown.any((o) => o.number == n) ? n : null;
  }

  /// Runs one request after any running one, with load and generate
  /// timeouts. Returns null on any failure.
  Future<EngineReply?> _run(ModelTier tier, String op, EngineRequest request) {
    final done = Completer<EngineReply?>();
    _queue = _queue.then((_) async {
      done.complete(await _runNow(tier, op, request));
    });
    return done.future;
  }

  Future<EngineReply?> _runNow(
    ModelTier tier,
    String op,
    EngineRequest request,
  ) async {
    final watch = _stopwatch()..start();
    var outcome = 'ok';
    _idleTimer?.cancel();
    try {
      final file = catalog.fileFor(tier);
      if (file == null) {
        outcome = 'noTier';
        return null;
      }
      final local = await _downloader.inspect([file]);
      final path = local.verified[file.fileName];
      if (path == null) {
        outcome = 'notInstalled';
        return null;
      }
      if (_engine.loaded != file) {
        try {
          await _engine.close();
          await _engine.load(file, path).timeout(loadTimeout);
          if (_issue == ModelIssue.engine) _issue = null;
        } on Object {
          outcome = 'loadFailed';
          _issue = ModelIssue.engine;
          await _closeQuietly();
          unawaited(_emit());
          return null;
        }
      }
      try {
        return await _engine.generate(request).timeout(generateTimeout);
      } on TimeoutException {
        outcome = 'timeout';
        try {
          await _engine.stop();
        } on Object {
          // Closing below frees it anyway.
        }
        await _closeQuietly();
        return null;
      } on Object {
        outcome = 'error';
        return null;
      }
    } on Object {
      outcome = 'error';
      return null;
    } finally {
      _log(
        'llm tier=${tier.name} op=$op '
        'ms=${watch.elapsedMilliseconds} outcome=$outcome',
      );
      _armIdle();
    }
  }

  void _armIdle() {
    _idleTimer?.cancel();
    _idleTimer = _timer(idle, () {
      _queue = _queue.then((_) => _closeQuietly());
    });
  }

  Future<void> _closeQuietly() async {
    try {
      await _engine.close();
    } on Object {
      // Nothing more to free.
    }
  }

  /// Frees the model now (app paused or signed out).
  Future<void> dispose() async {
    _idleTimer?.cancel();
    _queue = _queue.then((_) => _closeQuietly());
    await _queue;
  }

  static String? _host(String? link) {
    if (link == null) return null;
    final uri = Uri.tryParse(link.trim());
    final host = uri?.host ?? '';
    return host.isEmpty ? null : host;
  }
}
