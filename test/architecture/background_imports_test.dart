import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/import_closure.dart';

/// The background isolate must stay small: no UI, routing, Material or
/// model code reachable from the dispatcher (ADR-0007, ADR-0008).
const backgroundEntry = 'lib/data/services/background_dispatcher.dart';

/// On-device model files that must never load in the WorkManager isolate.
const modelFiles = {
  'data/services/edge_engine.dart',
  'data/services/edge_llm_service.dart',
  'data/services/model_downloader.dart',
  'data/services/llm_service.dart',
};

void main() {
  test('background_dispatcher reaches no ui, routing, material or ai code', () {
    expect(File(backgroundEntry).existsSync(), isTrue);
    final closure = importClosure(backgroundEntry);
    final files = closure.files;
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
    expect(files.intersection(modelFiles), isEmpty);
    for (final e in closure.packages) {
      expect(e, isNot(startsWith('package:flutter/material')));
      expect(e, isNot(startsWith('package:go_router')));
      expect(e, isNot(contains('flutter_edge_ai')));
      expect(e, isNot(contains('flutter_gemma')));
    }
  });
}
