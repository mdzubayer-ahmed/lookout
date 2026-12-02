import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/domain/models/watch_card.dart';
import 'package:lookout/domain/watch_draft_validator.dart';
import 'package:lookout/ui/core/pending_draft.dart';
import 'package:lookout/ui/new_watch/view_models/new_watch_view_model.dart';

const _args = (boardId: null, link: null);
const _xm4 = 'https://www.bestbuy.ca/en-ca/product/sony-wh1000xm4/14478431';
const _xm5 = 'https://www.bestbuy.ca/en-ca/product/sony-wh1000xm5/17110555';

void main() {
  ProviderContainer make() {
    final c = ProviderContainer(
      overrides: [aiRepositoryProvider.overrideWithValue(FakeAiRepository())],
    );
    addTearDown(c.dispose);
    c.listen(newWatchViewModelProvider(_args), (_, _) {});
    return c;
  }

  NewWatchViewModel vm(ProviderContainer c) =>
      c.read(newWatchViewModelProvider(_args).notifier);
  NewWatchState read(ProviderContainer c) =>
      c.read(newWatchViewModelProvider(_args));

  // BUG: B73. NewWatchViewModel.setLink (new_watch_view_model.dart:118)
  // changes only state.link, never the card, while the card link edit
  // (setCardLink) writes both. With the model off, a user who taps Create
  // and then corrects the Link field above the card (same host, other
  // product) sees the same "bestbuy.ca product page" row, Next stays on, and
  // the watch is saved for the OLD link the field no longer shows. A request
  // with no link gives "Fill this in" on Source; typing the link into the
  // Link field never fills it, so Next stays off.
  // Expected: the Link field and the card's link are one value.
  test(
    'B73 a Link field change after Create is the link that is saved',
    () async {
      final c = make();
      vm(c)
        ..setRequest('Sony headphones under \$150')
        ..setLink(_xm4);
      await vm(c).create();
      expect(read(c).card.link, _xm4);

      vm(c).setLink(_xm5);
      expect(read(c).link, _xm5);
      expect(read(c).card.link, _xm5);
      final draft = vm(c).next();
      expect(draft?.sourceUrl, _xm5);
      expect(c.read(pendingDraftProvider)?.sourceUrl, _xm5);
    },
  );

  test('B73 a link typed after Create fills the blank Source row', () async {
    final c = make();
    vm(c).setRequest('Sony headphones under \$150');
    await vm(c).create();
    expect(read(c).errors[CardField.link], CardError.missing);
    expect(read(c).canNext, isFalse);

    vm(c).setLink(_xm5);
    expect(read(c).card.link, _xm5);
    expect(read(c).errors, isEmpty);
    expect(read(c).canNext, isTrue);
  });

  test(
    'B73 while editing, a Link field change rebuilds only the card link field',
    () async {
      final c = make();
      vm(c)
        ..setRequest('Sony headphones under \$150')
        ..setLink(_xm4);
      await vm(c).create();
      vm(c).edit();
      final before = read(c).revision;
      final linkBefore = read(c).linkRevision;
      vm(c).setLink(_xm5);
      expect(read(c).card.link, _xm5);
      // Only the card's link field is rebuilt (linkRevision); the whole-card
      // revision stays, so the title, target and type fields keep their text.
      expect(read(c).linkRevision, greaterThan(linkBefore));
      expect(read(c).revision, before);
    },
  );

  test('B73 before Create the Link field does not show the card', () {
    final c = make();
    vm(c).setLink(_xm5);
    expect(read(c).cardVisible, isFalse);
    expect(read(c).card.link, isNull);
  });
}
