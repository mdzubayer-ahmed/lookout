import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/join_code.dart';
import 'package:lookout/domain/models/board_check.dart';

void main() {
  group('JoinCode', () {
    test('generate always makes a valid XXX-XXX code', () {
      final random = Random(7);
      for (var i = 0; i < 200; i++) {
        expect(JoinCode.isValid(JoinCode.generate(random)), isTrue);
      }
    });

    test('alphabet has no I, L, O, 0 or 1', () {
      for (final c in 'ILO01'.split('')) {
        expect(JoinCode.alphabet.contains(c), isFalse);
      }
      expect(JoinCode.alphabet.length, 31);
    });

    test('normalize upper-cases and inserts the dash', () {
      expect(JoinCode.normalize('k7p29q'), 'K7P-29Q');
      expect(JoinCode.normalize(' k7p-29q '), 'K7P-29Q');
    });

    test('normalize rejects bad length and characters', () {
      expect(JoinCode.normalize('K7P29'), isNull);
      expect(JoinCode.normalize('K7P-29Q1'), isNull);
      expect(JoinCode.normalize('K7P-29I'), isNull);
      expect(JoinCode.normalize('K7P-290'), isNull);
      expect(JoinCode.normalize(''), isNull);
    });

    test('format adds the dash while typing and drops bad characters', () {
      expect(JoinCode.format('k7'), 'K7');
      expect(JoinCode.format('k7p2'), 'K7P-2');
      expect(JoinCode.format('K7P-29Qxyz'), 'K7P-29Q');
      expect(JoinCode.format('lo1'), '');
    });
  });

  group('BoardCheck id', () {
    test('is uid_yyyy-MM-dd of the UTC date', () {
      expect(
        BoardCheck.idFor('u1', DateTime.utc(2026, 12, 2, 10)),
        'u1_2026-12-02',
      );
    });

    test('23:59 in St. John\'s (UTC-3:30) is already the next UTC day', () {
      // 23:59 NST on Dec 1 is 03:29 UTC on Dec 2.
      final at = DateTime.utc(
        2026,
        12,
        1,
        23,
        59,
      ).add(const Duration(hours: 3, minutes: 30));
      expect(BoardCheck.idFor('u1', at), 'u1_2026-12-02');
      expect(BoardCheck.dayKey(DateTime.utc(2026, 1, 5)), '2026-01-05');
    });
  });

  group('JoinCode in pasted text', () {
    const pasted =
        'Join my Lookout board "Concerts in St. John\'s" with code K7P-29Q.';

    test('format takes the code out of the shared invite text', () {
      expect(JoinCode.format(pasted), 'K7P-29Q');
    });

    test('normalize takes the last XXX-XXX token', () {
      expect(JoinCode.normalize(pasted), 'K7P-29Q');
      expect(
        JoinCode.normalize(
          'Join my Lookout board "Ski-Swap" with code R9D-3FB.',
        ),
        'R9D-3FB',
      );
    });

    test('typing behaviour is unchanged', () {
      expect(JoinCode.format('K7P-29Qxyz'), 'K7P-29Q');
      expect(JoinCode.format('k7p2'), 'K7P-2');
      expect(JoinCode.normalize('K7P-29Q1'), isNull);
    });
  });
}
