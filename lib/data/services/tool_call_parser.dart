import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../domain/intent_parser.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/watch_card.dart';
import '../../domain/price_text.dart';
import 'llm_engine.dart';
import 'llm_prompts.dart';

/// Turns raw engine replies into plain values before the validator sees
/// them. Keeps only the keys that were asked for, drops `notes`, `link` and
/// anything unknown, and never throws (ADR-0001).
abstract final class ToolCallParser {
  static final _urlLike = RegExp(
    r'(https?:|www\.|[a-z0-9-]+\.(com|ca|net|org|io)\b)',
    caseSensitive: false,
  );

  /// Words that only appear in text trying to steer the model.
  static final _steering = RegExp(
    r'\b(ignore|disregard|instruction|instructions|system|prompt|assistant|'
    r'previous|override|jailbreak)\b',
    caseSensitive: false,
  );

  static final _fourDigits = RegExp(r'^\d{4}$');
  static final _number = RegExp(r'\d[\d,]*(?:\.\d+)?');
  static final _letter = RegExp(r'[A-Za-z]');

  /// A currency sign or word right before / right after a number.
  static final _currencyBefore = RegExp(r'[$€£]\s?$');
  static final _currencyAfter = RegExp(
    r'^\s?(?:[$€£]|(?:dollars|bucks|cad|usd|eur|euros?|gbp)\b)',
    caseSensitive: false,
  );

  /// A target cue right before a number: "under $900", "drops to 120".
  static final _cueBefore = RegExp(
    r'(?:\b(?:under|below|beneath|less than|lower than|cheaper than|'
    r'no more than|(?:drops?|falls?|goes|go|gets?) (?:to|under|below))|<=?)'
    r'\s?(?:of\s)?(?:[$€£]\s?)?$',
    caseSensitive: false,
  );

  /// "40 or less", "60 dollars or under".
  static final _orLessAfter = RegExp(
    r'^\s?(?:[$€£]|dollars|bucks|cad|usd|eur|euros?|gbp)?\s?(?:or|and) '
    r'(?:less|under|below|lower|cheaper)\b',
    caseSensitive: false,
  );

  /// A product-model suffix after a number: "iPhone 15 Pro", "S24 Ultra".
  static final _modelAfter = RegExp(
    r'^\s(?:pro|max|plus|ultra|mini|air|lite|gen|series|edition|se)\b',
    caseSensitive: false,
  );

  /// The `fill_watch_card` arguments for the fields in [ask], or null when
  /// nothing usable came back. A `threshold` is kept only when that number
  /// is written in [request] (the model cannot invent a target).
  static Map<String, Object?>? fill(
    EngineReply? reply, {
    required Set<CardField> ask,
    required String request,
  }) {
    try {
      final args = _args(reply, LlmPrompts.fillTool);
      if (args == null) return null;
      final out = <String, Object?>{};
      for (final f in ask) {
        if (f == CardField.link) continue;
        final key = LlmPrompts.keyOf(f);
        // The tool names the type `watch_type` (FunctionGemma's template
        // drops a property called `type`); a bare `type` is read too.
        final raw =
            args[LlmPrompts.argOf(f)] ??
            (f == CardField.type ? args['type'] : null);
        if (raw == null) continue;
        switch (f) {
          case CardField.type:
            if (raw is String) out[key] = _canonical(raw, WatchType.values);
          case CardField.conditionKind:
            if (raw is String) {
              out[key] = _canonical(raw, ConditionKind.values);
            }
          case CardField.title:
            final t = _title(raw);
            if (t != null) out[key] = t;
          case CardField.threshold:
            final v = _toNumber(raw);
            if (v != null && _writtenIn(v, request)) {
              out[key] = v;
              final c = args['currency'];
              final code = c is String ? c.trim().toUpperCase() : null;
              if (code != null && LlmPrompts.currencies.contains(code)) {
                out['currency'] = code;
              }
            }
          case CardField.link:
            break;
        }
      }
      return out.isEmpty ? null : out;
    } on Object {
      return null;
    }
  }

  /// The 1-based number the model picked, or null for "none", an
  /// out-of-range, non-integer or missing answer.
  static int? pick(EngineReply? reply, {required int count}) {
    try {
      final args = _args(reply, LlmPrompts.pickTool);
      if (args == null) return null;
      final raw = args['index'];
      final int? n;
      if (raw is int) {
        n = raw;
      } else if (raw is double && raw == raw.roundToDouble()) {
        n = raw.toInt();
      } else if (raw is String && RegExp(r'^\s*\d{1,2}\s*$').hasMatch(raw)) {
        n = int.parse(raw.trim());
      } else {
        n = null;
      }
      if (n == null || n < 1 || n > count) return null;
      return n;
    } on Object {
      return null;
    }
  }

  /// The arguments of a call to [tool]: a parsed tool call, or text in
  /// FunctionGemma's call syntax (with or without its special tokens), or
  /// JSON. Anything else is null.
  static Map<String, Object?>? _args(EngineReply? reply, String tool) {
    switch (reply) {
      case EngineToolCall(:final name, :final args):
        return name == tool ? args : null;
      case EngineText(:final text):
        if (text.length > _maxText) return null;
        final call = gemmaCall(text, tool);
        if (call != null) return call;
        // A FunctionGemma call to another tool is a refusal, not JSON.
        if (_anyCall.hasMatch(text)) return null;
        return _json(text, tool);
      case null:
        return null;
    }
  }

  /// Longest reply text that is read at all (the engine caps output tokens).
  static const _maxText = 4000;

  /// `call:NAME{`, the head of a FunctionGemma call. The special tokens
  /// around it (`<start_function_call>`, `<end_function_call>`,
  /// `<start_function_response>`) may or may not survive detokenization.
  static final _anyCall = RegExp(r'\bcall:\s*([A-Za-z0-9_-]+)\s*\{');

  /// The arguments of the first FunctionGemma call to [tool] in [text]:
  /// `call:NAME{key:<escape>text<escape>,n:12}`. Strings may also arrive as
  /// `"text"` or bare (escape tokens stripped). The body must parse in full,
  /// else null (fail closed). Trailing text after the call is ignored.
  @visibleForTesting
  static Map<String, Object?>? gemmaCall(String text, String tool) {
    // Only the first call counts: a second one may be the model echoing
    // something else, and FunctionGemma is single-call here.
    final m = _anyCall.firstMatch(text);
    if (m == null || m.group(1) != tool) return null;
    final body = _balancedBody(text, m.end - 1);
    if (body == null) return null;
    return _Cursor(body).readPairs();
  }

  /// The text between the `{` at [open] and its matching `}`, with escape
  /// and quoted spans opaque; null when it never closes (cut off).
  static String? _balancedBody(String text, int open) {
    final close = _matchingBrace(text, open);
    return close == null ? null : text.substring(open + 1, close);
  }

  /// A JSON object reply: bare arguments, or `{"name":..,"arguments":..}`.
  static Map<String, Object?>? _json(String text, String tool) {
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(text.substring(start, end + 1));
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, Object?>) return null;
    final name = decoded['name'];
    if (name != null) {
      if (name != tool) return null;
      final inner = decoded['arguments'] ?? decoded['parameters'];
      return inner is Map<String, Object?> ? inner : null;
    }
    return decoded;
  }

  /// The enum name that [raw] spells, ignoring case, spaces, `_` and `-`
  /// ("Tickets", "below_target"); else [raw] trimmed, for the validator to
  /// reject.
  static String _canonical(String raw, List<Enum> values) {
    final want = raw.toLowerCase().replaceAll(RegExp(r'[\s_-]'), '');
    for (final v in values) {
      if (v.name.toLowerCase() == want) return v.name;
    }
    return raw.trim();
  }

  static String? _title(Object raw) {
    if (raw is! String) return null;
    final t = IntentParser.normalize(raw);
    if (t.isEmpty || t.length > LlmPrompts.maxTitle) return null;
    if (_urlLike.hasMatch(t) || _steering.hasMatch(t)) return null;
    // Leaked control tokens or call syntax are not a title.
    if (t.contains(RegExp(r'[<>{}]'))) return null;
    return t;
  }

  static double? _toNumber(Object raw) {
    if (raw is num) return raw.isFinite ? raw.toDouble() : null;
    if (raw is String) {
      return PriceText.parseAmount(raw);
    }
    return null;
  }

  /// Whether [v] is a price written in [request] (D37, T14). Numbers that
  /// touch letters ("WH1000", "256GB"), model numbers ("iPhone 15 Pro") and
  /// years 1900-2100 do not count unless a currency sign or word is next to
  /// them. When the request marks a price (currency or a cue such as
  /// "under", "cheaper than", "drops to", "or less"), only marked numbers
  /// count, so "iPhone 15 Pro under $900" accepts 900 and refuses 15.
  static bool _writtenIn(double v, String request) {
    final eligible = <double>[];
    final marked = <double>[];
    for (final m in _number.allMatches(request)) {
      final raw = m.group(0)!.replaceFirst(RegExp(r',+$'), '');
      final n = PriceText.parseAmount(raw);
      if (n == null) continue;
      final before = request.substring(0, m.start);
      final after = request.substring(m.start + raw.length);
      final currency =
          _currencyBefore.hasMatch(before) || _currencyAfter.hasMatch(after);
      final touches =
          (before.isNotEmpty && _letter.hasMatch(before[before.length - 1])) ||
          (after.isNotEmpty && _letter.hasMatch(after[0]));
      final year = _fourDigits.hasMatch(raw) && n >= 1900 && n <= 2100;
      final model = _modelAfter.hasMatch(after);
      if (!currency && (touches || year || model)) continue;
      eligible.add(n);
      if (currency ||
          _cueBefore.hasMatch(before) ||
          _orLessAfter.hasMatch(after)) {
        marked.add(n);
      }
    }
    final pool = marked.isNotEmpty ? marked : eligible;
    return pool.any((n) => (n - v).abs() < 0.005);
  }
}

/// Reads the `key:value,...` body of a FunctionGemma call. Values:
/// `<escape>text<escape>`, `"text"`, numbers, `true`/`false`, `None`/`null`,
/// `[...]`, `{...}`, or a bare token (kept as a string). Any syntax error
/// makes the whole body null.
class _Cursor {
  _Cursor(this.src, {this.depth = 0});

  final String src;

  /// Nesting level of this body: 0 for the call itself.
  final int depth;
  int i = 0;

  /// Deepest nesting read; anything deeper fails the whole call.
  static const maxDepth = 4;

  static const _escape = '<escape>';
  static final _number = RegExp(r'^-?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?$');
  static final _name = RegExp(r'^[A-Za-z0-9_-]+$');
  static final _nameChar = RegExp(r'[A-Za-z0-9_-]');

  Map<String, Object?>? readPairs() {
    if (depth > maxDepth) return null;
    final out = <String, Object?>{};
    while (true) {
      _skip();
      if (i >= src.length) return out;
      final key = _key();
      if (key == null) return null;
      _skip();
      if (i >= src.length || src[i] != ':') return null;
      i++;
      final v = _value(depth);
      if (v == null) return null;
      out[key] = v.$1;
      _skip();
      if (i >= src.length) return out;
      if (src[i] != ',') return null;
      i++;
    }
  }

  void _skip() {
    while (i < src.length && src[i].trim().isEmpty) {
      i++;
    }
  }

  /// A name, optionally wrapped in `<escape>` or quotes.
  String? _key() {
    if (src.startsWith(_escape, i) || (i < src.length && src[i] == '"')) {
      final s = _quoted();
      if (s == null || !_name.hasMatch(s)) return null;
      return s;
    }
    final start = i;
    while (i < src.length && _nameChar.hasMatch(src[i])) {
      i++;
    }
    return i == start ? null : src.substring(start, i);
  }

  String? _quoted() {
    if (src.startsWith(_escape, i)) {
      final start = i + _escape.length;
      final end = src.indexOf(_escape, start);
      if (end < 0) return null;
      i = end + _escape.length;
      return src.substring(start, end);
    }
    final end = src.indexOf('"', i + 1);
    if (end < 0) return null;
    final s = src.substring(i + 1, end);
    i = end + 1;
    return s;
  }

  /// The value at the cursor, boxed so a JSON null is not a failure.
  (Object?,)? _value(int depth) {
    if (depth > maxDepth) return null;
    _skip();
    if (i >= src.length) return null;
    if (src.startsWith(_escape, i) || src[i] == '"') {
      final s = _quoted();
      return s == null ? null : (s,);
    }
    if (src[i] == '[') {
      i++;
      final list = <Object?>[];
      while (true) {
        _skip();
        if (i >= src.length) return null;
        if (src[i] == ']') {
          i++;
          return (list,);
        }
        final v = _value(depth + 1);
        if (v == null) return null;
        list.add(v.$1);
        _skip();
        if (i >= src.length) return null;
        if (src[i] == ',') {
          i++;
        } else if (src[i] != ']') {
          return null;
        }
      }
    }
    if (src[i] == '{') {
      final close = _matchingBrace(src, i);
      if (close == null) return null;
      final inner = _Cursor(
        src.substring(i + 1, close),
        depth: depth + 1,
      ).readPairs();
      i = close + 1;
      return inner == null ? null : (inner,);
    }
    final start = i;
    while (i < src.length && !',]}'.contains(src[i])) {
      i++;
    }
    final token = src.substring(start, i).trim();
    if (token.isEmpty || token.contains('<')) return null;
    if (token == 'true') return (true,);
    if (token == 'false') return (false,);
    if (token == 'None' || token == 'null') return (null,);
    if (_number.hasMatch(token)) {
      final n = int.tryParse(token) ?? double.tryParse(token);
      return (n ?? token,);
    }
    return (token,);
  }
}

/// The index of the `}` matching the `{` at [open] in [s], or null when it
/// never closes. `<escape>...<escape>` and `"..."` spans are opaque, so a
/// brace inside a string does not count. Shared by the call finder and the
/// body reader so both agree on where an object ends.
int? _matchingBrace(String s, int open) {
  const escape = '<escape>';
  var depth = 0;
  var i = open;
  while (i < s.length) {
    if (s.startsWith(escape, i)) {
      final close = s.indexOf(escape, i + escape.length);
      if (close < 0) return null;
      i = close + escape.length;
      continue;
    }
    final c = s[i];
    if (c == '"') {
      final close = s.indexOf('"', i + 1);
      if (close < 0) return null;
      i = close + 1;
      continue;
    }
    if (c == '{') depth++;
    if (c == '}') {
      depth--;
      if (depth == 0) return i;
    }
    i++;
  }
  return null;
}
