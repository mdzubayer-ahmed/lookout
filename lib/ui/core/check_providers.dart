import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/repository_providers.dart';
import '../../domain/deal_score.dart';
import '../../domain/models/check.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/watch.dart';

/// The checks watch details needs: the 60-day window, live, plus the two
/// older ones the deal score reaches back for (the earliest check and the
/// newest lower one), read once. The whole history is never read.
final watchChecksProvider = StreamProvider.autoDispose
    .family<List<Check>, String>((ref, id) async* {
      final start = ref
          .watch(clockProvider)()
          .subtract(const Duration(days: 60));
      final repository = ref.watch(checkRepositoryProvider);
      final older = [
        for (final c in await repository.dealScoreInputs(
          id,
          now: ref.read(clockProvider)(),
        ))
          if (c.checkedAt.isBefore(start)) c,
      ];
      await for (final window in repository.forWatch(id, since: start)) {
        yield [...older, ...window];
      }
    });

/// Bounded deal score input of one watch: the 60-day window, the earliest
/// check and the newest lower one (a few documents, not the history). Keyed
/// on the watch's last check time so a new reading reads it again.
final dealScoreInputsProvider = FutureProvider.autoDispose
    .family<List<Check>, ({String id, DateTime? lastCheckedAt})>(
      (ref, key) => ref
          .watch(checkRepositoryProvider)
          .dealScoreInputs(key.id, now: ref.watch(clockProvider)()),
    );

/// The deal score of [watch] now, or null for types without a price or while
/// the checks load. Never stored (SPEC 4.3).
DealScore? dealScoreFor(Ref ref, Watch watch, DateTime now) {
  if (!watch.type.hasChart) return null;
  final checks = ref
      .watch(
        dealScoreInputsProvider((
          id: watch.id,
          lastCheckedAt: watch.lastCheckedAt,
        )),
      )
      .value;
  return checks == null ? null : DealScore.from(checks, now);
}
