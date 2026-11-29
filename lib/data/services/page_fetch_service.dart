import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/models/source_read.dart';

/// Resolves a host name to addresses. Injected in tests (no real network).
typedef HostResolver = Future<List<InternetAddress>> Function(String host);

/// What one HTTP exchange returned. The body is a stream so the size cap is
/// enforced while reading.
class HopResponse {
  HopResponse({
    required this.statusCode,
    required this.body,
    required this.close,
    this.location,
    this.contentType,
  });

  final int statusCode;
  final String? location;
  final String? contentType;
  final Stream<List<int>> body;

  /// Aborts the exchange and frees the socket. Safe to call twice.
  final void Function() close;
}

/// Sends one GET to [url] over a connection pinned to [pinned] (already
/// vetted). Redirects are never followed here.
typedef HopFetcher = Future<HopResponse> Function(
  Uri url,
  InternetAddress pinned,
);

sealed class FetchResult {
  const FetchResult();
}

final class FetchOk extends FetchResult {
  const FetchOk({required this.finalUrl, required this.body, this.contentType});

  final Uri finalUrl;
  final String body;
  final String? contentType;
}

final class FetchFailure extends FetchResult {
  const FetchFailure(this.reason);

  final SourceFailure reason;
}

/// Downloads a watched page safely (ADR-0006, SPEC 4.2).
///
/// https only; the host is resolved here and every address must be public;
/// the socket is pinned to the vetted address (no DNS rebinding); each
/// redirect hop is vetted again (max [maxRedirects]); one [timeout] covers
/// the whole fetch; the body is cut off past [maxBytes] while streaming.
/// The page is returned as data. Nothing about the url, headers or body is
/// logged, and no cookies are sent.
class PageFetchService {
  PageFetchService({
    HostResolver? resolve,
    HopFetcher? fetchHop,
    this.timeout = const Duration(seconds: 10),
    this.maxBytes = 2 * 1024 * 1024,
    this.maxRedirects = 3,
  }) : _resolve = resolve ?? InternetAddress.lookup,
       _fetchHop = fetchHop ?? _ioHop;

  final HostResolver _resolve;
  final HopFetcher _fetchHop;
  final Duration timeout;
  final int maxBytes;
  final int maxRedirects;

  static const _userAgent = 'Mozilla/5.0 (Android) Lookout/1.0';

  /// Fetches [url]; never throws.
  Future<FetchResult> fetch(Uri url) async {
    final open = <void Function()>[];
    try {
      return await _run(url, open).timeout(timeout);
    } on TimeoutException {
      return const FetchFailure(SourceFailure.timeout);
    } on _Stop catch (e) {
      return FetchFailure(e.reason);
    } on Object {
      return const FetchFailure(SourceFailure.network);
    } finally {
      for (final close in open) {
        close();
      }
    }
  }

  Future<FetchResult> _run(Uri start, List<void Function()> open) async {
    var url = start;
    for (var hop = 0; ; hop++) {
      final pinned = await _vet(url);
      final response = await _fetchHop(url, pinned);
      open.add(response.close);
      final code = response.statusCode;
      if (const {301, 302, 303, 307, 308}.contains(code)) {
        final location = response.location;
        response.close();
        if (location == null || location.isEmpty) {
          throw const _Stop(SourceFailure.httpStatus);
        }
        if (hop >= maxRedirects) {
          throw const _Stop(SourceFailure.tooManyRedirects);
        }
        final Uri next;
        try {
          next = url.resolve(location);
        } on FormatException {
          throw const _Stop(SourceFailure.httpStatus);
        }
        url = next;
        continue;
      }
      if (code < 200 || code > 299) throw const _Stop(SourceFailure.httpStatus);
      final type = response.contentType?.toLowerCase();
      final isHtml =
          type != null &&
          (type.startsWith('text/html') ||
              type.startsWith('application/xhtml+xml'));
      if (!isHtml) throw const _Stop(SourceFailure.notHtml);
      final bytes = <int>[];
      await for (final chunk in response.body) {
        bytes.addAll(chunk);
        if (bytes.length > maxBytes) {
          throw const _Stop(SourceFailure.tooLarge);
        }
      }
      return FetchOk(
        finalUrl: url,
        body: utf8.decode(bytes, allowMalformed: true),
        contentType: response.contentType,
      );
    }
  }

  /// Checks scheme, port, user info and every resolved address of [url];
  /// returns the address to pin the connection to.
  Future<InternetAddress> _vet(Uri url) async {
    if (url.scheme != 'https' || url.host.isEmpty) {
      throw const _Stop(SourceFailure.notHttps);
    }
    if (url.userInfo.isNotEmpty || (url.hasPort && url.port != 443)) {
      throw const _Stop(SourceFailure.blockedAddress);
    }
    final literal = InternetAddress.tryParse(url.host);
    final List<InternetAddress> addresses;
    if (literal != null) {
      addresses = [literal];
    } else {
      try {
        addresses = await _resolve(url.host);
      } on Object {
        throw const _Stop(SourceFailure.dns);
      }
      if (addresses.isEmpty) throw const _Stop(SourceFailure.dns);
    }
    if (!addresses.every(isPublicAddress)) {
      throw const _Stop(SourceFailure.blockedAddress);
    }
    return addresses.first;
  }

  /// True only for an address on the public internet. Unwraps IPv4-mapped,
  /// NAT64 and 6to4 forms and checks the embedded IPv4 address.
  static bool isPublicAddress(InternetAddress a) {
    final b = a.rawAddress;
    if (b.length == 4) return _publicV4(b);
    if (b.length != 16) return false;
    bool zeros(int from, int to) {
      for (var i = from; i < to; i++) {
        if (b[i] != 0) return false;
      }
      return true;
    }

    // :: and ::1
    if (zeros(0, 15) && (b[15] == 0 || b[15] == 1)) return false;
    // ::ffff:0:0/96 IPv4-mapped, and ::/96 IPv4-compatible.
    if (zeros(0, 10) && b[10] == 0xff && b[11] == 0xff) {
      return _publicV4(b.sublist(12));
    }
    if (zeros(0, 12)) return false;
    // 64:ff9b::/96 NAT64 (also 64:ff9b:1::/48 local-use).
    if (b[0] == 0x00 && b[1] == 0x64 && b[2] == 0xff && b[3] == 0x9b) {
      if (zeros(4, 12)) return _publicV4(b.sublist(12));
      return false;
    }
    // 2002::/16 6to4: embedded IPv4 is bytes 2..5.
    if (b[0] == 0x20 && b[1] == 0x02) return _publicV4(b.sublist(2, 6));
    // Teredo 2001::/32 embeds addresses we cannot trust.
    if (b[0] == 0x20 && b[1] == 0x01 && b[2] == 0 && b[3] == 0) return false;
    if ((b[0] & 0xfe) == 0xfc) return false; // fc00::/7 unique local
    if (b[0] == 0xfe && (b[1] & 0xc0) == 0x80) return false; // fe80::/10
    if (b[0] == 0xfe && (b[1] & 0xc0) == 0xc0) return false; // fec0::/10
    if (b[0] == 0xff) return false; // ff00::/8 multicast
    // Global unicast is 2000::/3; everything else is unassigned.
    return (b[0] & 0xe0) == 0x20;
  }

  static bool _publicV4(List<int> b) {
    final a = b[0], c = b[1];
    if (a == 0 || a == 10 || a == 127) return false;
    if (a == 100 && c >= 64 && c <= 127) return false; // CGNAT
    if (a == 169 && c == 254) return false;
    if (a == 172 && c >= 16 && c <= 31) return false;
    if (a == 192 && c == 0 && b[2] == 0) return false; // 192.0.0.0/24
    if (a == 192 && c == 168) return false;
    if (a == 198 && (c == 18 || c == 19)) return false;
    if (a >= 224) return false; // multicast, reserved, broadcast
    return true;
  }

  /// The real exchange: a fresh client per hop whose only route is the
  /// vetted address, with TLS checked against the host name.
  static Future<HopResponse> _ioHop(Uri url, InternetAddress pinned) async {
    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..autoUncompress = true
      ..userAgent = _userAgent
      ..connectionFactory = (uri, proxyHost, proxyPort) async {
        if (uri.host != url.host || proxyHost != null) {
          throw const SocketException('unexpected route');
        }
        final plain = await Socket.startConnect(pinned, 443);
        return ConnectionTask.fromSocket(
          plain.socket.then(
            (socket) => SecureSocket.secure(socket, host: url.host),
          ),
          plain.cancel,
        );
      };
    try {
      final request = await client.getUrl(url);
      request.followRedirects = false;
      request.persistentConnection = false;
      request.headers
        ..set(HttpHeaders.acceptHeader, 'text/html,application/xhtml+xml')
        ..set(HttpHeaders.acceptLanguageHeader, 'en-CA,en;q=0.8');
      final response = await request.close();
      return HopResponse(
        statusCode: response.statusCode,
        location: response.headers.value(HttpHeaders.locationHeader),
        contentType: response.headers.value(HttpHeaders.contentTypeHeader),
        body: response,
        close: () => client.close(force: true),
      );
    } on Object {
      client.close(force: true);
      rethrow;
    }
  }
}

class _Stop implements Exception {
  const _Stop(this.reason);

  final SourceFailure reason;
}
