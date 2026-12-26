import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poznamkovac/data/sklad.dart';
import 'package:poznamkovac/data/zaznam.dart';
import 'package:poznamkovac/main.dart';

import 'pomocne.dart';

void main() {
  Future<Sklad> spust(WidgetTester t, {double pismo = 1}) async {
    t.view.physicalSize = const Size(360, 720);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    t.platformDispatcher.textScaleFactorTestValue = pismo;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    final sklad = (await t.runAsync(() async => Sklad.otevri(await ZkusebniPlatforma.nova())))!;
    addTearDown(sklad.dispose);
    await t.pumpWidget(Aplikace(sklad: sklad));
    await t.pumpAndSettle();
    return sklad;
  }

  /// Zápis do databáze běží mimo falešný čas testu.
  Future<void> klepni(WidgetTester t, Finder f) async {
    // Dlouhé seznamy staví jen to, co je vidět, takže k položce může být potřeba dorolovat.
    for (var i = 0; i < 20 && f.evaluate().isEmpty; i++) {
      await t.drag(find.byType(Scrollable).last, const Offset(0, -200));
      await t.pumpAndSettle();
    }
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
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

  testWidgets('první blok, poznámka k němu a hledání', (t) async {
    final sklad = await spust(t);
    await klepni(t, find.text('Přidat první blok'));
    await klepni(t, find.widgetWithText(ChoiceChip, 'Dílo'));
    await t.enterText(find.byKey(const ValueKey('nazev-bloku')), 'Máj');
    await t.enterText(find.byKey(const ValueKey('pole-rok')), '1836');
    await klepni(t, find.text('Uložit blok'));
    expect(find.text('1836'), findsOneWidget);
    final maj = sklad.najdiBlok('dilo', 'maj')!;

    await klepni(t, find.text('Přidat zdroj'));
    await klepni(t, find.text('Uložit zdroj'));
    expect(find.text('Vyber soubor.'), findsOneWidget);
    await klepni(t, find.text('Poznámku'));
    await t.enterText(find.byKey(const ValueKey('text-poznamky')), 'Kolikrát zazní láska?');
    await klepni(t, find.text('Uložit zdroj'));
    expect(sklad.zdrojeBloku(maj.id).single.nazev, 'Kolikrát zazní láska?');
    expect(find.text('Kolikrát zazní láska?'), findsOneWidget);

    await klepni(t, find.byTooltip('Zpět'));
    await klepni(t, find.text('Hledat autora, dílo, směr…'));
    await t.enterText(find.byType(TextField), 'laska');
    await t.pumpAndSettle();
    expect(find.text('Zdroje · 1'), findsOneWidget);
  });

  testWidgets('kniha vyplněná ručně se zařadí pod dílo a autora', (t) async {
    final sklad = await spust(t);
    await t.runAsync(() async {
      await sklad.ulozBlok(typ: 'dilo', nazev: 'Kytice');
      await sklad.ulozBlok(typ: 'autor', nazev: 'Karel Jaromír Erben');
    });
    await t.pumpAndSettle();
    await klepni(t, find.text('Přidat'));
    await klepni(t, find.text('Knihu'));
    await klepni(t, find.text('Vyplnit ručně'));
    await t.enterText(find.byKey(const ValueKey('nazev-bloku')), 'Kytice');
    await t.enterText(find.byKey(const ValueKey('pole-autor')), 'Karel Jaromir Erben');
    await klepni(t, find.text('Uložit knihu'));
    final kniha = sklad.najdiBlok(typKniha, 'Kytice')!;
    expect(sklad.nadbloky(kniha.id).map((b) => b.nazev), ['Karel Jaromír Erben', 'Kytice']);
    expect(find.text('Přidat poznámku'), findsOneWidget);
  });

  testWidgets('nadblok jde přidat z výběru a rozkliknout', (t) async {
    final sklad = await spust(t);
    final maj = (await t.runAsync(() async {
      await sklad.ulozBlok(typ: 'autor', nazev: 'Mácha');
      return sklad.ulozBlok(typ: 'dilo', nazev: 'Máj');
    }))!;
    await t.pumpAndSettle();
    await klepni(t, find.text('Máj'));
    await klepni(t, find.text('Nadblok'));
    await klepni(t, find.widgetWithText(ListTile, 'Mácha'));
    expect(sklad.nadbloky(maj).single.nazev, 'Mácha');
    await klepni(t, find.text('Mácha'));
    expect(find.text('↓ Podbloky'), findsOneWidget);
    expect(sklad.casOtevreni(sklad.najdiBlok('autor', 'Mácha')!), greaterThan(0));
  });

  for (final pismo in [1.0, 2.0]) {
    testWidgets('obrazovky se vejdou na malý telefon, písmo ×$pismo', (t) async {
      final sklad = await spust(t, pismo: pismo);
      final id = (await t.runAsync(() async {
        final rod = await sklad.ulozBlok(typ: 'zanr', nazev: 'Lyrickoepická báseň s velmi dlouhým názvem');
        final id = await sklad.ulozBlok(
          typ: 'slohovy-utvar',
          nazev: 'Nejneobhospodařovávatelnější úvaha',
          popis: 'Popis',
          hodnoty: {'postup': 'úvahový'},
        );
        await sklad.spoj(nad: rod, pod: id);
        await sklad.ulozZdroj(druh: DruhZdroje.odkaz, nazev: 'Odkaz', url: 'https://example.cz/a', bloky: [id]);
        return id;
      }))!;
      await t.pumpAndSettle();
      await klepni(t, find.text(sklad.blok(id)!.nazev));
      await klepni(t, find.byTooltip('Upravit blok'));
      await klepni(t, find.byType(BackButton));
      await klepni(t, find.text('Přidat zdroj'));
      for (final z in ['Fotku', 'Odkaz', 'Poznámku', 'Knihu', 'Blok']) {
        await klepni(t, find.text(z).last);
      }
      await klepni(t, find.byTooltip('Zpět'));
      await klepni(t, find.byTooltip('Zpět'));
      await klepni(t, find.byTooltip('Nastavení'));
      await klepni(t, find.text('Upravit typy a jejich pole'));
      await klepni(t, find.text('Kniha'));
      expect(t.takeException(), isNull);
    });
  }
}
