import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_repository.dart';
import 'package:lookout/data/repositories/cascade_ai_repository.dart';
import 'package:lookout/data/services/fake_llm_service.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/watch_card.dart';
import 'package:lookout/domain/watch_draft_validator.dart';

const _link = 'https://shop.example/items/lamp';
const _vague = 'tell me when it is ready';
final _ask = {CardField.type, CardField.conditionKind};

void main() {
  group('adversarial kind strings', () {
    for (final raw in <Object?>[
      'BackInStock',
      'back_in_stock',
      'backinstock',
      ' pageChange',
      '',
      'nonsense',
      7,
      1.5,
      true,
      ['pageChange'],
      {'a': 1},
    ]) {
      test('unusable kind $raw derives no type, errors missing', () {
        final r = WatchDraftValidator.screenModelOutput({
          'condition_kind': raw,
        }, ask: _ask);
        expect(r.kept.type, isNull);
        expect(r.kept.conditionKind, isNull);
        expect(r.errors[CardField.conditionKind], CardError.missing);
      });
    }
    test('null kind: nothing derived, no error', () {
      final r = WatchDraftValidator.screenModelOutput({
        'condition_kind': null,
      }, ask: _ask);
      expect(r.kept.type, isNull);
      expect(r.errors, isEmpty);
    });
    test('kind not asked: ignored, no type derived', () {
      final r = WatchDraftValidator.screenModelOutput(
        {'condition_kind': 'pageChange'},
        ask: {CardField.title},
      );
      expect(r.kept.type, isNull);
    });
    test('hint ignored when kind not asked', () {
      final r = WatchDraftValidator.screenModelOutput(
        {},
        ask: {CardField.title},
        tier0Kind: ConditionKind.onSale,
      );
      expect(r.kept.type, isNull);
      expect(r.kept.conditionKind, isNull);
    });
  });

  group('cascade', () {
    test(
      'retry: attempt 1 derived type is kept, attempt 2 fills title',
      () async {
        final llm = FakeLlmService(
          answers: [
            {'condition_kind': 'goodDeal', 'title': ''},
            {'title': 'Lamp'},
          ],
        );
        final r = await CascadeAiRepository(llm)
            .draftWatch(_vague, link: _link);
        expect(r, isA<DraftFilled>());
        expect(r.card.type, WatchType.price);
        expect(r.card.conditionKind, ConditionKind.goodDeal);
        expect(r.card.title, 'Lamp');
      },
    );
    test('retry after garbage kind then valid kind', () async {
      final llm = FakeLlmService(
        answers: [
          {'condition_kind': 'BackInStock'},
          {'condition_kind': 'backInStock'},
        ],
      );
      final r = await CascadeAiRepository(llm).draftWatch(_vague, link: _link);
      expect(r.card.type, WatchType.stock);
    });
    test('belowTarget alone: price card, threshold left blank', () async {
      final llm = FakeLlmService(
        answers: [
          {'condition_kind': 'belowTarget'},
        ],
      );
      final r = await CascadeAiRepository(llm).draftWatch(_vague, link: _link);
      expect(r.card.type, WatchType.price);
      expect(r.card.threshold, isNull);
      expect(
        WatchDraftValidator.errorsOf(r.card)[CardField.threshold],
        isNotNull,
      );
    });
    test('kind as int on both attempts: DraftFailed', () async {
      final llm = FakeLlmService(
        answers: [
          {'condition_kind': 3},
          {'condition_kind': 3},
        ],
      );
      final r = await CascadeAiRepository(llm).draftWatch(_vague, link: _link);
      expect(r, isA<DraftFailed>());
    });
    test('board: derived page type is flagged', () {
      final card = WatchCard(
        type: WatchType.page,
        conditionKind: ConditionKind.pageChange,
      );
      expect(
        WatchDraftValidator.errorsOf(card, board: true)[CardField.type],
        CardError.typeNotAllowedOnBoard,
      );
    });
  });
}
