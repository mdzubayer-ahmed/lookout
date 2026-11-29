import 'package:flutter/services.dart';

/// Hands a text to the user to send somewhere. Behind this interface so that
/// switching to the Android share sheet (`share_plus`, owner decision D8) is
/// one file.
abstract class ShareService {
  /// Returns true when the text was copied to the clipboard, so the caller
  /// can say so; false when a share sheet took over.
  Future<bool> share(String text);
}

/// Copies the text to the clipboard (no new dependency).
class ClipboardShareService implements ShareService {
  const ClipboardShareService();

  @override
  Future<bool> share(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    return true;
  }
}

/// Records what was shared, for tests.
class FakeShareService implements ShareService {
  final shared = <String>[];

  @override
  Future<bool> share(String text) async {
    shared.add(text);
    return true;
  }
}
