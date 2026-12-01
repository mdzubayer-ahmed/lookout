import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/display_name.dart';

void main() {
  _hardeningTests();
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

  test('a long run of combining marks is refused', () {
    final stacked = 'a${'́' * 5000}';
    expect(member(stacked), isNull);
    expect(member('á̂̃'), isNull);
    expect(member('á̂'), isNotNull);
    // 30 graphemes of 2 marks each stay under 120 code units.
    expect(member('á̂' * 30), isNotNull);
  });

  test('the UTF-16 length is capped at 4 per allowed character', () {
    expect(member('\u{1F600}' * 30), isNotNull); // 60 units
    expect(member('á̂' * 31), isNull); // over 30 graphemes
    expect(DisplayName.board('\u{1F1E8}\u{1F1E6}' * 60), isNotNull);
    expect(DisplayName.board('\u{1F1E8}\u{1F1E6}' * 61), isNull);
  });

  test('each extra invisible code point is stripped', () {
    final points = <int>[
      0x00AD,
      0x034F,
      0x061C,
      0x180E,
      0x2060,
      0x2061,
      0x2062,
      0x2063,
      0x2064,
      0x206A,
      0x206B,
      0x206C,
      0x206D,
      0x206E,
      0x206F,
      0xFFF9,
      0xFFFA,
      0xFFFB,
      0xFE00,
      0xFE0F,
      0xE0001,
      0xE0020,
      0xE007F,
      0xE0100,
      0xE01EF,
      0xD800,
      0xE000,
      0xF8FF,
    ];
    for (final p in points) {
      final c = String.fromCharCode(p);
      expect(member('A${c}na'), 'Ana', reason: 'U+${p.toRadixString(16)}');
    }
  });

  test('blank fillers alone leave an empty name that is refused', () {
    for (final p in [0x115F, 0x1160, 0x3164, 0xFFA0, 0x2800]) {
      final c = String.fromCharCode(p);
      expect(member(c), isNull, reason: 'U+${p.toRadixString(16)}');
      expect(member(' $c$c '), isNull);
    }
  });

  test('line and paragraph separators become a space', () {
    expect(member('Ana\u2028Lee\u2029X'), 'Ana Lee X');
  });

  test('hidden characters between spaces do not leave double spaces', () {
    expect(member('Ana ​ Lee'), 'Ana Lee');
  });

  group('isTaken', () {
    test('hidden characters do not make a different name', () {
      for (final p in [0x2060, 0x061C, 0x200B, 0x00AD, 0x034F, 0xFE0F]) {
        expect(
          DisplayName.isTaken('A${String.fromCharCode(p)}na', ['Ana']),
          isTrue,
          reason: 'U+${p.toRadixString(16)}',
        );
      }
    });

    test('NFC and NFD forms of an accented name collide', () {
      expect(DisplayName.isTaken('José', ['José']), isTrue);
      expect(DisplayName.isTaken('José', ['José']), isTrue);
    });

    test('unsanitised stored names still collide with their clean form', () {
      expect(DisplayName.isTaken('Ana Lee', [' Ana \t Lee​ ']), isTrue);
    });

    test('different names do not collide', () {
      expect(DisplayName.isTaken('Ana', ['Anna', 'Ava']), isFalse);
    });
  });
}

void _hardeningTests() {
  group('hardening', () {
    test('a name whose key is empty is refused', () {
      // A lone combining mark survives cleaning but its key is empty.
      expect(DisplayName.board('́'), isNull);
      expect(DisplayName.member('́̂'), isNull);
      expect(DisplayName.key('́'), isEmpty);
      expect(DisplayName.member('Á'), isNotNull);
    });

    test('Default_Ignorable_Code_Point characters are stripped', () {
      final ignorable = <int>[
        0x00AD, 0x034F, 0x061C, 0x115F, 0x1160, 0x17B4, 0x17B5, //
        0x180B, 0x180C, 0x180D, 0x180E, 0x180F, 0x200B, 0x200F, 0x202A,
        0x202E, 0x2060, 0x2064, 0x2065, 0x206F, 0x3164, 0xFE00, 0xFE0F,
        0xFEFF, 0xFFA0, 0xFFF0, 0xFFF8, 0x1BCA0, 0x1BCA3, 0xE0001, 0xE0020,
        0xE007F, 0xE0100, 0xE01EF,
      ];
      for (final cp in ignorable) {
        final c = String.fromCharCode(cp);
        expect(DisplayName.board('A${c}B'), 'AB', reason: cp.toRadixString(16));
        expect(DisplayName.key('A${c}B'), 'ab', reason: cp.toRadixString(16));
        expect(DisplayName.board(c), isNull, reason: cp.toRadixString(16));
      }
    });

    test('key() caps its input so a huge name stays cheap', () {
      final huge = 'a' * 1000000;
      expect(DisplayName.key(huge).length, lessThanOrEqualTo(1024));
      // Two huge names differing only past the cap are the same key, which
      // is safe: a real name is at most 240 code units.
      expect(DisplayName.key('${'a' * 5000}x'), DisplayName.key('a' * 5000));
    });
  });
}
