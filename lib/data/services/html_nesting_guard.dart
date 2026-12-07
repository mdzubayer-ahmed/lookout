import 'package:html/dom.dart';
import 'package:html/parser.dart'
    show HtmlParser, InSelectInTablePhase, InSelectPhase;
// The guard must see exactly the parser's token stream, so it drives the
// parser through a subclass of its own tokenizer (ADR-0006). pubspec pins
// html to exactly 0.15.7 because these two imports reach into its src/
// internals; a bump needs a parity re-check (ADR-0006).
// ignore: implementation_imports
import 'package:html/src/token.dart';
// ignore: implementation_imports
import 'package:html/src/tokenizer.dart';
// ignore: implementation_imports
import 'package:html/src/treebuilder.dart' show TreeBuilder;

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
///    markup survive;
///  * every start tag keeps at most `maxAttributesPerTag` attributes (the
///    first ones in document order), and formatting start tags keep only
///    `formattingAttributes`, because the parser copies a formatting
///    element's whole attribute map each time it reconstructs it.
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

/// Most attributes any start tag keeps (first ones in document order).
const maxAttributesPerTag = 32;

/// The only attributes a formatting start tag keeps. Extractors read
/// itemprop/content/itemscope/itemtype from microdata on `<b>` etc., and
/// `href` from `<a itemprop="availability" href="schema.org/InStock">`, and
/// `value` is read by the extractor too. `color`, `face` and `size` are what
/// let a `<font>` break out of foreign content (SVG/MathML), so they must
/// survive for the parser to behave as it does on the unguarded page.
const formattingAttributes = {
  'itemprop', 'content', 'itemscope', 'itemtype', 'href', 'value', //
  'color', 'face', 'size', //
};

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
    if (_createsElement(token, tree) && ++_startTags > maxStartTags) {
      return _stop();
    }
    if (token is StartTagToken) _capAttributes(token);
    if (_neutralise && token is TagToken && _formatting.contains(token.name)) {
      token.name = 'span';
      token.selfClosing = false;
      if (token is StartTagToken) token.data.clear();
    }
    return true;
  }

  /// Start tags create elements, and so do `</br>` (becomes a `<br>`) and a
  /// `</p>` with no `p` in button scope (becomes an empty `<p>`).
  bool _createsElement(Token token, TreeBuilder tree) {
    if (token is StartTagToken) return true;
    if (token is! EndTagToken) return false;
    if (token.name == 'br') return true;
    if (token.name != 'p') return false;
    // The parser ignores </p> in select phases, so skip the scope walk there
    // (it is linear in the open stack and would run once per token).
    final phase = parser!.phase;
    if (phase is InSelectPhase || phase is InSelectInTablePhase) return false;
    try {
      return !tree.elementInScope('p', variant: 'button');
    } on StateError {
      return true; // the parser throws when the scope walk finds no root
    }
  }

  void _capAttributes(StartTagToken token) {
    final data = token.data;
    if (data.isEmpty) return;
    if (_formatting.contains(token.name)) {
      data.removeWhere((k, _) => !formattingAttributes.contains(k));
    }
    if (data.length > maxAttributesPerTag) {
      final drop = data.keys.skip(maxAttributesPerTag).toList();
      drop.forEach(data.remove);
    }
  }
}
