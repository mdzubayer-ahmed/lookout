import '../../domain/models/board.dart';
import '../../domain/models/board_check.dart';
import '../../domain/models/board_target.dart';
import '../../domain/models/condition.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/locator.dart';
import '../../domain/models/member.dart';
import '../../domain/models/source_read.dart';

/// The boards of SPEC section 6, for the signed-in user [uid]: owner of
/// "Concerts in St. John's", member of the other two. Counts are 8/3, 12/5
/// and 21/9. Checks are relative to [now].
class SampleBoards {
  SampleBoards(this.now, this.uid) {
    _build();
  }

  final DateTime now;
  final String uid;

  /// The first fake account (FakeAuthRepository numbers uids from 1): the
  /// demo user who owns "Concerts in St. John's". Another account has to join
  /// with the code, like a real student would.
  static const demoUid = 'fake-uid-1';

  /// The signed-in user's name on every sample board.
  static const myName = 'Ana';
  static const concertsId = 'b-concerts';
  static const concertsCode = 'K7P-29Q';
  static const winterId = 'b-winter';
  static const winterCode = 'H4M-7WX';
  static const textbooksId = 'b-textbooks';
  static const textbooksCode = 'R9D-3FB';
  static const jazzId = 't-jazz';
  static const comedyId = 't-comedy';
  static const hockeyId = 't-hockey';

  /// What the fake page source answers for the Concerts targets, so "Add my
  /// check" and the daily run record the numbers the board already shows:
  /// Jazz night $79, Comedy not on sale, Hockey $52.
  static const sourceReads = <String, SourceRead>{
    'https://example.com/$jazzId': ValueRead(value: 79, inStock: true),
    'https://example.com/$comedyId': ValueRead(inStock: false),
    'https://example.com/$hockeyId': ValueRead(value: 52, inStock: true),
  };

  static const _names = [
    'Maya', 'Liam', 'Noor', 'Chen', 'Sofia', 'Omar', 'Priya', 'Jon',
    'Aisha', 'Tomas', 'Grace', 'Ravi', 'Elena', 'Marcus', 'Yuki', 'Dana',
    'Felix', 'Hana', 'Idris', 'Kofi', 'Lena', //
  ];

  /// The uid of a sample member by name ("Maya" -> "u-maya").
  static String uidOf(String name) => 'u-${name.toLowerCase()}';

  final boards = <Board>[];

  /// By board id, owner first.
  final members = <String, List<Member>>{};
  final targets = <BoardTarget>[];
  final checks = <BoardCheck>[];

  DateTime get _today => BoardCheck.dayOf(now);

  void _build() {
    _board(concertsId, "Concerts in St. John's", concertsCode, uid, 8, 10);
    _board(winterId, 'Winter gear deals', winterCode, uidOf('Sam'), 12, 20);
    _board(
      textbooksId,
      'Textbooks, Winter 2027',
      textbooksCode,
      uidOf('Priya'),
      21,
      30,
    );

    _target(
      concertsId,
      jazzId,
      "Jazz night, Mary Brown's Ctr",
      WatchType.tickets,
      const Condition(kind: ConditionKind.onSale),
    );
    _target(
      concertsId,
      comedyId,
      'Comedy show, Arts & Culture',
      WatchType.tickets,
      const Condition(kind: ConditionKind.onSale),
    );
    _target(
      concertsId,
      hockeyId,
      'Hockey game, Mile One Centre',
      WatchType.tickets,
      const Condition(kind: ConditionKind.belowTarget, threshold: 45),
    );
    const winter = [
      'Winter boots, size 9',
      'Parka, Canada Goose',
      'Snow tires 205/55R16',
      'Ski pass, Marble Mountain',
      'Heated gloves',
    ];
    for (var i = 0; i < winter.length; i++) {
      _target(
        winterId,
        't-winter-$i',
        winter[i],
        WatchType.price,
        const Condition(kind: ConditionKind.goodDeal),
      );
    }
    const books = [
      'COMP 4768 textbook',
      'Calculus, 8th edition',
      'Organic chemistry',
      'Intro to psychology',
      'Statistics for engineers',
      'Technical writing',
      'Physics for scientists',
      'Linear algebra',
      'Microeconomics',
    ];
    for (var i = 0; i < books.length; i++) {
      _target(
        textbooksId,
        't-book-$i',
        books[i],
        WatchType.price,
        const Condition(kind: ConditionKind.goodDeal),
      );
    }

    // Jazz: on sale since two days ago, seen by 3 today, from $79.
    const jazz = [null, null, 89.0, 85.0, 79.0];
    _history(
      jazzId,
      jazz,
      ['Maya', 'Liam', 'Noor'],
      today: const [79.0, 79.0, 82.0],
    );
    // Comedy: not on sale yet, seen by 2 today.
    _history(
      comedyId,
      const [null, null, null, null, null],
      ['Maya', 'Liam'],
      today: const [null, null],
    );
    // Hockey: one member checked today.
    _history(hockeyId, const [], ['Noor'], today: const [52.0]);
  }

  void _board(
    String id,
    String name,
    String code,
    String ownerId,
    int memberCount,
    int ageDays,
  ) {
    final created = now.subtract(Duration(days: ageDays));
    boards.add(
      Board(
        id: id,
        name: name,
        ownerId: ownerId,
        joinCode: code,
        createdAt: created,
      ),
    );
    final list = <Member>[];
    Member of(String mid, String mname, MemberRole role) => Member(
      uid: mid,
      name: mname,
      role: role,
      code: code,
      joinedAt: created,
    );
    list.add(
      ownerId == uid
          ? of(uid, myName, MemberRole.owner)
          : of(ownerId, _nameOf(ownerId), MemberRole.owner),
    );
    if (ownerId != uid) list.add(of(uid, myName, MemberRole.member));
    for (final n in _names) {
      if (list.length == memberCount) break;
      if (list.any((m) => m.uid == uidOf(n))) continue;
      list.add(of(uidOf(n), n, MemberRole.member));
    }
    members[id] = list;
  }

  static String _nameOf(String memberUid) =>
      _names.firstWhere((n) => uidOf(n) == memberUid, orElse: () => 'Sam');

  void _target(
    String boardId,
    String id,
    String title,
    WatchType type,
    Condition condition,
  ) {
    targets.add(
      BoardTarget(
        id: id,
        boardId: boardId,
        title: title,
        type: type,
        sourceUrl: 'https://example.com/$id',
        sourceKind: SourceKind.jsonld,
        locator: const Locator(path: r'jsonld/0/offers/price'),
        condition: condition,
        createdAt: now.subtract(const Duration(days: 20)),
      ),
    );
  }

  /// [past] values for the days before today (oldest first, the last one is
  /// yesterday), checked by the first [who] member; [today] one per member.
  void _history(
    String targetId,
    List<double?> past,
    List<String> who, {
    required List<double?> today,
  }) {
    void add(String name, int daysAgo, double? value, int minute) {
      final at = _today
          .subtract(Duration(days: daysAgo))
          .add(Duration(minutes: minute));
      checks.add(
        BoardCheck(
          id: BoardCheck.idFor(uidOf(name), at),
          targetId: targetId,
          uid: uidOf(name),
          checkedAt: at,
          value: value,
          inStock: value != null,
        ),
      );
    }

    for (var i = 0; i < past.length; i++) {
      add(who.first, past.length - i, past[i], 5);
    }
    for (var i = 0; i < today.length; i++) {
      add(who[i], 0, today[i], 10 + i);
    }
  }
}
