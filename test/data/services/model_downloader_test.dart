import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/services/model_catalog.dart';
import 'package:lookout/data/services/model_downloader.dart';

import '../../helpers/fake_model_http.dart';

const _url = 'https://models.example/m.task';
final _bytes = List<int>.generate(1000, (i) => i % 251);

ModelFile _file({String? sha, int? size, String url = _url}) => ModelFile(
  name: 'Test model',
  tier: ModelTier.tier1,
  format: ModelFormat.task,
  url: url,
  fileName: 'm.task',
  sizeBytes: size ?? _bytes.length,
  sha256: sha,
);

void main() {
  late Directory tmp;
  late FakeModelHttp http;
  var onWifi = true;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('lookout_model_');
    http = FakeModelHttp({_url: _bytes});
    onWifi = true;
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  ModelDownloader make() => ModelDownloader(
    http: http,
    directory: () async => tmp,
    isOnWifi: () async => onWifi,
    hasher: (p) async => ModelDownloader.sha256OfFileSync(p),
    allowedHost: (h) => h == 'models.example' || ModelDownloader.isModelHost(h),
  );

  File onDisk(String name) => File('${tmp.path}/models/$name');

  test('downloads, reports progress 0..1 and verifies the pin', () async {
    final f = _file(sha: sha256Hex(_bytes));
    final progress = <double>[];
    final r = await make().download(
      [f],
      wifiOnly: true,
      onProgress: progress.add,
    );
    expect(r.result, DownloadResult.ready);
    expect(progress.first, 0);
    expect(progress.last, 1);
    for (var i = 1; i < progress.length; i++) {
      expect(progress[i], greaterThanOrEqualTo(progress[i - 1]));
    }
    expect(onDisk('m.task').readAsBytesSync(), _bytes);
    expect(onDisk('m.task.part').existsSync(), isFalse);
    final local = await make().inspect([f]);
    expect(local.hasAll([f]), isTrue);
    expect(local.pinReport, isNull);
  });

  test('Wi-Fi only and no Wi-Fi: refuses before any request', () async {
    onWifi = false;
    final r = await make().download([_file()], wifiOnly: true);
    expect(r.result, DownloadResult.needsWifi);
    expect(http.requests, isEmpty);
    // Wi-Fi only off: the download goes ahead on mobile data.
    final r2 = await make().download([_file()], wifiOnly: false);
    expect(r2.result, DownloadResult.ready);
  });

  test('an interrupted download resumes from the partial byte offset '
      'and is never ready in between', () async {
    final f = _file(sha: sha256Hex(_bytes));
    http.failAfter = 400;
    final first = await make().download([f], wifiOnly: false);
    expect(first.result, DownloadResult.network);
    // A restart now: a .part file, nothing that looks ready.
    final local = await make().inspect([f]);
    expect(local.hasAll([f]), isFalse);
    expect(File('${tmp.path}/models/m.task.part').lengthSync(), 400);
    expect(onDisk('m.task').existsSync(), isFalse);

    final second = await make().download([f], wifiOnly: false);
    expect(second.result, DownloadResult.ready);
    expect(http.requests.last.from, 400);
    expect(onDisk('m.task').readAsBytesSync(), _bytes);
  });

  test('a server that ignores Range restarts the file cleanly', () async {
    final f = _file(sha: sha256Hex(_bytes));
    http.failAfter = 300;
    await make().download([f], wifiOnly: false);
    http.ignoreRange = true;
    final r = await make().download([f], wifiOnly: false);
    expect(r.result, DownloadResult.ready);
    expect(onDisk('m.task').readAsBytesSync(), _bytes);
  });

  test('a SHA-256 mismatch deletes the file and is an error', () async {
    final f = _file(sha: 'a' * 64);
    final r = await make().download([f], wifiOnly: false);
    expect(r.result, DownloadResult.checksum);
    expect(onDisk('m.task').existsSync(), isFalse);
    expect(onDisk('m.task.part').existsSync(), isFalse);
    expect((await make().inspect([f])).hasAll([f]), isFalse);
  });

  test('a tampered file after install is no longer ready', () async {
    final f = _file(sha: sha256Hex(_bytes));
    await make().download([f], wifiOnly: false);
    onDisk('m.task').writeAsBytesSync([1, 2, 3], mode: FileMode.append);
    expect((await make().inspect([f])).hasAll([f]), isFalse);
  });

  test(
    'no pin: the computed hash is stored and reported for pinning',
    () async {
      final f = _file();
      final r = await make().download([f], wifiOnly: false);
      expect(r.result, DownloadResult.ready);
      expect(r.pinReport, 'm.task sha256=${sha256Hex(_bytes)}');
      expect((await make().inspect([f])).pinReport, r.pinReport);
    },
  );

  test('a body larger than the pinned size is cut off and deleted', () async {
    final f = _file(sha: sha256Hex(_bytes), size: 500);
    final r = await make().download([f], wifiOnly: false);
    expect(r.result, DownloadResult.checksum);
    expect(onDisk('m.task.part').existsSync(), isFalse);
  });

  test('redirects are followed only over https', () async {
    const hop = 'https://cdn-lfs.hf.co/blob';
    http.redirects[_url] = hop;
    http.files[hop] = _bytes;
    final f = _file(sha: sha256Hex(_bytes));
    expect(
      (await make().download([f], wifiOnly: false)).result,
      DownloadResult.ready,
    );

    onDisk('m.task').deleteSync();
    http.redirects[_url] = 'http://cdn-lfs.hf.co/blob';
    expect(
      (await make().download([f], wifiOnly: false)).result,
      DownloadResult.network,
    );
  });

  test('a non-https catalog URL is never requested', () async {
    final r = await make().download([
      _file(url: 'http://models.example/m.task'),
    ], wifiOnly: false);
    expect(r.result, DownloadResult.network);
    expect(http.requests, isEmpty);
  });

  test(
    'two files: progress spans both and existing files are skipped',
    () async {
      const url2 = 'https://models.example/q.litertlm';
      final bytes2 = List<int>.generate(1000, (i) => (i * 7) % 256);
      http.files[url2] = bytes2;
      final a = _file(sha: sha256Hex(_bytes));
      final b = ModelFile(
        name: 'Q',
        tier: ModelTier.tier2,
        format: ModelFormat.litertlm,
        url: url2,
        fileName: 'q.litertlm',
        sizeBytes: 1000,
        sha256: sha256Hex(bytes2),
      );
      await make().download([a], wifiOnly: false);
      http.requests.clear();
      final progress = <double>[];
      final r = await make().download(
        [a, b],
        wifiOnly: false,
        onProgress: progress.add,
      );
      expect(r.result, DownloadResult.ready);
      expect(http.requests.map((x) => x.url), [url2]);
      expect(progress.where((p) => p > 0 && p < 0.5), isEmpty);
      expect(progress.last, 1);
    },
  );

  test(
    'unpinned files are allowed in debug builds only (profile is release)',
    () {
      final d = ModelDownloader(
        http: http,
        directory: () async => tmp,
        isOnWifi: () async => true,
      );
      // Tests run in debug mode, so this proves only the wiring to
      // kDebugMode, not the release or profile behaviour.
      expect(d.allowUnpinned, kDebugMode);
    },
  );

  group('redirect hosts', () {
    test('Hugging Face and its CDNs are allowed, nothing else', () {
      for (final h in [
        'huggingface.co',
        'cdn-lfs.huggingface.co',
        'cdn-lfs-us-1.hf.co',
        'cas-bridge.xethub.hf.co',
        'us.gcp.cdn.hf.co',
        'us.aws.cdn.hf.co',
        'eu.gcp.cdn.hf.co',
        'eu.aws.cdn.hf.co',
        'cdn-lfs.hf.co',
        'cdn-lfs-eu-12.hf.co',
      ]) {
        expect(ModelDownloader.isModelHost(h), isTrue, reason: h);
      }
      for (final h in [
        'evil.example',
        'huggingface.co.evil.example',
        'evilhuggingface.co',
        'hf.co.evil.example',
        'xhf.co',
        'attacker.hf.co',
        'x.cas-bridge.xethub.hf.co',
        'xcdn-lfs.hf.co',
        'cdn-lfsX.evil.hf.co',
        'cdn-lfs.evil.hf.co',
        'cdn-lfs-us.hf.co',
        'cdn-lfs-us-1.hf.co.evil.example',
        'x.us.gcp.cdn.hf.co',
        'x.us.aws.cdn.hf.co',
        'ap.aws.cdn.hf.co',
        'us.azure.cdn.hf.co',
        'us.aws.cdn.hf.co.evil.example',
        'cdn.hf.co',
        'cdn-lfs.hf.co.evil.example',
      ]) {
        expect(ModelDownloader.isModelHost(h), isFalse, reason: h);
      }
    });

    test(
      'a redirect to another host ends the download, no request there',
      () async {
        const hf = 'https://huggingface.co/org/repo/resolve/abc/m.task';
        const cdn = 'https://cas-bridge.xethub.hf.co/xet/m.task';
        const evil = 'https://evil.example/m.task';
        final f = _file(url: hf, sha: sha256Hex(_bytes));
        ModelDownloader real() => ModelDownloader(
          http: http,
          directory: () async => tmp,
          isOnWifi: () async => true,
          hasher: (p) async => ModelDownloader.sha256OfFileSync(p),
        );

        http.files[evil] = _bytes;
        http.redirects[hf] = evil;
        var r = await real().download([f], wifiOnly: false);
        expect(r.result, DownloadResult.network);
        expect(http.requests.map((q) => q.url), [hf]);

        http.requests.clear();
        http.files[cdn] = _bytes;
        http.redirects[hf] = cdn;
        r = await real().download([f], wifiOnly: false);
        expect(r.result, DownloadResult.ready);
        expect(http.requests.map((q) => q.url), [hf, cdn]);
      },
    );
  });

  test(
    'leaving Wi-Fi mid-download stops it, keeps the part, resumes later',
    () async {
      final wifi = StreamController<bool>.broadcast();
      addTearDown(wifi.close);
      final f = _file(sha: sha256Hex(_bytes));
      final d = ModelDownloader(
        http: http,
        directory: () async => tmp,
        isOnWifi: () async => true,
        hasher: (p) async => ModelDownloader.sha256OfFileSync(p),
        allowedHost: (h) => h == 'models.example',
        wifiChanges: () => wifi.stream,
      );
      var sent = false;
      final r = await d.download(
        [f],
        wifiOnly: true,
        onProgress: (p) {
          if (p > 0.2 && !sent) {
            sent = true;
            wifi.add(false);
          }
        },
      );
      expect(r.result, DownloadResult.needsWifi);
      final part = File('${tmp.path}/models/m.task.part');
      expect(part.existsSync(), isTrue);
      final kept = part.lengthSync();
      expect(kept, inInclusiveRange(1, _bytes.length - 1));
      expect(part.readAsBytesSync(), _bytes.sublist(0, kept));
      expect(onDisk('m.task').existsSync(), isFalse);

      // Back on Wi-Fi: resumes from the kept offset and verifies.
      final again = await d.download([f], wifiOnly: true);
      expect(again.result, DownloadResult.ready);
      expect(http.requests.last.from, kept);
    },
  );

  test(
    'without Wi-Fi only, leaving Wi-Fi does not stop the download',
    () async {
      final wifi = StreamController<bool>.broadcast();
      addTearDown(wifi.close);
      final d = ModelDownloader(
        http: http,
        directory: () async => tmp,
        isOnWifi: () async => false,
        hasher: (p) async => ModelDownloader.sha256OfFileSync(p),
        allowedHost: (h) => h == 'models.example',
        wifiChanges: () => wifi.stream,
      );
      final r = await d.download(
        [_file(sha: sha256Hex(_bytes))],
        wifiOnly: false,
        onProgress: (_) => wifi.add(false),
      );
      expect(r.result, DownloadResult.ready);
    },
  );

  test('a .part written under an older catalog pin is not resumed', () async {
    Directory('${tmp.path}/models').createSync();
    onDisk('m.task.part').writeAsBytesSync(List<int>.filled(400, 7));
    onDisk('m.task.part.pin').writeAsStringSync('oldsha 999');
    final r = await make().download([
      _file(sha: sha256Hex(_bytes)),
    ], wifiOnly: false);
    expect(r.result, DownloadResult.ready);
    expect(onDisk('m.task').readAsBytesSync(), _bytes);
    expect(onDisk('m.task.part.pin').existsSync(), isFalse);
  });

  test('a malformed pin file discards the .part and starts from 0', () async {
    Directory('${tmp.path}/models').createSync();
    onDisk('m.task.part').writeAsBytesSync(List<int>.filled(400, 7));
    // Invalid UTF-8: readAsString throws.
    onDisk('m.task.part.pin').writeAsBytesSync([0xFF, 0xFE, 0xC0]);
    final r = await make().download([
      _file(sha: sha256Hex(_bytes)),
    ], wifiOnly: false);
    expect(r.result, DownloadResult.ready);
    expect(onDisk('m.task').readAsBytesSync(), _bytes);
  });
}
