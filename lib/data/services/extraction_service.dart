import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import '../../domain/models/candidate.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/locator.dart';
import '../../domain/price_text.dart';

/// Turns fetched page HTML into numbered candidate values (SPEC 4.2).
///
/// Order of trust: JSON-LD, microdata, meta tags, then currency text in the
/// visible page. The page is data only: nothing here reads it as an
/// instruction, and a model never sees it (ADR-0001). A pure function of its
/// input.
class ExtractionService {
  const ExtractionService();

  static const maxCandidates = 12;
  static const _maxContext = 60;
  static const _maxPath = 300;
  static const _skipTags = {'script', 'style', 'noscript', 'template'};

  /// Candidates for [type], best source first, numbered from 1.
  List<Candidate> extract(String html, WatchType type) {
    final doc = html_parser.parse(html);
    if (type == WatchType.page) return _pageSections(doc);
    final found = <Candidate>[
      ..._jsonLd(doc),
      ..._microdata(doc),
      ..._meta(doc),
      ..._visibleText(doc),
    ];
    final seen = <String>{};
    final out = <Candidate>[];
    for (final c in found) {
      if (type == WatchType.stock && c.inStock == null) continue;
      if (c.locator.path.length > _maxPath) continue;
      // One candidate per value: the best source wins. Stock candidates
      // without a value are told apart by their locator.
      final key = c.value != null
          ? 'v${(c.value! * 100).round()}'
          : 'l${c.locator.path}#${c.locator.index}';
      if (!seen.add(key)) continue;
      out.add(c.copyWith(number: out.length + 1));
      if (out.length == maxCandidates) break;
    }
    return out;
  }

  /// The visible text of the whole page, whitespace collapsed (scripts and
  /// styles removed). What [PriceText.appearsInPage] is checked against.
  String visibleText(String html) {
    final body = html_parser.parse(html).documentElement;
    return body == null ? '' : _visibleTextOf(body);
  }

  /// Finds the value a saved [locator] points at, or null if it is gone.
  Candidate? reread(String html, SourceKind kind, Locator locator) {
    final doc = html_parser.parse(html);
    final p = locator.path;
    switch (kind) {
      case SourceKind.jsonld:
        return _rereadJsonLd(doc, locator);
      case SourceKind.microdata:
        if (p.startsWith('meta/')) {
          return _meta(doc).where((c) => c.locator == locator).firstOrNull;
        }
        return _microdata(doc).where((c) => c.locator == locator).firstOrNull;
      case SourceKind.locator:
        return _textMatches(doc)
            .where((m) => m.$1.locator == locator)
            .map((m) => m.$1)
            .firstOrNull;
      case SourceKind.ticketmaster:
        return null;
    }
  }

  /// SHA-256 (64 hex chars) of the normalised visible text of the section a
  /// page watch's [locator] names, or null if the section is gone or empty.
  String? sectionHash(String html, Locator locator) {
    final doc = html_parser.parse(html);
    final root = _sectionRoot(doc, locator.path);
    if (root == null) return null;
    final text = _visibleTextOf(root);
    if (text.isEmpty) return null;
    return sha256.convert(utf8.encode(text)).toString();
  }

  // ---------- visible text ----------

  static String _collapse(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _visibleTextOf(Node node) {
    final b = StringBuffer();
    void walk(Node n) {
      if (n is Element && _skipTags.contains(n.localName)) return;
      if (n is Text) b.write('${n.text} ');
      for (final c in n.nodes) {
        walk(c);
      }
    }

    walk(node);
    return _collapse(b.toString());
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
        ),
      );
    }
    return out;
  }

  static String _clip(String s) =>
      s.length <= _maxContext ? s : '${s.substring(0, _maxContext - 3)}...';

  /// Every currency token in visible text, with its locator: the tag chain of
  /// the element holding the text and the match's position within that chain.
  List<(Candidate, String)> _textMatches(Document doc) {
    final out = <(Candidate, String)>[];
    final perPath = <String, int>{};
    void walk(Element el, String path) {
      final own = StringBuffer();
      for (final n in el.nodes) {
        if (n is Text) own.write('${n.text} ');
      }
      final text = _collapse(own.toString());
      if (text.isNotEmpty) {
        for (final m in PriceText.findAllWithOffsets(text)) {
          final index = perPath[path] ?? 0;
          perPath[path] = index + 1;
          out.add((
            Candidate(
              number: 0,
              value: m.price.value,
              currency: m.price.currency,
              sourceKind: SourceKind.locator,
              locator: Locator(path: path, index: index),
              context: _window(text, m.start, m.end),
            ),
            text,
          ));
        }
      }
      for (final child in el.children) {
        final tag = child.localName ?? '';
        if (_skipTags.contains(tag)) continue;
        walk(child, '$path>$tag');
      }
    }

    final root = doc.documentElement;
    if (root != null) walk(root, 'html');
    return out;
  }

  static String _window(String text, int start, int end) {
    if (text.length <= _maxContext) return text;
    var from = start - (_maxContext - (end - start)) ~/ 2;
    if (from < 0) from = 0;
    var to = from + _maxContext;
    if (to > text.length) {
      to = text.length;
      from = to - _maxContext;
    }
    return text.substring(from, to);
  }

  List<Candidate> _visibleText(Document doc) => [
    for (final m in _textMatches(doc)) m.$1,
  ];

  // ---------- JSON-LD ----------

  static const _offerTypes = {'Offer', 'AggregateOffer'};
  static const _holderTypes = {'Product', 'Event', 'ProductGroup', 'Service'};

  static List<Object?> _ldScripts(Document doc) {
    final out = <Object?>[];
    for (final s in doc.querySelectorAll('script')) {
      final type = (s.attributes['type'] ?? '').toLowerCase();
      if (!type.contains('ld+json')) continue;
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
    if (types.any(_holderTypes.contains) || node['offers'] != null) {
      if (node['offers'] != null) {
        _walkLd(node['offers'], '$path/offers', title, out, depth + 1);
      }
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
          context: _clip(_collapse(name ?? 'Product data')),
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
    if (key != 'price' && key != 'lowPrice') return null;
    final v = _number(node[key]);
    if (v == null) return null;
    var offer = node;
    if (seg[seg.length - 2] == 'priceSpecification' &&
        trail.length >= 2 &&
        trail[trail.length - 2] is Map) {
      offer = trail[trail.length - 2] as Map;
    }
    return Candidate(
      number: 1,
      value: v,
      currency: _currency(offer['priceCurrency']),
      inStock: _availability(offer['availability']),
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
    if (v == null || !v.isFinite) return null;
    final cents = (v * 100).round();
    return cents > 0 && cents < 100000 * 100 ? cents / 100 : null;
  }

  static String _currency(Object? raw) {
    if (raw is String && RegExp(r'^[A-Za-z]{3}$').hasMatch(raw.trim())) {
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

  List<Candidate> _microdata(Document doc) {
    final out = <Candidate>[];
    final els = doc.querySelectorAll('[itemprop="price"]');
    for (var i = 0; i < els.length; i++) {
      final el = els[i];
      final raw = el.attributes['content'] ?? el.attributes['value'] ?? el.text;
      final v = _number(raw);
      if (v == null) continue;
      Element? scope = el.parent;
      while (scope != null && !scope.attributes.containsKey('itemscope')) {
        scope = scope.parent;
      }
      final currencyEl = (scope ?? doc.documentElement)?.querySelector(
        '[itemprop="priceCurrency"]',
      );
      final availEl = (scope ?? doc.documentElement)?.querySelector(
        '[itemprop="availability"]',
      );
      final inStock = _availability(
        availEl?.attributes['href'] ??
            availEl?.attributes['content'] ??
            availEl?.text,
      );
      // The name sits on the product, which may be an outer itemscope.
      Element? nameEl;
      for (var up = scope; up != null && nameEl == null; up = up.parent) {
        nameEl = up.querySelector('[itemprop="name"]');
      }
      out.add(
        Candidate(
          number: 0,
          value: v,
          currency: _currency(
            currencyEl?.attributes['content'] ?? currencyEl?.text,
          ),
          inStock: inStock,
          sourceKind: SourceKind.microdata,
          locator: Locator(path: 'microdata/price', index: i),
          context: _clip(_collapse(nameEl?.text ?? 'Page microdata')),
          detail: inStock == null
              ? null
              : (inStock ? 'In stock' : 'Out of stock'),
        ),
      );
    }
    return out;
  }

  static const _metaNames = ['og:price:amount', 'product:price:amount'];

  List<Candidate> _meta(Document doc) {
    final out = <Candidate>[];
    for (final name in _metaNames) {
      for (final m in doc.querySelectorAll('meta')) {
        final key = m.attributes['property'] ?? m.attributes['name'];
        if (key != name) continue;
        final v = _number(m.attributes['content']);
        if (v == null) continue;
        final cur = doc
            .querySelectorAll('meta')
            .where(
              (c) =>
                  (c.attributes['property'] ?? c.attributes['name']) ==
                  '${name.substring(0, name.lastIndexOf(':'))}:currency',
            )
            .firstOrNull;
        out.add(
          Candidate(
            number: 0,
            value: v,
            currency: _currency(cur?.attributes['content']),
            sourceKind: SourceKind.microdata,
            locator: Locator(path: 'meta/$name'),
            context: _clip(
              _collapse(
                doc
                        .querySelector('meta[property="og:title"]')
                        ?.attributes['content'] ??
                    'Page meta tags',
              ),
            ),
          ),
        );
        break;
      }
    }
    return out;
  }
}
