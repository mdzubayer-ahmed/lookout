import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/price_text.dart';

void main() {
  group('PriceText.parse', () {
    test('plain and grouped dollars', () {
      expect(PriceText.parse(r'$129.99'), (value: 129.99, currency: 'CAD'));
      expect(PriceText.parse(r'$1,299.99'), (value: 1299.99, currency: 'CAD'));
      expect(PriceText.parse(r'CA$1,299.00'), (value: 1299.0, currency: 'CAD'));
    });

    test('prefix variants', () {
      expect(PriceText.parse(r'CA$129'), (value: 129.0, currency: 'CAD'));
      expect(PriceText.parse(r'C$ 79'), (value: 79.0, currency: 'CAD'));
      expect(PriceText.parse(r'US$5.50'), (value: 5.5, currency: 'USD'));
      expect(PriceText.parse('€ 20'), (value: 20.0, currency: 'EUR'));
    });

    test('suffix variants with decimal comma', () {
      expect(PriceText.parse(r'129,99 $'), (value: 129.99, currency: 'CAD'));
      expect(PriceText.parse('1.299,99 €'), (value: 1299.99, currency: 'EUR'));
      expect(PriceText.parse('79 CAD'), (value: 79.0, currency: 'CAD'));
    });

    test('rejects zero, huge and non-prices', () {
      expect(PriceText.parse(r'$0'), isNull);
      expect(PriceText.parse(r'$100000'), isNull);
      expect(PriceText.parse(r'$100,000.00'), isNull);
      expect(PriceText.parse('no price here 2026'), isNull);
      expect(PriceText.parse(''), isNull);
    });
  });

  group('PriceText.findAll', () {
    test('keeps reading order', () {
      const text = r'Was $179.99 now $129.99, or 140,00 $ in store';
      expect(PriceText.findAll(text).map((p) => p.value), [
        179.99,
        129.99,
        140.0,
      ]);
    });

    test('a number next to a dollar sign is not read twice', () {
      expect(PriceText.findAll(r'$10 $20').map((p) => p.value), [10.0, 20.0]);
    });
  });

  group('PriceText.appearsInPage', () {
    const page = r'Sony WH-1000XM5 now $129.99 (was $179.99). Ships free.';

    test('true only for a value written in the text, to the cent', () {
      expect(PriceText.appearsInPage(129.99, page), isTrue);
      expect(PriceText.appearsInPage(179.99, page), isTrue);
      expect(PriceText.appearsInPage(129.98, page), isFalse);
      expect(PriceText.appearsInPage(130, page), isFalse);
      expect(PriceText.appearsInPage(1.0, 'abc'), isFalse);
    });

    test('a bare number without a currency does not count', () {
      expect(PriceText.appearsInPage(129.99, 'Item 129.99 units'), isFalse);
    });
  });

  group('PriceText hostile and regional input', () {
    test('a 308-digit amount is ignored, not thrown (B13)', () {
      final text = 'Now \$${'9' * 308}';
      expect(() => PriceText.findAll(text), returnsNormally);
      expect(PriceText.findAll(text), isEmpty);
      expect(PriceText.toCents(1e307), isNull);
      expect(PriceText.toCents(double.infinity), isNull);
      expect(PriceText.appearsInPage(1e307, r'$129.99'), isFalse);
    });

    test('200 KB of "111 " finishes and finds nothing (SEC-1)', () {
      // Clock-noise tolerant (B44): warm up, best of 3 per size, 8x the
      // input must cost under 24x the time (linear is about 8x, quadratic
      // about 64x). A floor of 5 ms absorbs timer noise on a fast first run.
      int best(String text) {
        var min = 1 << 30;
        for (var i = 0; i < 3; i++) {
          final s = Stopwatch()..start();
          PriceText.centsIn(text);
          PriceText.findAll(text);
          s.stop();
          if (s.elapsedMicroseconds < min) min = s.elapsedMicroseconds;
        }
        return min;
      }

      final small = '111 ' * 6250; // 25 KB
      final large = '111 ' * 50000; // 200 KB
      PriceText.centsIn(small); // warm up
      PriceText.centsIn(large);
      final a = best(small);
      final b = best(large);
      expect(b, lessThan((a < 5000 ? 5000 : a) * 24));
      expect(b, lessThan(30 * 1000 * 1000)); // 30 s
      expect(PriceText.centsIn(large), isEmpty);
      expect(PriceText.findAll(large), isEmpty);
    });

    test('space thousands without cents and with comma cents (B19)', () {
      expect(PriceText.parse('Prix : 1 299 \$')?.value, 1299);
      expect(PriceText.parse('CA\$ 1 299,00')?.value, 1299);
      expect(PriceText.parse('1 299,00 \$')?.value, 1299);
      expect(PriceText.parse('12,50 \$')?.value, 12.5);
      expect(PriceText.parse('129 \$')?.value, 129);
    });

    test('centsIn collects every price once', () {
      expect(PriceText.centsIn(r'Was $179.99 now $129.99 or $129.99'), {
        17999,
        12999,
      });
    });
  });
}
