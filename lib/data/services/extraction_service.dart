import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:html/dom.dart';

import '../../domain/models/candidate.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/locator.dart';
import '../../domain/price_text.dart';
import 'html_nesting_guard.dart';

/// Candidates of one page, already checked against the visible text.
class PageAnalysis {
  const PageAnalysis(this.candidates);

  /// Numbered from 1. Every value is written in the page.
  final List<Candidate> candidates;
}

/// One re-reading of a saved locator.
class ReadAnalysis {
  const ReadAnalysis({
    this.found,
    this.valueInPage = false,
    this.hash,
    this.oneStructuredPrice = false,
    this.blocks = const [],
  });

  /// Page watches: the visible text of each block of the watched section,
  /// for the change filter. Stays on the phone.
  final List<String> blocks;

  /// The candidate the locator still points at, or null if it is gone.
  final Candidate? found;

  /// [found]'s value is written in the visible page text.
  final bool valueInPage;

  /// The page's product data holds exactly one distinct price. A saved
  /// product-data locator whose value is not written in the page is only
  /// trusted then: with several products, an index path can drift to
  /// another product.
  final bool oneStructuredPrice;

  /// Section hash for page watches.
  final String? hash;
}

/// Turns fetched page HTML into numbered candidate values (SPEC 4.2).
///
/// Order of trust: JSON-LD, microdata, meta tags, then currency text in the
/// visible page. The page is data only: nothing here reads it as an
/// instruction, and a model never sees it (ADR-0001). A pure function of its
/// input. Every walk is iterative with a depth cap, and every scan is
/// bounded, so a hostile page cannot overflow the stack or stall the run.
class ExtractionService {
  const ExtractionService();

  static const maxCandidates = 12;
  static const _maxContext = 60;
  static const _maxPath = 300;
  static const _maxDepth = 256;
  static const _maxNodeText = 4 * 1024;
  static const _maxScanned = 2 * 1024 * 1024;
  static const _maxTextCandidates = 300;
  static const _maxMicrodata = 20;
  static const _maxUpwalk = 50;
  static const _maxLdScripts = 20;
  static const _skipTags = {'script', 'style', 'noscript', 'template'};

  /// Pages bigger than this are analysed in a killable background isolate.
  static const isolateThreshold = 16 * 1024;

  /// Tag names allowed in a locator path; anything else is written as "x" so
  /// page-chosen names never reach a saved locator (SEC-7).
  static const _knownTags = {
    'a',
    'abbr',
    'address',
    'area',
    'article',
    'aside',
    'audio',
    'b',
    'base',
    'bdi',
    'bdo',
    'blockquote',
    'body',
    'br',
    'button',
    'canvas',
    'caption',
    'cite',
    'code',
    'col',
    'colgroup',
    'data',
    'datalist',
    'dd',
    'del',
    'details',
    'dfn',
    'dialog',
    'div',
    'dl',
    'dt',
    'em',
    'embed',
    'fieldset',
    'figcaption',
    'figure',
    'font',
    'footer',
    'form',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'head',
    'header',
    'hgroup',
    'hr',
    'html',
    'i',
    'iframe',
    'img',
    'input',
    'ins',
    'kbd',
    'label',
    'legend',
    'li',
    'link',
    'main',
    'map',
    'mark',
    'menu',
    'meta',
    'meter',
    'nav',
    'noscript',
    'object',
    'ol',
    'optgroup',
    'option',
    'output',
    'p',
    'param',
    'picture',
    'pre',
    'progress',
    'q',
    's',
    'samp',
    'script',
    'search',
    'section',
    'select',
    'slot',
    'small',
    'source',
    'span',
    'strong',
    'style',
    'sub',
    'summary',
    'sup',
    'svg',
    'table',
    'tbody',
    'td',
    'template',
    'textarea',
    'tfoot',
    'th',
    'thead',
    'time',
    'title',
    'tr',
    'track',
    'u',
    'ul',
    'var',
    'video',
    'wbr',
  };

  /// Elements whose text runs on into their neighbours: no space is put
  /// between them, so "$129<small>.99</small>" reads "$129.99" (B16).
  static const _inlineTags = {
    'a',
    'abbr',
    'b',
    'bdi',
    'bdo',
    'cite',
    'code',
    'data',
    'del',
    'dfn',
    'em',
    'font',
    'i',
    'ins',
    'kbd',
    'mark',
    'q',
    's',
    'samp',
    'small',
    'span',
    'strong',
    'sub',
    'sup',
    'time',
    'u',
    'var',
    'wbr',
  };

  static final RegExp _ws = RegExp(r'\s+');
  static final RegExp _invisible = RegExp(
    r'[\u202A-\u202E\u2066-\u2069\u200B-\u200F\u061C\u2060-\u2064\uFEFF'
    r'\u00AD\u180E\uFE00-\uFE0F\u115F\u1160\u3164\uFFA0\u{E0000}-\u{E007F}\u0000-\u0008\u000B\u000C'
    r'\u000E-\u001F\u007F]',
    unicode: true,
  );
  static final RegExp _currencyCode = RegExp(r'^[A-Za-z]{3}$');
  static final RegExp _segment = RegExp(r'^([a-z0-9]{1,12}):([0-9]{1,5})$');

  static const _maxParseDepth = 256;

  /// Parses [html]. The HTML parser takes time quadratic in nesting depth and
  /// its selectors recurse, so the page is first cut where nesting passes
  /// [_maxParseDepth] (see [HtmlNestingGuard]; SEC-2).
  static Document _parse(String html) =>
      HtmlNestingGuard.parse(html, maxDepth: _maxParseDepth);

  /// Candidates for [type], best source first, numbered from 1. Values are
  /// not yet checked against the page text: see [analyze].
  List<Candidate> extract(String html, WatchType type) =>
      _candidatesFrom(_parse(html), type);

  /// Parses [html] once and returns the candidates that are written in the
  /// visible page text, or in the shop's product data (B86). The text is
  /// scanned for prices a single time. Order: product data shown in the
  /// text, other text prices, product data the page only draws with
  /// JavaScript (`inPage` false), then savings and old prices.
  PageAnalysis analyze(String html, WatchType type) {
    final doc = _parse(html);
    if (type == WatchType.page) {
      return PageAnalysis(_candidatesFrom(doc, type));
    }
    final cents = PriceText.centsIn(_pageText(doc));
    return PageAnalysis(_candidatesFrom(doc, type, inText: cents));
  }

  /// [analyze], in a background isolate when the page is large. Only the
  /// html text and the type go in; plain candidates come out. Throws on
  /// timeout or failure: callers turn that into a typed failure.
  Future<PageAnalysis> analyzeAsync(
    String html,
    WatchType type, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (html.length <= isolateThreshold) {
      try {
        return analyze(html, type);
      } on Object {
        // Same typed failure the isolate path gives (package:html can fail an
        // internal assert in debug builds on odd markup).
        throw StateError('analysis failed');
      }
    }
    return runKillable(
      () => const ExtractionService().analyze(html, type),
      timeout,
    );
  }

  /// Runs [job] in a new isolate and returns its result. On timeout, error
  /// or early exit the isolate is killed at once and this throws
  /// ([TimeoutException] or [StateError]): runaway work never keeps a core.
  /// [job] may capture only sendable values (strings, enums, numbers).
  static Future<T> runKillable<T>(T Function() job, Duration timeout) async {
    final port = ReceivePort();
    final done = Completer<T>();
    port.listen((Object? m) {
      if (done.isCompleted) return;
      if (m is List && m.length == 2 && m[0] == _okTag) {
        done.complete(m[1] as T);
      } else {
        done.completeError(StateError('analysis failed'));
      }
    });
    Isolate? isolate;
    try {
      isolate = await Isolate.spawn<(SendPort, T Function())>(
        _entry<T>,
        (port.sendPort, job),
        onError: port.sendPort,
        onExit: port.sendPort,
      );
      return await done.future.timeout(timeout);
    } finally {
      isolate?.kill(priority: Isolate.immediate);
      port.close();
    }
  }

  static const _okTag = '__lookout_ok__';

  static void _entry<T>((SendPort, T Function()) args) {
    args.$1.send([_okTag, args.$2()]);
  }

  /// Parses [html] once and re-reads a saved locator; see [ReadAnalysis].
  ReadAnalysis analyzeRead(
    String html,
    WatchType type,
    SourceKind kind,
    Locator locator,
  ) {
    final doc = _parse(html);
    if (type == WatchType.page) {
      final root = _sectionRoot(doc, locator.path);
      return ReadAnalysis(
        hash: _sectionHashOf(doc, locator),
        blocks: root == null ? const [] : _blocksOf(root),
      );
    }
    final found = _rereadFrom(doc, kind, locator);
    final v = found?.value;
    var inPage = false;
    var one = false;
    if (v != null) {
      inPage = PriceText.centsIn(_pageText(doc)).contains(PriceText.toCents(v));
      // Meta tags are left out: a meta locator is never a hidden
      // product-data value (SourceKind.isStructured is JSON-LD and
      // microdata only).
      if (!inPage && kind.isStructured) {
        final prices = {
          for (final c in [..._jsonLd(doc), ..._microdata(doc)])
            if (c.value != null) PriceText.toCents(c.value!),
        };
        one = prices.length == 1;
      }
    }
    return ReadAnalysis(
      found: found,
      valueInPage: inPage,
      oneStructuredPrice: one,
    );
  }

  /// [analyzeRead], in a background isolate when the page is large.
  Future<ReadAnalysis> analyzeReadAsync(
    String html,
    WatchType type,
    SourceKind kind,
    Locator locator, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (html.length <= isolateThreshold) {
      try {
        return analyzeRead(html, type, kind, locator);
      } on Object {
        throw StateError('analysis failed');
      }
    }
    return runKillable(
      () => const ExtractionService().analyzeRead(html, type, kind, locator),
      timeout,
    );
  }

  /// With [inText] (the cents written in the visible text), values are
  /// checked against it and ordered as [analyze] says; without, every
  /// candidate is returned, product data first.
  List<Candidate> _candidatesFrom(
    Document doc,
    WatchType type, {
    Set<int>? inText,
  }) {
    if (type == WatchType.page) return _pageSections(doc);
    final structured = [..._jsonLd(doc), ..._microdata(doc), ..._meta(doc)];
    final (text, promo) = _visibleText(doc);
    bool shown(Candidate c) =>
        c.value == null || inText!.contains(PriceText.toCents(c.value!));
    final List<Candidate> found;
    if (inText == null) {
      found = [...structured, ...text, ...promo];
    } else {
      Iterable<Candidate> checked(List<Candidate> list) sync* {
        for (final c in list) {
          if (shown(c)) {
            yield c;
          } else if (type == WatchType.stock) {
            // The stock flag is still real; only the price is not on the page.
            yield c.withoutValue();
          }
        }
      }

      final textOk = checked(text).toList();
      found = [
        ...structured.where(shown),
        ...textOk.take(1),
        // Product data the page draws with JavaScript (SourceKind.isStructured).
        // Kept ahead of the remaining text so the candidate cap cannot drop
        // it. An AggregateOffer low price that is not written on the page is
        // a range end, not the product's price, so it is left out.
        for (final c in structured)
          if (!shown(c) && !c.locator.path.endsWith('/lowPrice'))
            c.copyWith(inPage: false),
        ...textOk.skip(1),
        ...checked(promo),
      ];
    }
    final seen = <String>{};
    final out = <Candidate>[];
    for (final c in found) {
      if (type == WatchType.stock && c.inStock == null) continue;
      if (type != WatchType.stock && c.value == null) continue;
      // Until currency is part of the watch, only CAD (or an unmarked "$")
      // can be compared with a CAD threshold (SEC-5).
      if (c.value != null && c.currency != 'CAD') continue;
      if (c.locator.path.length > _maxPath) continue;
      // One candidate per value: the best source wins. Stock candidates
      // without a value are told apart by their locator.
      final cents = c.value == null ? null : PriceText.toCents(c.value!);
      final key = cents != null
          ? 'v$cents'
          : 'l${c.locator.path}#${c.locator.index}';
      if (!seen.add(key)) continue;
      out.add(c.copyWith(number: out.length + 1));
      if (out.length == maxCandidates) break;
    }
    return out;
  }

  /// The visible text of the whole page, whitespace collapsed (scripts and
  /// styles removed). What [PriceText.appearsInPage] is checked against.
  String visibleText(String html) => _pageText(_parse(html));

  String _pageText(Document doc) {
    final root = doc.documentElement;
    return root == null ? '' : _visibleTextOf(root);
  }

  /// Finds the value a saved [locator] points at, or null if it is gone.
  Candidate? reread(String html, SourceKind kind, Locator locator) =>
      _rereadFrom(_parse(html), kind, locator);

  Candidate? _rereadFrom(Document doc, SourceKind kind, Locator locator) {
    final p = locator.path;
    final Candidate? c;
    switch (kind) {
      case SourceKind.jsonld:
        c = _rereadJsonLd(doc, locator);
      case SourceKind.microdata:
        c = p.startsWith('meta/')
            ? _meta(doc).where((c) => c.locator == locator).firstOrNull
            : _microdata(doc).where((c) => c.locator == locator).firstOrNull;
      case SourceKind.locator:
        c = _rereadText(doc, locator);
      case SourceKind.ticketmaster:
        c = null;
    }
    if (c != null && c.value != null && c.currency != 'CAD') return null;
    return c;
  }

  /// SHA-256 (64 hex chars) of the normalised visible text of the section a
  /// page watch's [locator] names, or null if the section is gone or empty.
  String? sectionHash(String html, Locator locator) =>
      _sectionHashOf(_parse(html), locator);

  String? _sectionHashOf(Document doc, Locator locator) {
    final root = _sectionRoot(doc, locator.path);
    if (root == null) return null;
    final text = _visibleTextOf(root);
    if (text.isEmpty) return null;
    return sha256.convert(utf8.encode(text)).toString();
  }

  // ---------- visible text ----------

  /// Removes bidi and control characters, then collapses whitespace.
  static String _collapse(String s) =>
      s.replaceAll(_invisible, '').replaceAll(_ws, ' ').trim();

  /// Visible text under [root], by an explicit stack (no recursion) and to
  /// at most [_maxDepth] levels. Block elements and <br> are separated by a
  /// space; inline elements run on into each other.
  static String _visibleTextOf(Node root) => _collapse(_visibleRaw(root, ' '));

  /// The visible text of each block element under [root] (paragraphs, list
  /// items, headings, ...), for the change filter: what is new on a page is
  /// the blocks that were not there before. At most [maxBlocks] blocks of
  /// at most [maxBlockLength] characters.
  static const maxBlocks = 2000;
  static const maxBlockLength = 300;
  static const _blockMark = '\u{E000}';
  static List<String> _blocksOf(Node root) {
    final out = <String>[];
    for (final part in _visibleRaw(root, _blockMark).split(_blockMark)) {
      final t = _collapse(part);
      if (t.isEmpty) continue;
      out.add(t.length <= maxBlockLength ? t : t.substring(0, maxBlockLength));
      if (out.length >= maxBlocks) break;
    }
    return out;
  }

  static String _visibleRaw(Node root, String sep) {
    final b = StringBuffer();
    // Entries are (node, depth); a null node is the end of a block element.
    final stack = <(Node?, int)>[(root, 0)];
    while (stack.isNotEmpty) {
      final (n, depth) = stack.removeLast();
      if (n == null) {
        b.write(sep);
        continue;
      }
      if (n is Text) {
        b.write(n.data);
        continue;
      }
      if (n is! Element && n is! Document) continue;
      var block = false;
      if (n is Element) {
        final tag = n.localName;
        if (_skipTags.contains(tag)) continue;
        block = !_inlineTags.contains(tag);
        if (block) b.write(sep);
      }
      if (depth >= _maxDepth) continue;
      if (block) stack.add((null, 0));
      final kids = n.nodes;
      for (var i = kids.length - 1; i >= 0; i--) {
        stack.add((kids[i], depth + 1));
      }
    }
    return b.toString();
  }

  static Element? _sectionRoot(Document doc, String path) => switch (path) {
    'section/main' => doc.querySelector('main'),
    'section/article' => doc.querySelector('article'),
    'section/body' => doc.body,
    _ => null,
  };

  List<Candidate> _pageSections(Document doc) {
    final out = <Candidate>[];
    final seen = <String>{};
    for (final name in const ['main', 'article', 'body']) {
      final el = _sectionRoot(doc, 'section/$name');
      if (el == null) continue;
      final text = _visibleTextOf(el);
      if (text.isEmpty || !seen.add(text)) continue;
      out.add(
        Candidate(
          number: out.length + 1,
          value: null,
          currency: 'CAD',
          sourceKind: SourceKind.locator,
          locator: Locator(path: 'section/$name'),
          context: _clip(text),
          sectionHash: sha256.convert(utf8.encode(text)).toString(),
        ),
      );
    }
    return out;
  }

  /// Cuts [s] to [_maxContext] chars without splitting a surrogate pair.
  static String _clip(String s) {
    final clean = _collapse(s);
    if (clean.length <= _maxContext) return clean;
    var end = _maxContext - 3;
    if (_isHigh(clean.codeUnitAt(end - 1))) end--;
    return '${clean.substring(0, end)}...';
  }

  static bool _isHigh(int u) => u >= 0xD800 && u <= 0xDBFF;
  static bool _isLow(int u) => u >= 0xDC00 && u <= 0xDFFF;

  static String _mapTag(String? tag) =>
      tag != null && _knownTags.contains(tag) ? tag : 'x';

  /// The text held directly by [el], cleaned and capped, with the price
  /// matches in it.
  static (String, List<({ParsedPrice price, int start, int end})>) _ownMatches(
    Element el,
  ) {
    final own = StringBuffer();
    for (final n in el.nodes) {
      if (n is Text) own.write('${n.data} ');
    }
    var text = _collapse(own.toString());
    if (text.isEmpty) return ('', const []);
    if (text.length > _maxNodeText) text = text.substring(0, _maxNodeText);
    return (text, PriceText.findAllWithOffsets(text));
  }

  Candidate _textCandidate(
    String text,
    ({ParsedPrice price, int start, int end}) m,
    String path,
    int index,
  ) => Candidate(
    number: 0,
    value: m.price.value,
    currency: m.price.currency,
    sourceKind: SourceKind.locator,
    locator: Locator(path: path, index: index),
    context: _window(text, m.start, m.end),
  );

  /// Every currency token in visible text, with its locator: the element
  /// chain (tag and 1-based position among same-tag siblings at each level)
  /// and the match's position inside that element's own text. Walks with an
  /// explicit stack, to [_maxDepth] levels; the path stops growing past
  /// [_maxPath] chars (the candidate is then dropped).
  (List<Candidate>, List<Candidate>) _visibleText(Document doc) {
    final out = <Candidate>[];
    // Savings, amounts off and old prices: offered after the real prices.
    final promo = <Candidate>[];
    final root = doc.documentElement;
    if (root == null) return (out, promo);
    var scanned = 0;
    // (element, path, depth)
    final stack = <(Element, String, int)>[(root, 'html', 0)];
    while (stack.isNotEmpty &&
        out.length + promo.length < _maxTextCandidates &&
        scanned < _maxScanned) {
      final (el, path, depth) = stack.removeLast();
      final (text, matches) = _ownMatches(el);
      scanned += text.length;
      for (var i = 0; i < matches.length; i++) {
        final m = matches[i];
        final c = _textCandidate(text, m, path, i);
        (_isPromoAmount(text, m.start, m.end) ? promo : out).add(c);
      }
      if (depth >= _maxDepth) continue;
      final kids = <(Element, String, int)>[];
      final counts = <String, int>{};
      for (final n in el.nodes) {
        if (n is! Element) continue;
        final tag = _mapTag(n.localName);
        final nth = counts[tag] = (counts[tag] ?? 0) + 1;
        if (_skipTags.contains(n.localName)) continue;
        final childPath = path.length > _maxPath ? path : '$path>$tag:$nth';
        kids.add((n, childPath, depth + 1));
      }
      for (var i = kids.length - 1; i >= 0; i--) {
        stack.add(kids[i]);
      }
    }
    return (out, promo);
  }

  static final _promoBefore = RegExp(
    r'(?:\bsave|\bsaving|\bsavings|\boff|\bdiscount|\brebate|\bless|'
    r'\bwas|\breg\.?|\bregular(?: price)?|\bcompare(?: at)?|\bbefore|'
    r'\bup to|\bextra|\b(?:less|more) than|\bunder|\bover)\W*$',
    caseSensitive: false,
  );
  static final _promoAfter = RegExp(
    r'^\W*(?:off\b|savings?\b|discount\b|rebate\b)',
    caseSensitive: false,
  );

  /// True when the amount at [start]..[end] in [text] reads as a saving or
  /// an old price ("save $50", "$50 off", "was $599") rather than the price
  /// itself.
  static bool _isPromoAmount(String text, int start, int end) {
    final before = text.substring(start < 24 ? 0 : start - 24, start);
    final stop = end + 12 > text.length ? text.length : end + 12;
    return _promoBefore.hasMatch(before) ||
        _promoAfter.hasMatch(text.substring(end, stop));
  }

  /// Follows a saved element chain straight to its element and reads the
  /// match at the locator's index. Null if the element is gone, the path is
  /// not in the current format, or the element holds no price.
  Candidate? _rereadText(Document doc, Locator locator) {
    final path = locator.path;
    if (path.length > _maxPath || locator.index < 0) return null;
    final parts = path.split('>');
    if (parts.length > _maxDepth + 1 || parts.first != 'html') return null;
    Element? el = doc.documentElement;
    if (el == null || _mapTag(el.localName) != 'html') return null;
    for (final part in parts.skip(1)) {
      final m = _segment.firstMatch(part);
      if (m == null) return null;
      final tag = m.group(1)!;
      var left = int.parse(m.group(2)!);
      Element? next;
      for (final n in el!.nodes) {
        if (n is! Element || _mapTag(n.localName) != tag) continue;
        if (--left == 0) {
          next = n;
          break;
        }
      }
      if (next == null || _skipTags.contains(next.localName)) return null;
      el = next;
    }
    final (text, matches) = _ownMatches(el!);
    if (locator.index >= matches.length) return null;
    return _textCandidate(text, matches[locator.index], path, locator.index);
  }

  /// A window of [_maxContext] chars around [start]..[end] that never splits
  /// a surrogate pair.
  static String _window(String text, int start, int end) {
    if (text.length <= _maxContext) return text;
    var from = start - (_maxContext - (end - start)) ~/ 2;
    if (from < 0) from = 0;
    var to = from + _maxContext;
    if (to > text.length) {
      to = text.length;
      from = to - _maxContext;
    }
    if (from > 0 && _isLow(text.codeUnitAt(from))) from++;
    if (to < text.length && _isHigh(text.codeUnitAt(to - 1))) to--;
    return text.substring(from, to);
  }

  // ---------- JSON-LD ----------

  static const _offerTypes = {'Offer', 'AggregateOffer'};

  static List<Object?> _ldScripts(Document doc) {
    final out = <Object?>[];
    for (final s in doc.querySelectorAll('script')) {
      final type = (s.attributes['type'] ?? '').toLowerCase();
      if (!type.contains('ld+json')) continue;
      if (out.length >= _maxLdScripts) break;
      try {
        out.add(jsonDecode(s.text));
      } on FormatException {
        out.add(null);
      }
    }
    return out;
  }

  static Set<String> _typesOf(Object? node) {
    if (node is! Map) return const {};
    final t = node['@type'];
    if (t is String) return {t};
    if (t is List) {
      return {
        for (final x in t)
          if (x is String) x,
      };
    }
    return const {};
  }

  List<Candidate> _jsonLd(Document doc) {
    final out = <Candidate>[];
    final scripts = _ldScripts(doc);
    for (var i = 0; i < scripts.length; i++) {
      _walkLd(scripts[i], 'jsonld/$i', null, out, 0);
    }
    return out;
  }

  void _walkLd(
    Object? node,
    String path,
    String? name,
    List<Candidate> out,
    int depth,
  ) {
    if (depth > 8 || out.length > 40) return;
    if (node is List) {
      for (var i = 0; i < node.length; i++) {
        _walkLd(node[i], '$path/$i', name, out, depth + 1);
      }
      return;
    }
    if (node is! Map) return;
    final types = _typesOf(node);
    final title = node['name'] is String ? node['name'] as String : name;
    if (types.any(_offerTypes.contains)) {
      _offerCandidates(node, path, title, out);
      if (node['offers'] != null) {
        _walkLd(node['offers'], '$path/offers', title, out, depth + 1);
      }
      return;
    }
    if (node['@graph'] != null) {
      _walkLd(node['@graph'], '$path/@graph', title, out, depth + 1);
    }
    if (node['offers'] != null) {
      _walkLd(node['offers'], '$path/offers', title, out, depth + 1);
    }
  }

  void _offerCandidates(
    Map offer,
    String path,
    String? name,
    List<Candidate> out,
  ) {
    final currency = _currency(offer['priceCurrency']);
    final inStock = _availability(offer['availability']);
    final before = out.length;
    void add(String key, String subPath, Object? raw) {
      final v = _number(raw);
      if (v == null) return;
      out.add(
        Candidate(
          number: 0,
          value: v,
          currency: currency,
          inStock: inStock,
          sourceKind: SourceKind.jsonld,
          locator: Locator(path: '$path$subPath/$key'),
          context: _clip(name ?? 'Product data'),
          detail: inStock == null
              ? null
              : (inStock ? 'In stock' : 'Out of stock'),
        ),
      );
    }

    if (offer.containsKey('price')) {
      add('price', '', offer['price']);
    } else if (offer['priceSpecification'] is Map) {
      add(
        'price',
        '/priceSpecification',
        (offer['priceSpecification'] as Map)['price'],
      );
    }
    if (_typesOf(offer).contains('AggregateOffer') &&
        offer.containsKey('lowPrice')) {
      add('lowPrice', '', offer['lowPrice']);
    }
    // An offer with availability but no usable price still says whether the
    // item is in stock (stock watches, SPEC 4.1).
    if (out.length == before && inStock != null) {
      out.add(
        Candidate(
          number: 0,
          value: null,
          currency: 'CAD',
          inStock: inStock,
          sourceKind: SourceKind.jsonld,
          locator: Locator(path: '$path/availability'),
          context: _clip(name ?? 'Product data'),
          detail: inStock ? 'In stock' : 'Out of stock',
        ),
      );
    }
  }

  Candidate? _rereadJsonLd(Document doc, Locator locator) {
    final seg = locator.path.split('/');
    if (seg.length < 4 || seg.first != 'jsonld') return null;
    final i = int.tryParse(seg[1]);
    final scripts = _ldScripts(doc);
    if (i == null || i < 0 || i >= scripts.length) return null;
    Object? node = scripts[i];
    final trail = <Object?>[node];
    for (final s in seg.sublist(2, seg.length - 1)) {
      if (node is Map) {
        node = node[s];
      } else if (node is List) {
        final n = int.tryParse(s);
        node = n != null && n >= 0 && n < node.length ? node[n] : null;
      } else {
        return null;
      }
      trail.add(node);
    }
    if (node is! Map) return null;
    final key = seg.last;
    if (key != 'price' && key != 'lowPrice' && key != 'availability') {
      return null;
    }
    final v = key == 'availability' ? null : _number(node[key]);
    var offer = node;
    if (seg[seg.length - 2] == 'priceSpecification' &&
        trail.length >= 2 &&
        trail[trail.length - 2] is Map) {
      offer = trail[trail.length - 2] as Map;
    }
    final inStock = _availability(offer['availability']);
    // A removed price leaves the stock flag readable (out-of-stock pages).
    if (v == null && inStock == null) return null;
    return Candidate(
      number: 1,
      value: v,
      currency: _currency(offer['priceCurrency']),
      inStock: inStock,
      sourceKind: SourceKind.jsonld,
      locator: locator,
      context: '',
    );
  }

  static double? _number(Object? raw) {
    double? v;
    if (raw is num) {
      v = raw.toDouble();
    } else if (raw is String) {
      final s = raw.trim();
      v = double.tryParse(s.replaceAll(',', '')) ?? PriceText.parse(s)?.value;
    }
    if (v == null) return null;
    final cents = PriceText.toCents(v);
    return cents == null ? null : cents / 100;
  }

  static String _currency(Object? raw) {
    if (raw is String && _currencyCode.hasMatch(raw.trim())) {
      return raw.trim().toUpperCase();
    }
    return 'CAD';
  }

  static bool? _availability(Object? raw) {
    if (raw is! String) return null;
    final s = raw.toLowerCase();
    if (s.contains('outofstock') ||
        s.contains('soldout') ||
        s.contains('discontinued')) {
      return false;
    }
    if (s.contains('instock') ||
        s.contains('limitedavailability') ||
        s.contains('onlineonly') ||
        s.contains('instoreonly') ||
        s.contains('preorder')) {
      return true;
    }
    return null;
  }

  // ---------- microdata and meta ----------

  /// Only the first [_maxMicrodata] price elements are read, and every walk
  /// up the tree is capped, so a page of thousands of itemprops stays fast.
  List<Candidate> _microdata(Document doc) {
    final out = <Candidate>[];
    final els = doc.querySelectorAll('[itemprop="price"]');
    final scopeInfo = <Element?, (Element?, Element?)>{};
    for (var i = 0; i < els.length && i < _maxMicrodata; i++) {
      final el = els[i];
      final raw =
          el.attributes['content'] ?? el.attributes['value'] ?? _shortText(el);
      final v = _number(raw);
      if (v == null) continue;
      Element? scope = el.parent;
      for (
        var up = 0;
        scope != null &&
            !scope.attributes.containsKey('itemscope') &&
            up < _maxUpwalk;
        up++
      ) {
        scope = scope.parent;
      }
      if (scope != null && !scope.attributes.containsKey('itemscope')) {
        scope = null;
      }
      final info = scopeInfo.putIfAbsent(scope, () {
        final base = scope ?? doc.documentElement;
        return (
          base?.querySelector('[itemprop="priceCurrency"]'),
          base?.querySelector('[itemprop="availability"]'),
        );
      });
      final currencyEl = info.$1;
      final availEl = info.$2;
      final inStock = _availability(
        availEl?.attributes['href'] ??
            availEl?.attributes['content'] ??
            (availEl == null ? null : _shortText(availEl)),
      );
      // The name sits on the product, which may be an outer itemscope.
      Element? nameEl;
      var up = scope;
      for (var n = 0; up != null && nameEl == null && n < 5; n++) {
        nameEl = up.querySelector('[itemprop="name"]');
        up = up.parent;
      }
      out.add(
        Candidate(
          number: 0,
          value: v,
          currency: _currency(
            currencyEl?.attributes['content'] ??
                (currencyEl == null ? null : _shortText(currencyEl)),
          ),
          inStock: inStock,
          sourceKind: SourceKind.microdata,
          locator: Locator(path: 'microdata/price', index: i),
          context: _clip(
            nameEl == null ? 'Page microdata' : _shortText(nameEl),
          ),
          detail: inStock == null
              ? null
              : (inStock ? 'In stock' : 'Out of stock'),
        ),
      );
    }
    return out;
  }

  /// The text of [el] cut to a small size, read without recursion into deep
  /// trees (an itemprop element holds a short value).
  static String _shortText(Element el) {
    final b = StringBuffer();
    final stack = <(Node, int)>[(el, 0)];
    while (stack.isNotEmpty && b.length < 256) {
      final (n, depth) = stack.removeLast();
      if (n is Text) {
        b.write(n.data);
      } else if (n is Element && depth < 8) {
        for (var i = n.nodes.length - 1; i >= 0; i--) {
          stack.add((n.nodes[i], depth + 1));
        }
      }
    }
    return b.toString();
  }

  static const _metaNames = ['og:price:amount', 'product:price:amount'];
  static const _metaKeys = {
    'og:price:amount',
    'product:price:amount',
    'og:price:currency',
    'product:price:currency',
    'og:title',
  };

  /// Meta-tag prices use [SourceKind.microdata]: the enum has no separate
  /// meta kind, and `meta/` locator paths tell the two apart on re-read.
  List<Candidate> _meta(Document doc) {
    // One pass over the page's meta tags into a map (a few values per key).
    final byKey = <String, List<String>>{};
    for (final m in doc.querySelectorAll('meta')) {
      final key = m.attributes['property'] ?? m.attributes['name'];
      final content = m.attributes['content'];
      if (key == null || content == null || !_metaKeys.contains(key)) continue;
      final list = byKey.putIfAbsent(key, () => []);
      if (list.length < 5) list.add(content);
    }
    final out = <Candidate>[];
    for (final name in _metaNames) {
      final v = byKey[name]?.map(_number).nonNulls.firstOrNull;
      if (v == null) continue;
      final prefix = name.substring(0, name.lastIndexOf(':'));
      out.add(
        Candidate(
          number: 0,
          value: v,
          currency: _currency(byKey['$prefix:currency']?.firstOrNull),
          sourceKind: SourceKind.microdata,
          locator: Locator(path: 'meta/$name'),
          context: _clip(byKey['og:title']?.firstOrNull ?? 'Page meta tags'),
        ),
      );
    }
    return out;
  }
}
