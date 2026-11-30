import 'condition.dart';
import 'enums.dart';

/// A watch card before its value is confirmed: what the New watch screen
/// hands to Confirm value. Saving it with a [Candidate] makes a Watch.
class WatchDraft {
  const WatchDraft({
    required this.type,
    required this.title,
    required this.sourceUrl,
    required this.condition,
  });

  final WatchType type;
  final String title;
  final String sourceUrl;
  final Condition condition;

  @override
  bool operator ==(Object other) =>
      other is WatchDraft &&
      other.type == type &&
      other.title == title &&
      other.sourceUrl == sourceUrl &&
      other.condition == condition;

  @override
  int get hashCode => Object.hash(type, title, sourceUrl, condition);

  @override
  String toString() => 'WatchDraft(${type.name}, $title)';
}
