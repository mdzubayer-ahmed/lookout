/// Rules for the Ticketmaster key the user types in Settings (D27).
abstract final class TicketmasterKey {
  static final _shape = RegExp(r'^[A-Za-z0-9]{8,64}$');

  /// The key without surrounding whitespace.
  static String clean(String raw) => raw.trim();

  /// True when [raw], trimmed, is 8 to 64 letters or digits.
  static bool isValid(String raw) => _shape.hasMatch(clean(raw));
}

/// Thrown by a repository when the key does not pass [TicketmasterKey.isValid].
/// It never carries the key.
class InvalidTicketmasterKey implements Exception {
  const InvalidTicketmasterKey();

  @override
  String toString() => 'InvalidTicketmasterKey';
}
