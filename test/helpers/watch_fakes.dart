import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_check_repository.dart';
import 'package:lookout/data/repositories/fake_watch_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/data/repositories/sample_data.dart';

/// A fixed "now" so SPEC section 6 numbers hold in every test.
final testNow = DateTime(2026, 11, 29, 12, 0);

/// Seeded fakes plus the provider overrides that install them.
class WatchFakes {
  WatchFakes({DateTime? now, bool seeded = true}) : now = now ?? testNow {
    final data = SampleData(this.now);
    checks = FakeCheckRepository(checks: seeded ? data.checks : const []);
    watches = FakeWatchRepository(
      checks: checks,
      watches: seeded ? data.watches : const [],
      clock: () => this.now,
    );
  }

  /// The test clock; move it to simulate time passing.
  DateTime now;
  late final FakeCheckRepository checks;
  late final FakeWatchRepository watches;
  final auth = FakeAuthRepository(signedInEmail: 'ana@mun.ca');

  List<Override> get overrides => [
    authRepositoryProvider.overrideWithValue(auth),
    clockProvider.overrideWithValue(() => now),
    watchRepositoryProvider.overrideWithValue(watches),
    checkRepositoryProvider.overrideWithValue(checks),
  ];
}
