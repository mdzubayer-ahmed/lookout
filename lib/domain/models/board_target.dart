import 'condition.dart';
import 'enums.dart';
import 'locator.dart';

/// Something the board watches together (`boards/{bid}/targets/{tid}`).
/// Price, tickets or stock only (SPEC screen 3 with `?board=`).
class BoardTarget {
  BoardTarget({
    required this.id,
    required this.boardId,
    required this.title,
    required this.type,
    required this.sourceUrl,
    required this.sourceKind,
    required this.locator,
    required this.condition,
    required this.createdAt,
  }) : assert(type != WatchType.page, 'board targets are never page watches');

  final String id;
  final String boardId;

  /// 1-80 chars.
  final String title;
  final WatchType type;
  final String sourceUrl;
  final SourceKind sourceKind;
  final Locator locator;
  final Condition condition;
  final DateTime createdAt;

  @override
  bool operator ==(Object other) =>
      other is BoardTarget &&
      other.id == id &&
      other.boardId == boardId &&
      other.title == title &&
      other.type == type &&
      other.sourceUrl == sourceUrl &&
      other.sourceKind == sourceKind &&
      other.locator == locator &&
      other.condition == condition &&
      other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(
    id,
    boardId,
    title,
    type,
    sourceUrl,
    sourceKind,
    locator,
    condition,
    createdAt,
  );

  @override
  String toString() => 'BoardTarget($id, $title)';
}
