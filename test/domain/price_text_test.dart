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

    test('200 KB of "111 " is scanned in linear time (SEC-1)', () {
      int best(String text) {
        var min = 1 << 30;
        for (var i = 0; i < 3; i++) {
          final s = Stopwatch()..start();
          PriceText.centsIn(text);
          if (s.elapsedMicroseconds < min) min = s.elapsedMicroseconds;
        }
        return min;
      }

      final t100 = '111 ' * 25000;
      final t200 = '111 ' * 50000;
      PriceText.centsIn(t100); // warm up
      final a = best(t100);
      final b = best(t200);
      // Floor of 5 ms: timer noise on a fast first run must not fail this.
      expect(b, lessThanOrEqualTo((a < 5000 ? 5000 : a) * 3));
      expect(b, lessThan(5000 * 1000)); // 5 s
      expect(PriceText.centsIn(t200), isEmpty);
      expect(PriceText.findAll(t200), isEmpty);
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
