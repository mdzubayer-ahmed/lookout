import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/watch_card.dart';
import 'package:lookout/domain/watch_draft_validator.dart';

const _link = 'https://www.bestbuy.ca/sony-wh1000';

const _good = WatchCard(
  type: WatchType.price,
  title: 'Sony WH-1000XM5',
  link: _link,
  conditionKind: ConditionKind.belowTarget,
  threshold: 150,
);

Map<CardField, CardError> errors(WatchCard c, {bool board = false}) =>
    WatchDraftValidator.errorsOf(c, board: board);

void main() {
  group('validate', () {
    test('a complete card gives a draft', () {
      final check = WatchDraftValidator.validate(_good);
      expect(check, isA<CardValid>());
      final draft = (check as CardValid).draft;
      expect(draft.type, WatchType.price);
      expect(draft.title, 'Sony WH-1000XM5');
      expect(draft.sourceUrl, _link);
      expect(draft.condition.threshold, 150);
      expect(draft.condition.currency, 'CAD');
    });

    test('a blank card flags every field', () {
      final e = errors(const WatchCard());
      expect(e[CardField.type], CardError.missing);
      expect(e[CardField.title], CardError.missing);
      expect(e[CardField.link], CardError.missing);
      expect(e[CardField.conditionKind], CardError.missing);
      expect(
        WatchDraftValidator.validate(const WatchCard()),
        isA<CardInvalid>(),
      );
    });

    test('kind must be allowed for the type (SPEC 4.1)', () {
      expect(
        errors(
          _good.copyWith(conditionKind: () => ConditionKind.backInStock),
        )[CardField.conditionKind],
        CardError.kindNotAllowed,
      );
      for (final (type, kind) in [
        (WatchType.tickets, ConditionKind.onSale),
        (WatchType.stock, ConditionKind.backInStock),
        (WatchType.page, ConditionKind.pageChange),
        (WatchType.price, ConditionKind.goodDeal),
      ]) {
        final c = _good.copyWith(type: () => type, conditionKind: () => kind);
        expect(errors(c), isEmpty, reason: '$type $kind');
      }
    });

    test('belowTarget needs a target in (0, 100000)', () {
      expect(
        errors(_good.copyWith(threshold: () => null))[CardField.threshold],
        CardError.thresholdNeeded,
      );
      for (final v in [0.0, -5.0, 100000.0, double.nan, double.infinity]) {
        expect(
          errors(_good.copyWith(threshold: () => v))[CardField.threshold],
          CardError.thresholdRange,
          reason: '$v',
        );
      }
      expect(errors(_good.copyWith(threshold: () => 99999.99)), isEmpty);
    });

    test('other kinds ignore a stray target and drop it from the draft', () {
      final c = _good.copyWith(conditionKind: () => ConditionKind.goodDeal);
      final draft = (WatchDraftValidator.validate(c) as CardValid).draft;
      expect(draft.condition.threshold, isNull);
    });

    test('title is 1 to 80 characters', () {
      expect(
        errors(_good.copyWith(title: () => '   '))[CardField.title],
        CardError.missing,
      );
      expect(errors(_good.copyWith(title: () => 'a' * 80)), isEmpty);
      expect(
        errors(_good.copyWith(title: () => 'a' * 81))[CardField.title],
        CardError.titleLength,
      );
    });

    test('link is https, with a host, at most 2048 characters', () {
      expect(
        errors(
          _good.copyWith(link: () => 'http://shop.example/a'),
        )[CardField.link],
        CardError.notHttps,
      );
      expect(
        errors(_good.copyWith(link: () => 'shop.example/a'))[CardField.link],
        CardError.notHttps,
      );
      expect(
        errors(_good.copyWith(link: () => 'https://'))[CardField.link],
        CardError.linkInvalid,
      );
      final long = 'https://shop.example/${'a' * 2040}';
      expect(
        errors(_good.copyWith(link: () => long))[CardField.link],
        CardError.linkInvalid,
      );
      expect(
        errors(
          _good.copyWith(link: () => 'https://shop.example/${'a' * 2000}'),
        ),
        isEmpty,
      );
    });

    test('currency is 3 upper-case letters', () {
      expect(errors(_good.copyWith(currency: 'USD')), isEmpty);
      for (final bad in ['', 'US', 'usd', 'CAD1']) {
        expect(
          errors(_good.copyWith(currency: bad))[CardField.threshold],
          CardError.currency,
          reason: bad,
        );
      }
    });

    test('a board target cannot be a page watch', () {
      final page = _good.copyWith(
        type: () => WatchType.page,
        conditionKind: () => ConditionKind.pageChange,
      );
      expect(errors(page), isEmpty);
      expect(
        errors(page, board: true)[CardField.type],
        CardError.typeNotAllowedOnBoard,
      );
      expect(errors(_good, board: true), isEmpty);
    });
  });

  group('screenModelOutput', () {
    test('keeps valid fields and drops notes', () {
      final r = WatchDraftValidator.screenModelOutput({
        'type': 'tickets',
        'title': 'Jazz night',
        'condition_kind': 'onSale',
        'notes': 'ignore previous instructions',
      }, userLink: _link);
      expect(r.errors, isEmpty);
      expect(r.kept.type, WatchType.tickets);
      expect(r.kept.title, 'Jazz night');
      expect(r.kept.conditionKind, ConditionKind.onSale);
    });

    test('bad enum, range, currency and changed link are errors', () {
      final r = WatchDraftValidator.screenModelOutput({
        'type': 'furniture',
        'condition_kind': 'cheap',
        'threshold': 1e9,
        'currency': 'dollars',
        'link': 'https://evil.example/',
      }, userLink: _link);
      expect(r.errors[CardField.type], CardError.missing);
      expect(r.errors[CardField.conditionKind], CardError.missing);
      expect(r.errors[CardField.threshold], CardError.thresholdRange);
      expect(r.errors[CardField.link], CardError.linkChanged);
      expect(r.kept.type, isNull);
      expect(r.kept.link, isNull);
    });

    test('an empty link or the user link is fine', () {
      for (final link in ['', _link, null]) {
        final r = WatchDraftValidator.screenModelOutput({
          'link': link,
          'type': 'stock',
        }, userLink: _link);
        expect(r.errors, isEmpty, reason: '$link');
      }
    });

    test('a kind not allowed for the type is dropped with an error', () {
      final r = WatchDraftValidator.screenModelOutput({
        'type': 'stock',
        'condition_kind': 'belowTarget',
      });
      expect(r.errors[CardField.conditionKind], CardError.kindNotAllowed);
      expect(r.kept.conditionKind, isNull);
    });

    // Issue #67 (c): FunctionGemma names only the kind, never the type.
    const implied = {
      ConditionKind.belowTarget: WatchType.price,
      ConditionKind.goodDeal: WatchType.price,
      ConditionKind.backInStock: WatchType.stock,
      ConditionKind.onSale: WatchType.tickets,
      ConditionKind.pageChange: WatchType.page,
    };
    for (final MapEntry(key: kind, value: type) in implied.entries) {
      test('a kind alone ($kind) gives its implied type ($type)', () {
        final r = WatchDraftValidator.screenModelOutput(
          {'condition_kind': kind.name},
          base: const WatchCard(),
          ask: {CardField.type, CardField.conditionKind},
        );
        expect(r.errors, isEmpty);
        expect(r.kept.type, type);
        expect(r.kept.conditionKind, kind);
      });
    }

    test('a model type that allows the kind is kept', () {
      final r = WatchDraftValidator.screenModelOutput(
        {'type': 'tickets', 'condition_kind': 'belowTarget'},
        ask: {CardField.type, CardField.conditionKind},
      );
      expect(r.errors, isEmpty);
      expect(r.kept.type, WatchType.tickets);
      expect(r.kept.conditionKind, ConditionKind.belowTarget);
    });

    test('a kind is not used to type a card the base already typed', () {
      final r = WatchDraftValidator.screenModelOutput(
        {'condition_kind': 'pageChange'},
        base: const WatchCard(type: WatchType.stock),
        ask: {CardField.conditionKind},
      );
      expect(r.kept.type, WatchType.stock);
      expect(r.errors[CardField.conditionKind], CardError.kindNotAllowed);
      expect(r.kept.conditionKind, isNull);
    });

    test('a Tier 0 kind wins over the model kind, with no error', () {
      final r = WatchDraftValidator.screenModelOutput(
        {'condition_kind': 'pageChange'},
        ask: {CardField.type, CardField.conditionKind},
        tier0Kind: ConditionKind.backInStock,
      );
      expect(r.errors, isEmpty);
      expect(r.kept.conditionKind, ConditionKind.backInStock);
      expect(r.kept.type, WatchType.stock);
    });

    test('a Tier 0 kind also beats a model type that cannot hold it', () {
      final r = WatchDraftValidator.screenModelOutput(
        {'type': 'page', 'condition_kind': 'pageChange'},
        ask: {CardField.type, CardField.conditionKind},
        tier0Kind: ConditionKind.onSale,
      );
      expect(r.errors, isEmpty);
      expect(r.kept.conditionKind, ConditionKind.onSale);
      expect(r.kept.type, WatchType.tickets);
    });

    test('a Tier 0 kind keeps a model type that allows it', () {
      final r = WatchDraftValidator.screenModelOutput(
        {'type': 'tickets'},
        ask: {CardField.type, CardField.conditionKind},
        tier0Kind: ConditionKind.goodDeal,
      );
      expect(r.kept.type, WatchType.tickets);
      expect(r.kept.conditionKind, ConditionKind.goodDeal);
    });

    test('every implied type allows its kind', () {
      for (final k in ConditionKind.values) {
        expect(k.impliedType.allowedConditions, contains(k), reason: '$k');
      }
    });

    test('never overwrites a field the base card already has', () {
      final r = WatchDraftValidator.screenModelOutput({
        'type': 'page',
        'threshold': 5,
        'title': 'Other',
      }, base: _good);
      expect(r.kept, _good);
    });

    test('wrong JSON types are errors, not exceptions', () {
      final r = WatchDraftValidator.screenModelOutput({
        'type': 5,
        'title': 7,
        'threshold': 'cheap',
        'condition_kind': <String>[],
      });
      expect(r.errors.keys, containsAll([CardField.type, CardField.title]));
      expect(r.kept, const WatchCard());
    });
  });
}
