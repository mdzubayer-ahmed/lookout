import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/routing/deep_link.dart';

void main() {
  test('accepts watch and board routes', () {
    expect(routeForPayload('/watches/w1'), '/watches/w1');
    expect(routeForPayload('/boards/b-2_x'), '/boards/b-2_x');
  });

  test('anything else opens Watches', () {
    for (final p in [
      null,
      '',
      '/settings',
      '/watches',
      '/watches/new',
      '/watches/a/b',
      '/watches/a?x=1',
      '/watches/../boards/x',
      'https://evil.example/watches/w1',
      '/watches/${'a' * 65}',
      '/boards/',
    ]) {
      expect(routeForPayload(p), '/watches', reason: '$p');
    }
  });
}
