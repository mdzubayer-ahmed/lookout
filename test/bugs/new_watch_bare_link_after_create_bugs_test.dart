import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/cascade_ai_repository.dart';
import 'package:lookout/data/services/llm_service.dart';
import 'package:lookout/domain/models/watch_card.dart';
import 'package:lookout/ui/new_watch/view_models/new_watch_view_model.dart';

const _args = (boardId: null, link: null);
// The wireframe link form (SPEC screen 3): no scheme.
const _bare = 'bestbuy.ca/en-ca/product/sony-wh1000xm5/17110555';
const _https = 'https://$_bare';

// BUG: B82. A link without "https://" is accepted in the Link field only
// before Create. IntentParser._link (intent_parser.dart:296) adds the scheme
// to a bare host, but after Create NewWatchViewModel.setLink
// (new_watch_view_model.dart:136) and setCardLink (line 208) copy the raw
// text onto the card. With the model off, a user who taps Create first and
// then types the wireframe-style link "bestbuy.ca/..." gets "Use an https
// link." on Source and Next stays disabled, while the very same text typed
// before Create gives a valid card. Expected: the same text gives the same
// https link before and after Create.
void main() {
  ProviderContainer make() {
    final c = ProviderContainer(
      overrides: [
        aiRepositoryProvider.overrideWithValue(
          CascadeAiRepository(const UnavailableLlmService()),
        ),
      ],
    );
    addTearDown(c.dispose);
    c.listen(newWatchViewModelProvider(_args), (_, _) {});
    return c;
  }

  NewWatchViewModel vm(ProviderContainer c) =>
      c.read(newWatchViewModelProvider(_args).notifier);
  NewWatchState read(ProviderContainer c) =>
      c.read(newWatchViewModelProvider(_args));

  test('Not a bug: a bare link typed before Create is made https', () async {
    final c = make();
    vm(c)
      ..setRequest('Sony headphones under \$150')
      ..setLink(_bare);
    await vm(c).create();
    expect(read(c).card.link, _https);
    expect(read(c).canNext, isTrue);
  });

  test(
    'B82 a bare link typed in the Link field after Create is accepted',
    () async {
      final c = make();
      vm(c).setRequest('Sony headphones under \$150');
      await vm(c).create();
      expect(read(c).errors[CardField.link], isNotNull); // blank Source

      vm(c).setLink(_bare);
      expect(read(c).errors[CardField.link], isNull);
      expect(read(c).canNext, isTrue);
      expect(vm(c).next()?.sourceUrl, _https);
    },
  );

  test('B82 a bare link typed in the card Link field is accepted', () async {
    final c = make();
    vm(c).setRequest('Sony headphones under \$150');
    await vm(c).create();
    vm(c).edit();
    vm(c).setCardLink(_bare);
    expect(read(c).errors[CardField.link], isNull);
    expect(read(c).canNext, isTrue);
  });

  test(
    'B82 the typed link text and other fields are kept, http refused',
    () async {
      final c = make();
      vm(c).setRequest('Sony headphones under \$150');
      await vm(c).create();
      vm(c).setLink(_bare);
      expect(read(c).link, _bare); // the text field is not rewritten
      expect(read(c).request, 'Sony headphones under \$150');
      expect(read(c).card.title, isNotEmpty);
      vm(c).setLink('http://$_bare');
      expect(read(c).errors[CardField.link], isNotNull);
      vm(c).setCardLink('localhost/x');
      expect(read(c).errors[CardField.link], isNotNull);
      expect(read(c).link, 'localhost/x');
    },
  );
}
