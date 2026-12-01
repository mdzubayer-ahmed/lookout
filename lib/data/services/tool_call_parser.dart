import 'dart:convert';

import '../../domain/intent_parser.dart';
import '../../domain/models/watch_card.dart';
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

  static final _number = RegExp(r'\d[\d,]*(?:\.\d+)?');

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
      return double.tryParse(raw.trim().replaceAll(RegExp(r'[$,\s]'), ''));
    }
    return null;
  }

  /// Whether [v] is one of the numbers written in [request].
  static bool _writtenIn(double v, String request) {
    for (final m in _number.allMatches(request)) {
      final n = double.tryParse(m.group(0)!.replaceAll(',', ''));
      if (n != null && (n - v).abs() < 0.005) return true;
    }
    return false;
  }
}
