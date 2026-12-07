// Ask Lookout (owner request 2026-12-07): + Ask opens a chat that drafts a
// watch card on the phone, asks for a missing link, answers questions about
// the user's own watches, and hands a valid card to Confirm value.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/app.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/models/model_status.dart';
import 'package:lookout/ui/chat/chat_copy.dart';
import 'package:lookout/ui/chat/view_models/chat_view_model.dart';
import 'package:lookout/ui/chat/widgets/chat_screen.dart';
import 'package:lookout/ui/core/pending_draft.dart';
import 'package:lookout/ui/watches/widgets/watches_screen.dart';

import '../../helpers/watch_fakes.dart';

void main() {
  Finder appBarTitle(String title) =>
      find.descendant(of: find.byType(AppBar), matching: find.text(title));

  Future<(FakeAiRepository, ProviderContainer)> openChat(
    WidgetTester tester, {
    ModelStatus status = const ModelStatus(ModelState.ready),
  }) async {
    final fakes = WatchFakes();
    final ai = FakeAiRepository(status: status);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...fakes.overrides,
          aiRepositoryProvider.overrideWithValue(ai),
        ],
        child: const LookoutApp(),
      ),
    );
    await tester.pumpAndSettle();
    // Without a model, the first-run download prompt shows first.
    final later = find.byKey(WatchesScreen.modelLaterKey);
    if (later.evaluate().isNotEmpty) {
      await tester.tap(later);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(WatchesScreen.askKey));
    await tester.pumpAndSettle();
    return (
      ai,
      ProviderScope.containerOf(tester.element(find.byType(ChatScreen))),
    );
  }

  Future<void> say(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(ChatScreen.inputKey), text);
    await tester.tap(find.byKey(ChatScreen.sendKey));
    await tester.pumpAndSettle();
  }

  testWidgets('+ Ask opens the chat with a welcome', (tester) async {
    await openChat(tester);
    expect(appBarTitle(ChatCopy.title), findsOneWidget);
    expect(find.text(ChatCopy.welcome), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('a request drafts a card and asks for the missing link, and '
      'the link fills it', (tester) async {
    // Tall enough that the longer ask-for-link text keeps both cards built.
    tester.view.physicalSize = const Size(1080, 3200);
    addTearDown(tester.view.resetPhysicalSize);
    final (ai, _) = await openChat(tester);
    await say(tester, r'Tell me when Sony headphones drop below $300');

    expect(ai.calls.single.request, contains('Sony'));
    expect(find.text(ChatCopy.cardTitle), findsOneWidget);
    expect(find.text(ChatCopy.askLink), findsOneWidget);
    final first = tester.widget<FilledButton>(
      find.byKey(ChatScreen.nextKey(2)),
    );
    expect(first.onPressed, isNull, reason: 'no link yet');

    await say(tester, 'https://shop.example.ca/sony-wh-1000xm5');
    // The link filled the waiting card; the model was not asked again.
    expect(ai.calls, hasLength(1));
    expect(find.text(ChatCopy.cardTitle), findsNWidgets(2));
    final filled = tester.widget<FilledButton>(
      find.byKey(ChatScreen.nextKey(5)),
    );
    expect(filled.onPressed, isNotNull);
  });

  testWidgets('Next hands a valid card to Confirm value', (tester) async {
    final (_, container) = await openChat(tester);
    await say(
      tester,
      r'Sony headphones below $300 https://shop.example.ca/sony-wh-1000xm5',
    );
    final vm = container.read(chatViewModelProvider.notifier);
    final card = container
        .read(chatViewModelProvider)
        .messages
        .whereType<CardMessage>()
        .single;
    expect(card.valid, isTrue);
    final draft = vm.next(card);
    expect(draft, isNotNull);
    expect(container.read(pendingDraftProvider), draft);
  });

  testWidgets('a question about my watches is answered from saved numbers', (
    tester,
  ) async {
    final (ai, _) = await openChat(tester);
    await say(tester, 'how much is my Sony now?');
    expect(ai.calls, isEmpty, reason: 'questions never draft a watch');
    expect(find.textContaining('Sony WH-1000XM5: '), findsOneWidget);
  });

  testWidgets('a new-watch request that says "my" is still drafted', (
    tester,
  ) async {
    final (ai, _) = await openChat(tester);
    await say(tester, r'Tell me when my headphones drop below $100');
    expect(ai.calls, hasLength(1));
    expect(find.text(ChatCopy.cardTitle), findsOneWidget);
    await say(tester, 'any deals?');
    expect(ai.calls, hasLength(1), reason: 'a question is answered');
  });

  testWidgets('without a model the quick-rules note is said once', (
    tester,
  ) async {
    final (_, container) = await openChat(
      tester,
      status: const ModelStatus(ModelState.notInstalled),
    );
    await say(tester, r'Sony headphones below $300');
    await say(tester, r'Nintendo Switch below $250');
    final notes = container
        .read(chatViewModelProvider)
        .messages
        .whereType<LookoutMessage>()
        .where((m) => m.text == ChatCopy.quickRulesOnly);
    expect(notes, hasLength(1));
  });

  testWidgets('Use the form opens New watch', (tester) async {
    await openChat(tester);
    await tester.tap(find.byKey(ChatScreen.useFormKey));
    await tester.pumpAndSettle();
    expect(appBarTitle('New watch'), findsOneWidget);
  });

  (ChatViewModel, FakeAiRepository, ProviderContainer) chatAlone() {
    final ai = FakeAiRepository(status: const ModelStatus(ModelState.ready));
    final container = ProviderContainer(
      overrides: [
        ...WatchFakes().overrides,
        aiRepositoryProvider.overrideWithValue(ai),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(chatViewModelProvider, (_, _) {});
    addTearDown(sub.close);
    return (container.read(chatViewModelProvider.notifier), ai, container);
  }

  test(
    'watch requests are drafted, questions about my watches answered',
    () async {
      for (final r in [
        'Watch my Sony headphones for a price drop',
        'Track my Nike shoes price',
        'Show me Taylor Swift tickets in Toronto',
        'Any deals on Sony headphones?',
      ]) {
        final (vm, ai, _) = chatAlone();
        await vm.send(r);
        expect(ai.calls, hasLength(1), reason: r);
      }
      for (final q in [
        'any deals?',
        'When did my AirPods last change?',
        'show me my watches',
        'any deals on my watches?',
        'any deals on my amazon.ca watches?',
      ]) {
        final (vm, ai, _) = chatAlone();
        await vm.send(q);
        expect(ai.calls, isEmpty, reason: q);
      }
    },
  );

  test('a link ending a sentence loses its trailing punctuation', () async {
    final (vm, _, container) = chatAlone();
    await vm.send(r'Sony headphones below $300');
    await vm.send('here: https://shop.example.ca/p.');
    final card = container
        .read(chatViewModelProvider)
        .messages
        .whereType<CardMessage>()
        .last;
    expect(card.card.link, 'https://shop.example.ca/p');
  });

  test(
    'a follow-up link without https:// or www. fills the card (D56)',
    () async {
      for (final (typed, stored) in [
        ('kijiji.ca/b-desktop/k0', 'https://kijiji.ca/b-desktop/k0'),
        ('www.bestbuy.ca/p/1', 'https://www.bestbuy.ca/p/1'),
        ('it is costco.ca/watch.html', 'https://costco.ca/watch.html'),
      ]) {
        final (vm, ai, container) = chatAlone();
        await vm.send(r'Sony headphones below $300');
        await vm.send(typed);
        final card = container
            .read(chatViewModelProvider)
            .messages
            .whereType<CardMessage>()
            .last;
        expect(card.card.link, stored, reason: typed);
        expect(ai.calls, hasLength(1), reason: 'no second draft for $typed');
      }
    },
  );

  group('bare links fill a waiting card', () {
    Future<String?> afterReply(String reply) async {
      final (vm, _, container) = chatAlone();
      await vm.send(r'Sony headphones below $300');
      await vm.send(reply);
      return container
          .read(chatViewModelProvider)
          .messages
          .whereType<CardMessage>()
          .last
          .card
          .link;
    }

    test('B1 a bare or www link alone fills the link', () async {
      expect(
        await afterReply('bestbuy.ca/site/sony/123'),
        'https://bestbuy.ca/site/sony/123',
      );
      expect(await afterReply('costco.ca'), 'https://costco.ca');
      expect(await afterReply('here it is: costco.ca.'), 'https://costco.ca');
      expect(await afterReply('www.costco.ca'), 'https://www.costco.ca');
      expect(await afterReply('https://x.ca/p'), 'https://x.ca/p');
    });

    test('B2 words that only look like hosts do not fill it', () async {
      for (final text in [
        r'$5.99',
        'e.g. the sale one',
        'it costs 3.50',
        'i.e.',
        'Thanks.',
        'ok sure.',
        'me@gmail.com',
        'U.S.',
        'notes.txt',
      ]) {
        expect(await afterReply(text), isNull, reason: text);
      }
    });

    test('a link glued to a label or in <> fills the link', () async {
      for (final text in [
        'link:https://x.ca/p',
        'here:https://x.ca/p',
        '<https://x.ca/p>',
      ]) {
        expect(await afterReply(text), 'https://x.ca/p', reason: text);
      }
    });

    test(
      'B3 with no card waiting a bare link in the request is used',
      () async {
        // Owner on #67: a link without https:// or www. is still a link, also
        // in the first message (the Tier 0 parser adds https://).
        final (vm, ai, _) = chatAlone();
        await vm.send('tell me when bestbuy.ca/site/x drops');
        expect(ai.calls.single.link, 'bestbuy.ca/site/x');
      },
    );

    test('B4 a refused bare host does not fill the link', () async {
      expect(await afterReply('localhost/x'), isNull);
      expect(await afterReply('10.0.0.1/x'), isNull);
    });

    test('adversarial: uppercase, query, two links, long sentence', () async {
      expect(await afterReply('COSTCO.CA'), 'https://COSTCO.CA');
      expect(
        await afterReply('Costco.ca/Item?x=1'),
        'https://Costco.ca/Item?x=1',
      );
      expect(await afterReply('costco.ca, thanks'), 'https://costco.ca');
      expect(await afterReply('(costco.ca/p)'), 'https://costco.ca/p');
      expect(await afterReply('a.ca b.ca'), 'https://a.ca');
    });

    test('B5 a long new request with a bare link drafts a new card', () async {
      final (vm, ai, _) = chatAlone();
      await vm.send(r'Sony headphones below $300');
      await vm.send(
        'costco.ca but actually I want the tickets for the Leafs game',
      );
      expect(ai.calls, hasLength(2));
    });
  });

  test('a link with a long new request drafts a new card', () async {
    final (vm, ai, _) = chatAlone();
    await vm.send(r'Sony headphones below $300');
    await vm.send(
      r'Nintendo Switch OLED below $250 https://shop.example.ca/switch',
    );
    expect(ai.calls, hasLength(2));
  });

  test('a failed draft with a link asks to check the card', () async {
    final (vm, ai, container) = chatAlone();
    ai.failWith = StateError('model');
    await vm.send('headphones https://shop.example.ca/p');
    final last = container.read(chatViewModelProvider).messages.last;
    expect(last, isA<LookoutMessage>());
    expect((last as LookoutMessage).text, ChatCopy.checkCard);
  });

  test('a long message is cut to the request limit before drafting', () async {
    final ai = FakeAiRepository(status: const ModelStatus(ModelState.ready));
    final container = ProviderContainer(
      overrides: [
        ...WatchFakes().overrides,
        aiRepositoryProvider.overrideWithValue(ai),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(chatViewModelProvider, (_, _) {});
    addTearDown(sub.close);
    await container
        .read(chatViewModelProvider.notifier)
        .send('watch ${'a' * 600}');
    expect(ai.calls.single.request.runes.length, IntentParser.maxLength);
  });
}
