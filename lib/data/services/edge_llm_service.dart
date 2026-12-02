import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;

import '../../domain/models/model_status.dart';
import '../../domain/models/watch_card.dart';
import 'llm_engine.dart';
import 'llm_prompts.dart';
import 'llm_service.dart';
import 'model_catalog.dart';
import 'model_downloader.dart';
import 'tool_call_parser.dart';

/// Registers [onPaused] to run when the app goes to the background and
/// returns a function that unregisters it (an `AppLifecycleListener` in
/// the app, a plain callback in tests).
typedef AppPauseHook = void Function() Function(void Function() onPaused);

/// One log line: tier, operation, milliseconds and outcome only. Request
/// text, candidates and model output are never logged (ADR-0003); the one
/// exception is [EdgeLlmService.debugRawOutput], debug builds only.
typedef LlmLog = void Function(String line);

/// The real [LlmService] (ADR-0001, ADR-0008): model files from
/// [ModelDownloader], inference through an [LlmEngine]. It runs on the UI
/// isolate only (never in the WorkManager isolate). Calls are serialized,
/// one model is resident at a time, and the model is closed after [idle]
/// without use. Every engine call has a timeout and nothing here throws.
class EdgeLlmService implements LlmService {
  EdgeLlmService({
    required this.catalog,
    required this._downloader,
    required this._engine,
    this.idle = const Duration(seconds: 60),
    this.loadTimeout = const Duration(seconds: 20),
    Duration? generateTimeout,
    LlmLog? log,
    Stopwatch Function()? stopwatch,
    Timer Function(Duration, void Function())? timer,
    AppPauseHook? onAppPaused,
  }) : generateTimeout =
           generateTimeout ??
           // x86_64 emulator CPU is slow; arm64 phones answer faster.
           (catalog.files.length > 1
               ? const Duration(seconds: 5)
               : const Duration(seconds: 8)),
       _log = log ?? ((_) {}),
       _stopwatch = stopwatch ?? Stopwatch.new,
       _timer = timer ?? Timer.new {
    try {
      _stopPauseHook = onAppPaused?.call(closeNow);
    } on Object {
      _stopPauseHook = null;
    }
  }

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
  bool _downloading = false;
  int _generation = 0;
  void Function()? _stopPauseHook;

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
    if (_downloading) return _downloadingStatus();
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

  /// The status while downloading, built without touching the disk.
  ModelStatus _downloadingStatus() => ModelStatus(
    ModelState.downloading,
    modelName: catalog.displayName,
    progress: _progress ?? 0,
    sizeBytes: catalog.totalBytes,
  );

  void _push(ModelStatus s) {
    if (s == _last) return;
    _last = s;
    _changes.add(s);
  }

  Future<void> _emit() async {
    // During a download each percent is emitted from memory (no inspect).
    if (_downloading) return _push(_downloadingStatus());
    _push(await status());
  }

  @override
  Stream<ModelStatus> statusChanges() {
    StreamSubscription<ModelStatus>? sub;
    late final StreamController<ModelStatus> out;
    out = StreamController<ModelStatus>(
      onListen: () async {
        // Listen first, so a change while the first status is read from
        // disk is not lost; a buffered change is newer than that read.
        final early = <ModelStatus>[];
        var live = false;
        sub = _changes.stream.listen((s) {
          if (live) {
            out.add(s);
          } else {
            early.add(s);
          }
        });
        final now = await status();
        if (out.isClosed) return;
        if (early.isEmpty) {
          _last ??= now;
          out.add(now);
        } else {
          early.forEach(out.add);
        }
        live = true;
      },
      onCancel: () async {
        await sub?.cancel();
      },
    );
    return out.stream;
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
    _downloading = true;
    _push(_downloadingStatus());
    ({DownloadResult result, String? pinReport}) r;
    try {
      r = await _downloader.download(
        catalog.files,
        wifiOnly: wifiOnly,
        onProgress: (p) {
          _progress = p;
          _push(_downloadingStatus());
        },
      );
    } on Object {
      r = (result: DownloadResult.network, pinReport: null);
    } finally {
      _downloading = false;
      _progress = null;
    }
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
    _generation++;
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
          final load = _engine.load(file, path);
          final token = _generation;
          try {
            await load.timeout(loadTimeout);
          } on TimeoutException {
            _closeLateLoad(load, token);
            rethrow;
          }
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
        final reply = await _engine.generate(request).timeout(generateTimeout);
        _debugRaw(tier, op, reply);
        return reply;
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

  /// Debug builds only: receives `llm raw tier=.. op=.. <first 300 chars>`
  /// of every engine reply, so the on-device eval shows the model's real
  /// output format (B53). Only the eval harness sets it; the app never
  /// does. It is called inside an `assert` behind [kDebugMode], so release
  /// builds never build or pass the text, and it goes to the device's debug logcat
  /// and the test console only, never off the device (ADR-0003).
  static void Function(String line)? debugRawOutput;

  /// The most characters of a reply [debugRawOutput] sees.
  static const debugRawChars = 300;

  /// [reply] as one line for [debugRawOutput]: `text:` and the generated
  /// text, or `call:` and the call the plugin already parsed.
  static String debugPreview(EngineReply reply) {
    final s = switch (reply) {
      EngineText(:final text) => 'text:$text',
      EngineToolCall(:final name, :final args) => 'call:$name$args',
    };
    final one = s.replaceAll('\n', r'\n');
    return one.length <= debugRawChars ? one : one.substring(0, debugRawChars);
  }

  static void _debugRaw(ModelTier tier, String op, EngineReply reply) {
    if (!kDebugMode) return;
    assert(() {
      final hook = debugRawOutput;
      if (hook != null) {
        try {
          hook('llm raw tier=${tier.name} op=$op ${debugPreview(reply)}');
        } on Object {
          // A broken debug hook never changes the answer.
        }
      }
      return true;
    }());
  }

  /// A timed-out native load keeps running and can still set the model
  /// after [_closeQuietly]. When it finishes, close that late model at
  /// once, unless a newer run ([token] is stale) has started and now owns
  /// the engine (it reloads or uses the model, and its idle timer frees it).
  void _closeLateLoad(Future<void> load, int token) {
    unawaited(
      load.then(
        (_) {
          _queue = _queue.then((_) async {
            if (token == _generation) await _closeQuietly();
          });
        },
        onError: (Object _) {
          // The late load failed: nothing was loaded.
        },
      ),
    );
  }

  void _armIdle() {
    _idleTimer?.cancel();
    final armedAt = _generation;
    _idleTimer = _timer(idle, () {
      _queue = _queue.then((_) async {
        // A run that started after this timer was armed keeps the model.
        if (armedAt == _generation) await _closeQuietly();
      });
    });
  }

  Future<void> _closeQuietly() async {
    try {
      await _engine.close();
    } on Object {
      // Nothing more to free.
    }
  }

  /// Frees the model now, after any running call (app paused).
  Future<void> closeNow() {
    _idleTimer?.cancel();
    _queue = _queue.then((_) => _closeQuietly());
    return _queue;
  }

  /// Frees the model and stops listening for app pauses.
  Future<void> dispose() async {
    try {
      _stopPauseHook?.call();
    } on Object {
      // Already gone.
    }
    _stopPauseHook = null;
    await closeNow();
  }

  static String? _host(String? link) {
    if (link == null) return null;
    final uri = Uri.tryParse(link.trim());
    final host = uri?.host ?? '';
    return host.isEmpty ? null : host;
  }
}
