import 'routes.dart';

final _route = RegExp(r'^/(watches|boards)/([A-Za-z0-9_-]{1,64})$');

/// The route a notification payload opens: `/watches/<id>` or
/// `/boards/<id>` with a plain id, else Watches (SPEC screen 6). Anything
/// else, including query strings and other paths, is ignored.
String routeForPayload(String? payload) {
  if (payload == null) return Routes.watches;
  final m = _route.firstMatch(payload);
  // "new" is the New watch screen, not a watch id.
  if (m == null || m[2] == 'new') return Routes.watches;
  return '/${m[1]}/${m[2]}';
}
