import 'package:lookout/data/services/share_service.dart';

/// Records what was shared, for tests.
class FakeShareService implements ShareService {
  final shared = <String>[];

  @override
  Future<bool> share(String text) async {
    shared.add(text);
    return true;
  }
}
