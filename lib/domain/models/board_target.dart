import 'condition.dart';
import 'enums.dart';
import 'locator.dart';
import 'watch.dart';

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

  /// This target as a watch, so [SourceRepository.read] can read it. It has
  /// no last value: a reading never starts from another member's value.
  Watch asWatch() => Watch(
    id: id,
    type: type,
    title: title,
    sourceUrl: sourceUrl,
    sourceKind: sourceKind,
    locator: locator,
    condition: condition,
    status: WatchStatus.active,
    createdAt: createdAt,
  );

  /// The document body stored at `boards/{bid}/targets/{tid}`: exactly the
  /// keys firestore.rules allows on create (the id and board id are in the
  /// path).
  Map<String, Object?> toMap() => {
    'title': title,
    'type': type.name,
    'sourceUrl': sourceUrl,
    'sourceKind': sourceKind.name,
    'locator': {'path': locator.path, 'index': locator.index},
    'condition': {
      'kind': condition.kind.name,
      if (condition.threshold != null) 'threshold': condition.threshold,
      'currency': condition.currency,
    },
    'createdAt': createdAt,
  };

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
