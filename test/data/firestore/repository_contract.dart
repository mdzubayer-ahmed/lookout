import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/board_repository.dart';
import 'package:lookout/data/repositories/check_repository.dart';
import 'package:lookout/data/repositories/watch_repository.dart';
import 'package:lookout/domain/models/candidate.dart';
import 'package:lookout/domain/models/check.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/member.dart';
import 'package:lookout/domain/models/watch_draft.dart';

const draft = WatchDraft(
  type: WatchType.price,
  title: 'Sony WH-1000XM5',
  sourceUrl: 'https://example.com/p/1',
  condition: Condition(kind: ConditionKind.belowTarget, threshold: 299),
);

const candidate = Candidate(
  number: 1,
  value: 349.99,
  currency: 'CAD',
  inStock: true,
  sourceKind: SourceKind.jsonld,
  locator: Locator(path: 'script[0]'),
  context: '',
);

/// Repositories under test plus a way to plant history with chosen times
/// (a Firestore write always stamps the server's time).
class WatchHarness {
  WatchHarness({
    required this.watches,
    required this.checks,
    required this.seedChecks,
  });

  final WatchRepository watches;
  final CheckRepository checks;
  final Future<void> Function(String watchId, List<Check> checks) seedChecks;
}

class BoardHarness {
  BoardHarness({required this.as, required this.now});

  /// The repository acting as [uid]; every call shares one store.
  final BoardRepository Function(String uid) as;
  final DateTime Function() now;
}

Future<T> _first<T>(Stream<T> s) => s.first.timeout(const Duration(seconds: 5));

final _epoch = DateTime.utc(2000);

/// The WatchRepository and CheckRepository contract, run against the fake
/// and the Firestore implementation.
void watchAndCheckContract(
  String name,
  WatchHarness Function() make, {
  required DateTime Function() now,
}) {
  group('$name watches and checks', () {
    late WatchHarness h;
    setUp(() => h = make());

    test('create saves an active watch with its first check', () async {
      final id = await h.watches.create(draft, candidate);
      final all = await _first(h.watches.watchAll());
      expect(all.map((w) => w.id), [id]);
      final w = all.single;
      expect(w.status, WatchStatus.active);
      expect(w.title, 'Sony WH-1000XM5');
      expect(w.lastValue, 349.99);
      expect(w.sourceKind, SourceKind.jsonld);
      final checks = await _first(h.checks.forWatch(id, since: _epoch));
      expect(checks.map((c) => c.value), [349.99]);
      expect(await _first(h.watches.watchOne(id)), isNotNull);
      expect(await _first(h.watches.watchOne('nope')), isNull);
    });

    test('update changes only the title and condition', () async {
      final id = await h.watches.create(draft, candidate);
      await h.watches.update(
        id,
        title: 'Headphones',
        condition: const Condition(kind: ConditionKind.goodDeal),
      );
      final w = (await _first(h.watches.watchOne(id)))!;
      expect(w.title, 'Headphones');
      expect(w.condition.kind, ConditionKind.goodDeal);
      expect(w.sourceUrl, draft.sourceUrl);
      await expectLater(
        h.watches.update(
          'missing',
          title: 't',
          condition: const Condition(kind: ConditionKind.goodDeal),
        ),
        throwsA(isA<WatchRepositoryException>()),
      );
    });

    test('pause remembers the status and resume clears it', () async {
      final id = await h.watches.create(draft, candidate);
      await h.watches.setStatus(id, WatchStatus.needsAttention);
      await h.watches.setStatus(id, WatchStatus.paused);
      var w = (await _first(h.watches.watchOne(id)))!;
      expect(w.status, WatchStatus.paused);
      expect(w.statusBeforePause, WatchStatus.needsAttention);
      await h.watches.setStatus(id, WatchStatus.paused);
      w = (await _first(h.watches.watchOne(id)))!;
      expect(w.statusBeforePause, WatchStatus.needsAttention);
      await h.watches.setStatus(id, WatchStatus.active);
      w = (await _first(h.watches.watchOne(id)))!;
      expect(w.status, WatchStatus.active);
      expect(w.statusBeforePause, isNull);
    });

    test(
      'recordCheck updates the last reading and heals needs attention',
      () async {
        final id = await h.watches.create(draft, candidate);
        await h.watches.setStatus(id, WatchStatus.needsAttention);
        await h.watches.recordCheck(
          id,
          Check(
            id: 'x',
            watchId: id,
            checkedAt: now(),
            value: 300,
            inStock: true,
          ),
          changedAt: now(),
        );
        final w = (await _first(h.watches.watchOne(id)))!;
        expect(w.status, WatchStatus.active);
        expect(w.lastValue, 300.0);
        expect(w.lastInStock, true);
        expect(w.lastChangedAt, isNotNull);
        await h.watches.recordCheck(
          id,
          Check(id: 'y', watchId: id, checkedAt: now()),
        );
        expect((await _first(h.watches.watchOne(id)))!.lastValue, 300.0);
      },
    );

    test('updateLocator re-activates and adds a check', () async {
      final id = await h.watches.create(draft, candidate);
      await h.watches.setStatus(id, WatchStatus.paused);
      await h.watches.updateLocator(
        id,
        SourceKind.microdata,
        const Locator(path: 'p', index: 3),
        value: 320,
        inStock: true,
      );
      final w = (await _first(h.watches.watchOne(id)))!;
      expect(w.status, WatchStatus.active);
      expect(w.statusBeforePause, isNull);
      expect(w.sourceKind, SourceKind.microdata);
      expect(w.locator.index, 3);
      expect(w.lastValue, 320.0);
      expect((await _first(h.checks.forWatch(id, since: _epoch))).length, 2);
    });

    test('create stores the section hash for a page watch only', () async {
      final hash = 'ab' * 32;
      final pageId = await h.watches.create(
        const WatchDraft(
          type: WatchType.page,
          title: 'Announcements',
          sourceUrl: 'https://example.com/a',
          condition: Condition(kind: ConditionKind.pageChange),
        ),
        Candidate(
          number: 1,
          value: null,
          currency: 'CAD',
          sourceKind: SourceKind.locator,
          locator: const Locator(path: 'section/main'),
          context: '',
          sectionHash: hash,
        ),
      );
      final priceId = await h.watches.create(draft, candidate);
      final page = await _first(h.checks.forWatch(pageId, since: _epoch));
      final price = await _first(h.checks.forWatch(priceId, since: _epoch));
      expect(page.single.hash, hash);
      expect(price.single.hash, isNull);
    });

    test('updateLocator stores the section hash on its check', () async {
      final id = await h.watches.create(draft, candidate);
      final hash = 'cd' * 32;
      await h.watches.updateLocator(
        id,
        SourceKind.locator,
        const Locator(path: 'section/main'),
        hash: hash,
      );
      final all = await _first(h.checks.forWatch(id, since: _epoch));
      expect(all.where((c) => c.hash == hash).length, 1);
    });

    group('malformed section hash is rejected before writing', () {
      const page = WatchDraft(
        type: WatchType.page,
        title: 'Announcements',
        sourceUrl: 'https://example.com/a',
        condition: Condition(kind: ConditionKind.pageChange),
      );
      Candidate withHash(String hash) => Candidate(
        number: 1,
        value: null,
        currency: 'CAD',
        sourceKind: SourceKind.locator,
        locator: const Locator(path: 'section/main'),
        context: '',
        sectionHash: hash,
      );

      for (final bad in ['xyz', 'AB' * 32, 'ab' * 31, '${'ab' * 32}0']) {
        test('create rejects "${bad.length} chars"', () async {
          await expectLater(
            h.watches.create(page, withHash(bad)),
            throwsArgumentError,
          );
          expect(await _first(h.watches.watchAll()), isEmpty);
        });

        test('updateLocator rejects "${bad.length} chars"', () async {
          final id = await h.watches.create(draft, candidate);
          await expectLater(
            h.watches.updateLocator(
              id,
              SourceKind.locator,
              const Locator(path: 'section/main'),
              hash: bad,
            ),
            throwsArgumentError,
          );
          final all = await _first(h.checks.forWatch(id, since: _epoch));
          expect(all.length, 1);
          expect(all.any((c) => c.hash != null), isFalse);
        });
      }
    });

    test('updateLocator on a missing id throws not-found', () async {
      await expectLater(
        h.watches.updateLocator(
          'nope',
          SourceKind.microdata,
          const Locator(path: 'p'),
        ),
        throwsA(isA<WatchNotFoundException>()),
      );
    });

    test('delete removes the watch and its checks', () async {
      final id = await h.watches.create(draft, candidate);
      final other = await h.watches.create(draft, candidate);
      await h.checks.add(
        Check(id: 'a', watchId: id, checkedAt: now(), value: 1),
      );
      expect(await h.checks.count(id, since: _epoch), 2);
      await h.watches.delete(id);
      expect(await _first(h.watches.watchOne(id)), isNull);
      expect(await h.checks.count(id, since: _epoch), 0);
      expect(await h.checks.count(other, since: _epoch), 1);
      expect((await _first(h.watches.watchAll())).map((w) => w.id), [other]);
      await expectLater(
        h.watches.delete(id),
        throwsA(isA<WatchRepositoryException>()),
      );
    });

    test('adding a check id twice saves one check', () async {
      final id = await h.watches.create(draft, candidate);
      final c = Check(id: 'day1', watchId: id, checkedAt: now(), value: 5);
      await h.checks.add(c);
      await h.checks.add(c);
      expect(await h.checks.count(id, since: _epoch), 2);
    });

    group('scoreHistory', () {
      final base = DateTime.utc(2026, 11, 29, 12);
      DateTime ago(int days) => base.subtract(Duration(days: days));
      final windowStart = ago(60);

      Check c(String id, int days, double? value) => Check(
        id: id,
        watchId: 'w',
        checkedAt: ago(days),
        value: value,
        inStock: value != null,
      );

      Future<String> seeded(List<Check> list) async {
        final id = await h.watches.create(draft, candidate);
        // The first check of create is not part of the planted history.
        await h.checks.deleteForWatch(id);
        await h.seedChecks(id, [
          for (final x in list)
            Check(
              id: x.id,
              watchId: id,
              checkedAt: x.checkedAt,
              value: x.value,
              inStock: x.inStock,
            ),
        ]);
        return id;
      }

      Future<List<String>> ids(String id, {double? below}) async => [
        for (final x in await h.checks.scoreHistory(
          id,
          windowStart: windowStart,
          below: below,
        ))
          x.id,
      ];

      test(
        'keeps the window, the earliest, the newest lower and the newest',
        () async {
          final id = await seeded([
            c('d100', 100, 10.00),
            c('d80', 80, 12.00),
            c('d70', 70, 9.996),
            c('d65', 65, 9.99),
            c('d30', 30, 15),
            c('d1', 1, 14),
          ]);
          // Whole cents: 9.996 rounds to 10.00 and is not lower than 10.00.
          expect(await ids(id, below: 10.00), ['d100', 'd65', 'd30', 'd1']);
          // No new value: the newest valued check (14) is the bound.
          expect(await ids(id), ['d100', 'd65', 'd30', 'd1']);
        },
      );

      test(
        'a lower value inside the window does not add an older one',
        () async {
          final id = await seeded([
            c('d100', 100, 20),
            c('d70', 70, 18),
            c('d10', 10, 9),
          ]);
          expect(await ids(id, below: 9), ['d100', 'd10']);
        },
      );

      test(
        'dealScoreInputs is the 60-day window without a new reading',
        () async {
          final id = await seeded([
            c('d100', 100, 10.00),
            c('d65', 65, 9.99),
            c('d30', 30, 15),
            c('d1', 1, 14),
          ]);
          final got = await h.checks.dealScoreInputs(id, now: base);
          expect(got.map((x) => x.id), ['d100', 'd65', 'd30', 'd1']);
        },
      );

      test('a mixed stock and price history finds the valued ends', () async {
        // Three leading and trailing checks without a value (stock flips), all
        // inside the probe of 8.
        final id = await seeded([
          c('s1', 120, null),
          c('s2', 119, null),
          c('s3', 118, null),
          c('p1', 100, 20),
          c('p2', 70, 12),
          c('p3', 30, 15),
          c('p4', 3, 14),
          c('s4', 2, null),
          c('s5', 1, null),
        ]);
        // Earliest valued p1; newest valued p4 (14): lower and older: p2 (12).
        expect(await ids(id), ['p1', 'p2', 'p3', 'p4', 's4', 's5']);
      });

      test('an empty history is an empty list', () async {
        final id = await seeded(const []);
        expect(await ids(id, below: 5), isEmpty);
      });

      test('a watch without values keeps the window and the newest', () async {
        final id = await seeded([c('d90', 90, null), c('d5', 5, null)]);
        expect(await ids(id, below: null), ['d5']);
      });
    });
  });
}

/// The BoardRepository contract, shared by the fake and the Firestore one.
///
/// [rulesDecideMembership] is true for the Firestore repository: whether a
/// non-member may read a board is up to firestore.rules (covered by the
/// emulator tests), which the in-memory Firestore does not enforce.
void boardContract(
  String name,
  BoardHarness Function() make, {
  bool rulesDecideMembership = false,
}) {
  group('$name boards', () {
    late BoardHarness h;
    late BoardRepository ana;
    late BoardRepository ben;
    setUp(() {
      h = make();
      ana = h.as('ana');
      ben = h.as('ben');
    });

    Future<String> boardWithTarget() async {
      final board = await ana.createBoard('Concerts', 'Ana');
      await ana.addTarget(board.id, draft, candidate);
      return board.id;
    }

    test('a member name with a slash is refused the same way', () async {
      await expectLater(ana.createBoard('Board', 'a/b'), throwsArgumentError);
      final board = await ana.createBoard('Board', 'Ana');
      expect(
        () => ben.joinWithCode(board.joinCode, 'x/y'),
        throwsArgumentError,
      );
    });

    test('createBoard makes the creator the owner and only member', () async {
      final board = await ana.createBoard('Textbooks', 'Ana');
      expect(board.ownerId, 'ana');
      expect(board.joinCode, matches(RegExp(r'^[A-Z2-9]{3}-[A-Z2-9]{3}$')));
      expect((await _first(ana.myBoards())).map((b) => b.id), [board.id]);
      expect(await _first(ben.myBoards()), isEmpty);
      final members = await _first(ana.members(board.id));
      expect(members.single.role, MemberRole.owner);
      expect(members.single.name, 'Ana');
      expect(await ana.counts(board.id), (members: 1, targets: 0));
      expect((await _first(ana.board(board.id)))?.name, 'Textbooks');
      if (!rulesDecideMembership) {
        expect(await _first(ben.board(board.id)), isNull);
      }
    });

    test('join by code adds a member; a repeat and a bad code fail', () async {
      final board = await ana.createBoard('Textbooks', 'Ana');
      final joined = await ben.joinWithCode(
        board.joinCode.toLowerCase().replaceAll('-', ' '),
        'Ben',
      );
      expect(joined.id, board.id);
      expect((await _first(ben.myBoards())).map((b) => b.id), [board.id]);
      expect(await ana.counts(board.id), (members: 2, targets: 0));
      await expectLater(
        ben.joinWithCode(board.joinCode, 'Ben2'),
        throwsA(
          isA<BoardRepositoryException>()
              .having((e) => e.error, 'error', BoardError.alreadyMember)
              .having((e) => e.boardId, 'boardId', board.id),
        ),
      );
      await expectLater(
        h.as('cy').joinWithCode('ZZZ-ZZZ', 'Cy'),
        throwsA(
          isA<BoardRepositoryException>().having(
            (e) => e.error,
            'error',
            BoardError.codeNotFound,
          ),
        ),
      );
      await expectLater(
        h.as('cy').joinWithCode('nonsense', 'Cy'),
        throwsA(isA<BoardRepositoryException>()),
      );
    });

    test('leave frees the place; the owner cannot leave', () async {
      final board = await ana.createBoard('Textbooks', 'Ana');
      await ben.joinWithCode(board.joinCode, 'Ben');
      await ben.leave(board.id);
      expect(await _first(ben.myBoards()), isEmpty);
      expect(await ana.counts(board.id), (members: 1, targets: 0));
      await expectLater(
        ana.leave(board.id),
        throwsA(
          isA<BoardRepositoryException>().having(
            (e) => e.error,
            'error',
            BoardError.ownerCannotLeave,
          ),
        ),
      );
      await expectLater(
        ben.leave(board.id),
        throwsA(isA<BoardRepositoryException>()),
      );
      // The name Ben used is free again.
      await h.as('cy').joinWithCode(board.joinCode, 'ben');
    });

    test('only the owner removes a member, and the name is freed', () async {
      final board = await ana.createBoard('Textbooks', 'Ana');
      await ben.joinWithCode(board.joinCode, 'Ben');
      await expectLater(
        ben.removeMember(board.id, 'ana'),
        throwsA(
          isA<BoardRepositoryException>().having(
            (e) => e.error,
            'error',
            BoardError.notOwner,
          ),
        ),
      );
      await expectLater(
        ana.removeMember(board.id, 'ana'),
        throwsA(isA<BoardRepositoryException>()),
      );
      await ana.removeMember(board.id, 'ben');
      expect((await _first(ana.members(board.id))).map((m) => m.uid), ['ana']);
      expect(await _first(ben.myBoards()), isEmpty);
      await h.as('cy').joinWithCode(board.joinCode, 'Ben');
    });

    test('myBoards emits again when a member or a target changes', () async {
      final board = await ana.createBoard('Textbooks', 'Ana');
      final emitted = <int>[];
      final sub = ana.myBoards().listen((l) => emitted.add(l.length));
      addTearDown(sub.cancel);
      await pumpEventQueue();
      final before = emitted.length;
      expect(before, greaterThanOrEqualTo(1));
      await ben.joinWithCode(board.joinCode, 'Ben');
      await pumpEventQueue();
      final afterMember = emitted.length;
      expect(afterMember, greaterThan(before), reason: 'a member joined');
      await ana.addTarget(board.id, draft, candidate);
      await pumpEventQueue();
      expect(emitted.length, greaterThan(afterMember), reason: 'a target');
      expect(emitted.last, 1);
    });

    test(
      'targets: only the owner adds and removes, checks go with it',
      () async {
        final board = await ana.createBoard('Concerts', 'Ana');
        await ben.joinWithCode(board.joinCode, 'Ben');
        await expectLater(
          ben.addTarget(board.id, draft, candidate),
          throwsA(
            isA<BoardRepositoryException>().having(
              (e) => e.error,
              'error',
              BoardError.notOwner,
            ),
          ),
        );
        final tid = await ana.addTarget(board.id, draft, candidate);
        final list = await _first(ben.targets(board.id));
        expect(list.single.id, tid);
        expect(list.single.title, 'Sony WH-1000XM5');
        expect(await ana.counts(board.id), (members: 2, targets: 1));
        await ben.addMyCheck(board.id, tid, value: 300, inStock: true);
        await ana.addMyCheck(board.id, tid, value: 310, inStock: true);
        await expectLater(
          ben.removeTarget(board.id, tid),
          throwsA(isA<BoardRepositoryException>()),
        );
        await ana.removeTarget(board.id, tid);
        expect(await _first(ana.targets(board.id)), isEmpty);
        expect(
          await _first(ana.checks(board.id, tid, since: DateTime.utc(2000))),
          isEmpty,
        );
        await expectLater(
          ana.removeTarget(board.id, tid),
          throwsA(
            isA<BoardRepositoryException>().having(
              (e) => e.error,
              'error',
              BoardError.targetNotFound,
            ),
          ),
        );
      },
    );

    test('addMyCheck twice the same UTC day is alreadyCheckedToday', () async {
      final bid = await boardWithTarget();
      final tid = (await _first(ana.targets(bid))).single.id;
      await ana.addMyCheck(bid, tid, value: 300, inStock: true);
      await expectLater(
        ana.addMyCheck(bid, tid, value: 301, inStock: true),
        throwsA(
          isA<BoardRepositoryException>().having(
            (e) => e.error,
            'error',
            BoardError.alreadyCheckedToday,
          ),
        ),
      );
      final checks = await _first(
        ana.checks(bid, tid, since: h.now().subtract(const Duration(days: 2))),
      );
      expect(checks.single.value, 300.0);
      expect(checks.single.uid, 'ana');
      await expectLater(
        ana.addMyCheck(bid, tid, value: 0, inStock: true),
        throwsArgumentError,
      );
      await expectLater(
        ana.addMyCheck(bid, 'nope', value: 5, inStock: true),
        throwsA(isA<BoardRepositoryException>()),
      );
      if (!rulesDecideMembership) {
        await expectLater(
          h.as('cy').addMyCheck(bid, tid, value: 5, inStock: true),
          throwsA(isA<BoardRepositoryException>()),
        );
      }
    });

    test('deleteCheck is owner-only', () async {
      final bid = await boardWithTarget();
      final tid = (await _first(ana.targets(bid))).single.id;
      final board = (await _first(ana.board(bid)))!;
      await ben.joinWithCode(board.joinCode, 'Ben');
      await ben.addMyCheck(bid, tid, value: 300, inStock: true);
      final check = (await _first(
        ana.checks(bid, tid, since: DateTime.utc(2000)),
      )).single;
      await expectLater(
        ben.deleteCheck(bid, tid, check.id),
        throwsA(
          isA<BoardRepositoryException>().having(
            (e) => e.error,
            'error',
            BoardError.notOwner,
          ),
        ),
      );
      await ana.deleteCheck(bid, tid, check.id);
      expect(
        await _first(ana.checks(bid, tid, since: DateTime.utc(2000))),
        isEmpty,
      );
    });
  });
}
