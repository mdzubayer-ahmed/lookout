import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/sample_data.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/watch.dart';
import 'package:lookout/ui/core/common_copy.dart';
import 'package:lookout/ui/sign_in/view_models/sign_in_view_model.dart';
import 'package:lookout/ui/watch_details/view_models/watch_details_view_model.dart';
import 'package:lookout/ui/watch_details/widgets/edit_watch_sheet.dart';

import '../../helpers/watch_fakes.dart';

void main() {
  group('WatchEditRules', () {
    test('title length counts characters, not UTF-16 units', () {
      // Each emoji is 2 UTF-16 code units but 1 character.
      expect(WatchEditRules.validTitle('🎧' * 80), isTrue);
      expect(WatchEditRules.validTitle('🎧' * 81), isFalse);
      expect(WatchEditRules.validTitle('   '), isFalse);
    });

    test('targets are rounded to cents before the bounds check', () {
      expect(WatchEditRules.parseTarget('0.001'), isNull);
      expect(WatchEditRules.parseTarget('0.004'), isNull);
      expect(WatchEditRules.parseTarget('0.005'), 0.01);
      expect(WatchEditRules.parseTarget('99999.999'), isNull);
      expect(WatchEditRules.parseTarget('99999.994'), 99999.99);
      expect(WatchEditRules.parseTarget('12.345'), 12.35);
      expect(WatchEditRules.parseTarget(r'$150'), 150);
      expect(WatchEditRules.parseTarget('Infinity'), isNull);
      expect(WatchEditRules.parseTarget('NaN'), isNull);
    });
  });

  test('"No connection. Try again." is shared copy in lib/ui/core', () {
    expect(CommonCopy.noConnection, 'No connection. Try again.');
    expect(SignInCopy.noConnection, CommonCopy.noConnection);
    final details = File(
      'lib/ui/watch_details/view_models/watch_details_view_model.dart',
    ).readAsStringSync();
    expect(details, isNot(contains('sign_in')));
  });

  Watch watchWith(WatchType type, Condition condition) => Watch(
    id: 'w',
    type: type,
    title: 'Test watch',
    sourceUrl: 'https://example.com/item',
    sourceKind: SourceKind.jsonld,
    locator: const Locator(path: 'p'),
    condition: condition,
    status: WatchStatus.active,
    createdAt: testNow,
  );

  Future<List<EditResult?>> pumpSheet(WidgetTester tester, Watch watch) async {
    final results = <EditResult?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  results.add(await EditWatchSheet.show(context, watch)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return results;
  }

  testWidgets('a stored kind the type does not allow saves the shown kind', (
    tester,
  ) async {
    final results = await pumpSheet(
      tester,
      watchWith(WatchType.stock, const Condition(kind: ConditionKind.goodDeal)),
    );
    expect(find.text('back in stock'), findsOneWidget);
    await tester.tap(find.byKey(EditWatchSheet.saveKey));
    await tester.pumpAndSettle();
    expect((results.single as EditSaved).kind, ConditionKind.backInStock);
  });

  testWidgets('the Alert label keeps the last valid target', (tester) async {
    await pumpSheet(
      tester,
      watchWith(
        WatchType.price,
        const Condition(kind: ConditionKind.belowTarget, threshold: 150),
      ),
    );
    expect(find.text(r'at most $150 or good deal'), findsOneWidget);

    await tester.enterText(find.byKey(EditWatchSheet.targetKey), '140');
    await tester.pump();
    expect(find.text(r'at most $140 or good deal'), findsOneWidget);

    await tester.enterText(find.byKey(EditWatchSheet.targetKey), '0.001');
    await tester.pump();
    expect(find.text(r'at most $140 or good deal'), findsOneWidget);
    final save = tester.widget<FilledButton>(
      find.byKey(EditWatchSheet.saveKey),
    );
    expect(save.onPressed, isNull);
    expect(find.textContaining('your target'), findsNothing);
  });

  test('sample Sony still uses the belowTarget kind', () {
    final sony = SampleData(testNow).watches
        .firstWhere((w) => w.id == SampleData.sonyId);
    expect(WatchType.price.allowedConditions, contains(sony.condition.kind));
  });
}
