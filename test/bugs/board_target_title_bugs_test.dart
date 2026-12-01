import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/watch_card.dart';
import 'package:lookout/domain/watch_draft_validator.dart';

// BUG: B46. A title with an emoji variation selector (U+FE0F, which Android
// keyboards add to emoji such as "❤️", "☕️", "🎟️") passes
// WatchDraftValidator.validate and is kept by IntentParser.normalize, but
// firestore.rules cleanText (firestore.rules:52) forbids U+FE00-U+FE0F. The
// board target create (firestore.rules:206) and the watch create
// (firestore.rules:58) are then denied, and Confirm value shows
// "No connection. Try again." on every Save. Confirmed on the Firestore
// emulator: title 'Jazz night ❤' allowed, 'Jazz night ❤️'
// denied. Expected: the validator strips (or refuses) every code point the
// rule refuses, as DisplayName already does for member names.
void main() {
  test(
    'a board target title with U+FE0F is stored without it',
    () {
      const card = WatchCard(
        type: WatchType.tickets,
        title: 'Jazz night ❤️',
        link: 'https://shop.example/jazz',
        conditionKind: ConditionKind.onSale,
      );
      final check = WatchDraftValidator.validate(card, board: true);
      // Either refused on the card, or saved without the selector.
      if (check is CardValid) {
        expect(check.draft.title.runes, isNot(contains(0xFE0F)));
      } else {
        expect(check, isA<CardInvalid>());
      }
    },
    skip: 'B46: titles with U+FE0F pass the validator but the rules deny them',
  );
}
