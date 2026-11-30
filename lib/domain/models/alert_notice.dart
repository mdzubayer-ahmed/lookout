/// What kind of notification (SPEC screen 6).
enum NoticeKind { watchAlert, boardAlert, needsAttention }

/// One notification to show: text, the route a tap opens, and the keys that
/// keep it from repeating. Built by the alert policy; shown by the alert
/// center. The payload is only the route (SPEC screen 6).
class AlertNotice {
  const AlertNotice({
    required this.kind,
    required this.title,
    required this.body,
    required this.route,
    this.repeatKey,
    this.dedupeKey,
  });

  final NoticeKind kind;
  final String title;
  final String body;

  /// `/watches/<id>` or `/boards/<id>`.
  final String route;

  /// `watch:<id>` or `board:<bid>:<tid>`: Repeat alert after applies. Null
  /// for the needs-attention notice, which is sent once per transition.
  final String? repeatKey;

  /// Board target-day key `board:<bid>:<tid>:<yyyy-MM-dd>`: alerts once.
  final String? dedupeKey;

  /// Stable 31-bit id (FNV-1a), so the same item replaces its own earlier
  /// notification instead of stacking.
  int get notificationId {
    var h = 0x811c9dc5;
    final text = '${kind.name}|${dedupeKey ?? repeatKey ?? route}';
    for (final unit in text.codeUnits) {
      h = ((h ^ unit) * 0x01000193) & 0xffffffff;
    }
    return h & 0x7fffffff;
  }

  @override
  String toString() => 'AlertNotice(${kind.name}, $route)';
}
