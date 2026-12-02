// Not a bug (S24 hunt, passes on 485b253): a regression guard. After Ana
// signs out and Bo signs in, Watches never shows Ana's cards while Bo's first
// watch list snapshot is still pending. In the real widget tree the Watches
// screen is still listening when the uid goes null, so watchListProvider
// rebuilds to the signed-out empty list before Bo's screen subscribes.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/app.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_check_repository.dart';
import 'package:lookout/data/repositories/fake_watch_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/data/repositories/sample_data.dart';
import 'package:lookout/domain/models/watch.dart';
import 'package:lookout/ui/watches/widgets/watch_card.dart';

import '../helpers/watch_fakes.dart';

/// Bo's list: like a Firestore query whose first snapshot is still on its
/// way from the server.
class _FirstSnapshotPending extends FakeWatchRepository {
  _FirstSnapshotPending() : super(checks: FakeCheckRepository());
  final gate = Completer<void>();
  @override
  Stream<List<Watch>> watchAll() async* {
    await gate.future;
    yield* super.watchAll();
  }
}

void main() {
  testWidgets('Bo never sees Ana\'s watch cards after an account switch', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      accounts: {'bo@mun.ca': 'secret1'},
      signedInEmail: 'ana@mun.ca',
    );
    final anaUid = auth.currentUser!.uid;
    final data = SampleData(testNow);
    final anaWatches = [
      data.watches.first.copyWith(title: "Ana's private watch"),
    ];
    final bo = _FirstSnapshotPending();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          clockProvider.overrideWithValue(() => testNow),
          watchRepositoryProvider.overrideWith((ref) {
            final uid = ref.watch(currentUidProvider);
            final checks = ref.watch(checkRepositoryProvider);
            if (uid == null) return FakeWatchRepository(checks: checks);
            if (uid == anaUid) {
              return FakeWatchRepository(
                checks: checks,
                watches: anaWatches,
                clock: () => testNow,
              );
            }
            return bo;
          }),
        ],
        child: const LookoutApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text("Ana's private watch"), findsOneWidget);

    await auth.signOut();
    await tester.pumpAndSettle();
    expect(find.byType(WatchCard), findsNothing, reason: 'Sign in shown');

    await auth.signIn('bo@mun.ca', 'secret1');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text("Ana's private watch"), findsNothing);
    expect(find.byType(WatchCard), findsNothing);
  });
}
