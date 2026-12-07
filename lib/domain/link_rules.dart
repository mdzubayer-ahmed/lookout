/// Rules for the link of a watch (SPEC 4.7, security review). Pure Dart.
abstract final class LinkRules {
  static const maxLength = 2048;

  static final _hostChars = RegExp(r'^[a-z0-9.-]+$');
  // WHATWG: a host whose last label is a number is an IPv4 address.
  static final _numericLabel = RegExp(r'^(?:0x[0-9a-f]*|[0-9]+)$');

  static final _bareHost = RegExp(
    r'^[a-z0-9-]{1,63}(?:\.[a-z0-9-]{1,63})+(?:[/?#]|$)',
  );

  /// A link written in plain text: with a scheme, starting with www., or a
  /// bare host on a common top-level domain ("kijiji.ca/b-desktop/...",
  /// "costco.ca"). An e-mail address, a number ("3.5") or "St. John's" is
  /// not one (owner, D56 on #67).
  static final _inText = RegExp(
    r'''https?://[^\s<>"']{1,2048}|'''
    r'''(?<![\w@./-])www\.[^\s<>"']{1,2044}|'''
    r'''(?<![\w@./-])(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+'''
    r'''(?:ca|com|org|net|io|co|us|uk|info|app|shop|store|me|tv|events|'''
    r'''edu|gov|biz|ly|gg|ai)(?![\w-])(?:[/?#][^\s<>"']{0,2000})?''',
    caseSensitive: false,
  );

  /// Every link in a text, as [findInText] reads them (for removing links
  /// from a request before a title is made from it).
  static RegExp get textLinks => _inText;

  /// Sentence punctuation after a link ("here: costco.ca/p.").
  static final _tail = RegExp(r'[.,;:!?)\]}]+$');

  /// The first link in [text] as written, sentence punctuation cut off, or
  /// null. [withScheme] turns a bare one into an https link.
  static String? findInText(String text) {
    final m = _inText.firstMatch(text)?.group(0)?.replaceFirst(_tail, '');
    return m == null || m.isEmpty ? null : m;
  }

  /// [link] with "https://" put in front when it is a bare host such as
  /// "bestbuy.ca/en-ca/..." (the wireframe form). Anything else, including
  /// "http://", is returned unchanged so [problem] still judges it (B82).
  static String withScheme(String link) {
    final t = link.trim();
    return !t.contains('://') && _bareHost.hasMatch(t.toLowerCase())
        ? 'https://$t'
        : link;
  }

  /// True for characters a link must never contain: controls, spaces, bidi
  /// and zero-width marks.
  static bool badRune(int c) =>
      c <= 0x20 ||
      (c >= 0x7F && c <= 0x9F) ||
      c == 0x061C ||
      (c >= 0x200B && c <= 0x200F) ||
      (c >= 0x202A && c <= 0x202E) ||
      (c >= 0x2066 && c <= 0x2069);

  /// The link as it is stored (`uri.toString()`), or null when it is not an
  /// acceptable https link. [LinkRules.problem] says why.
  static String? normalize(String? link) =>
      problem(link) == null ? Uri.parse(link!.trim()).toString() : null;

  /// Null when [link] is acceptable; otherwise `blank`, `length`, `scheme`
  /// or `invalid`.
  static String? problem(String? link) {
    final value = link?.trim() ?? '';
    if (value.isEmpty) return 'blank';
    if (value.length > maxLength) return 'length';
    if (value.runes.any(badRune)) return 'invalid';
    final uri = Uri.tryParse(value);
    if (uri == null || !uri.hasScheme || uri.scheme != 'https') {
      return 'scheme';
    }
    if (uri.userInfo.isNotEmpty) return 'invalid';
    String host;
    try {
      host = Uri.decodeComponent(uri.host).toLowerCase();
    } on Object {
      return 'invalid';
    }
    if (host.isEmpty || !_hostChars.hasMatch(host)) return 'invalid';
    if (host.length > 253 ||
        host.split('.').any((l) => l.length > 63) ||
        !host.contains('.') ||
        host.startsWith('.') ||
        host.endsWith('.') ||
        host.contains('..') ||
        host == 'localhost' ||
        host.endsWith('.localhost') ||
        host.endsWith('.local') ||
        host.endsWith('.internal') ||
        _numericLabel.hasMatch(host.split('.').last)) {
      return 'invalid';
    }
    if (uri.hasPort && (uri.port < 1 || uri.port > 65535)) return 'invalid';
    // The stored form percent-encodes some characters and must fit the rules'
    // validUrl limit (size() <= 2048).
    if (uri.toString().length > maxLength) return 'length';
    return null;
  }

  /// The host of [link] for display, in ASCII (punycode for non-ASCII
  /// labels), without a leading "www.". Null when there is no host.
  static String? displayHost(String? link) {
    if ((link ?? '').trim().runes.any(badRune)) return null;
    final uri = Uri.tryParse(link?.trim() ?? '');
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return null;
    String decoded;
    try {
      decoded = Uri.decodeComponent(uri.host);
    } on Object {
      decoded = uri.host;
    }
    // Control or bidi characters (also percent-encoded) are never shown.
    if (decoded.runes.any(badRune)) return null;
    final host = [
      for (final label in decoded.toLowerCase().split('.')) _toAscii(label),
    ].join('.');
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  static String _toAscii(String label) {
    if (label.runes.every((c) => c < 0x80)) return label;
    return 'xn--${_punycode(label.runes.toList())}';
  }

  // RFC 3492 encoder.
  static String _punycode(List<int> input) {
    const base = 36, tMin = 1, tMax = 26, skew = 38, damp = 700;
    var n = 128, delta = 0, bias = 72;
    final out = StringBuffer();
    for (final c in input) {
      if (c < 0x80) out.writeCharCode(c);
    }
    final basic = out.length;
    var h = basic;
    if (basic > 0) out.write('-');
    String digit(int d) => String.fromCharCode(d < 26 ? 97 + d : 22 + d);
    int adapt(int d, int points, bool first) {
      d = first ? d ~/ damp : d ~/ 2;
      d += d ~/ points;
      var k = 0;
      while (d > ((base - tMin) * tMax) ~/ 2) {
        d ~/= base - tMin;
        k += base;
      }
      return k + ((base - tMin + 1) * d) ~/ (d + skew);
    }

    while (h < input.length) {
      var m = 0x7FFFFFFF;
      for (final c in input) {
        if (c >= n && c < m) m = c;
      }
      delta += (m - n) * (h + 1);
      n = m;
      for (final c in input) {
        if (c < n) delta++;
        if (c == n) {
          var q = delta;
          for (var k = base; ; k += base) {
            final t = k <= bias ? tMin : (k >= bias + tMax ? tMax : k - bias);
            if (q < t) break;
            out.write(digit(t + (q - t) % (base - t)));
            q = (q - t) ~/ (base - t);
          }
          out.write(digit(q));
          bias = adapt(delta, h + 1, h == basic);
          delta = 0;
          h++;
        }
      }
      delta++;
      n++;
    }
    return out.toString();
  }
}
