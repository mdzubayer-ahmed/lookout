import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/fake_source_repository.dart';
import 'package:lookout/data/repositories/sample_data.dart';
import 'package:lookout/data/repositories/source_providers.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/watch_draft.dart';
import 'package:lookout/ui/confirm_value/view_models/confirm_value_view_model.dart';
import 'package:lookout/ui/core/pending_draft.dart';

import '../../helpers/check_fakes.dart';

const draft = WatchDraft(
  type: WatchType.price,
  title: 'Sony WH-1000XM5',
  sourceUrl: 'https://shop.example/sony',
  condition: Condition(kind: ConditionKind.goodDeal),
);

void main() {
  late CheckFakes fakes;
  late ProviderContainer container;

  setUp(() {
    fakes = CheckFakes();
    container = ProviderContainer(
      overrides: [
        ...fakes.overrides,
        sourceRepositoryProvider.overrideWithValue(FakeSourceRepository()),
      ],
    );
    addTearDown(container.dispose);
  });

  Future<void> saveNew() async {
    const args = (watchId: null, boardId: null);
    container.read(pendingDraftProvider.notifier).set(draft);
    final sub = container.listen(
      confirmValueViewModelProvider(args),
      (_, _) {},
    );
    addTearDown(sub.close);
    final vm = container.read(confirmValueViewModelProvider(args).notifier);
    await vm.load();
    await vm.save();
    expect(sub.read().phase, ConfirmPhase.saved);
    await Future<void>.delayed(Duration.zero);
  }

  test('the first saved watch asks for notification permission once', () async {
    await saveNew();
    expect(fakes.notifications.permissionRequests, 1);
    await saveNew();
    expect(fakes.notifications.permissionRequests, 1);
  });

  test('a failed save does not ask', () async {
    fakes.watches.failing = true;
    const args = (watchId: null, boardId: null);
    container.read(pendingDraftProvider.notifier).set(draft);
    container.listen(confirmValueViewModelProvider(args), (_, _) {});
    final vm = container.read(confirmValueViewModelProvider(args).notifier);
    await vm.load();
    await vm.save();
    expect(fakes.notifications.permissionRequests, 0);
  });

  test('confirming an existing watch again never asks', () async {
    final args = (watchId: SampleData.tiresId, boardId: null);
    container.listen(confirmValueViewModelProvider(args), (_, _) {});
    final vm = container.read(confirmValueViewModelProvider(args).notifier);
    await vm.load();
    await vm.save();
    expect(fakes.notifications.permissionRequests, 0);
  });
}
