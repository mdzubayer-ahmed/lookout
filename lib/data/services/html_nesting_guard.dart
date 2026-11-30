import 'package:html/dom.dart';
import 'package:html/parser.dart' show HtmlParser;
// The guard must see exactly the parser's token stream, so it drives the
// parser through a subclass of its own tokenizer (ADR-0006). pubspec pins
// html to exactly 0.15.7 because these two imports reach into its src/
// internals; a bump needs a parity re-check (ADR-0006).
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
  /// Parses [html] under the guard's limits.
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
    );
    return HtmlParser(tokenizer).parse();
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
  }) : super(generateSpans: false, parseMeta: false);

  final int maxDepth;
  final int maxFormatting;
  final int maxStartTags;
  var _stopped = false;
  var _neutralise = false;
  var _startTags = 0;

  bool _stop() {
    _stopped = true;
    return false;
  }

  @override
  bool moveNext() {
    if (_stopped) return false;
    final tree = parser!.tree;
    // html and body are implied, so "depth" counts elements below them.
    if (tree.openElements.length > maxDepth + 2) return _stop();
    if (tree.activeFormattingElements.length >= maxFormatting) {
      _neutralise = true;
    }
    if (!super.moveNext()) return false;
    final token = current;
    if (token is ParseErrorToken) return true;
    if (token is StartTagToken && ++_startTags > maxStartTags) {
      return _stop();
    }
    if (_neutralise && token is TagToken && _formatting.contains(token.name)) {
      token.name = 'span';
      token.selfClosing = false;
      if (token is StartTagToken) token.data.clear();
    }
    return true;
  }
}
