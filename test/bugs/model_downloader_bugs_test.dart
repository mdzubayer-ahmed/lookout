import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/services/model_catalog.dart';
import 'package:lookout/data/services/model_downloader.dart';

import '../helpers/fake_model_http.dart';

const _url = 'https://models.example/m.task';
final _bytes = List<int>.generate(1000, (i) => i % 251);

/// A server (or proxy) that answers every Range request with
/// `206 Content-Range: bytes 0-...` and a plain GET with 200.
class _WrongRangeHttp extends FakeModelHttp {
  _WrongRangeHttp(super.files);

  @override
  Future<ModelHttpResponse> get(Uri url, {int from = 0}) async {
    requests.add((url: url.toString(), from: from));
    return ModelHttpResponse(
      statusCode: from > 0 ? 206 : 200,
      contentRangeStart: 0,
      body: Stream.value(files[url.toString()]!),
    );
  }
}

// BUG: B45. ModelDownloader._downloadOne (model_downloader.dart:329-336)
// treats a 206 whose Content-Range start is not the requested offset as a
// plain network error and keeps the .part file. Every retry asks for the
// same offset, gets the same answer and fails again: the download is stuck
// on "network error" forever (only clearing app data recovers). The answer
// shows the server cannot resume at that offset, so the part file should be
// dropped and the next try (or this one) should start from byte 0.
void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('lookout_b45_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test(
    'a 206 with the wrong Content-Range does not leave the download stuck',
    () async {
      final f = ModelFile(
        name: 'Test model',
        tier: ModelTier.tier1,
        format: ModelFormat.task,
        url: _url,
        fileName: 'm.task',
        sizeBytes: _bytes.length,
        sha256: sha256Hex(_bytes),
      );
      // An earlier, interrupted download left 400 good bytes.
      Directory('${tmp.path}/models').createSync();
      File('${tmp.path}/models/m.task.part')
          .writeAsBytesSync(_bytes.sublist(0, 400));
      final http = _WrongRangeHttp({_url: _bytes});
      ModelDownloader make() => ModelDownloader(
        http: http,
        directory: () async => tmp,
        isOnWifi: () async => true,
        hasher: (p) async => ModelDownloader.sha256OfFileSync(p),
        allowedHost: (h) => h == 'models.example',
      );

      final first = await make().download([f], wifiOnly: false);
      final second = await make().download([f], wifiOnly: false);
      // Today: network, network (and every later retry the same).
      expect([first.result, second.result], contains(DownloadResult.ready));
    },
    skip: 'B45: 206 with a wrong Content-Range keeps the .part, every retry fails',
  );
}
