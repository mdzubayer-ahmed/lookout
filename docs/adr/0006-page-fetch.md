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
