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
  }) {
    final n = html.length;
    final stack = <String>[];
    // Open formatting elements by name. The parser re-opens these after an
    // unrelated end tag, so only their own end tag counts them down.
    final formatting = <String, int>{};
    var formattingOpen = 0;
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
        final open = formatting[name] ?? 0;
        final counts = open > 0 && _closesFormatting(stack, name);
        _end(stack, name);
        if (counts) {
          formatting[name] = open - 1;
          formattingOpen--;
        }
        continue;
      }
      // Whatever the parser does, the page never builds a bigger tree.
      if (++startTags > maxStartTags) return html.substring(0, lt);
      if (_formatting.contains(name)) {
        formatting[name] = (formatting[name] ?? 0) + 1;
        if (++formattingOpen > maxFormatting) return html.substring(0, lt);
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
        while (stack.isNotEmpty && closes.contains(stack.last)) {
          stack.removeLast();
        }
      }
      stack.add(name);
      if (stack.length > maxDepth) return html.substring(0, lt);
    }
  }

  static bool _isAlpha(int c) =>
      (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);
  static bool _isSpace(int c) =>
      c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0C || c == 0x0D;
  static bool _endsAttrName(int c) => _endsName(c) || c == 0x3D;
  static bool _endsName(int c) => _isSpace(c) || c == 0x2F || c == 0x3E;

  /// False when a marker (cell, caption, object, ...) sits above the nearest
  /// [name] on the stack: there the parser ignores `</name>` and keeps the
  /// element, so it must stay counted.
  static bool _closesFormatting(List<String> stack, String name) {
    for (var k = stack.length - 1; k >= 0; k--) {
      if (stack[k] == name) return true;
      if (_markers.contains(stack[k])) return false;
    }
    return true;
  }

  static const _markers = {
    'td', 'th', 'caption', 'object', 'marquee', 'applet', 'template', //
  };

  static bool _inForeign(List<String> stack) =>
      stack.contains('svg') || stack.contains('math');

  static void _end(List<String> stack, String name) {
    final tableLike = _tableEnd.contains(name);
    if (tableLike || _scoped.contains(name)) {
      final stops = tableLike ? _tableStops : _scopeStops;
      for (var k = stack.length - 1; k >= 0; k--) {
        if (stack[k] == name) {
          stack.length = k;
          return;
        }
        if (stops.contains(stack[k])) return;
      }
      return;
    }
    // Any other end tag: stops at the first special element.
    for (var k = stack.length - 1; k >= 0; k--) {
      if (stack[k] == name) {
        stack.length = k;
        return;
      }
      if (_special.contains(stack[k])) return;
    }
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
  static const _tableStops = {'html', 'template'};
  static const _scopeStops = {
    'applet', 'caption', 'html', 'table', 'td', 'th', 'marquee', 'object',
    'template', //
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
    'title', 'tr', 'track', 'ul', 'wbr', 'xmp', //
  };
}
