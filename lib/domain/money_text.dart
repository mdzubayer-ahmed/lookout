/// Money as shown in notifications and reasons (SPEC 4.3, 6).
abstract final class MoneyText {
  /// "$79", "$169", "$129.99": cents only when there are any.
  static String format(double value) {
    final cents = (value * 100).round();
    return cents % 100 == 0
        ? '\$${cents ~/ 100}'
        : '\$${(cents / 100).toStringAsFixed(2)}';
  }
}
