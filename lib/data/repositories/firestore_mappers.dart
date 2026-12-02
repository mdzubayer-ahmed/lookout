import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/models/board.dart';
import '../../domain/models/board_check.dart';
import '../../domain/models/board_target.dart';
import '../../domain/models/candidate.dart';
import '../../domain/models/check.dart';
import '../../domain/models/condition.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/locator.dart';
import '../../domain/models/member.dart';
import '../../domain/models/watch.dart';
import '../../domain/models/watch_draft.dart';

/// Document maps for PLAN section 2, both ways. Writes carry
/// `FieldValue.serverTimestamp()` for every time field (the rules compare it
/// with `request.time`). Reads never throw on unexpected data: an unknown
/// enum string becomes a safe default, a pending server timestamp (null in a
/// local snapshot) becomes [now].
abstract final class FirestoreMappers {
  // -- primitives ------------------------------------------------------------

  static DateTime? time(Object? raw) => raw is Timestamp ? raw.toDate() : null;

  /// A key that is present but null is a server timestamp the server has not
  /// confirmed yet (writers never store explicit nulls): read it as [now]. An
  /// absent key stays null.
  static DateTime? _timeOrPending(
    Map<String, Object?> d,
    String key,
    DateTime now,
  ) => d.containsKey(key) ? (time(d[key]) ?? now) : null;

  static double? number(Object? raw) =>
      raw is num && raw.isFinite ? raw.toDouble() : null;

  static T _enum<T extends Enum>(List<T> values, Object? raw, T fallback) {
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return fallback;
  }

  static Map<String, Object?> _map(Object? raw) =>
      raw is Map ? raw.cast<String, Object?>() : const {};

  // -- watch fields -------------------------------------------------------------

  static Map<String, Object?> locatorToMap(Locator l) => {
    'path': l.path,
    'index': l.index,
  };

  static Locator locatorFromMap(Object? raw) {
    final m = _map(raw);
    final path = m['path'];
    final index = m['index'];
    return Locator(
      path: path is String ? path : '',
      index: index is int && index >= 0 ? index : 0,
    );
  }

  static Map<String, Object?> conditionToMap(Condition c) => {
    'kind': c.kind.name,
    if (c.threshold != null) 'threshold': c.threshold,
    'currency': c.currency,
  };

  static Condition conditionFromMap(Object? raw, WatchType type) {
    final m = _map(raw);
    final currency = m['currency'];
    return Condition(
      kind: _enum(
        ConditionKind.values,
        m['kind'],
        type.allowedConditions.first,
      ),
      threshold: number(m['threshold']),
      currency: currency is String && currency.length == 3 ? currency : 'CAD',
    );
  }

  // -- watches --------------------------------------------------------------------

  /// The body of a new watch: active, created now, first reading included.
  static Map<String, Object?> watchCreate(
    WatchDraft draft,
    Candidate candidate,
  ) => {
    'type': draft.type.name,
    'title': draft.title,
    'sourceUrl': draft.sourceUrl,
    'sourceKind': candidate.sourceKind.name,
    'locator': locatorToMap(candidate.locator),
    'condition': conditionToMap(draft.condition),
    'status': WatchStatus.active.name,
    'createdAt': FieldValue.serverTimestamp(),
    'lastCheckedAt': FieldValue.serverTimestamp(),
    if (candidate.value != null) 'lastValue': candidate.value,
    if (candidate.inStock != null) 'lastInStock': candidate.inStock,
  };

  static Watch watchFromMap(String id, Map<String, Object?> d, DateTime now) {
    final type = _enum(WatchType.values, d['type'], WatchType.price);
    final before = d['statusBeforePause'];
    return Watch(
      id: id,
      type: type,
      title: d['title'] is String ? d['title']! as String : '',
      sourceUrl: d['sourceUrl'] is String ? d['sourceUrl']! as String : '',
      sourceKind: _enum(SourceKind.values, d['sourceKind'], SourceKind.locator),
      locator: locatorFromMap(d['locator']),
      condition: conditionFromMap(d['condition'], type),
      status: _enum(WatchStatus.values, d['status'], WatchStatus.active),
      createdAt: time(d['createdAt']) ?? now,
      lastCheckedAt: _timeOrPending(d, 'lastCheckedAt', now),
      lastValue: number(d['lastValue']),
      lastInStock: d['lastInStock'] is bool ? d['lastInStock']! as bool : null,
      lastChangedAt: _timeOrPending(d, 'lastChangedAt', now),
      statusBeforePause: before == null
          ? null
          : _enum(WatchStatus.values, before, WatchStatus.active),
    );
  }

  // -- checks ---------------------------------------------------------------------

  static Map<String, Object?> checkCreate(Check c) => {
    'checkedAt': FieldValue.serverTimestamp(),
    if (c.value != null) 'value': c.value,
    if (c.inStock != null) 'inStock': c.inStock,
    if (c.hash != null) 'hash': c.hash,
  };

  static Check checkFromMap(
    String id,
    String watchId,
    Map<String, Object?> d,
    DateTime now,
  ) => Check(
    id: id,
    watchId: watchId,
    checkedAt: time(d['checkedAt']) ?? now,
    value: number(d['value']),
    inStock: d['inStock'] is bool ? d['inStock']! as bool : null,
    hash: d['hash'] is String ? d['hash']! as String : null,
  );

  // -- boards ---------------------------------------------------------------------

  static Map<String, Object?> boardCreate({
    required String name,
    required String ownerId,
    required String joinCode,
  }) => {
    'name': name,
    'ownerId': ownerId,
    'joinCode': joinCode,
    'createdAt': FieldValue.serverTimestamp(),
  };

  static Board boardFromMap(String id, Map<String, Object?> d, DateTime now) =>
      Board(
        id: id,
        name: d['name'] is String ? d['name']! as String : '',
        ownerId: d['ownerId'] is String ? d['ownerId']! as String : '',
        joinCode: d['joinCode'] is String ? d['joinCode']! as String : '',
        createdAt: time(d['createdAt']) ?? now,
      );

  static Map<String, Object?> memberCreate({
    required String uid,
    required String name,
    required String nameKey,
    required MemberRole role,
    required String code,
  }) => {
    'uid': uid,
    'name': name,
    'nameKey': nameKey,
    'role': role.name,
    'code': code,
    'joinedAt': FieldValue.serverTimestamp(),
  };

  static Member memberFromMap(
    String uid,
    Map<String, Object?> d,
    DateTime now,
  ) => Member(
    uid: uid,
    name: d['name'] is String ? d['name']! as String : '',
    role: _enum(MemberRole.values, d['role'], MemberRole.member),
    code: d['code'] is String ? d['code']! as String : '',
    joinedAt: time(d['joinedAt']) ?? now,
  );

  static Map<String, Object?> targetCreate(
    WatchDraft draft,
    Candidate candidate,
    String title,
  ) => {
    'title': title,
    'type': draft.type.name,
    'sourceUrl': draft.sourceUrl,
    'sourceKind': candidate.sourceKind.name,
    'locator': locatorToMap(candidate.locator),
    'condition': conditionToMap(draft.condition),
    'createdAt': FieldValue.serverTimestamp(),
  };

  static BoardTarget targetFromMap(
    String id,
    String boardId,
    Map<String, Object?> d,
    DateTime now,
  ) {
    var type = _enum(WatchType.values, d['type'], WatchType.price);
    // Board targets are never page watches (the model asserts it).
    if (type == WatchType.page) type = WatchType.price;
    return BoardTarget(
      id: id,
      boardId: boardId,
      title: d['title'] is String ? d['title']! as String : '',
      type: type,
      sourceUrl: d['sourceUrl'] is String ? d['sourceUrl']! as String : '',
      sourceKind: _enum(SourceKind.values, d['sourceKind'], SourceKind.locator),
      locator: locatorFromMap(d['locator']),
      condition: conditionFromMap(d['condition'], type),
      createdAt: time(d['createdAt']) ?? now,
    );
  }

  static Map<String, Object?> boardCheckCreate({
    required double? value,
    required bool inStock,
  }) => {
    'value': value,
    'inStock': inStock,
    'checkedAt': FieldValue.serverTimestamp(),
  };

  static BoardCheck boardCheckFromMap(
    String id,
    String targetId,
    Map<String, Object?> d,
    DateTime now,
  ) {
    final underscore = id.lastIndexOf('_');
    return BoardCheck(
      id: id,
      targetId: targetId,
      uid: underscore > 0 ? id.substring(0, underscore) : id,
      checkedAt: time(d['checkedAt']) ?? now,
      value: number(d['value']),
      inStock: d['inStock'] is bool ? d['inStock']! as bool : null,
    );
  }
}
