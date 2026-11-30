# ADR-0006: Pinned-IP page fetch with dart:io

Status: accepted (2026-11-29). Owner: security-specialist. Related: ADR-0001, ADR-0003.

## Context
The phone downloads watched pages itself (ADR-0003). The URL is user input and every page is hostile.
A plain `http` or `dio` call resolves the host inside the library, so we cannot vet the address that is
really used (DNS rebinding) and cannot cap the body while it streams.

## Decision
`PageFetchService` (lib/data/services/page_fetch_service.dart) uses `dart:io` `HttpClient` only, with no
new network package. Per request:
1. https only, no user info, port 443 or none.
2. Resolve the host once and reject the request if ANY address is not public (loopback, private, link-local,
   CGNAT, multicast, unspecified, reserved, IPv4-mapped/NAT64/6to4 with a non-public embedded IPv4, ULA,
   Teredo). IP-literal hosts get the same check.
3. Connect to the vetted IP through `HttpClient.connectionFactory` and run TLS with the host name
   (`SecureSocket.secure(socket, host:)`), so certificate and SNI checks stay correct and a second DNS answer
   is never used.
4. `followRedirects = false`; up to 3 redirects handled by hand, each hop vetted from step 1.
5. One 10 s deadline for the whole fetch; body read as a stream and cut at 2 MB; only `text/html` and
   `application/xhtml+xml` accepted; no cookies; fixed generic User-Agent; nothing about the URL or body logged.
6. A fresh client per hop, closed with `force` on every exit.

## Consequences
- The proxy environment variables are ignored on purpose (`findProxy` is DIRECT).
- Tests inject a resolver and a hop function; the real socket path has no network test in CI.
- Ticketmaster (T11) is a separate JSON call and reuses steps 1 to 6 with a JSON content type.
- Parsed pages are bounded by construction, not by chasing tree-builder rules, and the guard does not re-implement the
  HTML tokenizer or tree builder. `HtmlNestingGuard` runs the real `package:html` parser through a subclass of its own
  `HtmlTokenizer` (imports from `package:html/src/`, with a justified `implementation_imports` ignore; `html` is pinned
  to `^0.15.7`) that looks at the parser's tree builder between tokens. Tokenizer parity is therefore exact by
  construction: raw text, script double-escape, bogus comments (`</` plus a non-letter), CDATA and foreign content with
  its HTML integration points are decided by the parser itself, so no input can desynchronise a second tokenizer from
  the real one (security review B1, round 7). The limits are read from the parser's own state: the document ends before
  the token that takes the open-element depth past 256 (below the implied html and body) or the start-tag count past
  20,000. Pages over 32 KB are analysed in a killable isolate; smaller pages are inline and bounded by the same limits.
- Formatting elements are neutralised, not cut. When the parser's list of active formatting elements (a, b, big, code,
  em, font, i, nobr, s, small, strike, strong, tt, u) reaches 16 entries, every later formatting start and end tag is
  rewritten to `span` / `</span>` before the parser sees it, and `cut` writes the same rewrite into the returned text.
  The list can then never grow, so one start tag rebuilds at most 16 formatting elements plus 1 for the start tag
  itself: the per-start-tag bound is 17 nodes (the earlier 33 = 32 non-`a` + 1 `a` came from a signature backstop that
  is no longer needed, because the list is read from the parser instead of mirrored). The tree holds at most
  17 x 20,000 = 340,000 nodes. Text, scripts, JSON-LD and microdata after the trip survive; only the formatting
  markup is lost. Well-formed pages close their formatting elements, which removes them from the list, so ordinary
  store grids never reach the cap.
- End tags can create nodes too (`</br>` makes a `<br>`, `</p>` makes an empty `<p>`), at about one node per 4 to 5 input
  bytes, which is linear in the input size and added to the 340,000-node bound above.
- `HtmlNestingGuard.parse` returns the parsed document directly (one pass, used by the extraction service);
  `HtmlNestingGuard.cut` returns the equivalent text for tests. Offsets come from the tokenizer's source spans, which
  are in UTF-16 code units, so emoji and CRLF do not shift the rewrite positions.
