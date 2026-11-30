import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_repository.dart';
import 'package:lookout/data/repositories/cascade_ai_repository.dart';
import 'package:lookout/data/services/fake_llm_service.dart';
import 'package:lookout/data/services/llm_service.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/model_status.dart';
import 'package:lookout/domain/models/watch_card.dart';

const _link = 'https://shop.example/items/lamp';
// Tier 0 cannot type this: only the model can.
const _vague = 'tell me when it is ready';
const _wireframe =
    'Tell me when these headphones drop under \$150 or are a real deal';

void main() {
  test('a complete Tier 0 card never calls the model', () async {
    final llm = FakeLlmService();
    final result = await CascadeAiRepository(llm)
        .draftWatch(_wireframe, link: _link);
    expect(llm.calls, isEmpty);
    expect(result, isA<DraftFilled>());
    expect((result as DraftFilled).usedModel, isFalse);
    expect(result.quickRulesOnly, isFalse);
    expect(result.card.threshold, 150);
  });

  test('no model: Tier 0 card and "quick rules only"', () async {
    final repo = CascadeAiRepository(const UnavailableLlmService());
    final result = await repo.draftWatch(_vague, link: _link) as DraftFilled;
    expect(result.quickRulesOnly, isTrue);
    expect(result.card.type, isNull);
    expect((await repo.modelStatus()).state, ModelState.notInstalled);
  });

  test('the model is asked only for the unresolved fields', () async {
    final llm = FakeLlmService(
      answers: [
        {'type': 'stock', 'condition_kind': 'backInStock', 'notes': 'x'},
      ],
    );
    final result = await CascadeAiRepository(
      llm,
    ).draftWatch(_vague, link: _link) as DraftFilled;
    expect(llm.calls, hasLength(1));
    expect(llm.calls.single.ask, {CardField.type, CardField.conditionKind});
    expect(llm.calls.single.link, _link);
    expect(llm.calls.single.previousError, isNull);
    expect(result.usedModel, isTrue);
    expect(result.card.type, WatchType.stock);
    expect(result.card.link, _link);
  });

  test('the model never overwrites a Tier 0 field', () async {
    final llm = FakeLlmService(
      answers: [
        {'type': 'page', 'condition_kind': 'pageChange', 'title': 'Other'},
      ],
    );
    // Tier 0 knows type and kind (back in stock) but cannot name the item.
    final result = await CascadeAiRepository(
      llm,
    ).draftWatch('back in stock', link: 'https://') as DraftFilled;
    expect(result.card.type, WatchType.stock);
    expect(result.card.conditionKind, ConditionKind.backInStock);
  });

  test(
    'the model currency never overwrites a currency in the request',
    () async {
      final llm = FakeLlmService(
        answers: [
          {'currency': 'USD', 'type': 'price', 'condition_kind': 'goodDeal'},
        ],
      );
      final result = await CascadeAiRepository(llm).draftWatch(
        'tell me about the laptop in euros',
        link: _link,
      ) as DraftFilled;
      expect(result.card.currency, 'EUR');
    },
  );

  test('a retry asks only for the fields still blank', () async {
    final llm = FakeLlmService(
      answers: [
        {'type': 'price', 'condition_kind': 'bogus'},
        {'condition_kind': 'goodDeal', 'type': 'stock'},
      ],
    );
    final result = await CascadeAiRepository(
      llm,
    ).draftWatch(_vague, link: _link) as DraftFilled;
    expect(llm.calls, hasLength(2));
    expect(llm.calls[1].ask, {CardField.conditionKind});
    // Attempt 1's type is kept; attempt 2 cannot replace it.
    expect(result.card.type, WatchType.price);
    expect(result.card.conditionKind, ConditionKind.goodDeal);
  });

  test('invalid answer: one retry with the error, then it is used', () async {
    final llm = FakeLlmService(
      answers: [
        {'type': 'furniture'},
        {'type': 'price', 'condition_kind': 'goodDeal'},
      ],
    );
    final result = await CascadeAiRepository(
      llm,
    ).draftWatch(_vague, link: _link) as DraftFilled;
    expect(llm.calls, hasLength(2));
    expect(llm.calls[1].previousError, contains('type'));
    expect(result.card.type, WatchType.price);
  });

  test('two bad answers leave the fields blank, no third call', () async {
    final llm = FakeLlmService(
      answers: [
        {'type': 'nope'},
        {'type': 'nope'},
      ],
    );
    final result = await CascadeAiRepository(llm)
        .draftWatch(_vague, link: _link);
    expect(llm.calls, hasLength(2));
    expect(result, isA<DraftFailed>());
    expect(result.card.type, isNull);
    expect(result.card.link, _link);
  });

  test('a model that throws or has no answer never throws out', () async {
    for (final answers in [
      <Object?>[StateError('boom'), StateError('boom')],
      <Object?>[null, null],
    ]) {
      final llm = FakeLlmService(answers: answers);
      final result = await CascadeAiRepository(llm).draftWatch(_vague);
      expect(result, isA<DraftFailed>());
    }
  });

  test('a changed link from the model is rejected', () async {
    final llm = FakeLlmService(
      answers: [
        {'type': 'price', 'link': 'https://evil.example/'},
        {'type': 'price', 'condition_kind': 'goodDeal'},
      ],
    );
    final result = await CascadeAiRepository(
      llm,
    ).draftWatch(_vague, link: _link) as DraftFilled;
    expect(llm.calls[1].previousError, contains('linkChanged'));
    expect(result.card.link, _link);
  });

  test('the model gets the cut, cleaned request only', () async {
    final llm = FakeLlmService();
    await CascadeAiRepository(llm)
        .draftWatch('${'x ' * 400}\u202E', link: _link);
    expect(llm.calls.first.request.length, 300);
    expect(llm.calls.first.request, isNot(contains('\u202E')));
  });
}
