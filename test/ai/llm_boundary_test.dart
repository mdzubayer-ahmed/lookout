import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Architecture guard for the on-device model (ADR-0003, ADR-0008).
void main() {
  final dart = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();

  String rel(File f) => f.path.replaceAll(r'\', '/');

  test('only lib/data/services/edge_engine.dart imports flutter_edge_ai', () {
    final importers = [
      for (final f in dart)
        if (f.readAsStringSync().contains('package:flutter_edge_ai')) rel(f),
    ];
    expect(importers, ['lib/data/services/edge_engine.dart']);
  });

  test('the engine is wired only through ai_providers.dart', () {
    final users = [
      for (final f in dart)
        if (RegExp(r"import '[^']*edge_engine\.dart'")
            .hasMatch(f.readAsStringSync()))
          rel(f),
    ];
    expect(users, ['lib/data/repositories/ai_providers.dart']);
  });

  test('no background or isolate entry point reads the model', () {
    for (final f in dart) {
      final src = f.readAsStringSync();
      final isBackground =
          src.contains('callbackDispatcher') ||
          src.contains("@pragma('vm:entry-point')");
      if (!isBackground) continue;
      expect(src, isNot(contains('ai_providers.dart')), reason: rel(f));
      expect(src, isNot(contains('edge_llm_service.dart')), reason: rel(f));
    }
  });
}
