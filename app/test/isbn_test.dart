import 'package:flutter_test/flutter_test.dart';
import 'package:poznamkovac/data/isbn.dart';

void main() {
  test('ISBN z čárového kódu', () {
    expect(overKod('9788024711164'), (isbn: '9788024711164', duvod: null));
    expect(overKod('978-80-247-1116-4').isbn, '9788024711164');
    expect(overKod('9791090636071').isbn, '9791090636071');
  });

  test('jiný kód se odmítne s důvodem', () {
    String? duvod(String kod) {
      final k = overKod(kod);
      expect(k.isbn, isNull, reason: kod);
      return k.duvod;
    }

    // Běžné zboží se správnou kontrolní číslicí.
    expect(duvod('8594001022052'), startsWith('Tohle není ISBN'));
    expect(duvod('9788024711165'), startsWith('Kód se nepřečetl'));
    expect(duvod('9771234567003'), contains('časopisu'));
    expect(duvod('9790260000438'), contains('not'));
    for (final k in ['', '978', '97880247111640', 'KN-000123', '97880247111٦4', 'https://example.cz/9788024711164']) {
      expect(duvod(k), startsWith('Tohle není ISBN'), reason: k);
    }
  });

  test('kontrolní číslice odhalí každou změněnou číslici', () {
    const kod = '9788024711164';
    expect(platnyEan13(kod), isTrue);
    for (var i = 0; i < 13; i++) {
      for (var c = 0; c < 10; c++) {
        if (kod[i] == '$c') continue;
        expect(platnyEan13(kod.replaceRange(i, i + 1, '$c')), isFalse);
      }
    }
  });

  test('ISBN napsané rukou', () {
    expect(isbnZTextu(' 978 80–247–1116–4 '), '9788024711164');
    expect(isbnZTextu('0-8044-2957-x'), '080442957X');
    expect(isbnZTextu('0-8044-2957-1'), isNull);
    expect(isbnZTextu('Kytice'), isNull);
    expect(isbnZTextu(''), isNull);
  });
}
