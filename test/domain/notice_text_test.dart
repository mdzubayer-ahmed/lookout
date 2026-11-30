import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/alert_policy.dart';
import 'package:lookout/domain/board_alert_policy.dart';
import 'package:lookout/domain/models/alert_notice.dart';
import 'package:lookout/domain/notice_text.dart';
import 'package:lookout/domain/short_title.dart';

void main() {
  const evil = 'Jazz‮night​\u0007⁦, Ctr';

  test('clean strips control and bidi characters and collapses spaces', () {
    expect(NoticeText.clean('a‮b\u0000c\n d‏'), 'abc d');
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
    final notice = AlertPolicy.boardAlert(alert, 'Con‮certs\u0085');
    expect(notice.kind, NoticeKind.boardAlert);
    expect(notice.title, 'Board: Concerts');
    expect(notice.body, 'Jazznight on sale. Seen by 3 members.');
  });
}
