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
- Parsed pages are bounded by construction, not by chasing tree-builder rules. `HtmlNestingGuard` cuts the HTML before
  `package:html` sees it: at most 20,000 start tags, element depth at most 256, and at most 16 open formatting elements
  (a, b, big, code, em, font, i, nobr, s, small, strike, strong, tt, u), counted up on a start tag and down only by that
  element's own end tag (and not at all when a cell, caption, object, marquee, applet or template marker sits in between,
  where the parser ignores the end tag). The parser can rebuild open formatting elements after unrelated end tags, but
  only the ones still open, so one start tag can add at most 16 rebuilt nodes. The tree therefore holds at most
  17 x 20,000 = 340,000 nodes whatever the markup does, and the guard over-counts rather than under-counts where it
  differs from the parser. Pages over 32 KB are analysed in a killable isolate; smaller pages are inline and bounded
  by the same limits.
- Formatting bookkeeping is conservative by construction. A formatting element is counted when it is pushed (at most three
  identical tag-and-attribute pairs per level, like the parser's Noah's ark rule). The count goes down only when
  `</name>` closes the guard's current node, or when the element was earlier popped by an unrelated end tag (an orphan the
  parser then drops from its list) at the same marker level. Any other `</b>`, such as one behind a table, a cell or an
  svg/math integration point, never decrements. Marker elements (td, th, caption, object, marquee, applet, template) open
  a level; when one is popped, everything counted inside it is dropped, as the parser clears its list back to the marker.
  Well-formed pages close the current node, so they are unaffected. Every mismatch over-counts, which only cuts earlier.
- End tags can create nodes too (`</br>` makes a `<br>`, `</p>` makes an empty `<p>`), at about one node per 4 to 5 input
  bytes, which is linear in the input size and added to the 340,000-node bound above.
- Backstop that does not depend on mirroring the parser: the guard also keeps a whole-document, never-decremented tally of
  formatting signatures (tag plus attributes, `a` excluded, each signature counted at most 3 times) and cuts the input at
  the start tag that takes the tally past 32. The parser's list of active formatting elements holds at most 3 per
  signature, and `a` at most once per marker level, so whatever end-tag handling the guard gets wrong, one start tag can
  rebuild at most 32 non-`a` nodes plus one `a` per open marker level. Typical bound: 20,000 x 33 = 660,000 nodes; worst
  case needs 256 nested marker elements each holding an `a`. Orphan count-downs also require no default-scope boundary
  above the marker level, `</li>` uses list-item scope (ol, ul stop) and `</p>` button scope, and `</td>` and friends
  stop at an inner `table`.
