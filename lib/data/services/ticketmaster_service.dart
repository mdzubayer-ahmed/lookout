import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// One HTTP answer: status and body text.
class TmResponse {
  const TmResponse(this.statusCode, this.body);

  final int statusCode;
  final String body;
}

/// Sends a GET to [url]. Injected in tests (no real network).
typedef TmFetcher = Future<TmResponse> Function(Uri url);

sealed class TicketmasterResult {
  const TicketmasterResult();
}

/// The event: lowest `priceRanges.min` ("From") and whether it is on sale.
final class TicketmasterEvent extends TicketmasterResult {
  const TicketmasterEvent({required this.lowestPrice, required this.onSale});

  final double lowestPrice;
  final bool onSale;
}

/// The API has no such event (404): the page engine may still read it.
final class TicketmasterNotFound extends TicketmasterResult {
  const TicketmasterNotFound();
}

/// The event has no `priceRanges` (or the answer is not usable).
final class TicketmasterNoPrice extends TicketmasterResult {
  const TicketmasterNoPrice();
}

enum TicketmasterProblem { badKey, rateLimited, network }

/// The key was refused (401), the rate limit was hit (429) or the call
/// failed. It never carries the key or the URL.
final class TicketmasterFailed extends TicketmasterResult {
  const TicketmasterFailed(this.problem);

  final TicketmasterProblem problem;
}

/// Reads one event from the Ticketmaster Discovery API. The host is fixed to
/// app.ticketmaster.com over https; the key is URL-encoded and never put in
/// an error, log line or result.
class TicketmasterService {
  TicketmasterService({
    TmFetcher? fetch,
    this.timeout = const Duration(seconds: 10),
  }) : _fetch = fetch ?? _ioFetch;

  final TmFetcher _fetch;
  final Duration timeout;

  static final _idShape = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

  /// The request address for [eventId] and [apiKey].
  static Uri requestUri(String eventId, String apiKey) => Uri(
    scheme: 'https',
    host: 'app.ticketmaster.com',
    pathSegments: ['discovery', 'v2', 'events', '$eventId.json'],
    queryParameters: {'apikey': apiKey},
  );

  Future<TicketmasterResult> event(String eventId, String apiKey) async {
    if (!_idShape.hasMatch(eventId)) return const TicketmasterNotFound();
    final TmResponse res;
    try {
      res = await _fetch(requestUri(eventId, apiKey)).timeout(timeout);
    } on Object {
      return const TicketmasterFailed(TicketmasterProblem.network);
    }
    switch (res.statusCode) {
      case 200:
        return _parse(res.body);
      case 401:
        return const TicketmasterFailed(TicketmasterProblem.badKey);
      case 404:
        return const TicketmasterNotFound();
      case 429:
        return const TicketmasterFailed(TicketmasterProblem.rateLimited);
      default:
        return const TicketmasterFailed(TicketmasterProblem.network);
    }
  }

  static TicketmasterResult _parse(String body) {
    try {
      final json = jsonDecode(body);
      if (json is! Map) return const TicketmasterNoPrice();
      final ranges = json['priceRanges'];
      double? lowest;
      if (ranges is List) {
        for (final r in ranges) {
          final min = r is Map ? r['min'] : null;
          if (min is num &&
              min > 0 &&
              min < 100000 &&
              (lowest == null || min < lowest)) {
            lowest = min.toDouble();
          }
        }
      }
      if (lowest == null) return const TicketmasterNoPrice();
      final dates = json['dates'];
      final status = dates is Map ? dates['status'] : null;
      final code = status is Map ? status['code'] : null;
      return TicketmasterEvent(lowestPrice: lowest, onSale: code == 'onsale');
    } on Object {
      return const TicketmasterNoPrice();
    }
  }

  /// Biggest answer read; an event is a few KB.
  static const maxBodyBytes = 512 * 1024;

  /// Most bytes read from a non-200 body (same cap as the page fetch).
  static const maxErrorBytes = 2 * 1024 * 1024;

  static Future<TmResponse> _ioFetch(Uri url) => ioFetch(url, HttpClient());

  /// GET over [client] without following redirects. The body is read only
  /// for a 200, refused up front when Content-Length is over
  /// [maxBodyBytes], and cut off while streaming. On timeout the client is
  /// closed by force, which aborts the socket.
  static Future<TmResponse> ioFetch(
    Uri url,
    HttpClient client, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    client.connectionTimeout = timeout;
    try {
      return await _exchange(url, client).timeout(
        timeout,
        onTimeout: () {
          client.close(force: true);
          throw TimeoutException('ticketmaster');
        },
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<TmResponse> _exchange(Uri url, HttpClient client) async {
    final req = await client.getUrl(url);
    req.followRedirects = false;
    final res = await req.close();
    if (res.statusCode != 200) {
      // Read at most the page-fetch cap of an error body, then hang up.
      var drained = 0;
      await for (final chunk in res) {
        drained += chunk.length;
        if (drained > maxErrorBytes) break;
      }
      return TmResponse(res.statusCode, '');
    }
    if (res.contentLength > maxBodyBytes) {
      throw const FormatException('too large');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in res) {
      bytes.add(chunk);
      if (bytes.length > maxBodyBytes) throw const FormatException('too large');
    }
    return TmResponse(
      200,
      utf8.decode(bytes.takeBytes(), allowMalformed: true),
    );
  }
}
