import 'intent_parser.dart';

/// Text that goes into a notification title or body.
abstract final class NoticeText {
  /// [raw] without control and bidi characters (the same set the T07 title
  /// rule rejects, [IntentParser.strippedRune]); tabs and line breaks become
  /// single spaces and the ends are trimmed.
  static String clean(String raw) {
    final out = StringBuffer();
    var space = false;
    for (final c in raw.runes) {
      if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0xA0) {
        space = true;
        continue;
      }
      if (IntentParser.strippedRune(c)) continue;
      if (space && out.isNotEmpty) out.write(' ');
      space = false;
      out.writeCharCode(c);
    }
    return out.toString();
  }
}
