import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/watch_card.dart';
import 'package:lookout/domain/price_text.dart';
import 'package:lookout/domain/watch_draft_validator.dart';
import 'package:lookout/ui/watch_details/view_models/watch_details_view_model.dart';

void main() {
  // BUG: B51. WatchEditRules.parseTarget (watch_details_view_model.dart:380)
  // is `double.tryParse(text.trim().replaceFirst(r'$', ''))`, so the Edit
  // sheet refuses targets that New watch accepts through
  // PriceText.parseAmount: "1,299" (thousands comma), "129,99" (French
  // decimal comma), "1 299,99". Save stays disabled with no error text.
  // Expected: the Edit sheet reads a target the same way New watch does.
  test('B51 the Edit sheet accepts the targets New watch accepts', () {
    for (final text in ['1,299', '129,99', '1 299,99', r'$1,299.99']) {
      expect(PriceText.parseAmount(text), isNotNull, reason: text);
      expect(
        WatchEditRules.parseTarget(text),
        PriceText.parseAmount(text),
        reason: text,
      );
    }
  });

  // BUG: B52. WatchDraftValidator.errorsOf (watch_draft_validator.dart:88)
  // checks `title.length > maxTitle`, which counts UTF-16 code units, not
  // characters (SPEC 4.7 "Titles 1-80 chars"). A 41-emoji title, or an
  // 80-letter French title typed with decomposed accents (NFD, two code
  // units per accented letter), gets "Use 1 to 80 characters." on New watch
  // and Next stays disabled, while the Edit sheet (WatchEditRules.validTitle
  // counts characters) and firestore.rules (cleanText(title, 320)) accept it.
  // Expected: the title limit counts user-perceived characters.
  test('B52 a 41-emoji title is within the 80-character limit', () {
    final title = List.filled(41, '\u{1F3B7}').join(); // 41 saxophones
    expect(WatchEditRules.validTitle(title), isTrue);
    final card = WatchCard(
      type: WatchType.tickets,
      title: title,
      link: 'https://shop.example/jazz',
      conditionKind: ConditionKind.onSale,
    );
    expect(WatchDraftValidator.errorsOf(card), isEmpty);
  });

  // Review H1/H2: the stored title is limited to 80 characters AND 320
  // UTF-16 units (firestore.rules cleanText(title, 320)).
  test('B52 80 characters of 6 code units are over the 320-unit limit', () {
    final title = '\u{20000}\u{1D167}\u{1D167}' * 80; // 80 graphemes, 480 units
    final card = WatchCard(
      type: WatchType.tickets,
      title: title,
      link: 'https://shop.example/jazz',
      conditionKind: ConditionKind.onSale,
    );
    expect(
      WatchDraftValidator.errorsOf(card)[CardField.title],
      CardError.titleLength,
    );
    expect(WatchEditRules.validTitle(title), isFalse);
  });

  test('Edit sheet title with U+FE0F and bidi marks is valid once stored', () {
    expect(WatchEditRules.validTitle('Sony\u202E head\uFE0Fphones'), isTrue);
    expect(WatchEditRules.validTitle('\uFE0F'), isFalse);
  });
}
