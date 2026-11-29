import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/app.dart';
import 'package:lookout/data/repositories/board_repository.dart';
import 'package:lookout/data/repositories/fake_board_repository.dart';
import 'package:lookout/domain/models/board.dart';
import 'package:lookout/ui/boards/board_copy.dart';
import 'package:lookout/ui/core/widgets/state_views.dart';

import '../../helpers/board_fakes.dart';

/// myBoards fails on the first call, then works; or never emits.
class _FlakyBoards extends FakeBoardRepository {
  _FlakyBoards(FakeBoardRepository base, {this.never = false})
    : super(uid: base.uid, data: base.data);

  final bool never;
  int calls = 0;
  bool healthy = false;

  @override
  Stream<List<Board>> myBoards() {
    calls++;
    if (never) return StreamController<List<Board>>().stream;
    if (!healthy) {
      return Stream.error(const BoardRepositoryException(BoardError.network));
    }
    return super.myBoards();
  }
}

void main() {
  Future<void> pump(WidgetTester tester, FakeBoardRepository repo) async {
    final f = BoardFakes();
    await tester.pumpWidget(
      ProviderScope(
        overrides: f.overrides(as: repo),
        child: const LookoutApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Boards').last);
    await tester.pump();
  }

  testWidgets('Boards shows the loading skeleton until data arrives', (
    tester,
  ) async {
    await pump(tester, _FlakyBoards(BoardFakes().repo, never: true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(LoadingList), findsOneWidget);
  });

  testWidgets('Boards load error shows SPEC copy; Retry reloads the cards', (
    tester,
  ) async {
    final repo = _FlakyBoards(BoardFakes().repo);
    await pump(tester, repo);
    await tester.pumpAndSettle();
    expect(find.text(BoardCopy.loadError), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    repo.healthy = true;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text(BoardCopy.loadError), findsNothing);
    expect(find.text("Concerts in St. John's"), findsOneWidget);
  });
}
