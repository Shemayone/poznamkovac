import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:poznamkovac/epub/archiv.dart';
import 'package:poznamkovac/epub/epub.dart';
import 'package:poznamkovac/epub/styly.dart';

import 'epub_pomocne.dart';

void main() {
  Matcher chyba(String text) => throwsA(isA<ChybaEpub>().having((e) => e.text, 'text', contains(text)));

  group('archiv', () {
    test('přečte stisknuté i nestisknuté soubory', () {
      final dlouhy = utf8.encode([for (var i = 0; i < 9000; i++) 'řádek $i'].join('\n'));
      for (final stisknout in [true, false]) {
        final a = Archiv(zabal({'a/č.txt': dlouhy, 'prazdny': []}, stisknout: stisknout));
        expect(a.cti('a/č.txt'), dlouhy);
        expect(a.cti('prazdny'), isEmpty);
        expect(a.cti('jinde'), isNull);
      }
    });

    test('cizí začátek souboru nevadí', () {
      final a = Archiv(
        Uint8List.fromList([
          1,
          2,
          3,
          4,
          5,
          ...zabal({'a': utf8.encode('obsah')}),
        ]),
      );
      expect(utf8.decode(a.cti('a')!), 'obsah');
    });

    test('bomba se nerozbalí, ani když lže o velikosti', () {
      final nuly = Uint8List(5 * 1024 * 1024);
      final bomba = zabal({'a': nuly}, upravHlavicku: (_, h) => h.setUint32(24, 100, Endian.little));
      expect(bomba.length, lessThan(10000));
      expect(() => Archiv(bomba).cti('a'), chyba('poškozený'));
      final obri = zabal({
        'a': [1],
      }, upravHlavicku: (_, h) => h.setUint32(24, 0x7fffffff, Endian.little));
      expect(() => Archiv(obri).cti('a'), chyba('moc velká'));
    });

    test('cesty ven z archivu se zahodí', () {
      final a = Archiv(
        zabal({
          '../ven': [1],
          '/etc/passwd': [1],
          'a/../../b': [1],
          r'c\d': [1],
          'a/../dobry': [1],
        }),
      );
      expect(a.cesty, ['dobry']);
      expect(slozCestu('OPS/text/k.xhtml', '../obr/a%20b.png'), 'OPS/obr/a b.png');
      expect(slozCestu('OPS/k.xhtml', '../../a'), isNull);
      expect(slozCestu('OPS/k.xhtml', 'https://example.cz/a'), isNull);
      expect(slozCestu('OPS/k.xhtml', '//example.cz/a'), isNull);
    });

    test('poškozený soubor skončí srozumitelnou chybou', () {
      final dobry = zkusebniKniha();
      expect(() => Epub.otevri(Uint8List(0)), chyba('není EPUB'));
      expect(() => Epub.otevri(utf8.encode('%PDF-1.7 tohle je něco úplně jiného než kniha')), chyba('není EPUB'));
      expect(() => Epub.otevri(Uint8List.sublistView(dobry, 0, dobry.length ~/ 2)), throwsA(isA<ChybaEpub>()));
      expect(() => Epub.otevri(Uint8List.sublistView(dobry, 200)), throwsA(isA<ChybaEpub>()));
      // Změna kteréhokoli bajtu smí skončit jedině knihou, nebo vysvětlením.
      for (var i = 0; i < dobry.length; i += 13) {
        final zmeneny = Uint8List.fromList(dobry)..[i] ^= 0x5a;
        try {
          final e = Epub.otevri(zmeneny);
          for (var c = 0; c < e.casti.length; c++) {
            Epub.rozeber(e.podklady(c));
          }
        } on ChybaEpub {
          continue;
        }
      }
    });
  });

  group('kniha', () {
    final epub = Epub.otevri(zkusebniKniha());
    Kapitola kapitola(int i) => Epub.rozeber(epub.podklady(i));

    test('název, pořadí a obsah', () {
      expect(epub.nazev, 'Máj');
      expect(epub.autori, ['Karel Hynek Mácha']);
      expect(epub.casti.map((c) => c.cesta), ['OPS/text/první.xhtml', 'OPS/text/druhy.xhtml']);
      expect(epub.casti.map((c) => c.kroky), [
        [6, 4],
        [6, 8],
      ]);
      expect(epub.obsah.map((o) => (o.nazev, o.cast, o.znacka, o.uroven)), [
        ('1. zpěv', 0, '', 0),
        ('Jezero', 0, 'jezero', 1),
        ('2. zpěv', 1, '', 0),
      ]);
      expect(epub.podil(1, 1), 1);
      expect(epub.podil(0, 0), 0);
    });

    test('text bez skriptů, s vzhledem a odkazy jen dovnitř', () {
      final k = kapitola(0);
      expect(k.text, isNot(contains('skript')));
      expect(k.odstavce[0].druh, DruhOdstavce.nadpis);
      expect(k.odstavce[1].text, 'Byl pozdní večer – první máj –\nvečerní máj – byl lásky čas.*');
      expect(k.odstavce[1].useky.where((u) => u.tucne), hasLength(1));
      expect(k.odstavce[2].text, 'Jezero hladké v křovích stinných\u00a0zvučelo temně tajný bol,');
      expect(k.odstavce[2].useky.every((u) => u.kurziva), isTrue);
      final obrazky = [
        for (final o in k.odstavce)
          if (o.druh == DruhOdstavce.obrazek) o,
      ];
      expect(obrazky.single.obrazek, 'OPS/obr/maj.png');
      expect(obrazky.single.text, 'Jezero v noci');
      expect(epub.obrazek('OPS/obr/maj.png'), obrazek);
      expect(k.znacky['jezero'], k.odstavce[2].zacatek);
      final odkaz = k.odstavce[1].useky.last.odkaz!;
      expect(epub.cilOdkazu(epub.casti[0].cesta, odkaz), (cast: 1, znacka: 'pozn'));
      expect(epub.cilOdkazu(epub.casti[0].cesta, 'https://example.cz'), isNull);
      expect(epub.polozkaObsahu(0, 0, k)!.nazev, '1. zpěv');
      expect(epub.polozkaObsahu(0, k.text.length, k)!.nazev, 'Jezero');
    });

    test('starší obsah NCX', () {
      final s = souboryKnihy()
        ..['OPS/kniha.opf'] = utf8.encode('''
<package xmlns="http://www.idpf.org/2007/opf" version="2.0"><metadata/>
<manifest><item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
<item id="k2" href="text/druhy.xhtml" media-type="application/xhtml+xml"/></manifest>
<spine toc="ncx"><itemref idref="k2"/></spine></package>''')
        ..['OPS/toc.ncx'] = utf8.encode('''
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap><navPoint><navLabel><text>2. zpěv</text></navLabel>
<content src="text/druhy.xhtml#pozn"/></navPoint></navMap></ncx>''');
      expect(Epub.otevri(zabal(s)).obsah.single, (nazev: '2. zpěv', cast: 0, znacka: 'pozn', uroven: 0));
    });

    test('zamčená kniha se neotevře, zakódované písmo nevadí', () {
      String sifra(String a) =>
          '<encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container" xmlns:enc="http://www.w3.org/2001/04/xmlenc#">'
          '<enc:EncryptedData><enc:EncryptionMethod Algorithm="$a"/></enc:EncryptedData></encryption>';
      Uint8List kniha(String a) => zabal(souboryKnihy()..['META-INF/encryption.xml'] = utf8.encode(sifra(a)));
      expect(() => Epub.otevri(kniha('http://www.w3.org/2001/04/xmlenc#aes128-cbc')), chyba('zamčená'));
      expect(Epub.otevri(kniha('http://www.idpf.org/2008/embedding')).nazev, 'Máj');
    });

    test('chyby ve značkách a hluboké vnoření knihu neshodí', () {
      final k = rozeberKapitolu('<html><body><p>jedna <b>dvě</p><p>tři</b> & čtyři<div>pět');
      expect(k.odstavce.map((o) => o.text), ['jedna dvě', 'tři & čtyři', 'pět']);
      expect(rozeberKapitolu('${'<div>' * 5000}dno').text, isEmpty);
      final dlouhy = rozeberKapitolu(stranka('<p>${'slovo ' * 5000}</p>'));
      expect(dlouhy.odstavce.length, greaterThan(5));
      expect(dlouhy.odstavce[1].pokracovani, isTrue);
      expect(rozeberKapitolu('').odstavce, isEmpty);
    });

    test('seznamy, citace a řádky tabulky', () {
      final k = rozeberKapitolu(
        stranka(
          '<ol start="3"><li>a</li><li><p>b</p><p>c</p></li></ol><ul><li>d</li></ul>'
          '<blockquote><p>e</p></blockquote><table><tr><td>f</td><td>g</td></tr></table>',
        ),
      );
      expect(k.odstavce.map((o) => (o.odrazka, o.text)), [
        ('3.', 'a'), ('4.', 'b'), (null, 'c'), ('•', 'd'), (null, 'e'), (null, 'f   g'), //
      ]);
      expect(k.odstavce[4].odsazeni, 1);
    });
  });

  test('vzhled z CSS', () {
    final s = Styly.zCss(
      '@media screen { .a { font-weight: 700 } } p.a{text-align:right} h1,.B{font-style:italic} div p{display:none}',
    );
    expect(s.pro('p', ['a'], null).tucne, isTrue);
    expect(s.pro('p', ['a'], null).zarovnani, Zarovnani.vpravo);
    expect(s.pro('p', ['a'], 'font-weight: normal').tucne, isFalse);
    expect(s.pro('span', ['B'], null).kurziva, isTrue);
    expect(s.pro('p', [], null).skryte, isFalse);
    expect(Styly.zCss('@import url(a.css); .v{font-style:italic}').pro('p', ['v'], null).kurziva, isTrue);
    expect(Styly.zCss('/* neukončený {').pro('p', [], null).skryte, isFalse);
  });

  group('kotvy', () {
    final epub = Epub.otevri(zkusebniKniha());
    final k = Epub.rozeber(epub.podklady(0));
    Rozsah najdi(String t) => (od: k.text.indexOf(t), konec: k.text.indexOf(t) + t.length);

    test('CFI ukazuje na znak ve zdrojovém dokumentu', () {
      final r = najdi('večerní máj – byl lásky čas.');
      final m = k.misto(epub.casti[0].kroky, r, otisk: 'x')!;
      // Druhý prvek v <body> je skript, odstavec je třetí. Text za <br/> začíná odsazením.
      expect(m.cfi, 'epubcfi(/6/4!/4/6,/5:3,/5:31)');
      expect(k.najdi(m), r);
    });

    test('každý úsek se najde na stejném místě', () {
      for (var od = 0; od < 200; od += 3) {
        for (final delka in [1, 7, 60]) {
          final r = (od: od, konec: od + delka);
          final m = k.misto(epub.casti[0].kroky, r, otisk: 'x')!;
          final b = Kotva.zCfi(m.cfi)!;
          expect(Kotva(kniha: b.kniha, od: b.od, konec: b.konec).cfi, m.cfi);
          expect(epub.cast(b.kniha), 0);
          expect(k.text.substring(k.najdi(m)!.od, k.najdi(m)!.konec), m.citat);
        }
      }
    });

    test('místo bez textu a cizí CFI', () {
      for (final o in k.odstavce) {
        final r = (od: o.zacatek, konec: o.zacatek);
        expect(k.najdi(k.misto(epub.casti[0].kroky, r, otisk: 'x')!), r);
      }
      final cizi = Kotva.zCfi('epubcfi(/6/4[k1^]a]!/4[telo]/8[jezero]/1:7[Jez;s=a])')!;
      expect(cizi.kniha, [6, 4]);
      expect(k.pozice(cizi.od), k.text.indexOf('hladké'));
      for (final spatne in [
        '',
        'epubcfi()',
        'epubcfi(/6/4)',
        'epubcfi(/6/4!/4/x)',
        'epubcfi(/6/4!/4,/1:0)',
        '/6/4!/4',
      ]) {
        expect(Kotva.zCfi(spatne), isNull, reason: spatne);
      }
    });

    test('po opravě knihy se citát najde podle okolí', () {
      const stare = '<p>Láska. Byl máj, lásky čas.</p><p>Znovu máj, lásky hlas.</p>';
      final puvodni = rozeberKapitolu(stranka(stare));
      final od = puvodni.text.lastIndexOf('máj');
      final m = puvodni.misto([6, 2], (od: od, konec: od + 3), otisk: 'x')!;
      final nova = rozeberKapitolu(stranka('<h1>Nadpis</h1><p>Úvod o máji a máj.</p>$stare'));
      expect(nova.najdi(m)!.od, nova.text.lastIndexOf('máj'));
      expect(rozeberKapitolu(stranka('<p>Něco jiného</p>')).najdi(m), isNull);
      expect(Misto.zJson(jsonDecode(jsonEncode(m.doJson())))!.doJson(), m.doJson());
      expect(Misto.zJson({'cfi': 1}), isNull);
    });
  });
}
