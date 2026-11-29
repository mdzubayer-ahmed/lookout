import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/repository_providers.dart';
import '../../domain/deal_score.dart';
import '../../domain/models/check.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/watch.dart';

/// Every check of a watch, live. The deal score needs the first check (for
/// N) as well as the 60-day window, and filters the window itself.
final watchChecksProvider = StreamProvider.autoDispose
    .family<List<Check>, String>(
      (ref, id) => ref
          .watch(checkRepositoryProvider)
          .forWatch(id, since: DateTime.utc(2000)),
    );

/// The deal score of [watch] now, or null for types without a price or while
/// the checks load. Never stored (SPEC 4.3).
DealScore? dealScoreFor(Ref ref, Watch watch, DateTime now) {
  if (!watch.type.hasChart) return null;
  final checks = ref.watch(watchChecksProvider(watch.id)).value;
  return checks == null ? null : DealScore.from(checks, now);
}
