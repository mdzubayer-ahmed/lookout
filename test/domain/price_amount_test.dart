import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/price_text.dart';

void main() {
  test('parseAmount reads thousands and decimal separators', () {
    expect(PriceText.parseAmount('1,299'), 1299);
    expect(PriceText.parseAmount('1,299.99'), 1299.99);
    expect(PriceText.parseAmount('1.299,99'), 1299.99);
    expect(PriceText.parseAmount('12,50'), 12.5);
    expect(PriceText.parseAmount('\$150'), 150);
    expect(PriceText.parseAmount('abc'), isNull);
    expect(PriceText.parseAmount(''), isNull);
  });
}
