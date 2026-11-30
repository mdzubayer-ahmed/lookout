import 'package:html/dom.dart';
import 'package:html/parser.dart' show HtmlParser;
// The guard must see exactly the parser's token stream, so it drives the
// parser through a subclass of its own tokenizer (ADR-0006). pubspec pins
// html to ^0.15.7; these two imports are the only use of its internals.
// ignore: implementation_imports
import 'package:html/src/token.dart';
// ignore: implementation_imports
import 'package:html/src/tokenizer.dart';

/// Bounds the work package:html does on hostile pages (SEC-2). The parser
/// takes time quadratic in nesting depth and its selectors recurse, and each
/// start tag can rebuild every open formatting element, so deep nesting or
/// many formatting elements cost seconds, a stack overflow or millions of
/// nodes.
///
/// The guard does not re-implement the tokenizer or the tree builder. It
/// runs the real parser with a tokenizer that watches the parser's own
/// state, so raw-text, script-escape, foreign-content and bogus-comment
/// rules always match what the parser does:
///
///  * nesting deeper than `maxDepth` ends the document at that token;
///  * more than `maxStartTags` start tags ends the document;
///  * when the parser's list of active formatting elements reaches
///    `maxFormatting`, every later formatting start and end tag is rewritten
///    to `span`, so nothing is rebuilt any more. Text, scripts and other
///    markup survive.
abstract final class HtmlNestingGuard {
  /// Parses [html] under the same limits as [cut], without a second pass.
  static Document parse(
    String html, {
    int maxDepth = 256,
    int maxFormatting = 16,
    int maxStartTags = 20000,
  }) {
    final tokenizer = _BoundedTokenizer(
      html,
      maxDepth: maxDepth,
      maxFormatting: maxFormatting,
      maxStartTags: maxStartTags,
      spans: false,
    );
    return HtmlParser(tokenizer).parse();
  }

  /// Returns [html] with formatting tags neutralised once the formatting
  /// limit is reached, and cut before the token that takes nesting past
  /// [maxDepth] or the start-tag count past [maxStartTags]. Returns [html]
  /// itself when nothing needed changing.
  static String cut(
    String html, {
    int maxDepth = 256,
    int maxFormatting = 16,
    int maxStartTags = 20000,
  }) {
    final tokenizer = _BoundedTokenizer(
      html,
      maxDepth: maxDepth,
      maxFormatting: maxFormatting,
      maxStartTags: maxStartTags,
      spans: true,
    );
    HtmlParser(tokenizer).parse();
    final end = tokenizer.cutAt ?? html.length;
    final rewrites = tokenizer.rewrites;
    if (end == html.length && rewrites.isEmpty) return html;
    final out = StringBuffer();
    var at = 0;
    for (final (start, stop, text) in rewrites) {
      if (stop > end) break;
      out
        ..write(html.substring(at, start))
        ..write(text);
      at = stop;
    }
    out.write(html.substring(at, end));
    return out.toString();
  }
}

const _formatting = {
  'a', 'b', 'big', 'code', 'em', 'font', 'i', 'nobr', 's', 'small', //
  'strike', 'strong', 'tt', 'u',
};

/// The parser's tokenizer, watched between tokens. The parser has fully
/// processed the previous token whenever [moveNext] is called, so its tree
/// builder state is current.
class _BoundedTokenizer extends HtmlTokenizer {
  _BoundedTokenizer(
    String super.doc, {
    required this.maxDepth,
    required this.maxFormatting,
    required this.maxStartTags,
    required bool spans,
  }) : _spans = spans,
       super(generateSpans: spans, parseMeta: false);

  final int maxDepth;
  final int maxFormatting;
  final int maxStartTags;
  final bool _spans;

  /// Offset where the document was cut, if it was.
  int? cutAt;

  /// Formatting tags rewritten to span: (start, end, replacement text).
  final List<(int, int, String)> rewrites = [];

  var _stopped = false;
  var _neutralise = false;
  var _startTags = 0;
  var _prevStart = 0;

  bool _stop(int at) {
    _stopped = true;
    cutAt = _spans ? at : null;
    return false;
  }

  @override
  bool moveNext() {
    if (_stopped) return false;
    final tree = parser!.tree;
    // html and body are implied, so "depth" counts elements below them.
    if (tree.openElements.length > maxDepth + 2) return _stop(_prevStart);
    if (tree.activeFormattingElements.length >= maxFormatting) {
      _neutralise = true;
    }
    if (!super.moveNext()) return false;
    final token = current;
    if (token is ParseErrorToken) return true;
    final start = _spans ? token.span!.start.offset : 0;
    if (token is StartTagToken && ++_startTags > maxStartTags) {
      return _stop(start);
    }
    if (_neutralise && token is TagToken && _formatting.contains(token.name)) {
      final isStart = token is StartTagToken;
      if (_spans) {
        rewrites.add((
          start,
          token.span!.end.offset,
          isStart ? '<span>' : '</span>',
        ));
      }
      token.name = 'span';
      token.selfClosing = false;
      if (token is StartTagToken) token.data.clear();
    }
    _prevStart = start;
    return true;
  }
}
