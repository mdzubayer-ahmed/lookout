/// Where on the page the value was confirmed: structure only, never page
/// text (PLAN section 2).
class Locator {
  const Locator({required this.path, this.index = 0});

  /// Structural path, at most 300 chars.
  final String path;

  /// Which match of [path], 0-based.
  final int index;

  @override
  bool operator ==(Object other) =>
      other is Locator && other.path == path && other.index == index;

  @override
  int get hashCode => Object.hash(path, index);
}
