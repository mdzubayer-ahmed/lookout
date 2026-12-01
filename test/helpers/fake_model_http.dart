import 'dart:async';

import 'package:lookout/data/services/model_downloader.dart';

/// Serves model bytes from memory with Range support.
class FakeModelHttp implements ModelHttp {
  FakeModelHttp(this.files);

  /// URL -> body.
  final Map<String, List<int>> files;

  /// URL -> redirect target.
  final Map<String, String> redirects = {};

  /// Every request: (url, from).
  final List<({String url, int from})> requests = [];

  /// When set, the body stream fails after this many bytes (once).
  int? failAfter;

  /// When true the server ignores Range and always answers 200.
  bool ignoreRange = false;

  @override
  Future<ModelHttpResponse> get(Uri url, {int from = 0}) async {
    final key = url.toString();
    requests.add((url: key, from: from));
    final to = redirects[key];
    if (to != null) {
      return ModelHttpResponse(
        statusCode: 302,
        location: to,
        body: const Stream.empty(),
      );
    }
    final body = files[key];
    if (body == null) {
      return ModelHttpResponse(statusCode: 404, body: const Stream.empty());
    }
    if (from > 0 && !ignoreRange && from >= body.length) {
      return ModelHttpResponse(statusCode: 416, body: const Stream.empty());
    }
    final start = ignoreRange ? 0 : from;
    final rest = body.sublist(start);
    final cut = failAfter;
    failAfter = null;
    return ModelHttpResponse(
      statusCode: start > 0 ? 206 : 200,
      contentRangeStart: start > 0 ? start : null,
      body: _chunks(rest, cut),
    );
  }

  static Stream<List<int>> _chunks(List<int> bytes, int? failAfter) async* {
    const size = 10;
    for (var i = 0; i < bytes.length; i += size) {
      if (failAfter != null && i >= failAfter) {
        throw StateError('connection lost');
      }
      yield bytes.sublist(i, i + size > bytes.length ? bytes.length : i + size);
    }
  }
}
