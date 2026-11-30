import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lookout/data/repositories/fake_source_repository.dart';
import 'package:lookout/data/repositories/sample_boards.dart';
import 'package:lookout/data/repositories/source_providers.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/watch_draft.dart';
import 'package:lookout/ui/boards/board_copy.dart';
import 'package:lookout/ui/confirm_value/confirm_copy.dart';
import 'package:lookout/ui/confirm_value/widgets/confirm_value_screen.dart';
import 'package:lookout/ui/core/pending_draft.dart';

import '../../helpers/board_fakes.dart';

const _bid = SampleBoards.concertsId;

void main() {
  late BoardFakes fakes;

  const draft = WatchDraft(
    title: 'Comedy night',
    type: WatchType.tickets,
    sourceUrl: 'https://tickets.example/comedy',
    condition: Condition(kind: ConditionKind.onSale),
  );

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    String uid = 'me',
  }) async {
    final router = GoRouter(
      initialLocation: '/start',
      routes: [
        GoRoute(
          path: '/start',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () => context.push('/confirm?board=$_bid'),
              child: const Text('open'),
            ),
          ),
        ),
        GoRoute(
          path: '/boards/:id',
          builder: (context, state) =>
              Text('Board page ${state.pathParameters['id']}'),
        ),
        GoRoute(
          path: '/confirm',
          builder: (context, state) =>
              ConfirmValueScreen(boardId: state.uri.queryParameters['board']),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...fakes.overrides(as: uid == 'me' ? null : fakes.repo.asUser(uid)),
          sourceRepositoryProvider.overrideWithValue(
            FakeSourceRepository(latency: const Duration(milliseconds: 50)),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    container.read(pendingDraftProvider.notifier).set(draft);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return container;
  }

  setUp(() => fakes = BoardFakes());

  testWidgets('owner: Yes, add target adds one target and opens the board', (
    tester,
  ) async {
    final container = await pump(tester);
    expect(find.text(ConfirmCopy.addTarget), findsOneWidget);
    final save = find.byKey(ConfirmValueScreen.saveKey);
    // A double tap still adds one target.
    await tester.tap(save);
    await tester.tap(save, warnIfMissed: false);
    await tester.pumpAndSettle();

    final targets = fakes.repo.data.targets.where((t) => t.boardId == _bid);
    expect(targets.where((t) => t.title == 'Comedy night'), hasLength(1));
    expect(targets, hasLength(4));
    expect(find.text('Board page $_bid'), findsOneWidget);
    expect(container.read(pendingDraftProvider), isNull);
  });

  testWidgets('member: Confirm value refuses and offers only Back', (
    tester,
  ) async {
    await fakes.repo.asUser('u-m').joinWithCode('K7P-29Q', 'Mo');
    await pump(tester, uid: 'u-m');
    expect(find.text(BoardCopy.notAllowed), findsOneWidget);
    expect(find.byKey(ConfirmValueScreen.saveKey), findsNothing);
    expect(find.byKey(ConfirmValueScreen.retryKey), findsNothing);
    expect(
      fakes.repo.data.targets.where((t) => t.title == 'Comedy night'),
      isEmpty,
    );
  });
}
