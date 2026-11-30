import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/source_repository.dart';
import 'package:lookout/data/repositories/ticketmaster_source_repository.dart';
import 'package:lookout/data/services/ticketmaster_service.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/source_read.dart';
import 'package:lookout/domain/models/watch.dart';

class _Inner implements SourceRepository {
  int reads = 0;
  @override
  Future<SourceResult> candidates(String url, WatchType type) async =>
      const CandidatesFailed(SourceFailure.noCandidates);
  @override
  Future<SourceRead> read(Watch watch) async {
    reads++;
    return const ValueRead(value: 99);
  }
}

Watch watch(String url, {WatchType type = WatchType.tickets}) => Watch(
  id: 'w',
  type: type,
  title: 't',
  sourceUrl: url,
  sourceKind: SourceKind.ticketmaster,
  locator: const Locator(path: 'x'),
  condition: const Condition(kind: ConditionKind.onSale),
  status: WatchStatus.active,
  createdAt: DateTime.utc(2026, 11, 1),
);

void main() {
  const url = 'https://www.ticketmaster.ca/sample-concert/event/Z7r9jZ1A7abcd';
  late _Inner inner;
  late FakeSettingsRepository settings;
  late int status;
  late String body;
  late List<Uri> calls;
  late TicketmasterSourceRepository repo;

  setUp(() async {
    inner = _Inner();
    settings = FakeSettingsRepository();
    status = 200;
    body =
        '{"dates":{"status":{"code":"onsale"}},"priceRanges":[{"min":61.5}]}';
    calls = [];
    repo = TicketmasterSourceRepository(
      inner: inner,
      settings: settings,
      service: TicketmasterService(
        fetch: (u) async {
          calls.add(u);
          return TmResponse(status, body);
        },
      ),
    );
    await settings.setTicketmasterKey('ab12' * 3);
  });

  test('event id comes only from ticketmaster /event/<id> links', () {
    expect(TicketmasterSourceRepository.eventId(url), 'Z7r9jZ1A7abcd');
    expect(
      TicketmasterSourceRepository.eventId(
        'https://www.ticketmaster.com/e/event/ABC',
      ),
      'ABC',
    );
    expect(
      TicketmasterSourceRepository.eventId(
        'https://evilticketmaster.ca/event/ABC',
      ),
      isNull,
    );
    expect(
      TicketmasterSourceRepository.eventId(
        'https://www.ticketmaster.ca/venue/12',
      ),
      isNull,
    );
    expect(
      TicketmasterSourceRepository.eventId(
        'http://www.ticketmaster.ca/event/ABC',
      ),
      isNull,
    );
  });

  test('tickets watch with a key reads the API value', () async {
    final r = await repo.read(watch(url)) as ValueRead;
    expect(r.value, 61.5);
    expect(r.inStock, isTrue);
    expect(inner.reads, 0);
  });

  test('no key, other link or other type uses the page engine', () async {
    await settings.clearTicketmasterKey();
    await repo.read(watch(url));
    await settings.setTicketmasterKey('ab12' * 3);
    await repo.read(watch('https://shop.example.com/event/ABC'));
    await repo.read(watch(url, type: WatchType.price));
    expect(inner.reads, 3);
    expect(calls, isEmpty);
  });

  test('a 404 falls back to the page engine', () async {
    status = 404;
    final r = await repo.read(watch(url)) as ValueRead;
    expect(r.value, 99);
    expect(inner.reads, 1);
  });

  test('401, 429 and a missing price are lost values', () async {
    status = 401;
    expect(await repo.read(watch(url)), isA<ValueLost>());
    status = 429;
    expect(await repo.read(watch(url)), isA<ValueLost>());
    status = 200;
    body = '{"dates":{"status":{"code":"onsale"}}}';
    final r = await repo.read(watch(url)) as ValueLost;
    expect(r.reason, SourceFailure.locatorMissed);
    expect(inner.reads, 0);
  });
}
