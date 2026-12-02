import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/firestore_mappers.dart';
import 'package:lookout/domain/models/candidate.dart';
import 'package:lookout/domain/models/check.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/member.dart';
import 'package:lookout/domain/models/watch_draft.dart';

void main() {
  final now = DateTime.utc(2026, 11, 29, 12);
  final at = DateTime.utc(2026, 11, 20, 8, 30);
  const draft = WatchDraft(
    type: WatchType.price,
    title: 'Sony WH-1000XM5',
    sourceUrl: 'https://example.com/p/1',
    condition: Condition(kind: ConditionKind.belowTarget, threshold: 299.99),
  );
  const candidate = Candidate(
    number: 1,
    value: 349.99,
    currency: 'CAD',
    inStock: true,
    sourceKind: SourceKind.jsonld,
    locator: Locator(path: 'script[0]', index: 2),
    context: 'ignored page text',
  );

  bool isServerTime(Object? v) => v is FieldValue;

  group('watch', () {
    test('create carries every PLAN field and server timestamps', () {
      final m = FirestoreMappers.watchCreate(draft, candidate);
      expect(m['type'], 'price');
      expect(m['title'], 'Sony WH-1000XM5');
      expect(m['sourceUrl'], 'https://example.com/p/1');
      expect(m['sourceKind'], 'jsonld');
      expect(m['locator'], {'path': 'script[0]', 'index': 2});
      expect(m['condition'], {
        'kind': 'belowTarget',
        'threshold': 299.99,
        'currency': 'CAD',
      });
      expect(m['status'], 'active');
      expect(m['lastValue'], 349.99);
      expect(m['lastInStock'], true);
      expect(isServerTime(m['createdAt']), isTrue);
      expect(isServerTime(m['lastCheckedAt']), isTrue);
      expect(
        m.containsKey('context'),
        isFalse,
        reason: 'page text is never stored',
      );
    });

    test('read round-trips every field, nulls and Timestamps', () {
      final w = FirestoreMappers.watchFromMap('w1', {
        'type': 'tickets',
        'title': 'Concert',
        'sourceUrl': 'https://tm.example/e',
        'sourceKind': 'ticketmaster',
        'locator': {'path': 'a', 'index': 0},
        'condition': {'kind': 'onSale', 'currency': 'CAD'},
        'status': 'paused',
        'statusBeforePause': 'needsAttention',
        'createdAt': Timestamp.fromDate(at),
        'lastCheckedAt': Timestamp.fromDate(now),
        'lastValue': 80,
        'lastInStock': false,
        'lastChangedAt': Timestamp.fromDate(now),
      }, DateTime(2000));
      expect(w.id, 'w1');
      expect(w.type, WatchType.tickets);
      expect(w.sourceKind, SourceKind.ticketmaster);
      expect(w.condition.kind, ConditionKind.onSale);
      expect(w.condition.threshold, isNull);
      expect(w.status, WatchStatus.paused);
      expect(w.statusBeforePause, WatchStatus.needsAttention);
      expect(w.createdAt.toUtc(), at);
      expect(w.lastCheckedAt!.toUtc(), now);
      expect(w.lastValue, 80.0);
      expect(w.lastInStock, false);
      expect(w.lastChangedAt!.toUtc(), now);
    });

    test(
      'B66 pending lastCheckedAt/lastChangedAt read as now, absent stay null',
      () {
        final pending = FirestoreMappers.watchFromMap('w', {
          'type': 'page',
          'title': 't',
          'createdAt': null,
          'lastCheckedAt': null,
          'lastChangedAt': null,
        }, now);
        expect(pending.lastCheckedAt, now);
        expect(pending.lastChangedAt, now);
        final absent = FirestoreMappers.watchFromMap('w', {
          'type': 'page',
          'title': 't',
        }, now);
        expect(absent.lastCheckedAt, isNull);
        expect(absent.lastChangedAt, isNull);
      },
    );

    test('nulls stay null and a pending createdAt becomes now', () {
      final w = FirestoreMappers.watchFromMap('w', {
        'type': 'stock',
        'title': 't',
        'createdAt': null,
      }, now);
      expect(w.createdAt, now);
      expect(w.lastCheckedAt, isNull);
      expect(w.lastValue, isNull);
      expect(w.lastInStock, isNull);
      expect(w.statusBeforePause, isNull);
    });

    test('unknown enum strings map to safe defaults and never throw', () {
      final w = FirestoreMappers.watchFromMap('w', {
        'type': 'bogus',
        'sourceKind': 'bogus',
        'status': 'bogus',
        'statusBeforePause': 'bogus',
        'condition': {'kind': 'bogus', 'currency': 'XX'},
        'locator': 'not a map',
        'lastValue': 'NaN',
      }, now);
      expect(w.type, WatchType.price);
      expect(w.sourceKind, SourceKind.locator);
      expect(w.status, WatchStatus.active);
      expect(w.condition.kind, ConditionKind.belowTarget);
      expect(w.condition.currency, 'CAD');
      expect(w.locator.path, '');
      expect(w.lastValue, isNull);
      expect(FirestoreMappers.watchFromMap('x', const {}, now).title, '');
    });
  });

  group('check', () {
    test('create omits nulls and uses a server timestamp', () {
      final m = FirestoreMappers.checkCreate(
        Check(
          id: 'c',
          watchId: 'w',
          checkedAt: now,
          value: 12.5,
          inStock: true,
        ),
      );
      expect(m.keys.toSet(), {'checkedAt', 'value', 'inStock'});
      expect(isServerTime(m['checkedAt']), isTrue);
      final h = FirestoreMappers.checkCreate(
        Check(id: 'c', watchId: 'w', checkedAt: now, hash: 'a' * 64),
      );
      expect(h.keys.toSet(), {'checkedAt', 'hash'});
    });

    test('read maps the Timestamp and the optional fields', () {
      final c = FirestoreMappers.checkFromMap('c', 'w', {
        'checkedAt': Timestamp.fromDate(at),
        'value': 10,
        'inStock': true,
        'hash': 'b' * 64,
      }, now);
      expect(c.checkedAt.toUtc(), at);
      expect(c.value, 10.0);
      expect(c.inStock, true);
      expect(c.hash, 'b' * 64);
      final n = FirestoreMappers.checkFromMap('c', 'w', {
        'checkedAt': null,
      }, now);
      expect(n.checkedAt, now);
      expect(n.value, isNull);
    });
  });

  group('board', () {
    test('board create and read', () {
      final m = FirestoreMappers.boardCreate(
        name: 'Textbooks',
        ownerId: 'u1',
        joinCode: 'K7P-29Q',
      );
      expect(m.keys.toSet(), {'name', 'ownerId', 'joinCode', 'createdAt'});
      expect(isServerTime(m['createdAt']), isTrue);
      final b = FirestoreMappers.boardFromMap('b1', {
        'name': 'Textbooks',
        'ownerId': 'u1',
        'joinCode': 'K7P-29Q',
        'createdAt': Timestamp.fromDate(at),
      }, now);
      expect(b.id, 'b1');
      expect(b.createdAt.toUtc(), at);
    });

    test('member create has nameKey and joinedAt server time', () {
      final m = FirestoreMappers.memberCreate(
        uid: 'u1',
        name: 'Ana',
        nameKey: 'ana',
        role: MemberRole.owner,
        code: 'K7P-29Q',
      );
      expect(m.keys.toSet(), {
        'uid',
        'name',
        'nameKey',
        'role',
        'code',
        'joinedAt',
      });
      expect(m['role'], 'owner');
      expect(isServerTime(m['joinedAt']), isTrue);
    });

    test('member read: unknown role is a plain member', () {
      final m = FirestoreMappers.memberFromMap('u1', {
        'name': 'Ana',
        'role': 'king',
        'code': 'K7P-29Q',
        'joinedAt': Timestamp.fromDate(at),
      }, now);
      expect(m.role, MemberRole.member);
      expect(m.joinedAt.toUtc(), at);
    });

    test('target create has a server createdAt and exactly the rule keys', () {
      final m = FirestoreMappers.targetCreate(draft, candidate, 'Sony');
      expect(m.keys.toSet(), {
        'title',
        'type',
        'sourceUrl',
        'sourceKind',
        'locator',
        'condition',
        'createdAt',
      });
      expect(isServerTime(m['createdAt']), isTrue);
    });

    test('target read never yields a page target', () {
      final t = FirestoreMappers.targetFromMap('t1', 'b1', {
        'type': 'page',
        'title': 'x',
        'createdAt': Timestamp.fromDate(at),
      }, now);
      expect(t.type, WatchType.price);
      expect(t.boardId, 'b1');
      expect(t.createdAt.toUtc(), at);
    });

    test('board check create and read', () {
      final m = FirestoreMappers.boardCheckCreate(value: null, inStock: false);
      expect(m.keys.toSet(), {'value', 'inStock', 'checkedAt'});
      expect(m['value'], isNull);
      expect(isServerTime(m['checkedAt']), isTrue);
      final c = FirestoreMappers.boardCheckFromMap('u_1_2026-11-20', 't', {
        'value': 5,
        'inStock': true,
        'checkedAt': Timestamp.fromDate(at),
      }, now);
      expect(
        c.uid,
        'u_1',
        reason: 'uid is everything before the last underscore',
      );
      expect(c.value, 5.0);
      expect(c.checkedAt.toUtc(), at);
    });
  });
}
