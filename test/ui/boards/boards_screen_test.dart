import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/app.dart';
import 'package:lookout/data/repositories/fake_board_repository.dart';
import 'package:lookout/ui/boards/board_copy.dart';
import 'package:lookout/ui/boards/widgets/boards_screen.dart';

import '../../helpers/board_fakes.dart';

void main() {
  Future<BoardFakes> pumpBoards(
    WidgetTester tester, {
    BoardFakes? fakes,
    bool empty = false,
  }) async {
    final f = fakes ?? BoardFakes();
    await tester.pumpWidget(
      ProviderScope(
        overrides: f.overrides(
          as: empty ? FakeBoardRepository(uid: 'me', clock: () => f.now) : null,
        ),
        child: const LookoutApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Boards').last);
    await tester.pumpAndSettle();
    return f;
  }

  testWidgets('shows the wireframe 7 cards, buttons and footnote', (
    tester,
  ) async {
    await pumpBoards(tester);

    expect(find.byType(BoardsScreen), findsOneWidget);
    expect(find.text('Join with code'), findsOneWidget);
    expect(find.text('+ Create board'), findsOneWidget);
    expect(find.text("Concerts in St. John's"), findsOneWidget);
    expect(find.text('8 members · 3 targets'), findsOneWidget);
    expect(find.text('Winter gear deals'), findsOneWidget);
    expect(find.text('12 members · 5 targets'), findsOneWidget);
    expect(find.text('Textbooks, Winter 2027'), findsOneWidget);
    expect(find.text('21 members · 9 targets'), findsOneWidget);
    expect(find.text('Join codes come from the board owner.'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        "Concerts in St. John's, 8 members, 3 targets. Opens board.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('no boards shows the SPEC empty text with both buttons', (
    tester,
  ) async {
    await pumpBoards(tester, empty: true);
    expect(find.text(BoardCopy.empty), findsOneWidget);
    expect(find.text(BoardCopy.footnote), findsOneWidget);
    expect(find.text('Join with code'), findsOneWidget);
    expect(find.text('+ Create board'), findsOneWidget);
  });

  testWidgets('tapping a card opens Board details', (tester) async {
    await pumpBoards(tester);
    await tester.tap(find.text("Concerts in St. John's"));
    await tester.pumpAndSettle();
    expect(find.text('Join code: K7P-29Q'), findsOneWidget);
  });

  testWidgets('Join: formats the code, shows the wrong-code error', (
    tester,
  ) async {
    await pumpBoards(tester);
    await tester.tap(find.byKey(BoardsScreen.joinKey));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Code'), 'zzzzzz');
    await tester.enterText(
      find.widgetWithText(TextField, BoardCopy.yourName),
      'Ana',
    );
    expect(find.text('ZZZ-ZZZ'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Join'));
    await tester.pumpAndSettle();
    expect(find.text('That code does not match a board.'), findsOneWidget);
  });

  testWidgets('a Join error stays while the boards list emits again', (
    tester,
  ) async {
    final f = await pumpBoards(tester);
    await tester.tap(find.byKey(BoardsScreen.joinKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Code'), 'zzzzzz');
    await tester.enterText(
      find.widgetWithText(TextField, BoardCopy.yourName),
      'Ana',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Join'));
    await tester.pumpAndSettle();
    expect(find.text('That code does not match a board.'), findsOneWidget);

    // Another student joins one of my boards: the list emits again.
    await f.repo.asUser('u-z').joinWithCode('K7P-29Q', 'Zed');
    await tester.pumpAndSettle();
    expect(find.text('9 members · 3 targets'), findsOneWidget);
    expect(find.text('That code does not match a board.'), findsOneWidget);
  });

  testWidgets('Join with my own board code opens it with a notice', (
    tester,
  ) async {
    await pumpBoards(tester);
    await tester.tap(find.byKey(BoardsScreen.joinKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Code'), 'k7p29q');
    await tester.enterText(
      find.widgetWithText(TextField, BoardCopy.yourName),
      'Ana',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Join'));
    await tester.pumpAndSettle();
    expect(find.text('You are already on this board.'), findsOneWidget);
    expect(find.text('Join code: K7P-29Q'), findsOneWidget);
  });

  testWidgets('Create board opens the new board showing its code', (
    tester,
  ) async {
    await pumpBoards(tester);
    await tester.tap(find.byKey(BoardsScreen.createKey));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, BoardCopy.boardNameLabel),
      'Bikes',
    );
    await tester.enterText(
      find.widgetWithText(TextField, BoardCopy.yourName),
      'Ana',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();
    expect(find.text('Bikes'), findsWidgets);
    expect(find.textContaining('Join code: '), findsOneWidget);
  });

  testWidgets('Create with an empty name shows an error and stays open', (
    tester,
  ) async {
    await pumpBoards(tester);
    await tester.tap(find.byKey(BoardsScreen.createKey));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();
    expect(find.text(BoardCopy.boardNameRequired), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('does not overflow at text scale 1.3 on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320 * 2, 640 * 2);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpBoards(tester);
    expect(find.text("Concerts in St. John's"), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
