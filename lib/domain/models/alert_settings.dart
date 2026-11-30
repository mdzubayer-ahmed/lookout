/// Alert preferences kept on the phone (SPEC 4.5, screen 9). Quiet hours are
/// minutes after local midnight and may cross midnight.
class AlertSettings {
  const AlertSettings({
    this.quietStartMinute = 22 * 60,
    this.quietEndMinute = 8 * 60,
    this.repeatAfterDays = 3,
  });

  /// Choices for "Repeat alert after" (SPEC screen 9).
  static const repeatChoices = [1, 2, 3, 5, 7];

  /// Default: 10 p.m.
  final int quietStartMinute;

  /// Default: 8 a.m.
  final int quietEndMinute;

  /// After an alert, no new alert for the same item for this many days.
  final int repeatAfterDays;

  /// Equal start and end mean no quiet hours.
  bool get hasQuietHours => quietStartMinute != quietEndMinute;

  AlertSettings copyWith({
    int? quietStartMinute,
    int? quietEndMinute,
    int? repeatAfterDays,
  }) => AlertSettings(
    quietStartMinute: quietStartMinute ?? this.quietStartMinute,
    quietEndMinute: quietEndMinute ?? this.quietEndMinute,
    repeatAfterDays: repeatAfterDays ?? this.repeatAfterDays,
  );

  @override
  bool operator ==(Object other) =>
      other is AlertSettings &&
      other.quietStartMinute == quietStartMinute &&
      other.quietEndMinute == quietEndMinute &&
      other.repeatAfterDays == repeatAfterDays;

  @override
  int get hashCode =>
      Object.hash(quietStartMinute, quietEndMinute, repeatAfterDays);

  @override
  String toString() =>
      'AlertSettings($quietStartMinute-$quietEndMinute, $repeatAfterDays d)';
}
