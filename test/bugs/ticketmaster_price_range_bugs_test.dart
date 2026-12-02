import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/services/ticketmaster_service.dart';

void main() {
  // BUG: B56. TicketmasterService._parse (ticketmaster_service.dart:102)
  // keeps any `priceRanges.min >= 0` with no upper bound, so a free event or
  // a placeholder range (`"min": 0.0`), or a range of 100000+, becomes a
  // reading. Every other source drops amounts outside (0, 100000)
  // (PriceText.toCents), and firestore.rules isNum() refuses them on
  // checks/{cid}.value and watches.lastValue. On Firebase the daily check of
  // that watch is denied every day (CheckFailed, "Last check" never moves);
  // on the fake backend a $0.00 check is saved (and is the latest value a
  // belowTarget alert compares with the target). Expected: an out-of-range min is ignored (the lowest
  // in-range min is used, or TicketmasterNoPrice when none is left).
  TicketmasterService serviceFor(String body) =>
      TicketmasterService(fetch: (_) async => TmResponse(200, body));

  const onsale = '"dates":{"status":{"code":"onsale"}}';

  test('B56 a 0 or 100000+ priceRanges.min is not a reading', () async {
    final key = 'ab12' * 3;
    final zeroOnly = await serviceFor(
      '{"priceRanges":[{"type":"standard","currency":"CAD","min":0.0,'
      '"max":0.0}],$onsale}',
    ).event('Z7r9', key);
    expect(zeroOnly, isA<TicketmasterNoPrice>());

    final zeroAndReal = await serviceFor(
      '{"priceRanges":[{"min":0.0,"max":0.0},{"min":45.5,"max":120}],'
      '$onsale}',
    ).event('Z7r9', key);
    expect(zeroAndReal, isA<TicketmasterEvent>());
    expect((zeroAndReal as TicketmasterEvent).lowestPrice, 45.5);

    final huge = await serviceFor(
      '{"priceRanges":[{"min":250000,"max":250000}],$onsale}',
    ).event('Z7r9', key);
    expect(huge, isA<TicketmasterNoPrice>());
  }, skip: 'B56 open');
}
