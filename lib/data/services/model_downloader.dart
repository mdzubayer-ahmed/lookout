import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kDebugMode;

import 'model_catalog.dart';

/// One HTTP response for a model file. Redirects are not followed by the
/// transport: [ModelDownloader] follows them itself so every hop is https
/// and keeps the Range header.
class ModelHttpResponse {
  ModelHttpResponse({
    required this.statusCode,
    required this.body,
    this.location,
    this.contentRangeStart,
    void Function()? cancel,
  }) : cancel = cancel ?? (() {});

  final int statusCode;
  final Stream<List<int>> body;

  /// The Location header of a redirect.
  final String? location;

  /// First byte of a 206 answer (`Content-Range: bytes START-...`).
  final int? contentRangeStart;
  final void Function() cancel;
}

/// The transport [ModelDownloader] uses; a fake in tests.
abstract class ModelHttp {
  /// GET [url]; with [from] > 0 asks for `Range: bytes=<from>-`.
  Future<ModelHttpResponse> get(Uri url, {int from = 0});
}

/// The real transport: dart:io, no redirects, no cookies, no extra headers.
class IoModelHttp implements ModelHttp {
  IoModelHttp({this.timeout = const Duration(seconds: 30)});

  final Duration timeout;

  @override
  Future<ModelHttpResponse> get(Uri url, {int from = 0}) async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..idleTimeout = timeout
      ..userAgent = 'Lookout-model-download';
    try {
      final request = await client.getUrl(url);
      request.followRedirects = false;
      if (from > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$from-');
      }
      final response = await request.close().timeout(timeout);
      return ModelHttpResponse(
        statusCode: response.statusCode,
        location: response.headers.value(HttpHeaders.locationHeader),
        contentRangeStart: _rangeStart(
          response.headers.value(HttpHeaders.contentRangeHeader),
        ),
        body: response.timeout(timeout),
        cancel: () => client.close(force: true),
      );
    } on Object {
      client.close(force: true);
      rethrow;
    }
  }

  static int? _rangeStart(String? header) {
    final m = RegExp(r'^bytes (\d+)-').firstMatch(header ?? '');
    return m == null ? null : int.tryParse(m.group(1)!);
  }
}

/// How a download ended.
enum DownloadResult { ready, needsWifi, checksum, network, storage }

/// What is on disk for a catalog.
class LocalModels {
  const LocalModels({required this.verified, this.pinReport});

  /// Files whose recorded hash and size check out, by file name -> path.
  final Map<String, String> verified;

  /// `FILE sha256=HEX` lines for verified files the catalog has no pin for.
  final String? pinReport;

  bool hasAll(List<ModelFile> files) =>
      files.isNotEmpty && files.every((f) => verified.containsKey(f.fileName));
}

/// Downloads model files: Wi-Fi only check first, resumable with Range,
/// SHA-256 checked against the catalog pin (ADR-0003, ADR-0008).
///
/// On disk: `DIR/FILE.part` while downloading, then `DIR/FILE` plus
/// `DIR/FILE.sha256` (`HEX LENGTH`). A file is ready only when the
/// sidecar exists, its length matches and its hash equals the pin (when the
/// catalog has one). The sidecar is written before the rename, so a restart
/// at any point leaves a `.part` file or a verified file, never a file that
/// looks ready but was not checked.
class ModelDownloader {
  ModelDownloader({
    required this._http,
    required this._directory,
    required this._isOnWifi,
    Future<String> Function(String path)? hasher,
    bool? allowUnpinned,
    bool Function(String host)? allowedHost,
    this._wifiChanges,
  }) : _allowedHost = allowedHost ?? isModelHost,
       _hasher = hasher ?? _isolateSha256,
       allowUnpinned = allowUnpinned ?? kDebugMode;

  final ModelHttp _http;
  final Future<Directory> Function() _directory;
  final Future<bool> Function() _isOnWifi;
  final Future<String> Function(String path) _hasher;

  /// Debug builds only (ADR-0008; profile counts as release): a file with no SHA-256 pin may be
  /// downloaded so the owner can read its hash and pin it. Release builds
  /// refuse unpinned files before any request and never treat one as ready.
  final bool allowUnpinned;

  static const _maxRedirects = 5;

  final bool Function(String host) _allowedHost;

  /// true/false as the phone joins or leaves Wi-Fi. With Wi-Fi only on, a
  /// false stops the transfer and keeps the `.part` file for a resume.
  final Stream<bool> Function()? _wifiChanges;

  static final _lfsHost = RegExp(r'^cdn-lfs(-[a-z]{2}-\d+)?\.hf\.co$');
  static const _exactHosts = {'cas-bridge.xethub.hf.co'};

  /// Xet bridge CDN, e.g. `us.aws.cdn.hf.co` (seen 2026-12-01 for the
  /// FunctionGemma file) and `us.gcp.cdn.hf.co`.
  static final _xetCdnHost = RegExp(r'^(us|eu)\.(aws|gcp)\.cdn\.hf\.co$');

  /// Hosts a model download may touch, on every hop: huggingface.co and
  /// `*.huggingface.co`, the LFS CDN (`cdn-lfs.hf.co`, `cdn-lfs-us-1.hf.co`)
  /// the Xet bridge and its regional CDN (`us|eu`.`aws|gcp`.cdn.hf.co).
  /// Anything else ends the download.
  static bool isModelHost(String host) {
    final h = host.toLowerCase();
    return h == 'huggingface.co' ||
        h.endsWith('.huggingface.co') ||
        _exactHosts.contains(h) ||
        _xetCdnHost.hasMatch(h) ||
        _lfsHost.hasMatch(h);
  }

  Future<Directory> _dir() async {
    final base = await _directory();
    final dir = Directory('${base.path}${Platform.pathSeparator}models');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  String _path(Directory dir, ModelFile f) =>
      '${dir.path}${Platform.pathSeparator}${f.fileName}';

  /// What is already downloaded and verified. Never throws.
  Future<LocalModels> inspect(List<ModelFile> files) async {
    try {
      final dir = await _dir();
      final verified = <String, String>{};
      final report = <String>[];
      for (final f in files) {
        final path = _path(dir, f);
        final hash = await _recordedHash(path, f);
        if (hash != null) {
          verified[f.fileName] = path;
          if (!f.isPinned) report.add('${f.fileName} sha256=$hash');
          continue;
        }
      }
      return LocalModels(
        verified: verified,
        pinReport: report.isEmpty ? null : report.join('\n'),
      );
    } on Object {
      return const LocalModels(verified: {});
    }
  }

  /// The sidecar hash when it checks out, else null.
  Future<String?> _recordedHash(String path, ModelFile f) async {
    if (!f.isPinned && !allowUnpinned) return null;
    final file = File(path);
    final side = File('$path.sha256');
    if (!await file.exists() || !await side.exists()) return null;
    final parts = (await side.readAsString()).trim().split(' ');
    if (parts.length != 2) return null;
    final length = int.tryParse(parts[1]);
    if (length == null || length != await file.length()) return null;
    if (f.isPinned && parts[0] != f.sha256) return null;
    return parts[0];
  }

  /// Downloads every missing file of [files]. [onProgress] gets 0..1 over
  /// all files. With [wifiOnly] and no Wi-Fi nothing is requested.
  /// Never throws.
  Future<({DownloadResult result, String? pinReport})> download(
    List<ModelFile> files, {
    required bool wifiOnly,
    void Function(double progress)? onProgress,
  }) async {
    try {
      if (wifiOnly && !await _isOnWifi()) {
        return (result: DownloadResult.needsWifi, pinReport: null);
      }
    } on Object {
      return (result: DownloadResult.needsWifi, pinReport: null);
    }
    final Directory dir;
    try {
      dir = await _dir();
    } on Object {
      return (result: DownloadResult.storage, pinReport: null);
    }
    final total = files.fold<int>(0, (s, f) => s + f.sizeBytes);
    var doneBefore = 0;
    var lastPct = -1;
    void report(int bytes) {
      if (onProgress == null || total <= 0) return;
      final p = ((doneBefore + bytes) / total).clamp(0.0, 1.0);
      final pct = (p * 100).floor();
      if (pct == lastPct) return;
      lastPct = pct;
      onProgress(p);
    }

    final guard = _WifiGuard();
    StreamSubscription<bool>? wifiSub;
    if (wifiOnly) {
      try {
        wifiSub = _wifiChanges?.call().listen((onWifi) {
          if (!onWifi) guard.lose();
        }, onError: (Object _) => guard.lose());
      } on Object {
        return (result: DownloadResult.needsWifi, pinReport: null);
      }
    }
    try {
      report(0);
      for (final f in files) {
        if (guard.lost) {
          return (result: DownloadResult.needsWifi, pinReport: null);
        }
        final path = _path(dir, f);
        if (await _recordedHash(path, f) != null) {
          doneBefore += f.sizeBytes;
          report(0);
          continue;
        }
        final result = await _downloadOne(f, path, report, guard);
        if (result != DownloadResult.ready) {
          return (result: result, pinReport: null);
        }
        doneBefore += f.sizeBytes;
        report(0);
      }
      onProgress?.call(1);
      final local = await inspect(files);
      return (result: DownloadResult.ready, pinReport: local.pinReport);
    } finally {
      await wifiSub?.cancel();
    }
  }

  Future<DownloadResult> _downloadOne(
    ModelFile f,
    String path,
    void Function(int) report,
    _WifiGuard guard, {
    bool restarted = false,
  }) async {
    if (!f.isPinned && !allowUnpinned) return DownloadResult.checksum;
    final part = File('$path.part');
    final pin = File('$path.part.pin');
    final pinText = '${f.sha256} ${f.sizeBytes}';
    // A hostile or wrong host must not fill the disk.
    final cap = f.isPinned
        ? f.sizeBytes
        : (f.sizeBytes * 1.1).round() + 1000000;
    var have = 0;
    try {
      if (await part.exists()) {
        // Bytes left by an older catalog pin must not be resumed.
        var stale = false;
        if (await pin.exists()) {
          try {
            stale = await pin.readAsString() != pinText;
          } on Object {
            stale = true; // unreadable or malformed pin
          }
        }
        if (stale) {
          await part.delete();
          await _delete(pin);
        } else {
          have = await part.length();
        }
      }
      if (have > cap) {
        await part.delete();
        have = 0;
      }
    } on Object {
      return DownloadResult.storage;
    }

    ModelHttpResponse? response;
    try {
      var url = Uri.parse(f.url);
      for (var hop = 0; ; hop++) {
        if (url.scheme != 'https' ||
            url.host.isEmpty ||
            !_allowedHost(url.host)) {
          return DownloadResult.network;
        }
        response = await _http.get(url, from: have);
        guard.response = response;
        if (guard.lost) {
          response.cancel();
          return DownloadResult.needsWifi;
        }
        final code = response.statusCode;
        if (code == 301 ||
            code == 302 ||
            code == 303 ||
            code == 307 ||
            code == 308) {
          response.cancel();
          final loc = response.location;
          if (loc == null || hop >= _maxRedirects) {
            return DownloadResult.network;
          }
          url = url.resolve(loc);
          continue;
        }
        break;
      }
      final r = response;
      switch (r.statusCode) {
        case 416 when have > 0:
          // Asked past the end: the part file is complete. Verify it.
          r.cancel();
          return await _finish(f, path, part);
        case 206 when r.contentRangeStart == have:
          break;
        case 200:
          // The server ignored Range: start again.
          have = 0;
        case 206 when !restarted:
          // The server cannot resume at our offset: drop the part file and
          // start again from byte 0.
          r.cancel();
          await _delete(part);
          await _delete(pin);
          return await _downloadOne(f, path, report, guard, restarted: true);
        default:
          r.cancel();
          return DownloadResult.network;
      }
      await pin.writeAsString(pinText, flush: true);
      final sink = part.openWrite(
        mode: have == 0 ? FileMode.writeOnly : FileMode.writeOnlyAppend,
      );
      var written = have;
      var tooBig = false;
      try {
        await for (final chunk in r.body) {
          // Left Wi-Fi: stop before writing, the part file stays valid.
          if (guard.lost) break;
          written += chunk.length;
          if (written > cap) {
            tooBig = true;
            break;
          }
          sink.add(chunk);
          report(written);
        }
      } finally {
        await sink.close();
        r.cancel();
      }
      if (tooBig) {
        await _delete(part);
        return DownloadResult.checksum;
      }
      if (guard.lost) return DownloadResult.needsWifi;
      return await _finish(f, path, part);
    } on FileSystemException {
      response?.cancel();
      return DownloadResult.storage;
    } on Object {
      // Network error or timeout (or the cancel after leaving Wi-Fi): the
      // part file stays for a resume.
      response?.cancel();
      return guard.lost ? DownloadResult.needsWifi : DownloadResult.network;
    }
  }

  Future<DownloadResult> _finish(ModelFile f, String path, File part) async {
    final String hash;
    final int length;
    try {
      hash = await _hasher(part.path);
      length = await part.length();
    } on Object {
      return DownloadResult.storage;
    }
    if (!f.isPinned && !allowUnpinned) {
      await _delete(part);
      return DownloadResult.checksum;
    }
    if (f.isPinned && (hash != f.sha256 || length != f.sizeBytes)) {
      await _delete(part);
      return DownloadResult.checksum;
    }
    try {
      await File('$path.sha256').writeAsString('$hash $length', flush: true);
      await part.rename(path);
      await _delete(File('$path.part.pin'));
      return DownloadResult.ready;
    } on Object {
      return DownloadResult.storage;
    }
  }

  static Future<void> _delete(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } on Object {
      // Nothing more to do; the next download overwrites it.
    }
  }

  /// SHA-256 of a file in a separate isolate (hundreds of MB).
  static Future<String> _isolateSha256(String path) =>
      Isolate.run(() => sha256OfFileSync(path));

  /// Streams the file through SHA-256 in 1 MB blocks.
  static String sha256OfFileSync(String path) {
    final out = _DigestSink();
    final input = sha256.startChunkedConversion(out);
    final raf = File(path).openSync();
    try {
      while (true) {
        final block = raf.readSync(1 << 20);
        if (block.isEmpty) break;
        input.add(block);
      }
    } finally {
      raf.closeSync();
    }
    input.close();
    return out.value.toString();
  }
}

/// Set when the phone leaves Wi-Fi during a Wi-Fi only download; cancels
/// the open response so a stalled transfer ends too.
class _WifiGuard {
  bool lost = false;
  ModelHttpResponse? response;

  void lose() {
    lost = true;
    response?.cancel();
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

/// Hex SHA-256 of [bytes]; for tests and small files.
String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();
