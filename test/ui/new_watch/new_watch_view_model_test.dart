import 'package:lookout/ui/new_watch/new_watch_copy.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/ai_repository.dart';
import 'package:lookout/data/repositories/cascade_ai_repository.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/data/services/fake_llm_service.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/watch_card.dart';
import 'package:lookout/domain/watch_draft_validator.dart';
import 'package:lookout/ui/core/pending_draft.dart';
import 'package:lookout/ui/new_watch/view_models/new_watch_view_model.dart';

const _bestBuy = 'https://www.bestbuy.ca/en-ca/product/sony-wh1000/17110555';
const _wireframe =
    'Tell me when these headphones drop under \$150 or are a real deal';

void main() {
  test('D56 the blank Link copy is exact', () {
    expect(
      NewWatchCopy.linkNeeded,
      'Add the link to the page to watch. For events, use the venue, '
      'Ticketmaster or city events page.',
    );
  });

  late FakeAiRepository ai;

  ProviderContainer make({
    NewWatchArgs args = (boardId: null, link: null),
    AiRepository? repository,
  }) {
    final c = ProviderContainer(
      overrides: [aiRepositoryProvider.overrideWithValue(repository ?? ai)],
    );
    addTearDown(c.dispose);
    c.listen(newWatchViewModelProvider(args), (_, _) {});
    return c;
  }

  NewWatchViewModel vm(ProviderContainer c, [NewWatchArgs? args]) => c.read(
    newWatchViewModelProvider(args ?? (boardId: null, link: null)).notifier,
  );
  NewWatchState read(ProviderContainer c, [NewWatchArgs? args]) =>
      c.read(newWatchViewModelProvider(args ?? (boardId: null, link: null)));

  setUp(() => ai = FakeAiRepository());

  test('starts with the card hidden and Create disabled', () {
    final c = make();
    final s = read(c);
    expect(s.phase, NewWatchPhase.idle);
    expect(s.cardVisible, isFalse);
    expect(s.canCreate, isFalse);
    expect(s.canNext, isFalse);
  });

  test('the wireframe request gives the wireframe card', () async {
    final c = make();
    vm(c)
      ..setRequest(_wireframe)
      ..setLink(_bestBuy);
    expect(read(c).canCreate, isTrue);
    final done = vm(c).create();
    expect(read(c).phase, NewWatchPhase.working);
    expect(read(c).canCreate, isFalse);
    await done;
    final s = read(c);
    expect(s.phase, NewWatchPhase.card);
    expect(s.card.type, WatchType.price);
    expect(s.card.conditionKind, ConditionKind.belowTarget);
    expect(s.card.threshold, 150);
    expect(s.card.currency, 'CAD');
    expect(s.card.link, _bestBuy);
    expect(s.errors, isEmpty);
    expect(s.canNext, isTrue);
    expect(s.quickRulesOnly, isTrue); // no model in the fake
  });

  test('next() puts the draft on Confirm value, without the request', () async {
    final c = make();
    vm(c)
      ..setRequest('$_wireframe zebra-unicorn')
      ..setLink(_bestBuy);
    await vm(c).create();
    final draft = vm(c).next()!;
    expect(c.read(pendingDraftProvider), draft);
    expect(draft.type, WatchType.price);
    expect(draft.sourceUrl, _bestBuy);
    expect(draft.condition.threshold, 150);
    // ADR-0003: the request text is on neither the card nor the draft.
    for (final text in [
      draft.toString(),
      draft.title,
      draft.sourceUrl,
      read(c).card.toString(),
      read(c).card.title ?? '',
    ]) {
      expect(text, isNot(contains('zebra')));
      expect(text, isNot(contains('Tell me')));
    }
  });

  test('blank fields are flagged and block Next', () async {
    final c = make();
    vm(c).setRequest('tell me when it is ready');
    await vm(c).create();
    final s = read(c);
    expect(s.phase, NewWatchPhase.card);
    expect(s.errors[CardField.type], CardError.missing);
    expect(s.errors[CardField.link], CardError.missing);
    expect(s.canNext, isFalse);
    expect(vm(c).next(), isNull);
    expect(c.read(pendingDraftProvider), isNull);
  });

  test('editing revalidates; Next turns on when the card is valid', () async {
    final c = make();
    vm(c).setRequest('tell me when it is ready');
    await vm(c).create();
    vm(c)
      ..setType(WatchType.stock)
      ..setTitle('Lamp')
      ..setCardLink('http://shop.example/lamp');
    expect(read(c).card.conditionKind, ConditionKind.backInStock);
    expect(read(c).errors, {CardField.link: CardError.notHttps});
    expect(read(c).canNext, isFalse);
    vm(c).setCardLink('https://shop.example/lamp');
    expect(read(c).errors, isEmpty);
    expect(read(c).canNext, isTrue);
    expect(vm(c).next()!.title, 'Lamp');
  });

  test('a target is needed for belowTarget and cleared for other kinds', () {
    final c = make();
    vm(c)
      ..edit()
      ..setType(WatchType.price)
      ..setTitle('Lamp')
      ..setCardLink('https://shop.example/lamp')
      ..setConditionKind(ConditionKind.belowTarget);
    expect(read(c).errors[CardField.threshold], CardError.thresholdNeeded);
    vm(c).setThreshold(0);
    expect(read(c).errors[CardField.threshold], CardError.thresholdRange);
    vm(c).setThreshold(80);
    expect(read(c).canNext, isTrue);
    vm(c).setConditionKind(ConditionKind.goodDeal);
    expect(read(c).card.threshold, isNull);
    expect(read(c).canNext, isTrue);
  });

  test('switching type keeps an allowed kind and drops a disallowed one', () {
    final c = make();
    vm(c)
      ..edit()
      ..setType(WatchType.price)
      ..setConditionKind(ConditionKind.goodDeal)
      ..setType(WatchType.tickets);
    expect(read(c).card.conditionKind, ConditionKind.goodDeal);
    vm(c).setType(WatchType.page);
    expect(read(c).card.conditionKind, ConditionKind.pageChange);
  });

  test('a repository that throws shows the error and a blank card', () async {
    ai.failWith = StateError('boom');
    final c = make();
    vm(c)
      ..setRequest('anything')
      ..setLink(_bestBuy);
    await vm(c).create();
    final s = read(c);
    expect(s.phase, NewWatchPhase.failed);
    expect(s.editing, isTrue);
    expect(s.cardVisible, isTrue);
    expect(s.card.type, isNull);
    expect(s.card.link, _bestBuy);
    expect(s.canNext, isFalse);
  });

  test('a failed cascade (model asked, no type) shows the error', () async {
    final llm = FakeLlmService(answers: [null, null]);
    final c = make(repository: CascadeAiRepository(llm));
    vm(c).setRequest('tell me when it is ready');
    await vm(c).create();
    expect(read(c).phase, NewWatchPhase.failed);
    expect(read(c).quickRulesOnly, isFalse);
  });

  test('a ready model with nothing to ask is not "quick rules only"', () async {
    final c = make(repository: CascadeAiRepository(FakeLlmService()));
    vm(c)
      ..setRequest(_wireframe)
      ..setLink(_bestBuy);
    await vm(c).create();
    expect(read(c).quickRulesOnly, isFalse);
    expect(read(c).phase, NewWatchPhase.card);
  });

  test('the request is capped at 300 characters', () {
    final c = make();
    vm(c).setRequest('a' * 400);
    expect(read(c).request.length, 300);
  });

  test('the Link field can start filled (?link=)', () {
    final args = (boardId: null, link: _bestBuy);
    final c = make(args: args);
    expect(read(c, args).link, _bestBuy);
    expect(read(c, args).canCreate, isTrue);
  });

  test('board mode: no page type, board id kept', () async {
    final args = (boardId: 'b1', link: null);
    final c = make(args: args);
    final s0 = read(c, args);
    expect(s0.isBoard, isTrue);
    expect(s0.allowedTypes, [
      WatchType.price,
      WatchType.tickets,
      WatchType.stock,
    ]);
    vm(c, args)
      ..setRequest('tell me when the page changes')
      ..setLink('https://www.mun.ca/exams');
    await vm(c, args).create();
    final s = read(c, args);
    expect(s.card.type, isNull);
    expect(s.errors[CardField.type], CardError.missing);
    expect(s.canNext, isFalse);
    expect(s.boardId, 'b1');
  });

  test(
    'request text never reaches the AiRepository other than as asked',
    () async {
      final c = make();
      vm(c)
        ..setRequest(_wireframe)
        ..setLink(_bestBuy);
      await vm(c).create();
      expect(ai.calls, [(request: _wireframe, link: _bestBuy)]);
    },
  );

  test('B65 a long link is never cut between a surrogate pair', () {
    final c = make();
    // Unit 2047 is the high surrogate of an emoji, 2048 its low surrogate.
    final link = '${'a' * 2047}\u{1F600}';
    vm(c).setLink(link);
    final out = read(c).link;
    expect(out.length, lessThanOrEqualTo(2048));
    final last = out.codeUnitAt(out.length - 1);
    expect(last >= 0xD800 && last <= 0xDBFF, isFalse, reason: 'lone high');
  });

  group('typing while create() is in flight', () {
    test('the newest link and request survive the older create()', () async {
      final gate = Completer<DraftResult>();
      final c = make(repository: _SlowAi(gate));
      vm(c)
        ..setRequest(_wireframe)
        ..setLink(_bestBuy);
      final done = vm(c).create();
      vm(c)
        ..setLink('https://example.com/newer')
        ..setRequest('$_wireframe please');
      gate.complete(
        DraftFilled(
          const WatchCard(
            type: WatchType.price,
            title: 'Headphones',
            link: _bestBuy,
            conditionKind: ConditionKind.belowTarget,
            threshold: 150,
          ),
        ),
      );
      await done;
      final s = read(c);
      expect(s.link, 'https://example.com/newer');
      expect(s.card.link, 'https://example.com/newer');
      expect(s.card.title, 'Headphones');
      expect(s.request, '$_wireframe please');
    });

    test('an untouched link still takes the card link', () async {
      final gate = Completer<DraftResult>();
      final c = make(repository: _SlowAi(gate));
      vm(c)
        ..setRequest(_wireframe)
        ..setLink('bestbuy.ca/x');
      final done = vm(c).create();
      gate.complete(DraftFilled(const WatchCard(link: _bestBuy)));
      await done;
      expect(read(c).link, _bestBuy);
    });
  });
}

class _SlowAi extends FakeAiRepository {
  _SlowAi(this.gate);
  final Completer<DraftResult> gate;

  @override
  Future<DraftResult> draftWatch(String request, {String? link}) => gate.future;
}
