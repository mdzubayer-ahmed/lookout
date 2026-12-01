import 'dart:io';

final _importLine = RegExp(r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''');

/// The lib/ files reachable by import/export from [entry] (paths relative to
/// lib/, with `/`) and the external `package:` URIs they use.
({Set<String> files, Set<String> packages}) importClosure(String entry) {
  final root = Directory('lib').absolute.uri;
  final seen = <String>{};
  final queue = [File(entry).absolute.uri.toFilePath()];
  final external = <String>{};
  while (queue.isNotEmpty) {
    final path = queue.removeLast();
    if (!seen.add(path)) continue;
    for (final line in File(path).readAsLinesSync()) {
      final m = _importLine.firstMatch(line);
      if (m == null) continue;
      final target = m[1]!;
      if (target.startsWith('package:lookout/')) {
        queue.add(
          root
              .resolve(target.substring('package:lookout/'.length))
              .toFilePath(),
        );
      } else if (target.startsWith('package:')) {
        external.add(target);
      } else if (!target.startsWith('dart:')) {
        queue.add(File(path).uri.resolve(target).toFilePath());
      }
    }
  }
  final rootPath = root.toFilePath();
  return (
    files: {
      for (final p in seen) p.substring(rootPath.length).replaceAll(r'\', '/'),
    },
    packages: external,
  );
}
