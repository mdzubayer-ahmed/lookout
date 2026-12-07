import 'dart:convert';

import 'package:crypto/crypto.dart';

/// What the change filter decided about a page that changed.
class PageChange {
  const PageChange({required this.relevant, this.matched});

  /// The new text on the page is about the watch's goal (or there is no
  /// goal to filter by).
  final bool relevant;

  /// The goal word found in the new text, for the alert ("mac mini").
  final String? matched;
}

/// Optional feature 1, the change filter (owner go 2026-12-07): a page
/// watch alerts only when what is new on the page is about the watch's
/// goal, not on every change (ads, dates, counters). Pure Dart; runs on
/// the phone, and page text never leaves it (ADR-0003).
///
/// The goal is the watch's name ("Mac mini posts"), which the user sees and
/// can edit on the watch card. A goal made only of general words ("City
/// events page") gives no filter: every change alerts, as before.
abstract final class ChangeFilter {
  /// Fingerprints kept per watch.
  static const maxFingerprints = 2000;

  /// Words that say how to watch, not what to watch for.
  static const _general = {
    'a',
    'an',
    'the',
    'and',
    'or',
    'of',
    'for',
    'to',
    'in',
    'on',
    'at',
    'by',
    'with',
    'from',
    'about',
    'any',
    'all',
    'my',
    'me',
    'new',
    'news',
    'latest',
    'post',
    'posts',
    'posted',
    'page',
    'pages',
    'site',
    'website',
    'web',
    'blog',
    'update',
    'updates',
    'updated',
    'change',
    'changes',
    'changed',
    'watch',
    'when',
    'tell',
    'notify',
    'alert',
    'listing',
    'listings',
    'list',
    'event',
    'events',
    'home',
    'www',
    'com',
    'ca',
    'org',
    'net',
    'html',
    'htm',
    'php',
    'aspx',
    'index',
    'article',
    'articles',
    'item',
    'items',
    'is',
    'are',
    'there',
    'some',
    'one',
    'it',
    'this',
    'that',
    'what',
    'whats',
    'city',
    'section',
    'main',
  };

  static final _word = RegExp(r"[\p{L}\p{N}]+", unicode: true);

  /// The words of [title] that name what the user waits for, folded
  /// (lower case, a plural "s" dropped).
  static Set<String> goalWords(String title) => {
    for (final m in _word.allMatches(title.toLowerCase()))
      if (!_general.contains(m.group(0)!) && _keeps(m.group(0)!))
        _fold(m.group(0)!),
  };

  static bool _keeps(String w) => w.length >= 3 || RegExp(r'\d').hasMatch(w);

  static String _fold(String w) =>
      w.length > 3 && w.endsWith('s') && !w.endsWith('ss')
      ? w.substring(0, w.length - 1)
      : w;

  /// A short fingerprint of one block of page text.
  static String fingerprint(String block) => sha256
      .convert(utf8.encode(block.toLowerCase()))
      .toString()
      .substring(0, 16);

  /// The blocks of [blocks] whose fingerprint is not in [before].
  static List<String> newBlocks(List<String> blocks, Set<String> before) => [
    for (final b in blocks)
      if (!before.contains(fingerprint(b))) b,
  ];

  /// Decides whether [added] (the new blocks) is about the goal in [title].
  /// With no goal words every change is relevant.
  static PageChange judge(String title, List<String> added, {String? link}) {
    // Words the link already names describe the whole page ("kijiji.ca/
    // .../mac-mini"): every post there is about them, so they do not filter.
    final named = link == null ? const <String>{} : goalWords(link);
    final goal = goalWords(title).difference(named);
    if (goal.isEmpty) return const PageChange(relevant: true);
    for (final block in added) {
      final words = {
        for (final m in _word.allMatches(block.toLowerCase()))
          _fold(m.group(0)!),
      };
      // Every goal word must be in one new block ("mac mini" needs both),
      // or, for a goal of 3 or more words, all but one.
      final hits = goal.where(words.contains).toList();
      final needed = goal.length >= 3 ? goal.length - 1 : goal.length;
      if (hits.length >= needed) {
        // The title's own words, not the folded ones ("exam hours").
        final shown = [
          for (final m in _word.allMatches(title.toLowerCase()))
            if (hits.contains(_fold(m.group(0)!))) m.group(0)!,
        ];
        return PageChange(relevant: true, matched: shown.toSet().join(' '));
      }
    }
    return const PageChange(relevant: false);
  }
}
