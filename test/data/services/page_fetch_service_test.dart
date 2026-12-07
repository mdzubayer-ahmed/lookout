import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/services/page_fetch_service.dart';
import 'package:lookout/domain/models/source_read.dart';

InternetAddress ip(String s) => InternetAddress(s);

HopResponse html(
  String body, {
  int status = 200,
  String? location,
  String type = 'text/html; charset=utf-8',
  List<void Function()>? closed,
}) => HopResponse(
  statusCode: status,
  location: location,
  contentType: type,
  body: Stream.value(utf8.encode(body)),
  close: () => closed?.add(() {}),
);

/// A service whose DNS answers [dns] (host -> addresses) and whose server
/// answers [pages] (url -> response). Records every pinned address used.
class Harness {
  Harness({
    this.dns = const {},
    this.pages = const {},
    Duration timeout = const Duration(seconds: 10),
    int maxBytes = 2 * 1024 * 1024,
  }) {
    service = PageFetchService(
      resolve: (host) async {
        resolved.add(host);
        final a = dns[host];
        if (a == null) throw const SocketException('no such host');
        return a.map(ip).toList();
      },
      fetchHop: (url, pinned, _) async {
        pinnedUsed.add(pinned.address);
        final r = pages['$url'];
        if (r == null) throw const SocketException('refused');
        return r();
      },
      timeout: timeout,
      maxBytes: maxBytes,
    );
  }

  final Map<String, List<String>> dns;
  final Map<String, HopResponse Function()> pages;
  final resolved = <String>[];
  final pinnedUsed = <String>[];
  late final PageFetchService service;
}

void main() {
  group('isPublicAddress', () {
    bool pub(String s) => PageFetchService.isPublicAddress(ip(s));

    test('public addresses pass', () {
      for (final a in [
        '8.8.8.8',
        '1.1.1.1',
        '172.15.0.1',
        '172.32.0.1',
        '100.63.255.255',
        '100.128.0.1',
        '198.17.0.1',
        '198.20.0.1',
        '2606:4700:4700::1111',
        '2001:4860:4860::8888',
        '::ffff:8.8.8.8',
        '64:ff9b::808:808',
        '2002:0808:0808::1',
      ]) {
        expect(pub(a), isTrue, reason: a);
      }
    });

    test('IPv4 private, loopback, link-local, CGNAT, reserved', () {
      for (final a in [
        '0.0.0.0',
        '0.1.2.3',
        '10.0.0.1',
        '10.255.255.255',
        '100.64.0.1',
        '100.127.255.255',
        '127.0.0.1',
        '127.255.255.254',
        '169.254.169.254',
        '172.16.0.1',
        '172.31.255.255',
        '192.0.0.1',
        '192.168.1.1',
        '198.18.0.1',
        '198.19.255.255',
        '224.0.0.1',
        '239.255.255.255',
        '240.0.0.1',
        '255.255.255.255',
      ]) {
        expect(pub(a), isFalse, reason: a);
      }
    });

    test('IPv6 unspecified, loopback, ULA, link-local, multicast', () {
      for (final a in [
        '::',
        '::1',
        'fc00::1',
        'fd12:3456::1',
        'fe80::1',
        'febf::1',
        'ff02::1',
      ]) {
        expect(pub(a), isFalse, reason: a);
      }
    });

    test('IPv4-mapped, NAT64 and 6to4 forms unwrap to the IPv4 rules', () {
      for (final a in [
        '::ffff:127.0.0.1',
        '::ffff:10.0.0.1',
        '::ffff:169.254.169.254',
        '::ffff:100.64.0.1',
        '64:ff9b::7f00:1',
        '64:ff9b::a00:1',
        '2002:7f00:0001::1',
        '2002:c0a8:0101::1',
        '2002:a9fe:a9fe::1',
        '::7f00:1',
      ]) {
        expect(pub(a), isFalse, reason: a);
      }
    });
  });

  group('fetch policy', () {
    const ok = '<html>hello</html>';

    test('https page is returned and the connection is pinned', () async {
      final h = Harness(
        dns: {
          'shop.example': ['93.184.216.34'],
        },
        pages: {'https://shop.example/p': () => html(ok)},
      );
      final r = await h.service.fetch(Uri.parse('https://shop.example/p'));
      expect(r, isA<FetchOk>());
      expect((r as FetchOk).body, ok);
      expect(h.pinnedUsed, ['93.184.216.34']);
    });

    test('http, ftp, file and empty host are refused before any I/O', () async {
      final h = Harness();
      for (final u in [
        'http://shop.example/p',
        'ftp://shop.example/p',
        'file:///etc/passwd',
        'https:///x',
      ]) {
        final r = await h.service.fetch(Uri.parse(u));
        expect((r as FetchFailure).reason, SourceFailure.notHttps, reason: u);
      }
      expect(h.resolved, isEmpty);
      expect(h.pinnedUsed, isEmpty);
    });

    test('user info and non-443 ports are blocked', () async {
      final h = Harness(
        dns: {
          'shop.example': ['93.184.216.34'],
        },
      );
      for (final u in [
        'https://user:pw@shop.example/',
        'https://shop.example:8443/',
      ]) {
        final r = await h.service.fetch(Uri.parse(u));
        expect(
          (r as FetchFailure).reason,
          SourceFailure.blockedAddress,
          reason: u,
        );
      }
      expect(h.pinnedUsed, isEmpty);
    });

    test('each blocked resolved address is refused, no request sent', () async {
      for (final a in [
        '127.0.0.1',
        '10.0.0.1',
        '172.16.5.5',
        '192.168.0.10',
        '169.254.169.254',
        '224.0.0.1',
        '::1',
        'fc00::1',
        '100.64.1.1',
        '::ffff:127.0.0.1',
        'fe80::1',
        '0.0.0.0',
      ]) {
        final h = Harness(
          dns: {
            'evil.example': [a],
          },
        );
        final r = await h.service.fetch(Uri.parse('https://evil.example/'));
        expect(
          (r as FetchFailure).reason,
          SourceFailure.blockedAddress,
          reason: a,
        );
        expect(h.pinnedUsed, isEmpty, reason: a);
      }
    });

    test('one private address among public ones blocks the host', () async {
      final h = Harness(
        dns: {
          'mixed.example': ['93.184.216.34', '10.0.0.1'],
        },
      );
      final r = await h.service.fetch(Uri.parse('https://mixed.example/'));
      expect((r as FetchFailure).reason, SourceFailure.blockedAddress);
    });

    test('IP-literal hosts get the same check, without DNS', () async {
      final h = Harness();
      for (final u in [
        'https://127.0.0.1/',
        'https://[::1]/',
        'https://[::ffff:7f00:1]/',
        'https://169.254.169.254/latest/meta-data',
      ]) {
        final r = await h.service.fetch(Uri.parse(u));
        expect(
          (r as FetchFailure).reason,
          SourceFailure.blockedAddress,
          reason: u,
        );
      }
      expect(h.resolved, isEmpty);
    });

    test('dns failure and empty answer are typed', () async {
      final h = Harness(dns: {'empty.example': []});
      expect(
        ((await h.service.fetch(
          Uri.parse('https://nx.example/'),
        )) as FetchFailure).reason,
        SourceFailure.dns,
      );
      expect(
        ((await h.service.fetch(
          Uri.parse('https://empty.example/'),
        )) as FetchFailure).reason,
        SourceFailure.dns,
      );
    });

    test('three redirects are followed; each hop is resolved again', () async {
      final h = Harness(
        dns: {
          'a.example': ['93.184.216.34'],
          'b.example': ['93.184.216.35'],
        },
        pages: {
          'https://a.example/1': () =>
              html('', status: 301, location: 'https://b.example/2'),
          'https://b.example/2': () => html('', status: 302, location: '/3'),
          'https://b.example/3': () =>
              html('', status: 307, location: 'https://a.example/4'),
          'https://a.example/4': () => html(ok),
        },
      );
      final r = await h.service.fetch(Uri.parse('https://a.example/1'));
      expect((r as FetchOk).finalUrl, Uri.parse('https://a.example/4'));
      expect(h.pinnedUsed, [
        '93.184.216.34',
        '93.184.216.35',
        '93.184.216.35',
        '93.184.216.34',
      ]);
    });

    test('a fourth redirect is refused', () async {
      final h = Harness(
        dns: {
          'a.example': ['93.184.216.34'],
        },
        pages: {
          for (var i = 1; i <= 5; i++)
            'https://a.example/$i': () =>
                html('', status: 302, location: '/${i + 1}'),
        },
      );
      final r = await h.service.fetch(Uri.parse('https://a.example/1'));
      expect((r as FetchFailure).reason, SourceFailure.tooManyRedirects);
      expect(h.pinnedUsed.length, 4);
    });

    test('redirect to a private address is refused before it is fetched', () {
      final h = Harness(
        dns: {
          'a.example': ['93.184.216.34'],
          'intranet.example': ['10.1.1.1'],
        },
        pages: {
          'https://a.example/': () =>
              html('', status: 302, location: 'https://intranet.example/'),
        },
      );
      return h.service.fetch(Uri.parse('https://a.example/')).then((r) {
        expect((r as FetchFailure).reason, SourceFailure.blockedAddress);
        expect(h.pinnedUsed, ['93.184.216.34']);
      });
    });

    test('redirect to http or to a loopback literal is refused', () async {
      for (final to in ['http://a.example/x', 'https://127.0.0.1/x']) {
        final h = Harness(
          dns: {
            'a.example': ['93.184.216.34'],
          },
          pages: {
            'https://a.example/': () => html('', status: 302, location: to),
          },
        );
        final r = await h.service.fetch(Uri.parse('https://a.example/'));
        expect(r, isA<FetchFailure>(), reason: to);
        expect(h.pinnedUsed.length, 1, reason: to);
      }
    });

    test('redirect without Location and error statuses are typed', () async {
      final h = Harness(
        dns: {
          'a.example': ['93.184.216.34'],
        },
        pages: {
          'https://a.example/r': () => html('', status: 302),
          'https://a.example/404': () => html('', status: 404),
          'https://a.example/500': () => html('', status: 500),
        },
      );
      for (final p in ['r', '404', '500']) {
        final r = await h.service.fetch(Uri.parse('https://a.example/$p'));
        expect((r as FetchFailure).reason, SourceFailure.httpStatus);
      }
    });

    test('non-HTML content types are refused', () async {
      final h = Harness(
        dns: {
          'a.example': ['93.184.216.34'],
        },
        pages: {
          'https://a.example/pdf': () => html('x', type: 'application/pdf'),
          'https://a.example/xh': () => html(ok, type: 'application/xhtml+xml'),
        },
      );
      expect(
        ((await h.service.fetch(
          Uri.parse('https://a.example/pdf'),
        )) as FetchFailure).reason,
        SourceFailure.notHtml,
      );
      expect(
        await h.service.fetch(Uri.parse('https://a.example/xh')),
        isA<FetchOk>(),
      );
    });

    test('exactly the cap passes; a longer page is cut at the cap', () async {
      HopResponse sized(int n, List<void Function()> closed) => HopResponse(
        statusCode: 200,
        contentType: 'text/html',
        body: Stream.fromIterable([
          List.filled(n ~/ 2, 0x61),
          List.filled(n - n ~/ 2, 0x61),
        ]),
        close: () => closed.add(() {}),
      );
      final closed = <void Function()>[];
      final h = Harness(
        dns: {
          'a.example': ['93.184.216.34'],
        },
        pages: {
          'https://a.example/at': () => sized(2 * 1024 * 1024, closed),
          'https://a.example/over': () => sized(2 * 1024 * 1024 + 1, closed),
        },
      );
      expect(
        await h.service.fetch(Uri.parse('https://a.example/at')),
        isA<FetchOk>(),
      );
      final r = await h.service.fetch(Uri.parse('https://a.example/over'));
      expect((r as FetchOk).body.length, 2 * 1024 * 1024);
      expect(closed, isNotEmpty);
    });

    test('the cap is enforced while streaming, not after', () async {
      var pulled = 0;
      Stream<List<int>> endless() async* {
        while (true) {
          pulled++;
          yield List.filled(1024, 0x61);
        }
      }

      final h = Harness(
        dns: {
          'a.example': ['93.184.216.34'],
        },
        pages: {
          'https://a.example/': () => HopResponse(
            statusCode: 200,
            contentType: 'text/html',
            body: endless(),
            close: () {},
          ),
        },
        maxBytes: 10 * 1024,
      );
      final r = await h.service.fetch(Uri.parse('https://a.example/'));
      expect((r as FetchOk).body.length, 10 * 1024);
      expect(pulled, lessThan(20));
    });

    test('a server that never answers times out and is closed', () async {
      final closed = <void Function()>[];
      // Body that never completes.
      final never = StreamController<List<int>>();
      final slow = Harness(
        dns: {
          'a.example': ['93.184.216.34'],
        },
        pages: {
          'https://a.example/': () => HopResponse(
            statusCode: 200,
            contentType: 'text/html',
            body: never.stream,
            close: () => closed.add(() {}),
          ),
        },
        timeout: const Duration(milliseconds: 50),
      );
      final r = await slow.service.fetch(Uri.parse('https://a.example/'));
      expect((r as FetchFailure).reason, SourceFailure.timeout);
      expect(closed, isNotEmpty);
      await never.close();
    });

    test('a slow DNS answer counts against the same deadline', () async {
      final service = PageFetchService(
        resolve: (_) => Completer<List<InternetAddress>>().future,
        timeout: const Duration(milliseconds: 50),
      );
      final r = await service.fetch(Uri.parse('https://a.example/'));
      expect((r as FetchFailure).reason, SourceFailure.timeout);
    });

    test('transport errors become network, never thrown', () async {
      final h = Harness(
        dns: {
          'a.example': ['93.184.216.34'],
        },
      );
      final r = await h.service.fetch(Uri.parse('https://a.example/none'));
      expect((r as FetchFailure).reason, SourceFailure.network);
    });

    test('malformed bytes decode without throwing', () async {
      final h = Harness(
        dns: {
          'a.example': ['93.184.216.34'],
        },
        pages: {
          'https://a.example/': () => HopResponse(
            statusCode: 200,
            contentType: 'text/html',
            body: Stream.value([0xff, 0xfe, 0x41]),
            close: () {},
          ),
        },
      );
      expect(
        await h.service.fetch(Uri.parse('https://a.example/')),
        isA<FetchOk>(),
      );
    });
  });

  group('cancellation, size and charset', () {
    HopResponse bytesOf(
      List<int> b, {
      String type = 'text/html',
      int? length,
      void Function()? onClose,
    }) => HopResponse(
      statusCode: 200,
      contentType: type,
      contentLength: length,
      body: Stream.value(b),
      close: onClose ?? () {},
    );

    PageFetchService serviceWith(
      HopFetcher hop, {
      Duration timeout = const Duration(seconds: 10),
      int maxBytes = 2 * 1024 * 1024,
    }) => PageFetchService(
      resolve: (_) async => [ip('93.184.216.34')],
      fetchHop: hop,
      timeout: timeout,
      maxBytes: maxBytes,
    );

    test(
      'a hop that never completes is cancelled on timeout (SEC-4)',
      () async {
        var closed = 0;
        final s = serviceWith((url, pinned, onCancel) {
          onCancel(() => closed++);
          return Completer<HopResponse>().future;
        }, timeout: const Duration(milliseconds: 30));
        final r = await s.fetch(Uri.parse('https://a.example/'));
        expect((r as FetchFailure).reason, SourceFailure.timeout);
        expect(closed, 1);
      },
    );

    test('a hop answering after the timeout is closed, body unread', () async {
      var closed = false;
      var pulled = false;
      final late = Completer<HopResponse>();
      final s = serviceWith(
        (url, pinned, onCancel) => late.future,
        timeout: const Duration(milliseconds: 20),
      );
      final r = await s.fetch(Uri.parse('https://a.example/'));
      expect(r, isA<FetchFailure>());
      late.complete(
        HopResponse(
          statusCode: 200,
          contentType: 'text/html',
          body: (StreamController<List<int>>(onListen: () => pulled = true))
              .stream,
          close: () => closed = true,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(closed, isTrue);
      expect(pulled, isFalse);
    });

    test(
      'a declared Content-Length over the cap reads only up to the cap',
      () async {
        var pulled = 0;
        Stream<List<int>> chunks() async* {
          for (var i = 0; i < 5; i++) {
            pulled++;
            yield List.filled(400, 0x61);
          }
        }

        final s = serviceWith((url, pinned, onCancel) async {
          return HopResponse(
            statusCode: 200,
            contentType: 'text/html',
            contentLength: 2000,
            body: chunks(),
            close: () {},
          );
        }, maxBytes: 1000);
        final r = await s.fetch(Uri.parse('https://a.example/'));
        expect((r as FetchOk).body.length, 1000);
        expect(pulled, 3);
      },
    );

    test('charset: windows-1252, latin1 and utf-8 default (B20)', () async {
      Future<String> body(List<int> b, String type) async {
        final s = serviceWith(
          (url, pinned, onCancel) async => bytesOf(b, type: type),
        );
        return ((await s.fetch(
          Uri.parse('https://a.example/'),
        )) as FetchOk).body;
      }

      expect(
        await body([0x80, 0x93, 0x94], 'text/html; charset=windows-1252'),
        '€“”',
      );
      expect(await body([0xE9], 'text/html; charset="ISO-8859-1"'), 'é');
      expect(await body([0xC3, 0xA9], 'text/html'), 'é');
      expect(await body([0xC3, 0xA9], 'text/html; charset=utf-8'), 'é');
      expect(await body([0xFF, 0x41], 'text/html; charset=bogus'), '�A');
    });

    test('documentation ranges are not public (SEC-6)', () {
      for (final a in [
        '192.0.2.1',
        '198.51.100.7',
        '203.0.113.200',
        '192.88.99.1',
        '2001:db8::1',
        '2001:db8:ffff::1',
        '3fff::1',
        '3fff:0fff::1',
        '::ffff:192.0.2.1',
      ]) {
        expect(PageFetchService.isPublicAddress(ip(a)), isFalse, reason: a);
      }
      for (final a in [
        '192.0.3.1',
        '198.51.101.1',
        '203.0.114.1',
        '2001:db9::1',
      ]) {
        expect(PageFetchService.isPublicAddress(ip(a)), isTrue, reason: a);
      }
    });
  });
}
