import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/fake_check_repository.dart';
import 'package:lookout/data/repositories/firestore_check_repository.dart';
import 'package:lookout/domain/deal_score.dart';
import 'package:lookout/domain/models/check.dart';

void main() {
  test(
    'a 400-check watch reads at most the window plus two documents',
    () async {
      final now = DateTime.utc(2026, 11, 29, 12);
      final firestore = FakeFirebaseFirestore();
      final all = <Check>[
        for (var i = 0; i < 400; i++)
          Check(
            id: 'c$i',
            watchId: 'w',
            // One a day, oldest first; prices wobble around 100.
            checkedAt: now.subtract(Duration(days: 399 - i)),
            value: 100 + (i * 7 % 23).toDouble(),
            inStock: true,
          ),
      ];
      for (final c in all) {
        await firestore.collection('users/u/watches/w/checks').doc(c.id).set({
          'checkedAt': Timestamp.fromDate(c.checkedAt),
          'value': c.value,
          'inStock': true,
        });
      }
      final reads = <int>[];
      final repo = FirestoreCheckRepository(
        firestore: firestore,
        uid: 'u',
        onRead: reads.add,
      );
      final start = now.subtract(const Duration(days: 60));
      final got = await repo.scoreHistory('w', windowStart: start, below: 104);
      final windowSize = all.where((c) => !c.checkedAt.isBefore(start)).length;
      expect(
        reads.fold<int>(0, (a, b) => a + b),
        lessThanOrEqualTo(windowSize + 2),
      );
      expect(got.length, lessThan(windowSize + 3));

      final fake = FakeCheckRepository(checks: all);
      final expected = await fake.scoreHistory(
        'w',
        windowStart: start,
        below: 104,
      );
      expect(got.map((c) => c.id), expected.map((c) => c.id));
      final a = DealScore.from(got, now);
      final b = DealScore.from(expected, now);
      expect(a.isGoodDeal, b.isGoodDeal);
      expect(a.n, b.n);
      expect(a.belowMedianPct, b.belowMedianPct);
    },
  );

  test(
    'a list of 5 watches with 400 checks each reads a bounded set',
    () async {
      final now = DateTime.utc(2026, 11, 29, 12);
      final firestore = FakeFirebaseFirestore();
      for (var w = 0; w < 5; w++) {
        for (var i = 0; i < 400; i++) {
          await firestore
              .collection('users/u/watches/w$w/checks')
              .doc('c$i')
              .set({
                'checkedAt': Timestamp.fromDate(
                  now.subtract(Duration(days: 399 - i)),
                ),
                'value': 100 + (i * 7 % 23).toDouble(),
                'inStock': true,
              });
        }
      }
      final reads = <int>[];
      final repo = FirestoreCheckRepository(
        firestore: firestore,
        uid: 'u',
        onRead: reads.add,
      );
      for (var w = 0; w < 5; w++) {
        final inputs = await repo.dealScoreInputs('w$w', now: now);
        expect(inputs.length, lessThan(70));
      }
      // 61 checks per 60-day window (edge included) + 2 per watch: never the
      // 2000 documents of the whole history.
      expect(
        reads.fold<int>(0, (a, b) => a + b),
        lessThanOrEqualTo(5 * (61 + 2)),
      );
    },
  );
}
