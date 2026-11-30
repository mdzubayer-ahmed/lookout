/// Ids of checks, so a repeated run never saves a second check (SPEC 4.4).
abstract final class CheckIds {
  /// One scheduled check per watch per UTC day: `<watchId>_<yyyy-MM-dd>`.
  static String daily(String watchId, DateTime now) {
    final u = now.toUtc();
    final m = u.month.toString().padLeft(2, '0');
    final d = u.day.toString().padLeft(2, '0');
    return '${watchId}_${u.year.toString().padLeft(4, '0')}-$m-$d';
  }

  /// A Check now reading: unique to the microsecond.
  static String manual(String watchId, DateTime now) =>
      '${watchId}_${now.toUtc().microsecondsSinceEpoch}';
}
