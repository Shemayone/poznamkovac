import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poznamkovac/data/server.dart';
import 'package:poznamkovac/data/sklad.dart';
import 'package:poznamkovac/data/zaznam.dart';
import 'package:poznamkovac/main.dart';

import 'pomocne.dart';

void main() {
  late ZkusebniServer server;
  late ZkusebniPlatforma zarizeni;

  Map<String, Object?> ekniha({bool keStazeni = true, bool presna = true}) => {
    'id': '1',
    'nazev': 'Máj',
    'autori': ['Karel Hynek Mácha'],
    'zdroj': 'Městská knihovna v Praze',
    'stranka': 'https://www.mlp.cz/katalog/titul/1',
    'ke_stazeni': keStazeni,
    'presna': presna,
  };

  setUp(() {
    server = ZkusebniServer()
      ..eknihy = [ekniha()]
      ..eknihaVKnihovne = utf8.encode('obsah e-knihy');
  });

  Future<Sklad> otevri() async {
    zarizeni = await ZkusebniPlatforma.nova();
    final s = await Sklad.otevri(zarizeni, klient: server.klient);
    addTearDown(s.dispose);
    await s.prihlas(ZkusebniServer.adresa, ZkusebniServer.heslo);
    return s;
  }

  test('stažená e-kniha je v zařízení, zná původ a neztratí ho při úpravě', () async {
    final s = await otevri();
    final kniha = await s.ulozBlok(typ: typKniha, nazev: 'Máj');
    await s.stahniEknihu(kniha, '1');
    final z = s.zdrojeBloku(kniha).single;
    expect([z.nazev, z.jeEpub, z.puvod?.licence], ['Máj', true, 'Volné dílo.']);
    server.dostupny = false;
    expect(utf8.decode(await s.ctiSoubor(z.soubory.single.otisk)), 'obsah e-knihy');

    await s.ulozZdroj(id: z.id, druh: z.druh, nazev: 'Máj, čtenářský deník', bloky: z.bloky);
    final upraveny = s.zdroj(z.id)!;
    expect(upraveny.nazev, 'Máj, čtenářský deník');
    expect(upraveny.puvod?.stranka, 'https://www.mlp.cz/katalog/titul/1');
    expect(upraveny.soubory.single.nazev, 'Máj.epub');
  });

  test('když knihovna knihu nevydá, nic se neuloží', () async {
    final s = await otevri();
    final kniha = await s.ulozBlok(typ: typKniha, nazev: 'Máj');
    server.eknihaVKnihovne = null;
    await expectLater(s.stahniEknihu(kniha, '1'), throwsA(isA<ChybaServeru>()));
    expect(s.zdrojeBloku(kniha), isEmpty);
  });

  group('obrazovky', () {
    Future<Sklad> spust(WidgetTester t, {double pismo = 1}) async {
      t.view.physicalSize = const Size(360, 720);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
      t.platformDispatcher.textScaleFactorTestValue = pismo;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      final sklad = (await t.runAsync(otevri))!;
      await t.pumpWidget(Aplikace(sklad: sklad));
      await t.pumpAndSettle();
      return sklad;
    }

    Future<void> pockej(WidgetTester t) async {
      for (var i = 0; i < 5; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> klepni(WidgetTester t, Finder f) async {
      await t.ensureVisible(f);
      await t.pump();
      await t.tap(f);
      await pockej(t);
    }

    /// Dokončí synchronizaci, jinak by po testu zůstal běžet její odklad.
    Future<void> ukonci(WidgetTester t, Sklad s) async {
      await t.runAsync(s.synchronizuj);
      await t.pumpAndSettle(const Duration(seconds: 5));
      expect(t.takeException(), isNull);
    }

    setUpAll(() async {
      for (final (rodina, soubory) in [
        ('Inter', ['Inter_400Regular', 'Inter_600SemiBold', 'Inter_700Bold']),
        ('Nunito', ['Nunito_800ExtraBold', 'Nunito_900Black']),
      ]) {
        final l = FontLoader(rodina);
        for (final s in soubory) {
          l.addFont(rootBundle.load('assets/fonty/$s.ttf'));
        }
        await l.load();
      }
    });

    testWidgets('e-kniha se stáhne rovnou při přidání knihy', (t) async {
      final s = await spust(t);
      await klepni(t, find.text('Přidat'));
      await klepni(t, find.text('Knihu'));
      await t.enterText(find.byType(TextField), 'Máj');
      await klepni(t, find.byTooltip('Hledat'));
      expect(find.text('EPUB zdarma ke stažení'), findsOneWidget);
      await klepni(t, find.text('Karel Hynek Mácha'));
      await klepni(t, find.text('Uložit knihu'));
      final kniha = s.najdiBlok(typKniha, 'Máj')!;
      expect(s.zdrojeBloku(kniha.id).single.jeEpub, isTrue);
      expect(find.text('Volné dílo.'), findsOneWidget);
      await ukonci(t, s);
    });

    for (final pismo in [1.0, 2.0]) {
      testWidgets('stránka knihy nabídne stažení i náhradní cestu, písmo ×$pismo', (t) async {
        final s = await spust(t, pismo: pismo);
        server.eknihy = [ekniha(presna: false), ekniha(keStazeni: false)..['id'] = '2'];
        final id = (await t.runAsync(() => s.ulozBlok(typ: typKniha, nazev: 'Máj')))!;
        await t.pumpAndSettle();
        await klepni(t, find.text('Máj'));
        expect(find.text('Otevřít u knihovny'), findsOneWidget);
        await klepni(t, find.text('Najít e-knihu jinde'));
        expect(find.text('Hledat na Wikizdrojích'), findsOneWidget);
        expect(find.text('Vložit stažený EPUB'), findsOneWidget);

        server.eknihaVKnihovne = null;
        await klepni(t, find.text('Stáhnout EPUB'));
        expect(find.textContaining('nepodařilo stáhnout z knihovny'), findsOneWidget);
        server.eknihaVKnihovne = utf8.encode('obsah');
        await klepni(t, find.text('Stáhnout EPUB'));
        expect(s.zdrojeBloku(id).single.puvod?.nazev, 'Městská knihovna v Praze');
        expect(find.text('Odkud je e-kniha'), findsOneWidget);
        expect(find.text('Stáhnout EPUB'), findsNothing);
        await ukonci(t, s);
      });
    }
  });
}
