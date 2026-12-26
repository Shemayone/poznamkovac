import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poznamkovac/data/cteni.dart';
import 'package:poznamkovac/data/sklad.dart';
import 'package:poznamkovac/data/zaznam.dart';
import 'package:poznamkovac/epub/epub.dart';
import 'package:poznamkovac/main.dart';
import 'package:poznamkovac/prvky/ekniha.dart';

import 'epub_pomocne.dart';
import 'pomocne.dart';

void main() {
  setUpAll(() async {
    for (final (rodina, soubory) in [
      ('Inter', ['Inter_400Regular', 'Inter_600SemiBold', 'Inter_700Bold']),
      ('Nunito', ['Nunito_800ExtraBold', 'Nunito_900Black']),
      ('Literata', ['Literata_400Regular', 'Literata_400Regular_Italic', 'Literata_700Bold']),
    ]) {
      final l = FontLoader(rodina);
      for (final s in soubory) {
        l.addFont(rootBundle.load('assets/fonty/$s.ttf'));
      }
      await l.load();
    }
  });

  /// Práce s databází běží mimo falešný čas testu.
  Future<void> dobehni(WidgetTester t) async {
    // Dokud se kniha načítá, točí se kolečko a pumpAndSettle by nikdy neskončilo.
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await t.pumpAndSettle();
  }

  Future<(Sklad, String)> spust(WidgetTester t, {double pismo = 1, Uint8List? epub}) async {
    t.view.physicalSize = const Size(360, 720);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    t.platformDispatcher.textScaleFactorTestValue = pismo;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    final (sklad, id) = (await t.runAsync(() async {
      final s = await Sklad.otevri(await ZkusebniPlatforma.nova());
      final id = await s.ulozBlok(typ: typKniha, nazev: 'Máj');
      await pridejEpub(s, s.blok(id)!, (nazev: 'maj', data: epub ?? zkusebniKniha()));
      return (s, id);
    }))!;
    addTearDown(sklad.dispose);
    await t.pumpWidget(Aplikace(sklad: sklad));
    await t.pumpAndSettle();
    await t.tap(find.text('Máj'));
    await dobehni(t);
    return (sklad, id);
  }

  Future<void> klepni(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await dobehni(t);
  }

  Finder text(String t) => find.textContaining(t, findRichText: true);
  String otisk(Sklad s, String kniha) => s.eknihyBloku(kniha).single.soubor.otisk;

  testWidgets('kniha se otevře a pamatuje si místo i vzhled', (t) async {
    final (sklad, id) = await spust(t);
    expect(sklad.eknihyBloku(id).single.soubor.nazev, 'maj.epub');
    expect(find.text('EPUB je stažený, jde číst i offline'), findsOneWidget);
    await klepni(t, find.text('Číst'));
    expect(text('Byl pozdní večer'), findsOneWidget);
    expect(find.text('1. zpěv'), findsOneWidget);
    // Samotné otevření ještě není čtení.
    expect(sklad.mistoCteni(otisk(sklad, id)), isNull);

    await klepni(t, find.byTooltip('Vzhled textu'));
    await klepni(t, find.byTooltip('Větší písmo'));
    await klepni(t, find.text('Noc'));
    await t.drag(text('Byl pozdní večer'), const Offset(0, -900));
    await t.pumpAndSettle();
    expect(text('Byl pozdní večer'), findsNothing);
    final videt = [
      for (var i = 1; i <= 40; i++)
        if (text('Verš číslo $i,').evaluate().isNotEmpty) i,
    ];
    await klepni(t, find.byTooltip('Zpět na knihu'));

    final misto = sklad.mistoCteni(otisk(sklad, id))!;
    expect(misto.podil, inInclusiveRange(0.05, 0.9));
    expect(misto.kapitola, 'Jezero');
    await klepni(t, find.text('Číst dál'));
    expect(text('Byl pozdní večer'), findsNothing);
    expect(text('Verš číslo ${videt[1]},'), findsOneWidget);
    expect(await t.runAsync(sklad.vzhledCteni), (motiv: 'Noc', pismo: 20.0));
  });

  testWidgets('změna písma nechá na obrazovce stejné místo', (t) async {
    final (_, _) = await spust(t);
    await klepni(t, find.text('Číst'));
    await klepni(t, find.byTooltip('Vzhled textu'));
    await t.drag(text('Byl pozdní večer'), const Offset(0, -1500));
    await t.pumpAndSettle();
    int prvni() => [
      for (var i = 1; i <= 40; i++)
        if (text('Verš číslo $i,').evaluate().isNotEmpty && t.getBottomLeft(text('Verš číslo $i,')).dy > 170) i,
    ].first;
    final pred = prvni();
    for (var i = 0; i < 4; i++) {
      await klepni(t, find.byTooltip('Větší písmo'));
    }
    expect(prvni(), closeTo(pred, 1));
    await klepni(t, find.byTooltip('Zpět na knihu'));
  });

  testWidgets('kapitoly, obsah, záložka a odkaz s návratem', (t) async {
    final (sklad, id) = await spust(t);
    await klepni(t, find.text('Číst'));
    await klepni(t, find.byTooltip('Přidat záložku'));
    expect(find.byTooltip('Odebrat záložku'), findsOneWidget);
    expect(sklad.zalozky(otisk(sklad, id)).single.misto.kapitola, '1. zpěv');

    await klepni(t, find.byTooltip('Obsah, záložky a poznámky'));
    await klepni(t, find.text('2. zpěv'));
    expect(text('Klesla hvězda'), findsOneWidget);
    expect(find.text('Konec knihy'), findsOneWidget);
    expect(find.text('100 %'), findsOneWidget);
    expect(find.byTooltip('Přidat záložku'), findsOneWidget);
    await klepni(t, find.text('Zpět na místo čtení'));
    expect(text('Byl pozdní večer'), findsOneWidget);

    await klepni(t, find.byTooltip('Obsah, záložky a poznámky'));
    await klepni(t, find.text('Záložky'));
    await klepni(t, find.byTooltip('Smazat záložku'));
    expect(sklad.zalozky(otisk(sklad, id)), isEmpty);
    await t.tapAt(const Offset(180, 20));
    await dobehni(t);
    await klepni(t, find.byTooltip('Zpět na knihu'));
  });

  testWidgets('poznámka k označenému textu', (t) async {
    final (sklad, id) = await spust(t);
    await klepni(t, find.text('Číst'));
    await t.longPressAt(t.getTopLeft(text('Jezero hladké')) + const Offset(20, 12));
    await dobehni(t);
    await klepni(t, find.text('Poznámka k označenému'));
    await t.enterText(find.byKey(const ValueKey('text-poznamky-v-knize')), 'Zlom nálady');
    await klepni(t, find.text('Uložit'));
    final z = sklad.zdrojeBloku(id).firstWhere((z) => z.druh == DruhZdroje.poznamka);
    expect(z.misto!.citat, 'Jezero');
    expect(z.misto!.kapitola, 'Jezero');
    expect(z.nazev, 'Zlom nálady');
    expect(sklad.hledej('jezero').zdroje.single.id, z.id);

    // Klepnutí na zvýrazněné místo ji znovu otevře.
    await t.tapAt(t.getTopLeft(text('Jezero hladké')) + const Offset(20, 12));
    await dobehni(t);
    expect(find.widgetWithText(TextField, 'Zlom nálady'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Zlom nálady, ukázat kontrast');
    await klepni(t, find.byTooltip('Zavřít poznámku'));
    expect(find.text('Zahodit změny?'), findsOneWidget);
    await klepni(t, find.text('Nechat'));
    await klepni(t, find.text('Uložit'));
    await klepni(t, find.byTooltip('Zpět na knihu'));

    await t.runAsync(
      () => sklad.ulozZdroj(
        druh: DruhZdroje.poznamka,
        nazev: 'Okopírovat',
        text: 'Okopírovat',
        strana: '24',
        bloky: [id],
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Tištěná, s. 24'), findsOneWidget);
    await klepni(t, find.text('E-kniha'));
    expect(find.text('Tištěná, s. 24'), findsNothing);
    await klepni(t, find.text('Zlom nálady, ukázat kontrast'));
    expect(text('Jezero hladké'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Zlom nálady, ukázat kontrast'), findsOneWidget);
    await klepni(t, find.byTooltip('Smazat poznámku'));
    await klepni(t, find.text('Smazat'));
    expect(sklad.poznamkyVKnize(otisk(sklad, id)), isEmpty);
  });

  testWidgets('poškozená kapitola skončí vysvětlením', (t) async {
    final kniha = zkusebniKniha();
    final (sklad, id) = await spust(t);
    // Stejný soubor v zařízení, jen s poškozeným obsahem.
    await t.runAsync(() async {
      final data = Uint8List.fromList(kniha)..fillRange(60, kniha.length, 0);
      final z = sklad.eknihyBloku(id).single.zdroj;
      await sklad.smazZdroj(z.id);
      await sklad.ulozZdroj(
        druh: DruhZdroje.soubor,
        nazev: 'Vadná',
        bloky: [id],
        nove: [(nazev: 'x.epub', data: data)],
      );
    });
    await t.pumpAndSettle();
    await klepni(t, find.text('Číst'));
    expect(find.text('Tenhle soubor není EPUB.'), findsOneWidget);
    final chyba = await t.runAsync(() async {
      try {
        await pridejEpub(sklad, sklad.blok(id)!, (nazev: 'a.epub', data: Uint8List(40)));
      } on ChybaEpub catch (e) {
        return e.text;
      }
    });
    expect(chyba, 'Tenhle soubor není EPUB.');
  });

  testWidgets('čtečka se vejde na malý telefon s dvojnásobným písmem', (t) async {
    final (_, _) = await spust(t, pismo: 2);
    await klepni(t, find.text('Číst'));
    await klepni(t, find.byTooltip('Vzhled textu'));
    await t.longPressAt(t.getTopLeft(text('Byl pozdní večer')) + const Offset(20, 12));
    await dobehni(t);
    await klepni(t, find.text('Poznámka k označenému'));
    await klepni(t, find.text('Uložit'));
    await klepni(t, find.byTooltip('Obsah, záložky a poznámky'));
    await klepni(t, find.text('Záložky'));
    await klepni(t, find.text('Poznámky'));
    expect(t.takeException(), isNull);
  });

  group('data', () {
    test('místo čtení, záložky a poznámky se přenesou na druhé zařízení', () async {
      final server = ZkusebniServer();
      Future<Sklad> zarizeni() async {
        final s = await Sklad.otevri(await ZkusebniPlatforma.nova(), klient: server.klient);
        addTearDown(s.dispose);
        await s.prihlas(ZkusebniServer.adresa, ZkusebniServer.heslo);
        return s;
      }

      final a = await zarizeni();
      final id = await a.ulozBlok(typ: typKniha, nazev: 'Máj');
      await pridejEpub(a, a.blok(id)!, (nazev: 'maj.epub', data: zkusebniKniha()));
      final m = Misto(
        otisk: otisk(a, id),
        cfi: 'epubcfi(/6/4!/4/6/1:4)',
        citat: 'pozdní',
        kapitola: '1. zpěv',
        podil: 0.1,
      );
      await a.ulozMistoCteni(m);
      await a.pridejZalozku(m);
      final p = await a.ulozPoznamkuKMistu(misto: m, text: 'Kdy?', bloky: [id]);
      await a.synchronizuj();

      final b = await zarizeni();
      expect(b.mistoCteni(m.otisk)!.cfi, m.cfi);
      expect(b.zalozky(m.otisk).single.misto.citat, 'pozdní');
      expect(b.zdroj(p)!.misto!.doJson(), m.doJson());
      expect(b.eknihaMista(b.zdroj(p)!.misto!), isNotNull);

      // Běžná úprava zdroje místo v knize ani neznámé údaje neztratí.
      await b.ulozZdroj(id: p, druh: DruhZdroje.poznamka, nazev: 'Vlastní název', text: 'Kdy přesně?', bloky: [id]);
      expect(b.zdroj(p)!.misto!.cfi, m.cfi);
      await b.ulozPoznamkuKMistu(id: p, misto: m, text: 'Kdy?', bloky: const []);
      expect(b.zdroj(p)!.nazev, 'Vlastní název');
      expect(b.zdroj(p)!.bloky, [id]);
    });
  });
}
