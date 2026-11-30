import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The background isolate must stay small: no UI, routing, Material or
/// model code reachable from the dispatcher (ADR-0007).
void main() {
  final importLine = RegExp(r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''');

  test('background_dispatcher reaches no ui, routing, material or ai code', () {
    final root = Directory('lib').absolute.path;
    final start = File('lib/data/services/background_dispatcher.dart');
    expect(start.existsSync(), isTrue);
    final seen = <String>{};
    final queue = [start.absolute.path];
    final external = <String>{};
    while (queue.isNotEmpty) {
      final path = queue.removeLast();
      if (!seen.add(path)) continue;
      for (final line in File(path).readAsLinesSync()) {
        final m = importLine.firstMatch(line);
        if (m == null) continue;
        final target = m[1]!;
        if (target.startsWith('package:lookout/')) {
          queue.add('$root/${target.substring('package:lookout/'.length)}');
        } else if (target.startsWith('package:')) {
          external.add(target);
        } else if (!target.startsWith('dart:')) {
          queue.add(File(path).parent.uri.resolve(target).toFilePath());
        }
      }
    }
    final files = seen.map((p) => p.substring(root.length + 1)).toList();
    expect(files.length, greaterThan(5));
    for (final f in files) {
      expect(f.startsWith('ui/'), isFalse, reason: 'ui reached: $f');
      expect(f.startsWith('routing/'), isFalse, reason: 'routing: $f');
      expect(
        RegExp(r'llm|ai_|_ai|cascade|intent_parser').hasMatch(f),
        isFalse,
        reason: 'model code reached: $f',
      );
    }
    for (final e in external) {
      expect(e, isNot(startsWith('package:flutter/material')));
      expect(e, isNot(startsWith('package:go_router')));
      expect(e, isNot(contains('flutter_edge_ai')));
      expect(e, isNot(contains('flutter_gemma')));
    }
  });
}
