import 'package:characters/characters.dart';

import 'notice_text.dart';

/// Longest short title (SPEC 6), in user-perceived characters.
const shortTitleMax = 30;

/// A comma is a separator unless a digit sits on both sides ("9,090", "1,5 L").
final _separator = RegExp(r',(?!\d)|(?<!\d),');

/// "Jazz night, Mary Brown's Ctr" -> "Jazz night": the title up to the first
/// comma, at most [shortTitleMax] characters (SPEC 6). Control and bidi
/// characters are removed: the result goes into notification text.
String shortTitle(String rawTitle) {
  final title = NoticeText.clean(rawTitle);
  final comma = _separator.firstMatch(title)?.start ?? -1;
  final head = (comma > 0 ? title.substring(0, comma) : title).trim();
  return head.characters.take(shortTitleMax).toString().trim();
}
