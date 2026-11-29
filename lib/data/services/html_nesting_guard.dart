/// Cuts HTML where its element nesting passes a depth limit, before the
/// real parser sees it. package:html takes time quadratic in nesting depth
/// and its selectors recurse, so 20k nested elements cost seconds or a stack
/// overflow (SEC-2).
///
/// One linear pass over the text. It follows the tokenizer rules that could
/// hide or fake a tag: comments (including `--!>`), bogus comments, quoted
/// attribute values, and raw-text elements. End tags close like the HTML
/// tree builder does: block and table elements stop at scope boundaries, any
/// other end tag stops at the first "special" element. Where it differs from
/// the parser it errs towards counting more depth, which only cuts earlier.
abstract final class HtmlNestingGuard {
  /// Returns [html], or the prefix before the start tag that takes nesting
  /// past [maxDepth].
  static String cut(
    String html, {
    int maxDepth = 256,
    int maxFormatting = 16,
    int maxStartTags = 20000,
    int maxSignatures = 32,
  }) {
    final n = html.length;
    final stack = <String>[];
    // For each stack entry: its formatting key if it counts towards the
    // formatting limit, else null.
    final keys = <String?>[];
    // Formatting elements the parser may rebuild: open ones, and ones popped
    // by an unrelated end tag (orphans). A marker element (cell, caption,
    // object, ...) starts a new level, as the parser's list of active
    // formatting elements does.
    final levels = <_Level>[_Level(-1, 0)];
    var formattingOpen = 0;
    // Whole-document backstop: formatting signatures seen, never counted
    // down, so mirroring errors cannot grow the parser's active list.
    final signatures = <String, int>{};
    var signatureTotal = 0;

    // Shortens the stack to [newLen]. Levels of popped markers are dropped
    // (their formatting elements are gone); formatting elements popped at
    // the surviving level stay counted as orphans.
    void shrink(int newLen) {
      final oldLen = stack.length;
      if (newLen >= oldLen) return;
      var lowest = oldLen;
      while (levels.length > 1 && levels.last.index >= newLen) {
        final dropped = levels.removeLast();
        formattingOpen = dropped.base;
        lowest = dropped.index;
      }
      for (var k = newLen; k < lowest; k++) {
        final key = keys[k];
        if (key != null) levels.last.orphans.add((stack[k], key));
      }
      stack.length = newLen;
      keys.length = newLen;
    }

    var startTags = 0;
    var i = 0;
    while (true) {
      final lt = html.indexOf('<', i);
      if (lt < 0 || lt + 1 >= n) return html;
      var p = lt + 1;
      final c = html.codeUnitAt(p);
      if (c == 0x21 && html.startsWith('--', p + 1)) {
        final a = html.indexOf('-->', p + 1);
        final b = html.indexOf('--!>', p + 1);
        if (a < 0 && b < 0) return html;
        if (b < 0 || (a >= 0 && a < b)) {
          i = a + 3;
        } else {
          i = b + 4;
        }
        continue;
      }
      if (c == 0x21 || c == 0x3F) {
        final e = html.indexOf('>', p);
        if (e < 0) return html;
        i = e + 1;
        continue;
      }
      final closing = c == 0x2F;
      if (closing) p++;
      if (p >= n || !_isAlpha(html.codeUnitAt(p))) {
        i = p;
        continue;
      }
      var j = p;
      while (j < n && !_endsName(html.codeUnitAt(j))) {
        j++;
      }
      final name = html.substring(p, j - p > 32 ? p + 32 : j).toLowerCase();
      final nameEnd = j;
      var selfClose = false;
      // Skip the attributes like the tokenizer: a leading "=" is part of a
      // name, and a quote opens a value only right after "name=".
      while (j < n) {
        final d = html.codeUnitAt(j);
        if (d == 0x3E) break;
        if (_isSpace(d) || d == 0x2F) {
          if (d == 0x2F && j + 1 < n && html.codeUnitAt(j + 1) == 0x3E) {
            selfClose = true;
          }
          j++;
          continue;
        }
        j++; // the first character of an attribute name, whatever it is
        while (j < n && !_endsAttrName(html.codeUnitAt(j))) {
          j++;
        }
        var k = j;
        while (k < n && _isSpace(html.codeUnitAt(k))) {
          k++;
        }
        if (k < n && html.codeUnitAt(k) == 0x3D) {
          k++;
          while (k < n && _isSpace(html.codeUnitAt(k))) {
            k++;
          }
          if (k >= n) return html;
          final q = html.codeUnitAt(k);
          if (q == 0x22 || q == 0x27) {
            final e = html.indexOf(html[k], k + 1);
            if (e < 0) return html;
            j = e + 1;
          } else {
            while (k < n &&
                !_isSpace(html.codeUnitAt(k)) &&
                html.codeUnitAt(k) != 0x3E) {
              k++;
            }
            j = k;
          }
        }
      }
      if (j >= n) return html;
      i = j + 1;

      if (closing) {
        if (_formatting.contains(name)) {
          final level = levels.last;
          if (stack.isNotEmpty && stack.last == name) {
            // Only the current node counts down: it is what a well-formed
            // page closes. Any other end tag never decrements.
            final key = keys.last;
            if (key != null) {
              level.keyCounts[key] = level.keyCounts[key]! - 1;
              formattingOpen--;
            }
            stack.removeLast();
            keys.removeLast();
            continue;
          }
          var onStack = false;
          for (var k = stack.length - 1; k > level.index; k--) {
            if (stack[k] == name) {
              onStack = true;
              break;
            }
          }
          var boundary = false;
          for (var k = stack.length - 1; k > level.index; k--) {
            if (_scopeStops.contains(stack[k])) {
              boundary = true;
              break;
            }
          }
          if (!onStack && !boundary) {
            // Popped earlier: the parser drops it from its list now.
            final at = level.orphans.lastIndexWhere((o) => o.$1 == name);
            if (at >= 0) {
              final key = level.orphans.removeAt(at).$2;
              level.keyCounts[key] = level.keyCounts[key]! - 1;
              formattingOpen--;
            }
          }
          if (!onStack) continue;
        }
        final to = _end(stack, name);
        if (to != null) shrink(to);
        continue;
      }
      // Whatever the parser does, the page never builds a bigger tree.
      if (++startTags > maxStartTags) return html.substring(0, lt);
      if (_formatting.contains(name) && name != 'a') {
        final sig = '$name|${html.substring(nameEnd, j).trim()}';
        final seen = signatures[sig] ?? 0;
        if (seen < 3) {
          signatures[sig] = seen + 1;
          if (++signatureTotal > maxSignatures) return html.substring(0, lt);
        }
      }
      if (_void.contains(name)) continue;
      final foreign = (selfClose || _raw.contains(name)) && _inForeign(stack);
      if (selfClose && foreign) continue;
      if (_raw.contains(name) && !foreign) {
        if (name == 'plaintext') return html;
        final close = RegExp(
          '</$name',
          caseSensitive: false,
        ).allMatches(html, i).firstOrNull;
        if (close == null) return html;
        i = close.start;
        continue;
      }
      final closes = _autoClose[name];
      if (closes != null) {
        var to = stack.length;
        while (to > 0 && closes.contains(stack[to - 1])) {
          to--;
        }
        shrink(to);
      }
      if (_markers.contains(name)) {
        levels.add(_Level(stack.length, formattingOpen));
      }
      String? key;
      if (_formatting.contains(name)) {
        // At most three identical elements are tracked per level, like the
        // parser's list; the rest are not counted.
        final k = '$name|${html.substring(nameEnd, j).trim()}';
        final level = levels.last;
        final seen = level.keyCounts[k] ?? 0;
        if (seen < 3) {
          level.keyCounts[k] = seen + 1;
          key = k;
          if (++formattingOpen > maxFormatting) return html.substring(0, lt);
        }
      }
      stack.add(name);
      keys.add(key);
      if (stack.length > maxDepth) return html.substring(0, lt);
    }
  }

  static bool _isAlpha(int c) =>
      (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);
  static bool _isSpace(int c) =>
      c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0C || c == 0x0D;
  static bool _endsAttrName(int c) => _endsName(c) || c == 0x3D;
  static bool _endsName(int c) => _isSpace(c) || c == 0x2F || c == 0x3E;

  static const _markers = {
    'td', 'th', 'caption', 'object', 'marquee', 'applet', 'template', //
  };

  static bool _inForeign(List<String> stack) =>
      stack.contains('svg') || stack.contains('math');

  /// The stack length after the end tag [name], or null if it is ignored.
  static int? _end(List<String> stack, String name) {
    final tableLike = _tableEnd.contains(name);
    if (tableLike || _scoped.contains(name)) {
      final stops = tableLike
          ? _tableStops
          : name == 'li'
          ? _listStops
          : name == 'p'
          ? _buttonStops
          : _scopeStops;
      for (var k = stack.length - 1; k >= 0; k--) {
        if (stack[k] == name) return k;
        if (stops.contains(stack[k])) return null;
      }
      return null;
    }
    // Any other end tag: stops at the first special element.
    for (var k = stack.length - 1; k >= 0; k--) {
      if (stack[k] == name) return k;
      if (_special.contains(stack[k])) return null;
    }
    return null;
  }

  static const _formatting = {
    'a', 'b', 'big', 'code', 'em', 'font', 'i', 'nobr', 's', 'small',
    'strike', 'strong', 'tt', 'u', //
  };

  static const _void = {
    'area', 'base', 'basefont', 'bgsound', 'br', 'col', 'embed', 'frame',
    'hr', 'img', 'input', 'keygen', 'link', 'meta', 'param', 'source',
    'track', 'wbr', //
  };

  // noscript is parsed as normal markup (scripting is off), so not raw.
  static const _raw = {
    'script', 'style', 'textarea', 'title', 'xmp', 'iframe', 'noembed',
    'noframes', 'plaintext', //
  };

  static const _autoClose = {
    'li': ['li'],
    'dt': ['dt', 'dd'],
    'dd': ['dt', 'dd'],
    'p': ['p'],
    'option': ['option'],
    'optgroup': ['optgroup', 'option'],
    'tr': ['td', 'th', 'tr'],
    'td': ['td', 'th'],
    'th': ['td', 'th'],
    'thead': ['td', 'th', 'tr', 'thead', 'tbody', 'tfoot'],
    'tbody': ['td', 'th', 'tr', 'thead', 'tbody', 'tfoot'],
    'tfoot': ['td', 'th', 'tr', 'thead', 'tbody', 'tfoot'],
  };

  static const _tableEnd = {
    'table', 'tbody', 'thead', 'tfoot', 'tr', 'td', 'th', 'caption',
    'colgroup', //
  };
  static const _tableStops = {'html', 'template', 'table'};
  static const _listStops = {
    'applet', 'caption', 'html', 'table', 'td', 'th', 'marquee', 'object',
    'template', 'svg', 'math', 'mi', 'mo', 'mn', 'ms', 'mtext',
    'annotation-xml', 'foreignobject', 'desc', 'title', 'ol', 'ul', //
  };
  static const _buttonStops = {
    'applet', 'caption', 'html', 'table', 'td', 'th', 'marquee', 'object',
    'template', 'svg', 'math', 'mi', 'mo', 'mn', 'ms', 'mtext',
    'annotation-xml', 'foreignobject', 'desc', 'title', 'button', //
  };
  static const _scopeStops = {
    'applet', 'caption', 'html', 'table', 'td', 'th', 'marquee', 'object',
    'template', 'svg', 'math', 'mi', 'mo', 'mn', 'ms', 'mtext',
    'annotation-xml', 'foreignobject', 'desc', 'title', //
  };

  static const _scoped = {
    'address', 'article', 'aside', 'blockquote', 'button', 'center',
    'details', 'dialog', 'dir', 'div', 'dl', 'fieldset', 'figcaption',
    'figure', 'footer', 'header', 'hgroup', 'listing', 'main', 'menu', 'nav',
    'ol', 'pre', 'search', 'section', 'summary', 'ul', 'p', 'li', 'dd', 'dt',
    'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'form', 'select', 'option',
    'optgroup', 'template', 'body', 'html', //
  };

  static const _special = {
    'address', 'applet', 'area', 'article', 'aside', 'base', 'basefont',
    'bgsound', 'blockquote', 'body', 'br', 'button', 'caption', 'center',
    'col', 'colgroup', 'dd', 'details', 'dir', 'div', 'dl', 'dt', 'embed',
    'fieldset', 'figcaption', 'figure', 'footer', 'form', 'frame',
    'frameset', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'head', 'header',
    'hgroup', 'hr', 'html', 'iframe', 'img', 'input', 'keygen', 'li', 'link',
    'listing', 'main', 'marquee', 'menu', 'meta', 'nav', 'noembed',
    'noframes', 'noscript', 'object', 'ol', 'p', 'param', 'plaintext', 'pre',
    'script', 'search', 'section', 'select', 'source', 'style', 'summary',
    'table', 'tbody', 'td', 'template', 'textarea', 'tfoot', 'th', 'thead',
    'title', 'tr', 'track', 'ul', 'wbr', 'xmp', 'svg', 'math', 'mi', 'mo',
    'mn', 'ms', 'mtext', 'annotation-xml', 'foreignobject', 'desc', //
  };
}

/// One marker level of the formatting bookkeeping in [HtmlNestingGuard.cut].
class _Level {
  _Level(this.index, this.base);

  /// Stack index of the marker element (-1 for the page itself).
  final int index;

  /// Formatting total when the level opened; restored when it closes.
  final int base;

  /// Tracked elements per (name, attributes) key, at most 3 each.
  final Map<String, int> keyCounts = {};

  /// Counted formatting elements popped by unrelated end tags: (name, key).
  final List<(String, String)> orphans = [];
}
