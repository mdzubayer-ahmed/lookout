import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/data/repositories/fake_source_repository.dart';
import 'package:lookout/data/repositories/sample_data.dart';
import 'package:lookout/data/repositories/source_providers.dart';
import 'package:lookout/domain/models/candidate.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/source_read.dart';
import 'package:lookout/domain/models/watch_draft.dart';
import 'package:lookout/ui/confirm_value/confirm_copy.dart';
import 'package:lookout/ui/confirm_value/widgets/confirm_value_screen.dart';
import 'package:lookout/ui/core/pending_draft.dart';
import 'package:lookout/ui/core/theme/app_theme.dart';

import '../../helpers/watch_fakes.dart';

void main() {
  late WatchFakes fakes;
  late FakeSourceRepository source;
  late FakeAiRepository ai;

  const draft = WatchDraft(
    title: 'Sony WH-1000XM5',
    type: WatchType.price,
    sourceUrl: 'https://shop.example/sony',
    condition: Condition(kind: ConditionKind.goodDeal),
  );

  // Streams of the fake repository need real async, not the test's fake one.
  Future<T?> once<T>(WidgetTester tester, Stream<T> stream) =>
      tester.runAsync(() => stream.first);

  setUp(() {
    fakes = WatchFakes();
    source = FakeSourceRepository(latency: const Duration(milliseconds: 50));
    ai = FakeAiRepository();
  });

  List<Override> overrides() => [
    ...fakes.overrides,
    sourceRepositoryProvider.overrideWithValue(source),
    aiRepositoryProvider.overrideWithValue(ai),
  ];

  /// Hosts the screen at /confirm, reached by push from /watches so that
  /// pop has somewhere to go.
  Future<ProviderContainer> pump(
    WidgetTester tester, {
    String query = '',
    bool withDraft = true,
    double textScale = 1.0,
    bool settle = true,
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
                  onPressed: () => context.push('/confirm$query'),
                  child: const Text('open'),
                ),
              ],
            ),
          ),
        ),
        GoRoute(
          path: '/confirm',
          builder: (context, state) => ConfirmValueScreen(
            watchId: state.uri.queryParameters['watch'],
            boardId: state.uri.queryParameters['board'],
          ),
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
    if (withDraft) container.read(pendingDraftProvider.notifier).set(draft);
    await tester.tap(find.text('open'));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump();
    }
    return container;
  }

  testWidgets('shows the loading state while the page opens', (tester) async {
    await pump(tester, settle: false);
    expect(find.text(ConfirmCopy.loading), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text(ConfirmCopy.loading), findsNothing);
  });

  testWidgets('shows the top candidate as in wireframe 4', (tester) async {
    await pump(tester);
    expect(find.text('Is this the price you mean?'), findsOneWidget);
    expect(find.text('Sony WH-1000XM5'), findsOneWidget);
    expect(find.text(r'$129.99'), findsOneWidget);
    expect(find.text(r'Was $179.99'), findsOneWidget);
    expect(find.text('In stock · Ships to NL'), findsOneWidget);
    expect(find.text('Found in: product data (JSON-LD)'), findsOneWidget);
    expect(find.text(ConfirmCopy.appearsInPage), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Yes, save watch'), findsOne);
    expect(find.widgetWithText(OutlinedButton, 'Pick another value'), findsOne);
  });

  testWidgets('never highlights a text candidate that fails the in-page '
      'check', (tester) async {
    final text = FakeSourceRepository.sony[2].copyWith(inPage: false);
    source.pages['https://shop.example/sony'] = [
      text,
      FakeSourceRepository.sony[3],
    ];
    await pump(tester);
    expect(find.text(r'$139.00'), findsNothing);
    expect(find.text(r'$24.99'), findsOneWidget);
  });

  testWidgets('text-only page: the on-device model picks the price (B86)', (
    tester,
  ) async {
    source.pages['https://shop.example/sony'] = [
      FakeSourceRepository.sony[3],
      FakeSourceRepository.sony[2],
    ];
    ai.refindAnswer = 1;
    await pump(tester);
    expect(ai.refindCalls, hasLength(1));
    expect(find.text(r'$139.00'), findsOneWidget);
    expect(find.text(r'$24.99'), findsNothing);
  });

  testWidgets('text-only page: a bad model answer keeps the first price', (
    tester,
  ) async {
    source.pages['https://shop.example/sony'] = [
      FakeSourceRepository.sony[3],
      FakeSourceRepository.sony[2],
    ];
    ai.refindAnswer = 7;
    await pump(tester);
    expect(find.text(r'$24.99'), findsOneWidget);
  });

  testWidgets('product data first: the model is not asked (B86)', (
    tester,
  ) async {
    await pump(tester);
    expect(ai.refindCalls, isEmpty);
    expect(find.text(r'$129.99'), findsOneWidget);
  });

  testWidgets('a product-data price the page draws with JavaScript is shown '
      'with its own note (B86)', (tester) async {
    final first = FakeSourceRepository.sony.first.copyWith(inPage: false);
    source.pages['https://shop.example/sony'] = [first];
    await pump(tester);
    expect(find.text(r'$129.99'), findsOneWidget);
    expect(find.text(ConfirmCopy.inProductData), findsOneWidget);
    expect(find.text(ConfirmCopy.appearsInPage), findsNothing);
  });

  testWidgets('Pick another value lists options and moves the highlight', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(ConfirmValueScreen.pickKey));
    await tester.pumpAndSettle();
    for (var i = 1; i <= 4; i++) {
      expect(find.byKey(ConfirmValueScreen.optionKey(i - 1)), findsOneWidget);
    }
    expect(find.bySemanticsLabel(RegExp(r'^Option 3: \$139\.00')), findsOne);

    await tester.tap(find.byKey(ConfirmValueScreen.optionKey(2)));
    await tester.pumpAndSettle();
    expect(find.byKey(ConfirmValueScreen.optionKey(2)), findsNothing);
    expect(find.text(r'$139.00'), findsOneWidget);
    expect(find.text(r'Was $179.99'), findsNothing);
  });

  testWidgets('the highlight card reads title, value, was price and detail', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    expect(
      find.bySemanticsLabel(
        ConfirmCopy.highlighted([
          'Sony WH-1000XM5',
          r'$129.99',
          r'Was $179.99',
          'In stock · Ships to NL',
        ]),
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('the sheet marks the selected option', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    await tester.tap(find.byKey(ConfirmValueScreen.pickKey));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.byKey(ConfirmValueScreen.optionKey(0))),
      matchesSemantics(
        label: ConfirmCopy.option(
          1,
          r'$129.99',
          FakeSourceRepository.sony.first.context,
        ),
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.byKey(ConfirmValueScreen.optionKey(1))),
      matchesSemantics(
        label: ConfirmCopy.option(2, r'$179.99', 'Was \$179.99'),
        isButton: true,
        hasSelectedState: true,
        hasTapAction: true,
      ),
    );
    expect(find.byIcon(Icons.check), findsOneWidget);
    handle.dispose();
  });

  testWidgets('renders in the dark theme', (tester) async {
    await pump(tester, dark: true);
    expect(find.text(r'$129.99'), findsOneWidget);
    await tester.tap(find.byKey(ConfirmValueScreen.pickKey));
    await tester.pumpAndSettle();
    expect(find.byKey(ConfirmValueScreen.optionKey(0)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a stock candidate does not claim a number is in the page', (
    tester,
  ) async {
    source.pages['https://shop.example/sony'] = const [
      Candidate(
        number: 1,
        value: null,
        currency: 'CAD',
        inStock: false,
        sourceKind: SourceKind.jsonld,
        locator: Locator(path: 'jsonld/0/offers/availability'),
        context: 'Sold out',
      ),
    ];
    await pump(tester);
    expect(find.text(ConfirmCopy.outOfStock), findsOneWidget);
    expect(find.text(ConfirmCopy.appearsInPage), findsNothing);
  });

  testWidgets('board mode with no draft offers Back only, no Try again', (
    tester,
  ) async {
    await pump(tester, query: '?board=b-concerts', withDraft: false);
    expect(find.text(ConfirmCopy.nothingToConfirm), findsOneWidget);
    expect(find.byKey(ConfirmValueScreen.retryKey), findsNothing);
    expect(find.byKey(ConfirmValueScreen.backKey), findsOneWidget);
  });

  testWidgets('nothing to confirm offers Back only, no Try again', (
    tester,
  ) async {
    await pump(tester, withDraft: false);
    expect(find.text(ConfirmCopy.nothingToConfirm), findsOneWidget);
    expect(find.byKey(ConfirmValueScreen.retryKey), findsNothing);
    expect(find.byKey(ConfirmValueScreen.backKey), findsOneWidget);
  });

  testWidgets('page error shows the reason and Try again reloads', (
    tester,
  ) async {
    source.failure = SourceFailure.timeout;
    await pump(tester);
    expect(find.text(ConfirmCopy.pageError), findsOneWidget);
    expect(find.text(ConfirmCopy.tooSlow), findsOneWidget);
    expect(find.text(ConfirmCopy.back), findsOneWidget);

    source.failure = null;
    await tester.tap(find.byKey(ConfirmValueScreen.retryKey));
    await tester.pumpAndSettle();
    expect(find.text(ConfirmCopy.pageError), findsNothing);
    expect(find.text(r'$129.99'), findsOneWidget);
  });

  testWidgets('Back on a page error returns to the previous screen', (
    tester,
  ) async {
    source.failure = SourceFailure.blockedAddress;
    await pump(tester);
    expect(find.text(ConfirmCopy.blocked), findsOneWidget);
    await tester.tap(find.byKey(ConfirmValueScreen.backKey));
    await tester.pumpAndSettle();
    expect(find.text('Watches list'), findsOneWidget);
  });

  testWidgets('no values found shows the message and Back', (tester) async {
    source.failure = SourceFailure.noCandidates;
    await pump(tester);
    expect(find.text(ConfirmCopy.noValues), findsOneWidget);
    expect(find.byKey(ConfirmValueScreen.saveKey), findsNothing);
    await tester.tap(find.byKey(ConfirmValueScreen.backKey));
    await tester.pumpAndSettle();
    expect(find.text('Watches list'), findsOneWidget);
  });

  testWidgets('new mode: Yes, save watch saves and shows Watch saved', (
    tester,
  ) async {
    await pump(tester);
    final before = (await once(tester, fakes.watches.watchAll()))!.length;
    await tester.tap(find.byKey(ConfirmValueScreen.saveKey));
    await tester.pumpAndSettle();
    expect(find.text(ConfirmCopy.watchSaved), findsOneWidget);
    expect(find.text('Watches list'), findsOneWidget);
    expect((await once(tester, fakes.watches.watchAll()))!.length, before + 1);
  });

  testWidgets('confirm again: Yes, use this value saves and pops back', (
    tester,
  ) async {
    await pump(tester, query: '?watch=${SampleData.tiresId}', withDraft: false);
    expect(find.text(ConfirmCopy.useValue), findsOneWidget);
    expect(find.text(r'$129.99'), findsOneWidget);
    await tester.tap(find.byKey(ConfirmValueScreen.saveKey));
    await tester.pumpAndSettle();
    expect(find.text('Watches list'), findsOneWidget);
    final w = await once(tester, fakes.watches.watchOne(SampleData.tiresId));
    expect(w?.status, WatchStatus.active);
    expect(w?.lastValue, 129.99);
  });

  testWidgets('works at 2.0 text scale without overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pump(tester, textScale: 2.0);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(ConfirmValueScreen.pickKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ConfirmValueScreen.pickKey));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(ConfirmValueScreen.optionKey(0)), findsOneWidget);
  });
}
