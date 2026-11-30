import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/data/repositories/fake_source_repository.dart';
import 'package:lookout/data/repositories/source_providers.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/ui/confirm_value/confirm_copy.dart';
import 'package:lookout/ui/confirm_value/widgets/confirm_value_screen.dart';
import 'package:lookout/ui/core/pending_draft.dart';
import 'package:lookout/ui/core/theme/app_theme.dart';
import 'package:lookout/ui/new_watch/new_watch_copy.dart';
import 'package:lookout/ui/new_watch/widgets/new_watch_screen.dart';

import '../../helpers/watch_fakes.dart';

const _wireframe =
    'Tell me when these headphones drop under \$150 or are a real deal';
const _bestBuy = 'https://www.bestbuy.ca/en-ca/product/sony-wh1000/17110555';

void main() {
  late WatchFakes fakes;
  late FakeAiRepository ai;

  setUp(() {
    fakes = WatchFakes();
    ai = FakeAiRepository(latency: const Duration(milliseconds: 200));
  });

  List<Override> overrides() => [
    ...fakes.overrides,
    aiRepositoryProvider.overrideWithValue(ai),
    sourceRepositoryProvider.overrideWithValue(
      FakeSourceRepository(latency: const Duration(milliseconds: 50)),
    ),
  ];

  /// Hosts New watch at `/watches/new`, pushed from `/watches` as in the app.
  Future<ProviderContainer> pump(
    WidgetTester tester, {
    String query = '',
    double textScale = 1.0,
    bool dark = false,
  }) async {
    final router = GoRouter(
      initialLocation: '/watches',
      routes: [
        GoRoute(
          path: '/watches',
          builder: (context, _) => Scaffold(
            body: Column(
              children: [
                const Text('Watches list'),
                TextButton(
                  onPressed: () => context.push('/watches/new$query'),
                  child: const Text('open'),
                ),
              ],
            ),
          ),
          routes: [
            GoRoute(
              path: 'new',
              builder: (context, state) => NewWatchScreen(
                boardId: state.uri.queryParameters['board'],
                link: state.uri.queryParameters['link'],
              ),
              routes: [
                GoRoute(
                  path: 'confirm',
                  builder: (context, state) => ConfirmValueScreen(
                    watchId: state.uri.queryParameters['watch'],
                    boardId: state.uri.queryParameters['board'],
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides(),
        child: MaterialApp.router(
          theme: dark ? AppTheme.dark : AppTheme.light,
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> enter(
    WidgetTester tester, {
    String? request,
    String? link,
  }) async {
    if (request != null) {
      await tester.enterText(find.byKey(NewWatchScreen.requestKey), request);
    }
    if (link != null) {
      await tester.enterText(find.byKey(NewWatchScreen.linkKey), link);
    }
    await tester.pump();
  }

  Future<void> create(WidgetTester tester) async {
    final button = find.byKey(NewWatchScreen.createKey);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.tap(find.byKey(key));
  }

  FilledButton filled(WidgetTester tester, Key key) =>
      tester.widget<FilledButton>(find.byKey(key));

  testWidgets('card is hidden until Create; Create needs some text', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('New watch'), findsOneWidget);
    expect(find.text(NewWatchCopy.requestLabel), findsOneWidget);
    expect(find.text(NewWatchCopy.create), findsOneWidget);
    expect(find.byKey(NewWatchScreen.cardKey), findsNothing);
    expect(filled(tester, NewWatchScreen.createKey).onPressed, isNull);
    await enter(tester, request: 'x');
    expect(filled(tester, NewWatchScreen.createKey).onPressed, isNotNull);
  });

  testWidgets('wireframe 3: request and link give the card rows', (
    tester,
  ) async {
    await pump(tester);
    await enter(tester, request: _wireframe, link: _bestBuy);
    await tester.tap(find.byKey(NewWatchScreen.createKey));
    await tester.pump();
    // Working: text shown, button disabled, card still hidden.
    expect(find.text(NewWatchCopy.working), findsOneWidget);
    expect(filled(tester, NewWatchScreen.createKey).onPressed, isNull);
    expect(find.byKey(NewWatchScreen.cardKey), findsNothing);
    await tester.pumpAndSettle();

    expect(find.text(NewWatchCopy.working), findsNothing);
    expect(find.text(NewWatchCopy.cardTitle), findsOneWidget);
    for (final row in [
      NewWatchCopy.rowType,
      NewWatchCopy.rowSource,
      NewWatchCopy.rowAlert,
      NewWatchCopy.rowChecks,
    ]) {
      expect(find.text(row), findsOneWidget);
    }
    expect(find.text('Price'), findsOneWidget);
    expect(find.text('bestbuy.ca product page'), findsOneWidget);
    expect(find.text('at most \$150 or good deal'), findsOneWidget);
    expect(find.text('about once a day'), findsOneWidget);
    expect(find.text(NewWatchCopy.quickRulesOnly), findsOneWidget);
    expect(find.text(NewWatchCopy.fillThisIn), findsNothing);
    expect(filled(tester, NewWatchScreen.nextKey).onPressed, isNotNull);
  });

  testWidgets('Edit makes the card editable in place', (tester) async {
    await pump(tester);
    await enter(tester, request: _wireframe, link: _bestBuy);
    await create(tester);
    await tapKey(tester, NewWatchScreen.editKey);
    await tester.pumpAndSettle();
    expect(find.byKey(NewWatchScreen.titleKey), findsNothing);
    expect(find.widgetWithText(TextFormField, 'Title'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Link'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Target value'), findsOneWidget);
    expect(find.text(NewWatchCopy.typeName(WatchType.price)), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Title'), 'Cans');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Target value'),
      '99',
    );
    await tester.pump();
    await tapKey(tester, NewWatchScreen.editKey); // back to rows
    await tester.pumpAndSettle();
    expect(find.text('Cans'), findsOneWidget);
    expect(find.text('at most \$99 or good deal'), findsOneWidget);
  });

  testWidgets('blank fields say Fill this in and Next stays off', (
    tester,
  ) async {
    await pump(tester);
    await enter(tester, request: 'tell me when it is ready');
    await create(tester);
    expect(find.text(NewWatchCopy.fillThisIn), findsWidgets);
    expect(filled(tester, NewWatchScreen.nextKey).onPressed, isNull);

    // Fix it in place: the card becomes valid and Next turns on.
    await tapKey(tester, NewWatchScreen.editKey);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<WatchType>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stock').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Title'), 'Lamp');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Link'),
      'https://shop.example/lamp',
    );
    await tester.pump();
    expect(filled(tester, NewWatchScreen.nextKey).onPressed, isNotNull);
  });

  testWidgets('an http link is refused with a line under the field', (
    tester,
  ) async {
    await pump(tester);
    await enter(tester, request: _wireframe, link: 'http://shop.example/a');
    await create(tester);
    expect(find.text(NewWatchCopy.notHttps), findsOneWidget);
    expect(filled(tester, NewWatchScreen.nextKey).onPressed, isNull);
  });

  testWidgets('a failing cascade shows the SPEC error and a blank card', (
    tester,
  ) async {
    ai.failWith = StateError('boom');
    await pump(tester);
    await enter(tester, request: 'anything', link: _bestBuy);
    await create(tester);
    expect(find.text(NewWatchCopy.aiError), findsOneWidget);
    expect(find.byKey(NewWatchScreen.cardKey), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Title'), findsOneWidget);
    expect(filled(tester, NewWatchScreen.nextKey).onPressed, isNull);
    expect(find.textContaining('boom'), findsNothing);
  });

  testWidgets('Next -> Confirm value -> Yes, save watch -> Watches', (
    tester,
  ) async {
    final container = await pump(tester);
    await enter(tester, request: _wireframe, link: _bestBuy);
    await create(tester);
    final next = find.byKey(NewWatchScreen.nextKey);
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();

    expect(find.text(ConfirmCopy.title), findsOneWidget);
    expect(find.text(ConfirmCopy.question(WatchType.price)), findsOneWidget);
    final draft = container.read(pendingDraftProvider)!;
    expect(draft.sourceUrl, _bestBuy);
    expect(draft.condition.threshold, 150);
    // The request text is nowhere on the draft (ADR-0003).
    expect(draft.toString(), isNot(contains('Tell me')));

    await tester.tap(find.text(ConfirmCopy.saveWatch));
    await tester.pumpAndSettle();
    expect(find.text('Watches list'), findsOneWidget);
    expect(find.text(ConfirmCopy.watchSaved), findsOneWidget);
    final saved = await tester.runAsync(() => fakes.watches.watchAll().first);
    final mine = saved!.where((w) => w.sourceUrl == _bestBuy).toList();
    expect(mine, hasLength(1));
    // The request text is not on the saved watch either (ADR-0003).
    final text = mine.single.toString();
    expect(text, isNot(contains('Tell me')));
    expect(text, isNot(contains('real deal')));
    expect(mine.single.title, isNot(contains('real deal')));
  });

  testWidgets('Edit reads Done while editing', (tester) async {
    await pump(tester);
    await enter(tester, request: _wireframe, link: _bestBuy);
    await create(tester);
    expect(
      find.descendant(
        of: find.byKey(NewWatchScreen.editKey),
        matching: find.text(NewWatchCopy.edit),
      ),
      findsOneWidget,
    );
    await tapKey(tester, NewWatchScreen.editKey);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(NewWatchScreen.editKey),
        matching: find.text(NewWatchCopy.done),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the title is a plain heading and the Source shows punycode', (
    tester,
  ) async {
    await pump(tester);
    await enter(
      tester,
      request: 'headphones under \$150',
      link: 'https://b\u00FCcher.example/x',
    );
    await create(tester);
    expect(find.byKey(NewWatchScreen.titleKey), findsOneWidget);
    expect(find.text('Title'), findsNothing);
    expect(find.text('xn--bcher-kva.example product page'), findsOneWidget);
  });

  testWidgets('?board= is New target, no page type, Next keeps the board', (
    tester,
  ) async {
    await pump(tester, query: '?board=b1');
    expect(find.text(NewWatchCopy.boardTitle), findsOneWidget);
    await enter(tester, request: _wireframe, link: _bestBuy);
    await create(tester);
    await tapKey(tester, NewWatchScreen.editKey);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<WatchType>));
    await tester.pumpAndSettle();
    expect(find.text('Page change'), findsNothing);
    expect(find.text('Tickets'), findsWidgets);
    await tester.tap(find.text('Tickets').last);
    await tester.pumpAndSettle();
    final next = find.byKey(NewWatchScreen.nextKey);
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    // Confirm value in board mode (the save belongs to the boards slice).
    expect(find.text(ConfirmCopy.title), findsOneWidget);
    expect(find.text(ConfirmCopy.boardsLater), findsOneWidget);
  });

  testWidgets('?link= starts with the Link field filled', (tester) async {
    await pump(tester, query: '?link=${Uri.encodeComponent(_bestBuy)}');
    final field = tester.widget<TextField>(find.byKey(NewWatchScreen.linkKey));
    expect(field.controller!.text, _bestBuy);
    expect(filled(tester, NewWatchScreen.createKey).onPressed, isNotNull);
  });

  testWidgets('the request box holds at most 300 characters', (tester) async {
    await pump(tester);
    await tester.enterText(find.byKey(NewWatchScreen.requestKey), 'a' * 400);
    await tester.pump();
    final field = tester.widget<TextField>(
      find.byKey(NewWatchScreen.requestKey),
    );
    expect(field.controller?.text.length ?? 300, lessThanOrEqualTo(300));
    expect(field.maxLength, 300);
  });

  for (final (scale, dark) in [(1.3, false), (1.3, true), (2.0, false)]) {
    testWidgets('no overflow at ${scale}x text, editing, dark=$dark', (
      tester,
    ) async {
      await pump(tester, textScale: scale, dark: dark);
      await enter(tester, request: _wireframe, link: _bestBuy);
      await create(tester);
      expect(tester.takeException(), isNull);
      await tapKey(tester, NewWatchScreen.editKey);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
