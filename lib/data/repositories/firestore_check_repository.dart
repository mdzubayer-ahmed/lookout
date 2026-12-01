import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/models/check.dart';
import '../services/firestore_writer.dart';
import 'firestore_mappers.dart';
import 'check_repository.dart';

/// [CheckRepository] on `users/{uid}/watches/{wid}/checks`.
///
/// Reads are bounded by queries (D41): [scoreHistory] reads the window plus
/// at most two more documents, never the whole history. [onRead] is told how
/// many documents each query returned (tests and the performance check).
class FirestoreCheckRepository implements CheckRepository {
  FirestoreCheckRepository({
    required this.firestore,
    required this.uid,
    FirestoreWriter? writer,
    DateTime Function()? clock,
    this.onRead,
    Future<int> Function(Query<Map<String, dynamic>> query)? countOf,
  }) : _countOf = countOf ?? _serverCount,
       _writer = writer ?? FirestoreWriter(),
       _clock = clock ?? DateTime.now;

  final FirebaseFirestore firestore;
  final String uid;
  final void Function(int documents)? onRead;
  final Future<int> Function(Query<Map<String, dynamic>> query) _countOf;

  static Future<int> _serverCount(Query<Map<String, dynamic>> query) async =>
      (await query.count().get()).count ?? 0;
  final FirestoreWriter _writer;
  final DateTime Function() _clock;

  /// How many newest or earliest checks are looked at when the very first or
  /// last one has no value (stock watches). A bound, not a guarantee: a
  /// history whose oldest (or newest) [_probe] checks all lack a value yields
  /// no earliest (or newest valued) check, where the fake would find one.
  /// Reads: window + 2 for a valued history; at most window + 2 * ([_probe] + 1)
  /// + 2 when the ends have no value.
  static const _probe = 8;

  CollectionReference<Map<String, dynamic>> _col(String watchId) => firestore
      .collection('users')
      .doc(uid)
      .collection('watches')
      .doc(watchId)
      .collection('checks');

  List<Check> _checks(String watchId, QuerySnapshot<Map<String, dynamic>> s) {
    onRead?.call(s.docs.length);
    final now = _clock();
    return [
      for (final d in s.docs)
        FirestoreMappers.checkFromMap(d.id, watchId, d.data(), now),
    ];
  }

  Query<Map<String, dynamic>> _since(String watchId, DateTime since) =>
      _col(watchId)
          .where('checkedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(since))
          .orderBy('checkedAt');

  @override
  Stream<List<Check>> forWatch(String watchId, {required DateTime since}) {
    if (uid.isEmpty) return Stream.value(const []);
    return _since(watchId, since).snapshots().map((s) {
      final now = _clock();
      return [
        for (final d in s.docs)
          FirestoreMappers.checkFromMap(d.id, watchId, d.data(), now),
      ];
    });
  }

  /// The first check with a value in the given direction, looking at one
  /// document and then at most [_probe] when the first has no value.
  Future<Check?> _firstValued(String watchId, {required bool newest}) async {
    final base = _col(watchId).orderBy('checkedAt', descending: newest);
    final one = _checks(watchId, await base.limit(1).get());
    if (one.isEmpty || one.first.value != null) {
      return one.isEmpty ? null : one.first;
    }
    final more = _checks(watchId, await base.limit(_probe).get());
    for (final c in more) {
      if (c.value != null) return c;
    }
    return null;
  }

  @override
  Future<List<Check>> scoreHistory(
    String watchId, {
    required DateTime windowStart,
    double? below,
  }) async {
    if (uid.isEmpty) return const [];
    final keep = <String, Check>{};
    // Round 1: the window and the earliest valued check are independent.
    final first = await Future.wait([
      _since(watchId, windowStart).get().then((s) => _checks(watchId, s)),
      _firstValued(watchId, newest: false),
    ]);
    final window = first[0]! as List<Check>;
    final earliest = first[1] as Check?;
    for (final c in window) {
      keep[c.id] = c;
    }
    if (earliest != null) keep[earliest.id] = earliest;

    // Round 2: the bound needs the window; the lower check and the newest
    // check of all then run together.
    final inWindow = window.where((c) => c.value != null);
    final second = await Future.wait([
      Future<double?>(() async {
        if (below != null) return below;
        if (inWindow.isNotEmpty) return inWindow.last.value;
        return (await _firstValued(watchId, newest: true))?.value;
      }).then(
        (bound) async => bound == null
            ? const <Check>[]
            : _checks(
                watchId,
                await _col(watchId)
                    // Whole cents: lower means fewer cents once rounded.
                    .where(
                      'value',
                      isLessThan: ((bound * 100).round() - 0.5) / 100,
                    )
                    .where(
                      'checkedAt',
                      isLessThan: Timestamp.fromDate(windowStart),
                    )
                    .orderBy('checkedAt', descending: true)
                    .limit(1)
                    .get(),
              ),
      ),
      // The newest check of all is the window's last, unless it is empty.
      window.isNotEmpty
          ? Future<Check?>.value(window.last)
          : _firstNewest(watchId),
    ]);
    for (final c in second[0]! as List<Check>) {
      keep[c.id] = c;
    }
    final newest = second[1] as Check?;
    if (newest != null) keep[newest.id] = newest;
    return keep.values.toList()
      ..sort((a, b) => a.checkedAt.compareTo(b.checkedAt));
  }

  Future<Check?> _firstNewest(String watchId) async {
    final one = _checks(
      watchId,
      await _col(watchId).orderBy('checkedAt', descending: true).limit(1).get(),
    );
    return one.isEmpty ? null : one.first;
  }

  @override
  Future<List<Check>> dealScoreInputs(
    String watchId, {
    required DateTime now,
  }) => scoreHistory(
    watchId,
    windowStart: now.subtract(const Duration(days: 60)),
  );

  @override
  Future<int> count(String watchId, {required DateTime since}) async {
    if (uid.isEmpty) return 0;
    final query = _since(watchId, since);
    try {
      return await _countOf(query);
    } on Object catch (e) {
      if (!isUnreachable(e)) rethrow;
      // Offline: count what the cache holds.
      final cached = await query.get(const GetOptions(source: Source.cache));
      return cached.docs.length;
    }
  }

  @override
  Future<void> add(Check check) async {
    if (uid.isEmpty) return;
    final ref = _col(check.watchId).doc(check.id);
    try {
      if ((await ref.get()).exists) return;
    } on Object catch (e) {
      // Offline and not cached: write anyway, the server decides.
      if (!isUnreachable(e)) rethrow;
    }
    final batch = firestore.batch()
      ..set(ref, FirestoreMappers.checkCreate(check));
    await _writer.commit(batch);
  }

  @override
  Future<void> deleteForWatch(String watchId) async {
    if (uid.isEmpty) return;
    final snap = await _col(watchId).get();
    await _writer.deleteAll(firestore, [
      for (final d in snap.docs) d.reference,
    ]);
  }
}
