import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/fake_board_repository.dart';
import 'package:lookout/data/repositories/fake_check_repository.dart';
import 'package:lookout/data/repositories/fake_watch_repository.dart';
import 'package:lookout/data/repositories/firestore_board_repository.dart';
import 'package:lookout/data/repositories/firestore_check_repository.dart';
import 'package:lookout/data/repositories/firestore_watch_repository.dart';

import 'repository_contract.dart';

/// One test body per interface, run against the in-memory fakes and the
/// Firestore repositories (on fake_cloud_firestore).
void main() {
  watchAndCheckContract('fake', () {
    final checks = FakeCheckRepository();
    final watches = FakeWatchRepository(checks: checks);
    return WatchHarness(
      watches: watches,
      checks: checks,
      seedChecks: (id, list) async {
        for (final c in list) {
          await checks.add(c);
        }
      },
    );
  }, now: DateTime.now);

  watchAndCheckContract('firestore', () {
    final firestore = FakeFirebaseFirestore();
    final checks = FirestoreCheckRepository(firestore: firestore, uid: 'u1');
    final watches = FirestoreWatchRepository(
      firestore: firestore,
      uid: 'u1',
      checks: checks,
    );
    return WatchHarness(
      watches: watches,
      checks: checks,
      seedChecks: (id, list) async {
        for (final c in list) {
          await firestore
              .collection('users/u1/watches/$id/checks')
              .doc(c.id)
              .set({
                'checkedAt': Timestamp.fromDate(c.checkedAt),
                if (c.value != null) 'value': c.value,
                if (c.inStock != null) 'inStock': c.inStock,
              });
        }
      },
    );
  }, now: DateTime.now);

  boardContract('fake', () {
    final data = FakeBoardData();
    return BoardHarness(
      as: (uid) => FakeBoardRepository(uid: uid, data: data),
      now: DateTime.now,
    );
  });

  boardContract('firestore', () {
    final firestore = FakeFirebaseFirestore();
    return BoardHarness(
      as: (uid) => FirestoreBoardRepository(firestore: firestore, uid: uid),
      now: DateTime.now,
    );
  }, rulesDecideMembership: true);
}
