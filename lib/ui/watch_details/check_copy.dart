import '../../domain/models/source_read.dart';

/// Wording of the Check now failure snackbar (SPEC screen 5: "Check failed:
/// reason"). The reasons themselves are not in SPEC: owner decisions.
abstract final class CheckCopy {
  static String failed(String reason) => 'Check failed: $reason';

  /// Spoken label of the spinner while a check runs.
  static const checking = 'Checking';

  /// Check now ignores a second tap on the same watch for this long.
  static const cooldown = Duration(seconds: 60);

  /// Snackbar time, long enough to read with a screen reader.
  static const snackbarTime = Duration(seconds: 6);

  static const lost = 'the value is no longer on the page';

  static const missing = 'this watch no longer exists';

  static String reason(SourceFailure failure) => switch (failure) {
    SourceFailure.timeout => 'the page took too long',
    SourceFailure.dns || SourceFailure.network => 'no connection',
    SourceFailure.httpStatus => 'the page did not answer',
    SourceFailure.tooLarge => 'the page is too large',
    SourceFailure.notHttps => 'it is not an https page',
    SourceFailure.blockedAddress => 'that address is blocked',
    _ => 'the page could not be read',
  };
}
