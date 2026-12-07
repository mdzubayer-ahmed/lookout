/// Route paths from SPEC.md section 2. Screen 6 (Notification) is an Android
/// notification, not a route: tapping it opens [watch] or [board].
abstract final class Routes {
  static const signIn = '/sign-in';
  static const watches = '/watches';
  static const newWatch = '/watches/new';
  static const chat = '/watches/ask';
  static const confirmValue = '/watches/new/confirm';
  static const watchDetails = '/watches/:id';
  static const boards = '/boards';
  static const boardDetails = '/boards/:id';
  static const settings = '/settings';

  static String watch(String id) => '$watches/${Uri.encodeComponent(id)}';
  static String board(String id) => '$boards/${Uri.encodeComponent(id)}';
}
