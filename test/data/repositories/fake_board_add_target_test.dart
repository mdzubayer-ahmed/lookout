import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/board_repository.dart';
import 'package:lookout/data/repositories/fake_board_repository.dart';
import 'package:lookout/data/repositories/sample_boards.dart';
import 'package:lookout/domain/models/candidate.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/watch_draft.dart';

const _draft = WatchDraft(
  type: WatchType.tickets,
  title: 'Comedy night',
  sourceUrl: 'https://tickets.example/comedy',
  condition: Condition(kind: ConditionKind.onSale),
);

const _candidate = Candidate(
  number: 1,
  value: 45,
  currency: 'CAD',
  sourceKind: SourceKind.jsonld,
  locator: Locator(path: 'jsonld/0/offers/price'),
  context: 'From \$45 (page text, never stored)',
);

/// The create key list of `match /targets/{tid}` in firestore.rules.
Set<String> _rulesTargetKeys() {
  final rules = File('firestore.rules').readAsStringSync();
  final block = rules.substring(rules.indexOf('match /targets/{tid}'));
  final list = RegExp(r'hasOnly\(\[([^\]]*)\]').firstMatch(block)!.group(1)!;
  return {for (final m in RegExp(r"'(\w+)'").allMatches(list)) m.group(1)!};
}

void main() {
  late FakeBoardRepository me;

  setUp(() {
    me = FakeBoardRepository.seeded(
      uid: 'me',
      clock: () => DateTime.utc(2026, 11, 29, 12),
    );
  });

  test('addTarget stores exactly the keys firestore.rules allows', () async {
    final id = await me.addTarget(SampleBoards.concertsId, _draft, _candidate);
    final stored = me.data.targets.singleWhere((t) => t.id == id);
    expect(stored.toMap().keys.toSet(), _rulesTargetKeys());
    expect(stored.toMap()['sourceKind'], 'jsonld');
    expect(stored.toMap().values.join(), isNot(contains('page text')));
  });

  test('the new target is listed and counted', () async {
    await me.addTarget(SampleBoards.concertsId, _draft, _candidate);
    final list = await me.targets(SampleBoards.concertsId).first;
    expect(list.map((t) => t.title), contains('Comedy night'));
    expect((await me.counts(SampleBoards.concertsId)).targets, 4);
  });

  test('a member who is not the owner is refused', () async {
    final other = me.asUser('u-maya');
    Object? error;
    try {
      await other.addTarget(SampleBoards.concertsId, _draft, _candidate);
    } on BoardRepositoryException catch (e) {
      error = e.error;
    }
    expect(error, BoardError.notOwner);
    expect(me.data.targets.where((t) => t.title == 'Comedy night'), isEmpty);
  });

  test('a page watch is never a target', () async {
    const page = WatchDraft(
      type: WatchType.page,
      title: 'Page',
      sourceUrl: 'https://example.com',
      condition: Condition(kind: ConditionKind.pageChange),
    );
    expect(
      () => me.addTarget(SampleBoards.concertsId, page, _candidate),
      throwsArgumentError,
    );
  });
}
