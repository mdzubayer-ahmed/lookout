import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/services/ticketmaster_service.dart';

String fixture(String name) =>
    File('test/fixtures/ticketmaster/$name').readAsStringSync();

void main() {
  final key = 'ab12' * 3;
  late List<Uri> requests;

  TicketmasterService serviceFor(int status, [String body = '']) {
    requests = [];
    return TicketmasterService(
      fetch: (url) async {
        requests.add(url);
        return TmResponse(status, body);
      },
    );
  }

  test('takes the lowest priceRanges.min and onsale', () async {
    final r = await serviceFor(
      200,
      fixture('event_onsale.json'),
    ).event('Z7r9', key);
    r as TicketmasterEvent;
    expect(r.lowestPrice, 42.25);
    expect(r.onSale, isTrue);
  });

  test('offsale is not on sale', () async {
    final r = await serviceFor(
      200,
      fixture('event_offsale.json'),
    ).event('Z7r9', key);
    r as TicketmasterEvent;
    expect(r.onSale, isFalse);
    expect(r.lowestPrice, 55);
  });

  test('missing priceRanges gives no price', () async {
    final r = await serviceFor(
      200,
      fixture('event_no_price.json'),
    ).event('Z7r9', key);
    expect(r, isA<TicketmasterNoPrice>());
    expect(
      await serviceFor(200, 'not json').event('Z7r9', key),
      isA<TicketmasterNoPrice>(),
    );
  });

  test('401, 404 and 429 are told apart', () async {
    final bad = await serviceFor(401).event('Z7r9', key);
    expect((bad as TicketmasterFailed).problem, TicketmasterProblem.badKey);
    expect(
      await serviceFor(404).event('Z7r9', key),
      isA<TicketmasterNotFound>(),
    );
    final slow = await serviceFor(429).event('Z7r9', key);
    expect(
      (slow as TicketmasterFailed).problem,
      TicketmasterProblem.rateLimited,
    );
  });

  test('host is fixed, https, key URL-encoded', () async {
    await serviceFor(404).event('Z7r9', 'AB/CD&x=1 TESTKEY');
    final u = requests.single;
    expect(u.scheme, 'https');
    expect(u.host, 'app.ticketmaster.com');
    expect(u.path, '/discovery/v2/events/Z7r9.json');
    expect(u.queryParameters, {'apikey': 'AB/CD&x=1 TESTKEY'});
    expect(u.toString(), isNot(contains('AB/CD&x')));
  });

  test('a hostile event id never reaches the network', () async {
    final s = serviceFor(200, fixture('event_onsale.json'));
    expect(await s.event('../../evil?x=', key), isA<TicketmasterNotFound>());
    expect(requests, isEmpty);
  });

  test('errors and results never contain the key', () async {
    final logs = <String?>[];
    final old = debugPrint;
    debugPrint = (m, {wrapWidth}) => logs.add(m);
    addTearDown(() => debugPrint = old);
    final s = TicketmasterService(
      fetch: (url) async => throw SocketException('failed for $url'),
    );
    final r = await s.event('Z7r9', key);
    expect((r as TicketmasterFailed).problem, TicketmasterProblem.network);
    expect(r.toString(), isNot(contains(key)));
    expect(logs.join(), isNot(contains(key)));
  });

  group('real HTTP exchange (loopback)', () {
    late HttpServer server;
    late int hits;

    Future<Uri> serve(Future<void> Function(HttpRequest) handler) async {
      hits = 0;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((r) async {
        hits++;
        await handler(r);
      });
      return Uri.parse('http://127.0.0.1:${server.port}/x');
    }

    test('a redirect is not followed and gives no body', () async {
      final url = await serve((r) async {
        if (r.uri.path == '/x') {
          r.response
            ..statusCode = 302
            ..headers.set('location', '/y');
        }
        await r.response.close();
      });
      final res = await TicketmasterService.ioFetch(url, HttpClient());
      expect(res.statusCode, 302);
      expect(hits, 1);
      final svc = TicketmasterService(fetch: (_) async => res);
      expect(
        ((await svc.event('Z7r9', key)) as TicketmasterFailed).problem,
        TicketmasterProblem.network,
      );
    });

    test('a body over 512 KB is refused', () async {
      final url = await serve((r) async {
        r.response.add(List.filled(600 * 1024, 0x20));
        await r.response.close();
      });
      await expectLater(
        TicketmasterService.ioFetch(url, HttpClient()),
        throwsA(isA<FormatException>()),
      );
    });

    test('an endless error body is cut off, status kept', () async {
      final url = await serve((r) async {
        r.response.statusCode = 500;
        final chunk = List.filled(64 * 1024, 0x20);
        try {
          // Never ends on its own; only the client closing stops it.
          for (var i = 0; i < 100000; i++) {
            r.response.add(chunk);
            await r.response.flush();
          }
        } on Object {
          // The client hung up: expected.
        }
      });
      final res = await TicketmasterService.ioFetch(
        url,
        HttpClient(),
        timeout: const Duration(seconds: 5),
      );
      expect(res.statusCode, 500);
      expect(res.body, isEmpty);
    });

    test('a slow server is cut off at the timeout', () async {
      final url = await serve((r) async {});
      await expectLater(
        TicketmasterService.ioFetch(
          url,
          HttpClient(),
          timeout: const Duration(milliseconds: 100),
        ),
        throwsA(isA<TimeoutException>()),
      );
    });
  });
}
