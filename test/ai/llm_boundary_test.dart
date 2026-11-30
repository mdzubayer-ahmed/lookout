import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/import_closure.dart';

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

  test('the real background entry never reaches the model', () {
    const entry = 'lib/data/services/background_dispatcher.dart';
    // If the dispatcher moves, this guard must move with it.
    expect(File(entry).existsSync(), isTrue, reason: '$entry is missing');
    final closure = importClosure(entry);
    expect(closure.files, contains('data/services/background_dispatcher.dart'));
    for (final f in [
      'data/repositories/ai_providers.dart',
      'data/services/edge_engine.dart',
      'data/services/edge_llm_service.dart',
      'data/services/model_downloader.dart',
      'data/services/llm_service.dart',
    ]) {
      expect(closure.files, isNot(contains(f)), reason: f);
    }
    for (final p in closure.packages) {
      expect(p, isNot(contains('flutter_edge_ai')), reason: p);
      expect(p, isNot(contains('connectivity_plus')), reason: p);
    }
  });
}
