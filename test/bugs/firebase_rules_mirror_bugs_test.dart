import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/display_name.dart';
import 'package:lookout/domain/link_rules.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/watch_card.dart';
import 'package:lookout/domain/watch_draft_validator.dart';

/// App-side validators that mirror firestore.rules, checked against the
/// rules' own limits. The fake repositories accept whatever the validators
/// pass; the Firestore repositories are refused by the rules.
void main() {
  // BUG: B63. WatchDraftValidator.validate (watch_draft_validator.dart:64)
  // checks the 2048 limit on the RAW link (LinkRules.problem,
  // link_rules.dart:29) but stores LinkRules.normalize(link)
  // (link_rules.dart:21), which is `Uri.parse(link).toString()` and
  // percent-encodes every non-ASCII character (é -> %C3%A9, 1 -> 6 chars)
  // and characters such as " < > | { }. A 1,796-character link with 60
  // accented letters (a French product slug) passes, is stored as 2,096
  // characters, and firestore.rules validUrl (`u.size() <= 2048`, line 36)
  // refuses the watch create (and the board target create). On the fake
  // backend the watch saves; on Firebase Confirm value fails with a generic
  // error. Expected: the stored (normalised) link is what is checked.
  test('B63 a link that passes validation is stored within 2048 chars', () {
    final link =
        'https://boutique.example.ca/fr/${'équipement-' * 60}'
        '?ref=${'a' * 1100}';
    expect(link.length, lessThanOrEqualTo(LinkRules.maxLength));
    const base = WatchCard(
      type: WatchType.price,
      title: 'Casque de hockey',
      conditionKind: ConditionKind.goodDeal,
    );
    for (final board in [false, true]) {
      final check = WatchDraftValidator.validate(
        base.copyWith(link: () => link),
        board: board,
      );
      final stored = check is CardValid ? check.draft.sourceUrl : null;
      expect(
        stored == null || stored.length <= 2048,
        isTrue,
        reason:
            'board: $board, raw ${link.length} chars, stored '
            '${stored?.length} chars (rules validUrl: size() <= 2048)',
      );
    }
  });

  // BUG: B64. DisplayName.isValidKey (display_name.dart:82) caps the
  // names/{key} id at 120 CODE POINTS (`key.runes.length <= 120`), but
  // firestore.rules member create checks `nameKey.size() <= 120` (line 156),
  // and the rules' size() counts UTF-16 code units (test/rules/
  // user-data.test.js:55-57: 161 astral characters = 322 units is denied at
  // 320). A member name whose key has astral characters (emoji, CJK
  // Extension B) and an NFKD-expanding ligature passes DisplayName.member,
  // so createBoard / joinWithCode write a batch the rules refuse: joining
  // shows "name taken" for a free name (firestore_board_repository.dart
  // :366) and createBoard shows a network error; the fake accepts it.
  // Expected: a name accepted by DisplayName.member has a key of at most
  // 120 UTF-16 units.
  test('B64 an accepted member name has a key the rules accept', () {
    final raw = '${'\u{FDFA}' * 6}${'\u{1F600}' * 7}';
    final name = DisplayName.member(raw);
    final key = name == null ? null : DisplayName.key(name);
    expect(
      key == null || key.length <= 120,
      isTrue,
      reason:
          'name accepted, key is ${key?.runes.length} code points but '
          '${key?.length} UTF-16 units (rules nameKey.size() <= 120)',
    );
  });
}
