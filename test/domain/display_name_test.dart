import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/display_name.dart';

void main() {
  String? member(String s) => DisplayName.member(s);

  test('trims and collapses whitespace, tabs and line breaks', () {
    expect(member('  Ana \t\n  Lee  '), 'Ana Lee');
  });

  test('strips C0 and C1 controls', () {
    expect(member('A\u0000n\u0007a\u007F\u0085\u009F'), 'Ana');
  });

  test('strips zero-width, direction, isolate and BOM characters', () {
    for (final c in [
      '\u200B', '\u200C', '\u200D', '\u200E', '\u200F', //
      '\u202A', '\u202B', '\u202C', '\u202D', '\u202E',
      '\u2066', '\u2067', '\u2068', '\u2069', '\uFEFF',
    ]) {
      expect(member('A${c}na'), 'Ana', reason: 'U+${c.codeUnitAt(0)}');
    }
  });

  test('a name of only invisible characters is rejected', () {
    expect(member('\u200B \u202E\u0000'), isNull);
    expect(member('   '), isNull);
  });

  test('length counts user-perceived characters after cleaning', () {
    expect(member('a' * 30), isNotNull);
    expect(member('a' * 31), isNull);
    expect(member('${'a' * 30}\u200B'), isNotNull);
    expect(DisplayName.board('b' * 60), isNotNull);
    expect(DisplayName.board('b' * 61), isNull);
    expect(member('🇨🇦' * 30), isNotNull);
  });

  test('isTaken ignores case', () {
    expect(DisplayName.isTaken('maya', ['Ana', 'MAYA']), isTrue);
    expect(DisplayName.isTaken('Mayo', ['Ana', 'Maya']), isFalse);
  });
}
