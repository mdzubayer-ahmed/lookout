import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/firestore_board_repository.dart';
import 'package:lookout/data/repositories/firestore_check_repository.dart';
import 'package:lookout/data/repositories/firestore_watch_repository.dart';
import 'package:lookout/domain/check_ids.dart';
import 'package:lookout/domain/models/check.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';

import '../../helpers/recording_firestore.dart';
import 'repository_contract.dart';

/// Every write the Firestore repositories make, in order, with who made it.
/// `test/rules/app-writes.test.js` replays the fixture on the rules emulator.
/// Regenerate with `LOOKOUT_REGEN_FIXTURES=1 flutter test <this file>`.
const fixturePath = 'test/fixtures/firestore_writes/app_writes.json';

Object? _encode(Object? v) {
  if (v is FieldValue) {
    return {r'$serverTimestamp': true};
  }
  if (v is Map) {
    return {for (final e in v.entries) '${e.key}': _encode(e.value)};
  }
  if (v is List) return [for (final x in v) _encode(x)];
  return v;
}

final _today = RegExp(r'_\d{4}-\d{2}-\d{2}$');

String _path(String p) => p.replaceFirst(_today, r'_{today}');

String _mask(String p) => p
    .split('/')
    .map(
      (s) =>
          RegExp(r'^[A-Za-z0-9]{20}(_.*)?$|^[A-Z2-9]{3}-[A-Z2-9]{3}$')
              .hasMatch(s)
          ? '*'
          : s,
    )
    .join('/');

Future<List<Map<String, Object?>>> generate() async {
  final fs = RecordingFirestore();
  final steps = <Map<String, Object?>>[];
  Future<void> step(
    String actor,
    String name,
    Future<void> Function() act,
  ) async {
    final before = fs.batches.length;
    await act();
    for (final b in fs.batches.skip(before)) {
      steps.add({
        'actor': actor,
        'name': name,
        'writes': [
          for (final w in b)
            {'kind': w.kind, 'path': _path(w.path), 'data': _encode(w.data)},
        ],
      });
    }
  }

  FirestoreCheckRepository checksFor(String uid) =>
      FirestoreCheckRepository(firestore: fs, uid: uid);
  final checks = checksFor('ana');
  final watches = FirestoreWatchRepository(
    firestore: fs,
    uid: 'ana',
    checks: checks,
  );
  late String wid;
  await step('ana', 'watch create + first check', () async {
    wid = await watches.create(draft, candidate);
  });
  await step(
    'ana',
    'watch update',
    () => watches.update(
      wid,
      title: 'Headphones',
      condition: const Condition(kind: ConditionKind.goodDeal),
    ),
  );
  await step(
    'ana',
    'watch pause',
    () => watches.setStatus(wid, WatchStatus.paused),
  );
  await step(
    'ana',
    'watch resume',
    () => watches.setStatus(wid, WatchStatus.active),
  );
  await step(
    'ana',
    'check add',
    () => checks.add(
      Check(
        id: CheckIds.daily(wid, DateTime.now()),
        watchId: wid,
        checkedAt: DateTime.now(),
        value: 320,
        inStock: true,
      ),
    ),
  );
  await step(
    'ana',
    'watch recordCheck',
    () => watches.recordCheck(
      wid,
      Check(
        id: 'x',
        watchId: wid,
        checkedAt: DateTime.now(),
        value: 320,
        inStock: true,
      ),
      changedAt: DateTime.now(),
    ),
  );
  await step(
    'ana',
    'watch updateLocator + check',
    () => watches.updateLocator(
      wid,
      SourceKind.microdata,
      const Locator(path: 'p', index: 1),
      value: 330,
      inStock: true,
    ),
  );
  await step('ana', 'watch delete', () => watches.delete(wid));

  final ana = FirestoreBoardRepository(firestore: fs, uid: 'ana');
  final ben = FirestoreBoardRepository(firestore: fs, uid: 'ben');
  final cy = FirestoreBoardRepository(firestore: fs, uid: 'cy');
  late String bid;
  late String code;
  await step('ana', 'board create', () async {
    final b = await ana.createBoard('Textbooks', 'Ana');
    bid = b.id;
    code = b.joinCode;
  });
  await step('ben', 'board join', () => ben.joinWithCode(code, 'Ben'));
  await step('cy', 'board join', () => cy.joinWithCode(code, 'Cy'));
  late String tid;
  await step('ana', 'target add', () async {
    tid = await ana.addTarget(bid, draft, candidate);
  });
  await step(
    'ben',
    'board check add',
    () => ben.addMyCheck(bid, tid, value: 300, inStock: true),
  );
  await step(
    'ana',
    'board check add',
    () => ana.addMyCheck(bid, tid, value: 310, inStock: true),
  );
  await step('ana', 'board check delete', () async {
    final id = (await ana.checks(bid, tid, since: DateTime.utc(2000)).first)
        .firstWhere((c) => c.uid == 'ben')
        .id;
    await ana.deleteCheck(bid, tid, id);
  });
  await step('ben', 'board leave', () => ben.leave(bid));
  await step('ana', 'board remove member', () => ana.removeMember(bid, 'cy'));
  await step(
    'ana',
    'target remove with checks',
    () => ana.removeTarget(bid, tid),
  );
  return steps;
}

void main() {
  test('the replay fixture matches what the repositories write', () async {
    final steps = await generate();
    expect(steps.length, greaterThan(15));
    if (Platform.environment['LOOKOUT_REGEN_FIXTURES'] == '1') {
      File(fixturePath).writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert({'steps': steps})}\n',
      );
    }
    final saved =
        (jsonDecode(File(fixturePath).readAsStringSync())
                as Map<String, dynamic>)['steps']
            as List;
    List<String> shape(List<dynamic> list) => [
      for (final s in list)
        '${s['actor']} ${s['name']}: ${[for (final w in s['writes']) '${w['kind']} ${_mask(w['path'] as String)}'].join(', ')}',
    ];
    expect(shape(saved), shape(steps));
    // Server timestamps are sentinels, never client times.
    expect(jsonEncode(saved), contains(r'$serverTimestamp'));
  });
}
