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
  group('option (c): the model classifies every request', () {
    test(
      'a complete Tier 0 card still asks the model for type and kind',
      () async {
        final llm = FakeLlmService(
          answers: [
            {'condition_kind': 'belowTarget'},
          ],
        );
        final result = await CascadeAiRepository(
          llm,
        ).draftWatch(_wireframe, link: _link) as DraftFilled;
        expect(llm.calls, hasLength(1));
        expect(llm.calls.single.ask, {CardField.type, CardField.conditionKind});
        // The model answers on its own: Tier 0's guess is not in the prompt.
        expect(llm.calls.single.known?.type, isNull);
        expect(llm.calls.single.known?.conditionKind, isNull);
        expect(result.usedModel, isTrue);
        expect(result.modelDecided, isTrue);
        expect(result.card.type, WatchType.price);
        expect(result.card.conditionKind, ConditionKind.belowTarget);
        expect(result.card.threshold, 150);
      },
    );

    test(
      'a kind alone gives the type (FunctionGemma names only the kind)',
      () async {
        for (final (kind, type) in [
          ('backInStock', WatchType.stock),
          ('pageChange', WatchType.page),
          ('onSale', WatchType.tickets),
          ('goodDeal', WatchType.price),
        ]) {
          final llm = FakeLlmService(
            answers: [
              {'condition_kind': kind},
            ],
          );
          final result = await CascadeAiRepository(
            llm,
          ).draftWatch(_vague, link: _link) as DraftFilled;
          expect(llm.calls, hasLength(1), reason: kind);
          expect(result.card.type, type, reason: kind);
          expect(result.card.conditionKind!.name, kind);
          expect(result.modelDecided, isTrue);
        }
      },
    );

    test('a Tier 0 keyword wins over a conflicting model kind', () async {
      final llm = FakeLlmService(
        answers: [
          {'type': 'page', 'condition_kind': 'pageChange'},
        ],
      );
      final result = await CascadeAiRepository(llm).draftWatch(
        'tell me when the switch is back in stock',
        link: _link,
      ) as DraftFilled;
      expect(result.card.type, WatchType.stock);
      expect(result.card.conditionKind, ConditionKind.backInStock);
      expect(result.modelDecided, isFalse);
    });

    test(
      'the model picks the kind only where Tier 0 had no kind word',
      () async {
        final llm = FakeLlmService(
          answers: [
            {'condition_kind': 'goodDeal'},
          ],
        );
        final result = await CascadeAiRepository(llm).draftWatch(
          'cheaper tickets for the Hozier concert',
          link: _link,
        ) as DraftFilled;
        expect(result.card.type, WatchType.tickets);
        expect(result.card.conditionKind, ConditionKind.goodDeal);
        expect(result.modelDecided, isTrue);
      },
    );

    test('a kind word in the request wins over the model (review)', () async {
      for (final (request, kind) in [
        ('Tell me when Hozier tickets go on sale', ConditionKind.onSale),
        ('Hozier tickets get cheaper', ConditionKind.goodDeal),
      ]) {
        final wrong = kind == ConditionKind.onSale ? 'goodDeal' : 'onSale';
        final llm = FakeLlmService(
          answers: [
            {'condition_kind': wrong},
          ],
        );
        final result = await CascadeAiRepository(
          llm,
        ).draftWatch(request, link: _link) as DraftFilled;
        expect(result.card.type, WatchType.tickets, reason: request);
        expect(result.card.conditionKind, kind, reason: request);
        expect(result.modelDecided, isFalse, reason: request);
      }
      // No kind word: Tier 0's default (on sale) gives way to the model.
      final llm = FakeLlmService(
        answers: [
          {'condition_kind': 'goodDeal'},
        ],
      );
      final result = await CascadeAiRepository(
        llm,
      ).draftWatch('Hozier concert tickets', link: _link) as DraftFilled;
      expect(result.card.conditionKind, ConditionKind.goodDeal);
      expect(result.modelDecided, isTrue);
    });

    test('a model "below target" without a number is not kept', () async {
      final llm = FakeLlmService(
        answers: [
          {'type': 'price', 'condition_kind': 'belowTarget'},
        ],
      );
      final result = await CascadeAiRepository(llm).draftWatch(
        'tell me when the lamp price drops',
        link: _link,
      ) as DraftFilled;
      expect(result.card.type, WatchType.price);
      expect(result.card.conditionKind, ConditionKind.goodDeal);
      expect(result.card.threshold, isNull);
    });

    test('no model answer keeps the Tier 0 card', () async {
      final llm = FakeLlmService();
      final result = await CascadeAiRepository(
        llm,
      ).draftWatch(_wireframe, link: _link) as DraftFilled;
      expect(llm.calls, hasLength(2));
      expect(result.card.type, WatchType.price);
      expect(result.card.conditionKind, ConditionKind.belowTarget);
      expect(result.card.threshold, 150);
      expect(result.modelDecided, isFalse);
    });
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

  group('type from the kind (issue #67 c)', () {
    test('a kind alone fills the card with its implied type', () async {
      final llm = FakeLlmService(
        answers: [
          {'condition_kind': 'pageChange'},
        ],
      );
      final result = await CascadeAiRepository(llm)
          .draftWatch(_vague, link: _link);
      expect(result, isA<DraftFilled>());
      expect((result as DraftFilled).usedModel, isTrue);
      expect(result.card.type, WatchType.page);
      expect(result.card.conditionKind, ConditionKind.pageChange);
      expect(result.card.link, _link);
      expect(llm.calls, hasLength(1));
    });

    test('Tier 0 type and kind never give way to a model kind', () async {
      for (final (request, type, kind) in [
        ('back in stock', WatchType.stock, ConditionKind.backInStock),
        (
          r'tell me when it is under $50',
          WatchType.price,
          ConditionKind.belowTarget,
        ),
      ]) {
        final llm = FakeLlmService(
          answers: [
            {'condition_kind': 'pageChange', 'title': 'Lamp'},
            {'condition_kind': 'pageChange', 'title': 'Lamp'},
          ],
        );
        final result = await CascadeAiRepository(llm)
            .draftWatch(request, link: 'https://');
        expect(result.card.type, type, reason: request);
        expect(result.card.conditionKind, kind, reason: request);
      }
    });

    test('a consistent model type and kind are kept as given', () async {
      // Tier 0 cannot type "released"; the model's own type is used.
      final llm = FakeLlmService(
        answers: [
          {'type': 'stock', 'condition_kind': 'backInStock'},
        ],
      );
      final result = await CascadeAiRepository(llm).draftWatch(
        'tell me when the new zelda game is released',
        link: 'https://www.bestbuy.ca/en-ca/product/zelda-game/17740001',
      );
      expect(result, isA<DraftFilled>());
      expect(result.card.type, WatchType.stock);
      expect(result.card.conditionKind, ConditionKind.backInStock);
    });
  });

  group('tiers (criterion 5)', () {
    test('arm64: Tier 1 fails validation, Tier 2 is asked once', () async {
      final llm = FakeLlmService(
        tiers: {ModelTier.tier1, ModelTier.tier2},
        answers: [
          {'type': 'furniture'},
          {'type': 'stock', 'condition_kind': 'backInStock'},
        ],
      );
      final result = await CascadeAiRepository(
        llm,
      ).draftWatch(_vague, link: _link) as DraftFilled;
      expect(llm.calls.map((c) => c.tier), [ModelTier.tier1, ModelTier.tier2]);
      expect(result.card.type, WatchType.stock);
    });

    test('x86_64: Tier 2 is never asked, the retry is Tier 1', () async {
      final llm = FakeLlmService(
        answers: [
          {'type': 'furniture'},
          {'type': 'furniture'},
        ],
      );
      await CascadeAiRepository(llm).draftWatch(_vague, link: _link);
      expect(llm.calls.map((c) => c.tier), [ModelTier.tier1, ModelTier.tier1]);
    });

    test('a valid Tier 1 answer never reaches Tier 2', () async {
      final llm = FakeLlmService(
        tiers: {ModelTier.tier1, ModelTier.tier2},
        answers: [
          {'type': 'price', 'condition_kind': 'goodDeal'},
        ],
      );
      await CascadeAiRepository(llm).draftWatch(_vague, link: _link);
      expect(llm.calls.map((c) => c.tier), [ModelTier.tier1]);
    });

    test('Tier 2 never overwrites Tier 0 fields', () async {
      final llm = FakeLlmService(
        tiers: {ModelTier.tier1, ModelTier.tier2},
        answers: [
          null,
          {'type': 'page', 'condition_kind': 'pageChange', 'title': 'Lamp'},
        ],
      );
      // Tier 0 knows type and kind (back in stock) but not the item name.
      final result = await CascadeAiRepository(
        llm,
      ).draftWatch('back in stock', link: 'https://') as DraftFilled;
      expect(llm.calls.last.tier, ModelTier.tier2);
      expect(result.card.type, WatchType.stock);
      expect(result.card.conditionKind, ConditionKind.backInStock);
    });
  });

  test(
    'a model slower than the budget: Tier 0 card, failed when untyped',
    () async {
      final repo = CascadeAiRepository(
        _SlowLlm(),
        fillBudget: const Duration(milliseconds: 20),
      );
      // Tier 0 cannot type this request: the error text, link kept.
      final untyped = await repo.draftWatch(_vague, link: _link);
      expect(untyped, isA<DraftFailed>());
      expect(untyped.card.type, isNull);
      expect(untyped.card.link, _link);
      // Tier 0 typed it (stock) but left the title: the Tier 0 card.
      final typed = await repo.draftWatch('back in stock', link: 'https://');
      expect(typed, isA<DraftFilled>());
      expect((typed as DraftFilled).usedModel, isFalse);
      expect(typed.card.type, WatchType.stock);
    },
  );

  group('refind', () {
    test('no model: null without asking', () async {
      final llm = FakeLlmService(
        modelStatus: const ModelStatus(ModelState.notInstalled),
        picks: [1],
      );
      expect(
        await CascadeAiRepository(llm).refind(const [], oldTitle: 't'),
        isNull,
      );
      expect(llm.pickCalls, isEmpty);
    });
  });
}

class _SlowLlm extends FakeLlmService {
  @override
  Future<Map<String, Object?>?> fillWatchCard({
    required String request,
    String? link,
    required Set<CardField> ask,
    String? previousError,
    WatchCard? known,
    ModelTier tier = ModelTier.tier1,
  }) async {
    await Future<void>.delayed(const Duration(seconds: 5));
    return {'type': 'price'};
  }
}
