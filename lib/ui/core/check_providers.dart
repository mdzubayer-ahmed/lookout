import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/repository_providers.dart';
import '../../domain/deal_score.dart';
import '../../domain/models/check.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/watch.dart';

/// The checks watch details needs: the 60-day window, live, plus the two
/// older ones the deal score reaches back for (the earliest check and the
/// newest lower one), read again for each new check. The whole history is never read.
final watchChecksProvider = StreamProvider.autoDispose
    .family<List<Check>, String>((ref, id) async* {
      final start = ref
          .watch(clockProvider)()
          .subtract(const Duration(days: 60));
      final repository = ref.watch(checkRepositoryProvider);
      final clock = ref.read(clockProvider);
      // Pre-window checks of the deal score inputs, plus the id of the
      // newest check the read saw.
      Future<(List<Check>, String?)> read() async {
        final all = await repository.dealScoreInputs(id, now: clock());
        return (
          [
            for (final c in all)
              if (c.checkedAt.isBefore(start)) c,
          ],
          all.isEmpty ? null : all.last.id,
        );
      }

      var (older, seenId) = await read();
      await for (final window in repository.forWatch(id, since: start)) {
        yield [...older, ...window];
        // The newest pre-window check below the latest value depends on the
        // latest value, so read again when a new check arrives: one bounded
        // read per new check (not only lower ones, because a higher value
        // can also change which older check is the newest lower one).
        final newestId = window.isEmpty ? null : window.last.id;
        if (newestId != null && newestId != seenId) {
          try {
            (older, seenId) = await read();
            yield [...older, ...window];
          } catch (_) {
            // Keep the last older list and carry on; retry on the next check.
            seenId = newestId;
          }
        }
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
