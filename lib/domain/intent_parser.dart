import 'package:characters/characters.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

import 'models/enums.dart';
import 'link_rules.dart';
import 'notice_text.dart';
import 'rule_text.dart';
import 'price_text.dart';
import 'title_rules.dart';
import 'models/watch_card.dart';

/// What Tier 0 understood: [card] plus the fields it could not fill.
class IntentParse {
  const IntentParse(
    this.card,
    this.unresolved, {
    this.currencyNamed = false,
    this.kindByKeyword = false,
  });

  final WatchCard card;

  /// Fields that are blank after parsing (the model may be asked for some).
  final Set<CardField> unresolved;

  /// True when the request itself named a currency (symbol or word).
  final bool currencyNamed;

  /// True when a word in the request chose the alert kind (a target, "go
  /// on sale", "cheaper"); false when Tier 0 only fell back to a default
  /// (tickets with no such word). The model may change only a default.
  final bool kindByKeyword;
}

/// Tier 0 of the cascade (ADR-0001, SPEC 5): a deterministic parser for the
/// free-text request. Pure Dart, no model, never throws.
///
/// Every pattern is linear (no nested or ambiguous quantifiers) and the text
/// is cut to [maxLength] first, so a hostile request cannot stall it.
/// The request text is read and dropped: only the structured card leaves.
abstract final class IntentParser {
  static const maxLength = 300;
  static const _maxInput = 2000;
  static const _maxTitle = 80;

  /// NFKC, bidi and control characters removed, whitespace collapsed, cut to
  /// [maxLength] characters. Never throws.
  static String normalize(String text) {
    try {
      final head = String.fromCharCodes(text.runes.take(_maxInput));
      final folded = unorm.nfkc(head);
      final out = StringBuffer();
      var space = false;
      var marks = 0;
      for (final c in folded.runes) {
        if (c == 0x20 ||
            c == 0x09 ||
            c == 0x0A ||
            c == 0x0D ||
            c == 0xA0 ||
            c == 0x2028 ||
            c == 0x2029 ||
            RuleText.isSpaceSeparator(c)) {
          space = true;
          continue;
        }
        // Also what firestore.rules cleanText refuses (see RuleText).
        if (strippedRune(c) || RuleText.refusedRune(c)) continue;
        if (RuleText.isMark(c)) {
          // The rule refuses 3 marks in a row: keep at most 2.
          if (++marks > 2) continue;
        } else {
          marks = 0;
        }
        if (space && out.isNotEmpty) out.write(' ');
        space = false;
        out.writeCharCode(c);
      }
      return String.fromCharCodes(out.toString().runes.take(maxLength));
    } on Object {
      return '';
    }
  }

  /// Control, bidi, soft-hyphen and tag characters (see
  /// [NoticeText.strippedRune], the one definition).
  static bool strippedRune(int c) => NoticeText.strippedRune(c);

  /// Parses [request]; [link] (the Link field) wins over a link in the text.
  static IntentParse parse(String request, {String? link}) {
    try {
      return _parse(request, link);
    } on Object {
      return const IntentParse(WatchCard(), {
        CardField.type,
        CardField.title,
        CardField.link,
        CardField.conditionKind,
      });
    }
  }

  /// A number, with `.`/`,` group separators, or a space (normalize() already
  /// turns NBSP and narrow NBSP into one) before exactly 3 digits when that
  /// group ends the number: next comes another space group, a decimal part or
  /// other punctuation, a currency symbol or word, "or less", or the end.
  /// So "1 299 $" is 1299 but "$10 500 sheets" is 10 and "$800 256gb" is 800.
  /// A space-grouped number followed by another number ("1 500 2 tickets")
  /// is ambiguous and gives no target (B57).
  /// A glued suffix ("2k", "256gb") is part of the match so it is not cut
  /// off; [_toValue] reads k and rejects the rest.
  static const _numEnd =
      r'(?= \d{3}(?!\d)|[^\w ]|$| ?(?:[$€£]|(?:dollars|bucks|cad|usd|eur|gbp|euros?)\b|'
      r'(?:or|and) (?:less|under|below|lower|cheaper|fewer)))';
  static const _num =
      r'((?:\d{1,3}(?:[.,]\d{3}|[ ]\d{3}(?!\d)'
      '$_numEnd'
      r')+(?:[.,]\d{1,2})?(?!\d)'
      r'|\d{1,3} \d{3} (?=\d)' // B57: ambiguous group, read as no target
      r'|\d{1,6}(?:[.,]\d{1,2})?(?!\d))'
      r'(?:k\b|(?!(?:dollars|bucks|cad|usd|eur|gbp|euros?)\b)[a-z]+)?)';
  static const _cur = r'(?:(?:ca|us|c|a)?\$|€|£)';
  static const _curWord = r'(?: ?(?:dollars|bucks|cad|usd|eur|gbp|euros?))';

  /// "under 5", "below $5", "<= 5": the number may stand alone.
  static final _strong = RegExp(
    r'(?:\b(?:under|undr|below|beneath|less than|lower than|cheaper than|'
    r'no more than)\b|<=?)(?: of)? ?'
    '($_cur)? ?$_num',
  );

  /// "max", "up to": a price only when a currency marker comes with it, so
  /// "Pro Max 256GB" and "up to 4 tickets" are not targets.
  static final _weak = RegExp(
    r'\b(?:at most|up to|maximum|max|hits?|reaches|(?:drops|falls|goes) to)\b(?: of)? ?'
    '(?:($_cur) ?$_num|$_num(?=$_curWord\\b| ?[\$€£]))',
  );
  // B81: the match must not start inside a token ("ps5 400", "RTX 4070 500").
  static final _orLess = RegExp(
    r'(?<![\w.,])'
    '$_cur? ?$_num'
    r' ?(?:dollars|bucks|cad|usd|eur|gbp|euros?|[$€£])? ?(?:or|and) '
    r'(?:less|under|below|lower|cheaper|fewer)',
  );

  /// The first target phrase; one with a currency marker wins.
  static ({String digits, bool marked})? _money(String t) {
    ({String digits, bool marked})? first;
    final all = [..._strong.allMatches(t), ..._weak.allMatches(t)]
      ..sort((a, b) => a.start.compareTo(b.start));
    for (final m in all) {
      final digits = m.group(2) ?? (m.groupCount >= 3 ? m.group(3) : null);
      if (digits == null) continue;
      final marked = (m.group(1) ?? '').isNotEmpty;
      if (marked) return (digits: digits, marked: true);
      first ??= (digits: digits, marked: false);
    }
    if (first != null) return first;
    final m = _orLess.firstMatch(t);
    final d = m?.group(1);
    return d == null ? null : (digits: d, marked: false);
  }

  static final _stockCue = RegExp(
    r'back in stock|in stock|restock|available again|sold out|out of stock|'
    r'\bstok\b',
  );
  static final _comesBack = RegExp(r'comes? back');
  static final _pageCue = RegExp(
    r'page changes|site changes|content changes|any change|changes\b|updat(?:e|es|ed)\b|'
    r'new post|\bposts?\b|(?:is|was|gets|been) posted|posted (?:on|about|when|if)|announce|new article|'
    r'new episode|blog|\bnew\b.{0,30}\b(?:listings?|ads)\b',
  );
  static final _ticketCue = RegExp(
    r'tickets?|concerts?|\bgigs?\b|festivals?|\bevents?\b|\btours?\b',
  );
  // Words that clearly mean tickets, including a singular "event". A bare
  // plural "events" is not one of them, so "tell me when the city events page
  // updates" stays a page watch.
  static final _ticketStrong = RegExp(
    r'tickets?|concerts?|\bgigs?\b|festivals?|\bevent\b|\btours?\b',
  );
  // "What is happening" requests about events: the user wants to hear when
  // new events are listed, so they watch an events page (owner, B87).
  static final _eventListing = RegExp(
    r"\bevents?\b.{0,40}(?:going on|happening|this week|tonight|near|around)|"
    r"(?:going on|happening|things to do|upcoming)\b.{0,40}\bevents?\b|"
    r"\bnew events?\b|things to do\b|"
    // "what's on" alone, or followed by a place or time; never "what's on
    // sale" or "what's on Netflix".
    r"what'?s on\s+(?:in|at|around|downtown|this|tonight|near)\b|"
    r"what'?s on\W*$",
  );
  static final _priceCue = RegExp(
    r'price|cheaper|drop|deal|discount|less than|under|below|at most|cost|'
    r'\bsale\b|lower|\$|€|£',
  );
  static final _dealWords = RegExp(r'price|cheaper|drop|deal|discount|lower');
  static final _onSale = RegExp(r'on sale|go on sale|goes on sale|released');

  static IntentParse _parse(String request, String? linkParam) {
    final text = normalize(request);
    final t = text.toLowerCase();
    final link = _link(linkParam, text);

    // Type: the most specific cue first.
    final money = _money(t);
    final host = _host(link);
    WatchType? type;
    var listing = false;
    if (_stockCue.hasMatch(t) ||
        (_comesBack.hasMatch(t) && money == null && !_dealWords.hasMatch(t))) {
      type = WatchType.stock;
    } else if (_pageCue.hasMatch(t) &&
        money == null &&
        !_dealWords.hasMatch(t) &&
        !_ticketStrong.hasMatch(t)) {
      type = WatchType.page;
    } else if (_eventListing.hasMatch(t) &&
        money == null &&
        !_dealWords.hasMatch(t) &&
        !_ticketStrong.hasMatch(t)) {
      type = WatchType.page;
      listing = true;
    } else if (_ticketStrong.hasMatch(t) ||
        (_ticketCue.hasMatch(t) && money == null && !_dealWords.hasMatch(t)) ||
        host.contains('ticketmaster') ||
        host.contains('eventbrite')) {
      type = WatchType.tickets;
    } else if (money != null || _priceCue.hasMatch(t)) {
      type = WatchType.price;
    }

    // Target and currency (only price and tickets have one).
    double? threshold;
    var asked = false;
    if (type == null || type == WatchType.price || type == WatchType.tickets) {
      final m = money;
      if (m != null) {
        asked = true;
        threshold = _toValue(m.digits);
        type ??= WatchType.price;
      }
    }

    ConditionKind? kind;
    // Only tickets have a default kind the model may change (option (c)).
    final kindByKeyword =
        type != WatchType.tickets ||
        asked ||
        _onSale.hasMatch(t) ||
        _dealWords.hasMatch(t);
    switch (type) {
      case WatchType.price:
        kind = asked ? ConditionKind.belowTarget : ConditionKind.goodDeal;
      case WatchType.tickets:
        kind = asked
            ? ConditionKind.belowTarget
            : _onSale.hasMatch(t)
            ? ConditionKind.onSale
            : _dealWords.hasMatch(t)
            ? ConditionKind.goodDeal
            : ConditionKind.onSale;
      case WatchType.stock:
        kind = ConditionKind.backInStock;
      case WatchType.page:
        kind = ConditionKind.pageChange;
      case null:
        kind = null;
    }

    final title = listing
        ? _eventsTitle(text)
        // A page watch is named after what to look for on the page ("posts
        // about exam hours"): the change filter uses the name as the goal.
        : (type == WatchType.page ? _topicTitle(text) : null) ??
              _slugTitle(link) ??
              _requestTitle(text) ??
              _hostTitle(host);
    final card = WatchCard(
      type: type,
      title: title,
      link: link,
      conditionKind: kind,
      threshold: kind == ConditionKind.belowTarget ? threshold : null,
      currency: _currency(t),
    );
    return IntentParse(
      card,
      {
        for (final f in CardField.values)
          if (card.isBlank(f) &&
              (f != CardField.threshold ||
                  card.conditionKind == ConditionKind.belowTarget))
            f,
      },
      currencyNamed: _currencyNamed(t),
      kindByKeyword: kindByKeyword,
    );
  }

  /// A shop's product page: /product/, /products/, /dp/ (Amazon), /ip/
  /// (Walmart), /p/ or /site/.../SKU.p (Best Buy US), or a numeric
  /// product .aspx page (Best Buy Canada).
  static final _productPath = RegExp(
    r'/(?:products?|dp|gp/product|ip|p)/|/\d{5,}\.(?:aspx|p)\b|\.p\?skuId=',
  );

  /// The last resort when nothing typed the card: a shop product link
  /// ("Pixel 11" + store.google.com/ca/product/pixel_11) makes a price
  /// watch with a good-deal alert. Used when no model is ready or it ran out
  /// of time (owner bug 2026-12-07); the model is asked first, so the eval
  /// requests still measure it.
  static WatchCard productFallback(WatchCard card) =>
      card.type == null && _productPage(card.link)
      ? card.copyWith(
          type: () => WatchType.price,
          conditionKind: () => ConditionKind.goodDeal,
          threshold: () => null,
        )
      : card;

  static bool _productPage(String? link) {
    final uri = link == null ? null : Uri.tryParse(link);
    if (uri == null || !uri.hasAuthority) return false;
    return _productPath.hasMatch(
      uri.path.toLowerCase() + (uri.hasQuery ? '?${uri.query}' : ''),
    );
  }

  static double? _toValue(String digits) {
    var d = digits;
    if (d.endsWith(' ')) return null; // B57: ambiguous trailing group
    var scale = 1;
    if (RegExp(r'[a-z]').hasMatch(d)) {
      // Only a lone "k" is a multiplier; any other letter means no target.
      if (!d.endsWith('k') || RegExp(r'[a-z]').allMatches(d).length != 1) {
        return null;
      }
      d = d.substring(0, d.length - 1);
      scale = 1000;
    }
    final base = PriceText.parseAmount(d);
    final v = base == null ? null : base * scale;
    return v != null && v > 0 && v < 100000 ? v : null;
  }

  static bool _currencyNamed(String t) =>
      t.contains('usd') ||
      t.contains('us\$') ||
      t.contains('us dollar') ||
      t.contains('€') ||
      t.contains('£') ||
      t.contains('gbp') ||
      RegExp(r'\beuros?\b|\beur\b|\bcad\b').hasMatch(t);

  static String _currency(String t) {
    if (t.contains('usd') || t.contains('us\$') || t.contains('us dollar')) {
      return 'USD';
    }
    if (t.contains('€') || RegExp(r'\beuros?\b|\beur\b').hasMatch(t)) {
      return 'EUR';
    }
    if (t.contains('£') || t.contains('gbp')) return 'GBP';
    return 'CAD';
  }

  static String? _link(String? param, String text) {
    var raw = param == null ? null : _clip(unorm.nfkc(param)).trim();
    if (raw == null || raw.isEmpty) {
      // With or without "https://" or "www." (D56).
      final m = LinkRules.findInText(text);
      if (m == null) return null;
      raw = LinkRules.withScheme(m);
    } else {
      raw = LinkRules.withScheme(raw);
    }
    if (raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    // Uri lowercases the scheme and host.
    return uri != null && uri.hasScheme && uri.hasAuthority
        ? uri.toString()
        : raw;
  }

  static String _clip(String s) =>
      s.length <= 2048 ? s : String.fromCharCodes(s.runes.take(2048));

  static String _host(String? link) {
    final uri = link == null ? null : Uri.tryParse(link);
    final host = (uri != null && uri.hasAuthority ? uri.host : '')
        .toLowerCase();
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  static String? _hostTitle(String host) => host.isEmpty ? null : host;

  /// "sony-wh1000xm5-headphones/17110555.aspx" -> "Sony WH1000XM5 Headphones".
  static String? _slugTitle(String? link) {
    final uri = link == null ? null : Uri.tryParse(link);
    if (uri == null) return null;
    for (final seg in uri.pathSegments.reversed) {
      final name = seg.replaceFirst(RegExp(r'\.[A-Za-z0-9]{2,5}$'), '');
      final words = <String>[];
      for (final raw in name.split(RegExp(r'[-_+ ]'))) {
        final w = raw.trim();
        if (w.isEmpty) continue;
        if (RegExp(r'^\d{6,}$').hasMatch(w)) continue;
        if (w.length >= 20) continue;
        words.add(_caseWord(w));
      }
      final joined = words.join(' ');
      if (RegExp(r'[A-Za-z]{3}').hasMatch(joined)) return _cut(joined);
    }
    return null;
  }

  static String _caseWord(String w) {
    if (RegExp(r'\d').hasMatch(w)) return w.toUpperCase();
    return w[0].toUpperCase() + w.substring(1).toLowerCase();
  }

  static const _filler = {
    'please',
    'tell',
    'me',
    'let',
    'know',
    'notify',
    'alert',
    'ping',
    'when',
    'if',
    'about',
    'watch',
    'keep',
    'an',
    'eye',
    'on',
    'i',
    'want',
    'need',
    'is',
    'there',
    'a',
    'the',
    'these',
    'this',
    'those',
    'that',
    'my',
    'any',
    'it',
    'warn',
    'whether',
    'for',
    'of',
  };
  static const _stop = {
    'drop',
    'drops',
    'goes',
    'go',
    'is',
    'are',
    'gets',
    'get',
    'under',
    'below',
    'at',
    'falls',
    'fall',
    'back',
    'on',
    'becomes',
    'changes',
    'has',
    'have',
    'comes',
    'come',
    'or',
    'if',
    'when',
    'costs',
    'cost',
    'to',
    'in',
    'hits',
    'reaches',
    'cheaper',
    'less',
    'new',
    'price',
    'will',
    'available',
    'sold',
    'out',
    'restocked',
    'updated',
    'posts',
    'posted',
    'and',
    'be',
  };

  /// Anything but a letter, digit, mark or apostrophe ends a title word, so
  /// "Pokémon" and non-Latin scripts stay whole (B72).
  static final _titleBreak = RegExp(r"[^\p{L}\p{M}\p{N}']+", unicode: true);

  static final _listingLead = RegExp(
    r"^.*?(?:events?\s+(?:going on|happening)|going on|happening|"
    r"what'?s on|things to do|upcoming events?|new events?)\s*"
    r"(?:(?:in|at|on|for|during|around|near)\s+)*(?:the\s+)?",
    caseSensitive: false,
  );

  /// "Events: Christmas eve at St. John's, NL downtown" for a request that
  /// asks what is going on (B87), from the request only (D15).
  static String _eventsTitle(String text) {
    // At most six plain words: no emails, numbers or other personal detail
    // from the request reaches the synced title.
    final rest = text
        .replaceAll(LinkRules.textLinks, ' ')
        .replaceFirst(_listingLead, '')
        .split(RegExp(r'\s+'))
        .where((w) => !w.contains('@'))
        .expand((w) => w.split(_titleBreak))
        .where((w) => w.isNotEmpty && !w.contains(RegExp(r'\d')))
        .take(6)
        .join(' ');
    return rest.isEmpty ? 'Events' : _cut('Events: $rest');
  }

  /// "posts about exam hours", "new mac mini listings", "mentions of the
  /// Hozier concert": the topic a page watch waits for (change filter).
  static final _topic = RegExp(
    r"\b(?:about|mentions? of|mentioning|regarding|on the topic of)\s+"
    r"((?:the\s+)?[\p{L}\p{N}][\p{L}\p{N}'\- ]{1,40}?)"
    r"(?=\s+(?:on|at|in|from|to|is|are|gets?|appears?|comes?)\b|\s*[.,!?;:]|\s*$)|"
    r"\bnew\s+([\p{L}\p{N}][\p{L}\p{N}'\- ]{1,30}?)\s+"
    r"(?:posts?|listings?|ads?|articles?|announcements?)\b",
    unicode: true,
    caseSensitive: false,
  );

  static String? _topicTitle(String text) {
    final m = _topic.firstMatch(
      text.replaceAll(LinkRules.textLinks, ' ').replaceAll(_ws, ' ').trim(),
    );
    final t = (m?.group(1) ?? m?.group(2))?.trim();
    if (t == null || t.isEmpty) return null;
    final words = t.split(' ').where((w) => w.isNotEmpty).take(6).join(' ');
    if (words.toLowerCase() == 'the' || RegExp(r'@').hasMatch(words)) {
      return null;
    }
    final s = words.characters;
    return _cut(s.first.toUpperCase() + s.skip(1).toString());
  }

  static final _ws = RegExp(r'\s+');

  /// A short noun phrase from the request, never from a page (D15).
  static String? _requestTitle(String text) {
    final words = text
        .toLowerCase()
        .replaceAll(LinkRules.textLinks, ' ')
        .split(_titleBreak)
        .where((w) => w.isNotEmpty)
        .toList();
    var i = 0;
    while (i < words.length && _filler.contains(words[i])) {
      i++;
    }
    final out = <String>[];
    for (; i < words.length && out.length < 5; i++) {
      if (_stop.contains(words[i])) break;
      out.add(words[i]);
    }
    if (out.isEmpty) return null;
    final s = out.join(' ').characters;
    return _cut(s.first.toUpperCase() + s.skip(1).toString());
  }

  /// At most [_maxTitle] characters and [TitleRules.maxUnits] UTF-16 units,
  /// cut on whole grapheme clusters so no surrogate pair is split.
  static String _cut(String s) {
    if (s.characters.length <= _maxTitle && s.length <= TitleRules.maxUnits) {
      return s;
    }
    var kept = s.characters.take(_maxTitle);
    while (kept.length > 1 && kept.string.length > TitleRules.maxUnits) {
      kept = kept.skipLast(1);
    }
    final cut = kept.toString();
    final space = cut.lastIndexOf(' ');
    return (space > 20 ? cut.substring(0, space) : cut).trim();
  }
}
