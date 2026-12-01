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
  }, skip: 'B51: Edit sheet target refuses "1,299" and "129,99"');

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
  }, skip: 'B52: New watch title limit counts UTF-16 units, not characters');
}
