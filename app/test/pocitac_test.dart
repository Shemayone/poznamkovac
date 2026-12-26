import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poznamkovac/data/sklad.dart';
import 'package:poznamkovac/data/zaznam.dart';
import 'package:poznamkovac/main.dart';
import 'package:poznamkovac/obrazovky/blok.dart';
import 'package:poznamkovac/obrazovky/trasy.dart';
import 'package:poznamkovac/obrazovky/typ.dart';
import 'package:poznamkovac/pocitac/ram.dart';
import 'package:poznamkovac/pocitac/stranka_bloku.dart';

import 'pomocne.dart';

typedef Data = ({Sklad sklad, String smer, String autor, String maj, String vilem});

void main() {
  void okno(WidgetTester t, double sirka) => t.view.physicalSize = Size(sirka, sirka < 600 ? 720 : 900);

  Future<Data> spust(WidgetTester t, {double sirka = 1440, double pismo = 1, String Function(Data)? adresa}) async {
    t.view.devicePixelRatio = 1;
    okno(t, sirka);
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    t.platformDispatcher.textScaleFactorTestValue = pismo;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    final data = (await t.runAsync(() async {
      final sklad = await Sklad.otevri(await ZkusebniPlatforma.nova());
      final smer = await sklad.ulozBlok(typ: 'smer', nazev: 'Romantismus');
      final autor = await sklad.ulozBlok(typ: 'autor', nazev: 'Karel Hynek Mácha');
      final maj = await sklad.ulozBlok(
        typ: 'dilo',
        nazev: 'Máj',
        popis: 'Lyrickoepická báseň',
        hodnoty: {'rok': '1836', 'druh': 'lyrika'},
      );
      final vilem = await sklad.ulozBlok(typ: 'postava', nazev: 'Vilém');
      await sklad.spoj(nad: smer, pod: autor);
      await sklad.spoj(nad: smer, pod: maj);
      await sklad.spoj(nad: autor, pod: maj);
      await sklad.spoj(nad: maj, pod: vilem);
      Future<void> poznamka(String nazev, String text, String blok) =>
          sklad.ulozZdroj(druh: DruhZdroje.poznamka, nazev: nazev, text: text, bloky: [blok]);
      await poznamka('Otázky k rozboru do hodiny', 'Kolikrát zazní láska?', maj);
      await sklad.ulozZdroj(druh: DruhZdroje.odkaz, nazev: 'Rozbor – video', url: 'https://example.cz/a', bloky: [maj]);
      await poznamka('Charakteristika Viléma', 'Loupežník', vilem);
      return (sklad: sklad, smer: smer, autor: autor, maj: maj, vilem: vilem);
    }))!;
    addTearDown(data.sklad.dispose);
    if (adresa != null) t.platformDispatcher.defaultRouteNameTestValue = adresa(data);
    await t.pumpWidget(Aplikace(sklad: data.sklad));
    await t.pumpAndSettle();
    return data;
  }

  Future<void> klikni(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
  }

  Future<void> ctrlK(WidgetTester t) async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
  }

  Finder radek(String nazev) => find.descendant(of: find.byType(StrankaBloku), matching: find.text(nazev));
  final tabulka = find.text('Soubory a zdroje');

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

  for (final sirka in [360.0, 900.0, 1024.0, 1440.0]) {
    for (final pismo in [1.0, 2.0]) {
      testWidgets('všechno se vejde na ${sirka.round()} px, písmo ×$pismo', (t) async {
        final d = await spust(t, sirka: sirka, pismo: pismo, adresa: (d) => Adresy.blok(d.maj));
        expect(find.byType(RamPocitace), sirka >= 900 ? findsOneWidget : findsNothing);
        expect(find.text('1836'), findsOneWidget);
        await t.runAsync(() async {
          final id = await d.sklad.ulozBlok(
            typ: 'slohovy-utvar',
            nazev: 'Nejneobhospodařovávatelnější úvaha s velmi dlouhým názvem',
          );
          await d.sklad.spoj(nad: id, pod: d.smer);
          await d.sklad.spoj(nad: d.maj, pod: id);
        });
        await t.pumpAndSettle();
        final nav = t.state<NavigatorState>(find.byType(Navigator));
        for (final o in [const TypObrazovka('dilo'), const TypObrazovka('zanr'), BlokObrazovka(d.vilem)]) {
          nav.push(trasa<void>(nav.context, o));
          await t.pumpAndSettle();
        }
        await klikni(t, sirka >= 900 ? find.text('Přidat') : find.text('Přidat zdroj'));
        expect(find.text('Co přidáváš?'), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('z typu na blok, výběr v tabulce, řazení a podbloky', (t) async {
    await spust(t);
    await klikni(t, find.byKey(const ValueKey('typ-dilo')));
    expect(find.text('1 blok'), findsOneWidget);
    await klikni(t, find.descendant(of: find.byType(GridView), matching: find.text('Máj')));
    expect(tabulka, findsOneWidget);

    await klikni(t, radek('Otázky k rozboru do hodiny').first);
    expect(find.text('Kolikrát zazní láska?'), findsOneWidget);

    double y(String nazev) => t.getTopLeft(radek(nazev).first).dy;
    await klikni(t, find.text('Název'));
    expect(y('Charakteristika Viléma'), lessThan(y('Otázky k rozboru do hodiny')));
    await klikni(t, find.text('Název'));
    expect(y('Charakteristika Viléma'), greaterThan(y('Otázky k rozboru do hodiny')));

    await klikni(t, find.byType(Checkbox));
    expect(radek('Charakteristika Viléma'), findsNothing);
    await klikni(t, find.byType(Checkbox));
    expect(radek('Charakteristika Viléma'), findsOneWidget);
    // Odkaz v tabulce i v poli Podbloky vede na blok.
    await klikni(t, radek('Vilém').last);
    expect(find.text('Loupežník'), findsOneWidget);
  });

  testWidgets('změna šířky nezahodí rozepsané ani otevřený blok', (t) async {
    await spust(t, adresa: (d) => Adresy.blok(d.maj));
    await klikni(t, find.text('Přidat'));
    await klikni(t, find.text('Poznámku'));
    final text = find.byKey(const ValueKey('text-poznamky'));
    await t.enterText(text, 'Rozepsaná věta');
    for (final sirka in [360.0, 1440.0, 900.0]) {
      okno(t, sirka);
      await t.pumpAndSettle();
      expect(find.text('Rozepsaná věta'), findsOneWidget);
    }

    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Zahodit rozepsané?'), findsOneWidget);
    await klikni(t, find.text('Pokračovat'));
    expect(find.text('Rozepsaná věta'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    await klikni(t, find.text('Zahodit'));
    expect(text, findsNothing);
    expect(find.text('1836'), findsOneWidget);

    okno(t, 360);
    await t.pumpAndSettle();
    expect(find.byType(RamPocitace), findsNothing);
    expect(find.text('1836'), findsOneWidget);
  });

  testWidgets('formulář otevřený na úzkém okně jde po roztažení zavřít klávesou', (t) async {
    await spust(t, sirka: 360, adresa: (d) => Adresy.blok(d.maj));
    await klikni(t, find.text('Přidat zdroj'));
    okno(t, 1440);
    await t.pumpAndSettle();
    expect(find.text('Co přidáváš?'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Co přidáváš?'), findsNothing);
    expect(tabulka, findsOneWidget);
  });

  testWidgets('uložená poznámka zavře okno bez ptaní a je v tabulce', (t) async {
    await spust(t, adresa: (d) => Adresy.blok(d.maj));
    await klikni(t, find.text('Přidat'));
    await klikni(t, find.text('Poznámku'));
    await t.enterText(find.byKey(const ValueKey('text-poznamky')), 'Nová poznámka');
    await klikni(t, find.text('Uložit zdroj'));
    expect(find.text('Zahodit rozepsané?'), findsNothing);
    expect(radek('Nová poznámka'), findsWidgets);
  });

  testWidgets('Ctrl+K hledá, Enter otevře první výsledek a Escape hledání zruší', (t) async {
    await spust(t);
    await ctrlK(t);
    t.testTextInput.enterText('loupez');
    await t.pumpAndSettle();
    expect(find.text('Zdroje · 1'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Zdroje · 1'), findsNothing);

    await ctrlK(t);
    t.testTextInput.enterText('macha');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(find.widgetWithText(StrankaBloku, 'Karel Hynek Mácha'), findsOneWidget);
  });

  testWidgets('Tab projde lištu, pak nabídku a pak stránku', (t) async {
    await spust(t, adresa: (d) => Adresy.blok(d.maj));
    final poradi = <String>[];
    String kde() {
      final c = FocusManager.instance.primaryFocus!.context!;
      if (c.findAncestorWidgetOfExactType<StrankaBloku>() != null) return 'stránka';
      final klic = <String>[];
      c.visitAncestorElements((e) {
        if (e.widget.key case ValueKey<String>(:final value)) klic.add(value);
        return true;
      });
      return klic.any((k) => k.startsWith('typ-') || k.startsWith('posledni-')) ? 'nabídka' : 'ostatní';
    }

    for (var i = 0; i < 40; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      final k = kde();
      if (k != 'ostatní' && (poradi.isEmpty || poradi.last != k)) poradi.add(k);
      if (k == 'stránka') break;
    }
    expect(poradi, ['nabídka', 'stránka']);
  });

  testWidgets('adresa bloku se hlásí prohlížeči a zpátky vede na úvod', (t) async {
    final hlasene = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, (c) async {
      if (c.method == 'routeInformationUpdated') hlasene.add((c.arguments as Map)['uri'] as String);
      return null;
    });
    final d = await spust(t, adresa: (d) => Adresy.blok(d.maj));
    expect(tabulka, findsOneWidget);
    await klikni(t, radek('Karel Hynek Mácha').first);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(hlasene.skipWhile((a) => a != Adresy.blok(d.autor)), [Adresy.blok(d.autor), Adresy.blok(d.maj), '/']);
  });

  test('neznámá adresa vede na úvod', () {
    expect(Adresy.obrazovka('/'), isNull);
    expect(Adresy.obrazovka('/neco/jineho'), isNull);
    expect(Adresy.obrazovka('/blok/a%2Fb'), isA<BlokObrazovka>().having((o) => o.id, 'id', 'a/b'));
    expect(Adresy.obrazovka(Adresy.typ('slohovy-utvar')), isA<TypObrazovka>());
  });

  test('cesta z nadbloků je nejdelší možná a kruh ji nezacyklí', () async {
    final sklad = await Sklad.otevri(await ZkusebniPlatforma.nova());
    addTearDown(sklad.dispose);
    final [a, b, c] = [for (final n in ['A', 'B', 'C']) await sklad.ulozBlok(typ: 'dilo', nazev: n)];
    await sklad.spoj(nad: a, pod: b);
    await sklad.spoj(nad: a, pod: c);
    await sklad.spoj(nad: b, pod: c);
    expect(cestaKBloku(sklad, c).map((b) => b.nazev), ['A', 'B']);
  });
}
