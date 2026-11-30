import 'package:characters/characters.dart';

import 'notice_text.dart';

/// Longest short title (SPEC 6), in user-perceived characters.
const shortTitleMax = 30;

/// "Jazz night, Mary Brown's Ctr" -> "Jazz night": the title up to the first
/// comma, at most [shortTitleMax] characters (SPEC 6). Control and bidi
/// characters are removed: the result goes into notification text.
String shortTitle(String rawTitle) {
  final title = NoticeText.clean(rawTitle);
  final comma = title.indexOf(',');
  final head = (comma > 0 ? title.substring(0, comma) : title).trim();
  return head.characters.take(shortTitleMax).toString().trim();
}
