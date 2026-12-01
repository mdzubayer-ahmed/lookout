import 'dart:convert';

import '../../domain/intent_parser.dart';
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
        final raw = args[key];
        if (raw == null) continue;
        switch (f) {
          case CardField.type:
          case CardField.conditionKind:
            if (raw is String) out[key] = raw.trim();
          case CardField.title:
            final t = _title(raw);
            if (t != null) out[key] = t;
          case CardField.threshold:
            final v = _toNumber(raw);
            if (v != null && _writtenIn(v, request)) {
              out[key] = v;
              final c = args['currency'];
              if (c is String && LlmPrompts.currencies.contains(c)) {
                out['currency'] = c;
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

  /// The arguments of a call to [tool], from a tool call or a JSON reply.
  static Map<String, Object?>? _args(EngineReply? reply, String tool) {
    switch (reply) {
      case EngineToolCall(:final name, :final args):
        return name == tool ? args : null;
      case EngineText(:final text):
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
      case null:
        return null;
    }
  }

  static String? _title(Object raw) {
    if (raw is! String) return null;
    final t = IntentParser.normalize(raw);
    if (t.isEmpty || t.length > LlmPrompts.maxTitle) return null;
    if (_urlLike.hasMatch(t) || _steering.hasMatch(t)) return null;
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
