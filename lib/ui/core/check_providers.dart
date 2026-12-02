import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/repository_providers.dart';
import '../../domain/deal_score.dart';
import '../../domain/models/check.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/watch.dart';

/// The checks watch details needs: the 60-day window, live, plus the two
/// older ones the deal score reaches back for (the earliest check and the
/// newest lower one), read again for each new check (one dealScoreInputs read, before the
/// emission). The whole history is never read.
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
        // The newest pre-window check below the latest value depends on the
        // latest value, so read again when a new check arrives, before
        // yielding, so no emission pairs the new check with stale older
        // ones. That is one dealScoreInputs read (the 60-day window plus a
        // couple of documents) per new check, not only for lower ones: a
        // higher value can also change which older check is the newest lower.
        // The first snapshot may come from the local cache. It costs no extra
        // read when its newest check is the one [read] already saw (the
        // usual case), because the newest id is compared, not the snapshot
        // source. Only a cache snapshot older than the server one, or a
        // genuinely new check, reads again. Skipping that read would risk
        // pairing a new check with stale older checks, so it is kept.
        final newestId = window.isEmpty ? null : window.last.id;
        if (newestId != null && newestId != seenId) {
          try {
            (older, seenId) = await read();
          } on Exception {
            // Keep the last older list; the window is still yielded.
            seenId = newestId;
          }
        }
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
