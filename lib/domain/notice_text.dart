/// Text that goes into a notification title or body.
abstract final class NoticeText {
  /// True for control, bidi, soft hyphen (U+00AD) and tag
  /// (U+E0000-E007F) characters. The one definition: the T07 title rule
  /// (`IntentParser.strippedRune`) calls it. It lives here because the
  /// background isolate must not import the request parser.
  static bool strippedRune(int c) =>
      c < 0x20 ||
      (c >= 0x7F && c <= 0x9F) ||
      c == 0x00AD ||
      c == 0x061C ||
      (c >= 0x200B && c <= 0x200F) ||
      (c >= 0x202A && c <= 0x202E) ||
      c == 0x2060 ||
      (c >= 0x2066 && c <= 0x2069) ||
      c == 0xFEFF ||
      (c >= 0xE0000 && c <= 0xE007F);

  /// [raw] without control and bidi characters; tabs, line breaks and U+2028/U+2029 become
  /// single spaces and the ends are trimmed.
  static String clean(String raw) {
    final out = StringBuffer();
    var space = false;
    for (final c in raw.runes) {
      if (c == 0x20 ||
          c == 0x09 ||
          c == 0x0A ||
          c == 0x0D ||
          c == 0xA0 ||
          c == 0x2028 ||
          c == 0x2029) {
        space = true;
        continue;
      }
      if (strippedRune(c)) continue;
      if (space && out.isNotEmpty) out.write(' ');
      space = false;
      out.writeCharCode(c);
    }
    return out.toString();
  }
}
