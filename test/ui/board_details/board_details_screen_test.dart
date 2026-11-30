import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/app.dart';
import 'package:lookout/data/repositories/board_providers.dart';
import 'package:lookout/data/repositories/fake_board_repository.dart';
import 'package:lookout/routing/router.dart';
import 'package:lookout/ui/board_details/widgets/board_details_screen.dart';
import 'package:lookout/ui/boards/board_copy.dart';
import 'package:lookout/ui/new_watch/widgets/new_watch_screen.dart';

import '../../helpers/board_fakes.dart';

void main() {
  late BoardFakes fakes;
  late ProviderContainer container;

  /// Opens /boards/b-concerts as [repo]'s user (the owner by default).
  Future<void> openConcerts(
    WidgetTester tester, {
    FakeBoardRepository? as,
    List<Override> extra = const [],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...fakes.overrides(as: as),
          ...extra,
        ],
        child: const LookoutApp(),
      ),
    );
    await tester.pumpAndSettle();
    container = ProviderScope.containerOf(
      tester.element(find.byType(LookoutApp)),
    );
    container.read(routerProvider).go('/boards/b-concerts');
    await tester.pumpAndSettle();
  }

  Future<FakeBoardRepository> member() async {
    final repo = fakes.repo.asUser('u-new');
    await repo.joinWithCode('K7P-29Q', 'Sam');
    return repo;
  }

  setUp(() => fakes = BoardFakes());

  testWidgets('owner sees wireframe 8', (tester) async {
    await openConcerts(tester);

    expect(find.byType(BoardDetailsScreen), findsOneWidget);
    expect(find.text("Concerts in St. John's"), findsOneWidget);
    expect(find.text('Join code: K7P-29Q'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Targets'), findsOneWidget);
    expect(find.text("Jazz night, Mary Brown's Ctr"), findsOneWidget);
    expect(find.text(r'From $79 · seen by 3 today'), findsOneWidget);
    expect(find.text('Comedy show, Arts & Culture'), findsOneWidget);
    expect(find.text('Not on sale yet · seen by 2'), findsOneWidget);
    expect(find.text('Members (8)'), findsOneWidget);
    expect(find.text(BoardCopy.ownerNote), findsOneWidget);
    expect(find.text('+ Add target'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        r"Jazz night, Mary Brown's Ctr, From $79, seen by 3 today. Opens shared history.",
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Join code K, 7, P, 2, 9, Q'), findsOneWidget);
  });

  testWidgets('Share hands over the exact text and says it was copied', (
    tester,
  ) async {
    await openConcerts(tester);
    await tester.tap(find.byKey(BoardDetailsScreen.shareKey));
    await tester.pumpAndSettle();
    expect(fakes.share.shared, [
      'Join my Lookout board "Concerts in St. John\'s" with code K7P-29Q.',
    ]);
    expect(find.text(BoardCopy.shareCopied), findsOneWidget);
  });

  testWidgets('a value that cannot be read is announced in a snack bar', (
    tester,
  ) async {
    await openConcerts(
      tester,
      extra: [
        boardValueReaderProvider.overrideWithValue(
          (t, checks) async => throw const BoardValueLost(),
        ),
      ],
    );
    await tester.tap(find.text("Jazz night, Mary Brown's Ctr"));
    await tester.pumpAndSettle();
    final add = find.widgetWithText(FilledButton, 'Add my check');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text(BoardCopy.couldNotRead), findsOneWidget);
    // Announced: the text sits in a live region.
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.liveRegion == true,
        ),
      ),
      findsWidgets,
    );
  });

  testWidgets('a member does not see + Add target', (tester) async {
    await openConcerts(tester, as: await member());
    expect(find.byType(BoardDetailsScreen), findsOneWidget);
    expect(find.byKey(BoardDetailsScreen.addTargetKey), findsNothing);
  });

  testWidgets('+ Add target opens New watch for this board', (tester) async {
    await openConcerts(tester);
    await tester.tap(find.byKey(BoardDetailsScreen.addTargetKey));
    await tester.pumpAndSettle();
    expect(find.byType(NewWatchScreen), findsOneWidget);
    expect(
      tester.widget<NewWatchScreen>(find.byType(NewWatchScreen)).boardId,
      'b-concerts',
    );
  });

  testWidgets('owner: shared history sheet with delete and Remove target', (
    tester,
  ) async {
    await openConcerts(tester);
    await tester.tap(find.text("Jazz night, Mary Brown's Ctr"));
    await tester.pumpAndSettle();

    expect(find.text('Shared history'), findsOneWidget);
    expect(find.text('Maya'), findsWidgets);
    expect(find.text('not on sale'), findsWidgets);
    expect(find.byTooltip('Delete check by Maya'), findsWidgets);
    expect(find.text('Remove target'), findsOneWidget);

    // Add my check: once, then "Checked today".
    final add = find.widgetWithText(FilledButton, 'Add my check');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    final done = find.widgetWithText(FilledButton, 'Checked today');
    expect(done, findsOneWidget);
    expect(tester.widget<FilledButton>(done).onPressed, isNull);
    expect(find.text('Ana'), findsOneWidget);

    // Remove target asks first, then removes it from the board.
    await tester.ensureVisible(find.text('Remove target'));
    await tester.tap(find.text('Remove target'));
    await tester.pumpAndSettle();
    expect(find.text(BoardCopy.removeTargetConfirm), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(find.text("Jazz night, Mary Brown's Ctr"), findsNothing);
    expect(find.text('Comedy show, Arts & Culture'), findsOneWidget);
  });

  testWidgets('owner: Members sheet removes a member after confirming', (
    tester,
  ) async {
    await openConcerts(tester);
    await tester.tap(find.text('Members (8)'));
    await tester.pumpAndSettle();

    expect(find.text('Owner'), findsOneWidget);
    expect(find.text('Leave board'), findsNothing);
    expect(find.widgetWithText(TextButton, 'Remove'), findsNWidgets(7));
    await tester.tap(find.widgetWithText(TextButton, 'Remove').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('from this board?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, 'Remove'), findsNWidgets(7));
  });

  testWidgets('a member who joined with K7P-29Q sees no owner actions', (
    tester,
  ) async {
    await openConcerts(tester, as: await member());

    expect(find.text('Join code: K7P-29Q'), findsOneWidget);
    expect(find.text('Members (9)'), findsOneWidget);
    expect(find.text(BoardCopy.ownerNote), findsNothing);
    expect(find.text('+ Add target'), findsNothing);

    await tester.tap(find.text("Jazz night, Mary Brown's Ctr"));
    await tester.pumpAndSettle();
    expect(find.text('Add my check'), findsOneWidget);
    expect(find.text('Remove target'), findsNothing);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    await tester.tapAt(const Offset(10, 10)); // close the sheet
    await tester.pumpAndSettle();

    await tester.tap(find.text('Members (9)'));
    await tester.pumpAndSettle();
    expect(find.text('Leave board'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Remove'), findsNothing);
  });

  testWidgets('a member leaves and lands on Boards', (tester) async {
    await openConcerts(tester, as: await member());
    await tester.tap(find.text('Members (9)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave board'));
    await tester.pumpAndSettle();
    expect(find.text(BoardCopy.leaveConfirm), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Leave board'));
    await tester.pumpAndSettle();
    expect(find.text(BoardCopy.empty), findsOneWidget);
  });

  testWidgets('a stranger sees the not-a-member state and can go back', (
    tester,
  ) async {
    await openConcerts(tester, as: fakes.repo.asUser('stranger'));
    expect(find.text('You are not a member of this board.'), findsOneWidget);
    await tester.tap(find.text('Back to Boards'));
    await tester.pumpAndSettle();
    expect(find.text('Join with code'), findsOneWidget);
  });

  testWidgets('a board with no targets says so, owner vs member', (
    tester,
  ) async {
    final repo = fakes.repo;
    final board = await repo.createBoard('Bikes', 'Ana');
    await tester.pumpWidget(
      ProviderScope(overrides: fakes.overrides(), child: const LookoutApp()),
    );
    await tester.pumpAndSettle();
    ProviderScope.containerOf(tester.element(find.byType(LookoutApp)))
        .read(routerProvider)
        .go('/boards/${board.id}');
    await tester.pumpAndSettle();
    expect(find.text(BoardCopy.noTargetsOwner), findsOneWidget);
    expect(find.text('Join code: ${board.joinCode}'), findsOneWidget);
  });

  testWidgets('member sees the member empty text', (tester) async {
    final owner = fakes.repo.asUser('u-owner2');
    final board = await owner.createBoard('Bikes', 'Sam');
    final me = fakes.repo;
    await me.joinWithCode(board.joinCode, 'Ana');
    await tester.pumpWidget(
      ProviderScope(overrides: fakes.overrides(), child: const LookoutApp()),
    );
    await tester.pumpAndSettle();
    ProviderScope.containerOf(tester.element(find.byType(LookoutApp)))
        .read(routerProvider)
        .go('/boards/${board.id}');
    await tester.pumpAndSettle();
    expect(find.text(BoardCopy.noTargetsMember), findsOneWidget);
  });

  testWidgets('does not overflow at text scale 1.3 on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320 * 2, 640 * 2);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openConcerts(tester);
    expect(find.text('Join code: K7P-29Q'), findsOneWidget);
    await tester.tap(find.text("Jazz night, Mary Brown's Ctr"));
    await tester.pumpAndSettle();
    expect(find.text('Shared history'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
