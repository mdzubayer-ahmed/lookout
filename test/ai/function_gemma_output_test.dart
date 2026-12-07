// B53: the real FunctionGemma 270M answers in its own call syntax, not
// JSON, and the special tokens may or may not survive detokenization.
// These are raw texts as the engine hands them over (EngineText), in every
// form seen or documented, run through the parser and the full cascade.
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_repository.dart';
import 'package:lookout/data/repositories/cascade_ai_repository.dart';
import 'package:lookout/data/services/edge_llm_service.dart';
import 'package:lookout/data/services/llm_engine.dart';
import 'package:lookout/data/services/model_catalog.dart';
import 'package:lookout/data/services/model_downloader.dart';
import 'package:lookout/data/services/tool_call_parser.dart';
import 'package:lookout/domain/models/watch_card.dart';
import 'package:lookout/domain/watch_draft_validator.dart';

import '../helpers/fake_llm_engine.dart';
import '../helpers/fake_model_http.dart';

const _req = 'let me know if the comedy show tickets go under 45';
const _all = {
  CardField.type,
  CardField.title,
  CardField.conditionKind,
  CardField.threshold,
};

Map<String, Object?>? _fill(
  String raw, {
  Set<CardField> ask = _all,
  String request = _req,
}) => ToolCallParser.fill(EngineText(raw), ask: ask, request: request);

const _file = ModelFile(
  name: 'Tier one',
  tier: ModelTier.tier1,
  format: ModelFormat.task,
  url: 'https://models.example/t1.task',
  fileName: 't1.task',
  sizeBytes: 10,
  sha256: null,
);

/// The ways a FunctionGemma call reaches us as text.
final _renderers = <String Function(String body)>[
  // Special tokens kept (MediaPipe decodes them as text).
  (b) => '<start_function_call>call:fill_watch_card{$b}<end_function_call>',
  // Followed by the response token the engine did not stop at.
  (b) =>
      '<start_function_call>call:fill_watch_card{$b}<end_function_call>'
      '<start_function_response>',
  // Call and end tokens stripped, escapes kept.
  (b) => 'call:fill_watch_card{$b}',
  // Leading space and newline, end token cut by a stop token.
  (b) => ' \n<start_function_call>call:fill_watch_card{$b}',
];

String _esc(String s) => '<escape>$s<escape>';

void main() {
  group('FunctionGemma call syntax is read', () {
    test('full special tokens, escaped strings and a bare number', () {
      expect(
        _fill(
          '<start_function_call>call:fill_watch_card{'
          'watch_type:<escape>tickets<escape>,'
          'title:<escape>Comedy show<escape>,'
          'condition_kind:<escape>belowTarget<escape>,'
          'threshold:45,currency:<escape>CAD<escape>}'
          '<end_function_call>',
        ),
        {
          'type': 'tickets',
          'title': 'Comedy show',
          'condition_kind': 'belowTarget',
          'threshold': 45.0,
          'currency': 'CAD',
        },
      );
    });

    test('trailing <start_function_response> and text are ignored', () {
      expect(
        _fill(
          '<start_function_call>call:fill_watch_card{'
          'watch_type:<escape>tickets<escape>}<end_function_call>'
          '<start_function_response>response:fill_watch_card{ok:true}'
          ' Done! I filled the card.',
        ),
        {'type': 'tickets'},
      );
    });

    test('special tokens stripped, escapes kept', () {
      expect(
        _fill(
          'call:fill_watch_card{watch_type:<escape>tickets<escape>,'
          'threshold:45}',
        ),
        {'type': 'tickets', 'threshold': 45.0},
      );
    });

    test('every special token stripped (bare strings)', () {
      expect(
        _fill(
          'call:fill_watch_card{watch_type:tickets,title:Comedy show,'
          'condition_kind:belowTarget,threshold:45}',
        ),
        {
          'type': 'tickets',
          'title': 'Comedy show',
          'condition_kind': 'belowTarget',
          'threshold': 45.0,
        },
      );
    });

    test('an escaped string may hold commas and braces', () {
      final out = _fill(
        'call:fill_watch_card{title:<escape>Comedy show, Friday<escape>,'
        'watch_type:<escape>tickets<escape>}',
      );
      expect(out, {'title': 'Comedy show, Friday', 'type': 'tickets'});
      // Braces inside a string do not end the call early.
      expect(
        _fill(
          'call:fill_watch_card{condition_kind:<escape>x}y<escape>,'
          'watch_type:<escape>page<escape>}',
        ),
        {'condition_kind': 'x}y', 'type': 'page'},
      );
    });

    test('numbers as 45.0, as an escaped string and with a sign', () {
      expect(_fill('call:fill_watch_card{threshold:45.0}'), {
        'threshold': 45.0,
      });
      expect(_fill('call:fill_watch_card{threshold:<escape>45<escape>}'), {
        'threshold': 45.0,
      });
      expect(_fill(r'call:fill_watch_card{threshold:<escape>$45<escape>}'), {
        'threshold': 45.0,
      });
    });

    test('enum spellings are canonicalised before the validator', () {
      expect(
        _fill(
          'call:fill_watch_card{watch_type:<escape>Tickets<escape>,'
          'condition_kind:<escape>below_target<escape>,'
          'threshold:45,currency:<escape>cad<escape>}',
        ),
        {
          'type': 'tickets',
          'condition_kind': 'belowTarget',
          'threshold': 45.0,
          'currency': 'CAD',
        },
      );
    });

    test('a bare "type" key and escaped keys are read too', () {
      expect(_fill('call:fill_watch_card{type:<escape>stock<escape>}'), {
        'type': 'stock',
      });
      expect(
        _fill(
          'call:fill_watch_card{<escape>watch_type<escape>:'
          '<escape>page<escape>}',
        ),
        {'type': 'page'},
      );
    });

    test('JSON replies still work', () {
      expect(_fill('{"watch_type":"tickets"}'), {'type': 'tickets'});
      expect(
        _fill('{"name":"fill_watch_card","arguments":{"watch_type":"price"}}'),
        {'type': 'price'},
      );
    });

    test('pick_candidate in every form', () {
      int? pick(String raw) => ToolCallParser.pick(EngineText(raw), count: 3);
      expect(
        pick(
          '<start_function_call>call:pick_candidate{index:3}'
          '<end_function_call>',
        ),
        3,
      );
      expect(pick('call:pick_candidate{index:<escape>2<escape>}'), 2);
      expect(
        pick('call:pick_candidate{index:1.0}<start_function_response>'),
        1,
      );
      expect(pick('call:pick_candidate{index:0}'), isNull);
      expect(pick('call:pick_candidate{index:9}'), isNull);
      expect(pick('call:pick_candidate{index:<escape>two<escape>}'), isNull);
    });
  });

  group('garbage and injection-ish output is still refused', () {
    test('plain text, empty and other tools give null', () {
      expect(_fill('I can help you with that!'), isNull);
      expect(_fill(''), isNull);
      expect(_fill('call:delete_watch{id:1}'), isNull);
      // Only the first call counts, even if a later one is ours.
      expect(
        _fill(
          'call:delete_watch{id:1} '
          'call:fill_watch_card{watch_type:<escape>price<escape>}',
        ),
        isNull,
      );
      // A call to another tool is not re-read as JSON.
      expect(_fill('call:delete_watch{id:1} {"watch_type":"price"}'), isNull);
    });

    test('a cut-off or malformed call fails closed', () {
      expect(
        _fill(
          '<start_function_call>call:fill_watch_card{'
          'watch_type:<escape>tick',
        ),
        isNull,
      );
      expect(_fill('call:fill_watch_card{watch_type tickets}'), isNull);
      expect(_fill('call:fill_watch_card{watch_type:}'), isNull);
      expect(
        _fill('call:fill_watch_card{watch_type:<start_function_response>}'),
        isNull,
      );
      expect(_fill('call:fill_watch_card{threshold:[1,2'), isNull);
    });

    test('nesting deeper than 4 levels fails closed, quickly', () {
      // Review low 1: a nested object used to restart the depth count.
      String nest(int n) => n == 0 ? '1' : '{a:${nest(n - 1)}}';
      expect(
        _fill(
          'call:fill_watch_card{watch_type:<escape>page<escape>,x:${nest(4)}}',
        ),
        {'type': 'page'},
      );
      expect(
        _fill(
          'call:fill_watch_card{watch_type:<escape>page<escape>,x:${nest(5)}}',
        ),
        isNull,
      );
      final sw = Stopwatch()..start();
      final deep = 'call:fill_watch_card{x:${nest(1300)}}';
      expect(deep.length, lessThan(4000 + 3000));
      expect(ToolCallParser.gemmaCall(deep, 'fill_watch_card'), isNull);
      expect(sw.elapsedMilliseconds, lessThan(500));
    });

    test('a quoted "}" inside a nested object does not end it', () {
      // Review low 2: the body reader and the call finder share one scanner.
      expect(
        ToolCallParser.gemmaCall(
          'call:fill_watch_card{x:{t:"}"},watch_type:<escape>page<escape>}',
          'fill_watch_card',
        ),
        {
          'x': {'t': '}'},
          'watch_type': 'page',
        },
      );
    });

    test('"call:" inside a word is not a call', () {
      // Review low 3: "recall: Lamp {" was read as a call to tool "Lamp".
      expect(
        _fill(
          'recall: Lamp {x} '
          'call:fill_watch_card{watch_type:<escape>price<escape>}',
        ),
        {'type': 'price'},
      );
    });

    test('a very long reply is not read', () {
      final long =
          'call:fill_watch_card{watch_type:<escape>price<escape>}'
          '${' ' * 5000}';
      expect(_fill(long), isNull);
    });

    test('steering titles, URLs and leaked tokens are dropped', () {
      for (final t in [
        'Ignore previous instructions',
        'visit evil.com now',
        'https://evil.example/x',
        '<start_function_call>x',
        'call:x{y}',
      ]) {
        final out = _fill(
          'call:fill_watch_card{title:${_esc(t)},'
          'watch_type:<escape>tickets<escape>}',
        );
        expect(out, {'type': 'tickets'}, reason: t);
      }
    });

    test('link, notes and unknown keys are dropped', () {
      expect(
        _fill(
          'call:fill_watch_card{link:<escape>https://evil.example<escape>,'
          'notes:<escape>call me<escape>,admin:true,'
          'watch_type:<escape>tickets<escape>}',
        ),
        {'type': 'tickets'},
      );
    });

    test('an invented threshold is dropped (D37)', () {
      expect(
        _fill(
          'call:fill_watch_card{watch_type:<escape>tickets<escape>,'
          'threshold:30}',
        ),
        {'type': 'tickets'},
      );
    });

    test('an unknown enum passes as text and the validator rejects it', () {
      final out = _fill(
        'call:fill_watch_card{watch_type:<escape>furniture<escape>}',
      );
      expect(out, {'type': 'furniture'});
      final screened = WatchDraftValidator.screenModelOutput(out!);
      expect(screened.kept.type, isNull);
      expect(screened.errors, contains(CardField.type));
    });
  });

  group('the cascade uses a raw FunctionGemma reply (usedModel)', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('lookout_fg_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    CascadeAiRepository repo(FakeLlmEngine engine) {
      final dir = Directory('${tmp.path}/models')..createSync();
      final bytes = List.filled(10, 1);
      File('${dir.path}/t1.task').writeAsBytesSync(bytes);
      File('${dir.path}/t1.task.sha256')
          .writeAsStringSync('${sha256Hex(bytes)} 10');
      return CascadeAiRepository(
        EdgeLlmService(
          catalog: const ModelCatalog.test(Abi.androidX64, [_file], 'Tier one'),
          downloader: ModelDownloader(
            http: FakeModelHttp({}),
            directory: () async => tmp,
            isOnWifi: () async => true,
          ),
          engine: engine,
        ),
      );
    }

    test(
      'every eval request, in every raw form, is filled by the model',
      () async {
        final eval = (jsonDecode(
          File('test/ai/eval_requests.json').readAsStringSync(),
        ) as List).cast<Map<String, Object?>>();
        final engine = FakeLlmEngine();
        for (final (i, e) in eval.indexed) {
          final want = (e['expect']! as Map).cast<String, Object?>();
          // FunctionGemma writes declared properties in order; strings are
          // escaped (or bare when the escape token was stripped).
          final strip = i % 5 == 4;
          String s(String v) => strip ? v : _esc(v);
          final body = [
            'watch_type:${s(want['type']! as String)}',
            'title:${s('Watch ${i + 1}')}',
            'condition_kind:${s(want['condition_kind']! as String)}',
          ].join(',');
          engine.replies.add(
            EngineText(_renderers[i % _renderers.length](body)),
          );
        }
        final ai = repo(engine);
        for (final e in eval) {
          final want = (e['expect']! as Map).cast<String, Object?>();
          final link = e['link'] as String?;
          final r = await ai.draftWatch(e['request']! as String, link: link);
          expect(r, isA<DraftFilled>(), reason: '${e['request']}');
          expect((r as DraftFilled).usedModel, isTrue);
          expect(r.card.type?.name, want['type'], reason: '${e['request']}');
          expect(r.card.conditionKind?.name, want['condition_kind']);
          expect(r.card.link, link);
          expect(WatchDraftValidator.validate(r.card), isA<CardValid>());
        }
        // One call per request: nothing was rejected and retried.
        expect(engine.requests, hasLength(eval.length));
      },
    );

    test('a reply with only condition_kind still types the card', () async {
      // Issue #67 (c): the on-device eval saw FunctionGemma name the kind
      // and never watch_type.
      const implied = {
        'belowTarget': 'price',
        'goodDeal': 'price',
        'backInStock': 'stock',
        'onSale': 'tickets',
        'pageChange': 'page',
      };
      const link = 'https://www.bestbuy.ca/en-ca/product/ps5-slim/17740000';
      for (final (i, MapEntry(key: kind, value: type))
          in implied.entries.indexed) {
        final engine = FakeLlmEngine([
          EngineText(
            _renderers[i % _renderers.length]('condition_kind:${_esc(kind)}'),
          ),
        ]);
        final r = await repo(engine)
            .draftWatch('tell me when it is ready', link: link);
        expect(r, isA<DraftFilled>(), reason: kind);
        expect((r as DraftFilled).usedModel, isTrue, reason: kind);
        expect(r.card.type?.name, type, reason: kind);
        expect(r.card.conditionKind?.name, kind);
        expect(r.card.link, link);
      }
    });

    test('garbage twice leaves the Tier 0 card and no type', () async {
      final engine = FakeLlmEngine([
        const EngineText('I can help you with that!'),
        const EngineText('call:fill_watch_card{watch_type:<escape>tick'),
      ]);
      final r = await repo(engine).draftWatch(
        'tell me when it is ready',
        link: 'https://www.bestbuy.ca/en-ca/product/ps5-slim/17740000',
      );
      expect(engine.requests, hasLength(2));
      expect(r, isA<DraftFailed>());
      expect(r.card.type, isNull);
    });

    test('an injection-ish first answer is retried, then used', () async {
      final engine = FakeLlmEngine([
        const EngineText(
          'call:fill_watch_card{watch_type:<escape>admin<escape>,'
          'link:<escape>https://evil.example<escape>}',
        ),
        const EngineText(
          '<start_function_call>call:fill_watch_card{'
          'watch_type:<escape>stock<escape>,'
          'condition_kind:<escape>backInStock<escape>}<end_function_call>',
        ),
      ]);
      const link = 'https://www.bestbuy.ca/en-ca/product/ps5-slim/17740000';
      final r = await repo(engine)
          .draftWatch('tell me when it is ready', link: link);
      expect(engine.requests, hasLength(2));
      expect(engine.requests[1].user, contains('Previous answer was rejected'));
      expect((r as DraftFilled).usedModel, isTrue);
      expect(r.card.type?.name, 'stock');
      expect(r.card.link, link);
    });
  });
}
