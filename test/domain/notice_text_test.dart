import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/alert_policy.dart';
import 'package:lookout/domain/board_alert_policy.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/models/alert_notice.dart';
import 'package:lookout/domain/notice_text.dart';
import 'package:lookout/domain/short_title.dart';

void main() {
  const evil = 'Jazz\u202Enight\u200B\u0007\u2066, Ctr';

  test('clean strips control and bidi characters and collapses spaces', () {
    expect(NoticeText.clean('a\u202Eb\u0000c\n d\u200F'), 'abc d');
  });

  test(
    'the T07 title rule uses the same set, including soft hyphen and tags',
    () {
      for (final c in [
        0x0A,
        0x7F,
        0x85,
        0x00AD,
        0x202E,
        0x2066,
        0xE0001,
        0xE007F,
      ]) {
        expect(IntentParser.strippedRune(c), isTrue, reason: '$c');
        expect(NoticeText.strippedRune(c), isTrue, reason: '$c');
      }
      for (final c in [0x41, 0x20AC, 0x1F600, 0xE0080]) {
        expect(IntentParser.strippedRune(c), isFalse, reason: '$c');
      }
    },
  );

  test('line and paragraph separators become spaces, tags vanish', () {
    expect(NoticeText.clean('a\u2028b\u2029c'), 'a b c');
    expect(NoticeText.clean('a\u00ADb\u{E0041}c'), 'abc');
  });

  test('shortTitle strips control and bidi characters', () {
    expect(shortTitle(evil), 'Jazznight');
  });

  test('board alert notice title and reason carry no control or bidi', () {
    final alert = BoardAlert(
      boardId: 'b1',
      targetId: 't1',
      day: DateTime.utc(2026, 11, 29),
      seenBy: 3,
      reason: '${shortTitle(evil)} on sale. Seen by 3 members.',
    );
    final notice = AlertPolicy.boardAlert(alert, 'Con\u202Ecerts\u0085');
    expect(notice.kind, NoticeKind.boardAlert);
    expect(notice.title, 'Board: Concerts');
    expect(notice.body, 'Jazznight on sale. Seen by 3 members.');
  });
}
