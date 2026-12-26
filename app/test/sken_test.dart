import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poznamkovac/data/sklad.dart';
import 'package:poznamkovac/main.dart';
import 'package:poznamkovac/obrazovky/sken.dart';
import 'package:poznamkovac/prvky/fotak.dart';

import 'pomocne.dart';

const isbn = '9788024711164', zbozi = '8594001022052';

class ZkusebniFotak extends ChangeNotifier implements Fotak {
  ZkusebniFotak({this.chyba, this.svetlo});
  final _kody = StreamController<List<String>>.broadcast(sync: true);
  var vypnuty = false;
  var pokusu = 0;

  @override
  ChybaFotaku? chyba;
  @override
  bool? svetlo;
  @override
  bool get bezi => chyba == null;
  @override
  Stream<List<String>> get kody => _kody.stream;
  @override
  Widget obraz() => const Placeholder();

  void zmenChybu(ChybaFotaku? nova) {
    chyba = nova;
    notifyListeners();
  }

  void ukaz(List<String> kody) => _kody.add(kody);

  @override
  Future<void> prepniSvetlo() async {
    svetlo = !svetlo!;
    notifyListeners();
  }

  @override
  Future<void> zkusZnovu() async {
    pokusu++;
    zmenChybu(null);
  }

  @override
  void dispose() {
    vypnuty = true;
    _kody.close();
    super.dispose();
  }
}

void main() {
  late ZkusebniFotak fotak;
  late List<String> dotazy;
  late bool dostupny;

  // Bez skutečných písem má každé písmeno plnou šířku a obrazovky by se nevešly.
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

  setUp(() {
    fotak = ZkusebniFotak();
    dotazy = [];
    dostupny = true;
    SkenObrazovka.novyFotak = () => fotak;
  });
  tearDown(() => SkenObrazovka.novyFotak = ZxingFotak.new);

  Future<http.Response> server(http.Request r) async {
    if (r.url.path == '/api/stav') return http.Response('{"verze":"test"}', 200);
    if (!dostupny) throw http.ClientException('offline');
    if (r.url.path != '/api/knihy') return http.Response('{"rev":0,"zmeny":[],"dalsi":false}', 200);
    dotazy.add(r.url.queryParameters['q']!);
    final telo = jsonEncode({
      'knihy': [
        {'nazev': 'Kytice', 'autori': ['Karel Jaromír Erben'], 'isbn': isbn, 'zdroj': 'Národní knihovna'},
      ],
      'nedostupne': <String>[],
    });
    return http.Response.bytes(utf8.encode(telo), 200);
  }

  Future<void> ustal(WidgetTester t) async {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
  }

  Future<void> klepni(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await ustal(t);
  }

  Future<void> otevriSken(WidgetTester t, {bool prihlasit = true, double pismo = 1, Size? velikost}) async {
    t.view.physicalSize = velikost ?? const Size(360, 720);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    t.platformDispatcher.textScaleFactorTestValue = pismo;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    final sklad = (await t.runAsync(() async {
      final s = await Sklad.otevri(await ZkusebniPlatforma.nova(), klient: MockClient(server));
      if (prihlasit) await s.prihlas(ZkusebniServer.adresa, ZkusebniServer.heslo);
      return s;
    }))!;
    addTearDown(sklad.dispose);
    await t.pumpWidget(Aplikace(sklad: sklad));
    await ustal(t);
    await klepni(t, find.text('Přidat'));
    await klepni(t, find.text('Knihu'));
    await klepni(t, find.byTooltip('Naskenovat čárový kód'));
    expect(find.text('Čárový kód'), findsOneWidget);
  }

  testWidgets('jiný kód odmítne a skenuje dál, ISBN rovnou vyhledá', (t) async {
    await otevriSken(t);
    fotak.ukaz([zbozi]);
    await t.pump();
    expect(find.textContaining('Tohle není ISBN'), findsOneWidget);
    expect(fotak.vypnuty, isFalse);
    await t.pump(const Duration(seconds: 6));
    expect(find.textContaining('Tohle není ISBN'), findsNothing);

    // Nálepka obchodu vedle ISBN nevadí a druhé přečtení už nic nezavře.
    fotak
      ..ukaz([zbozi, isbn])
      ..ukaz([isbn]);
    await ustal(t);
    expect(fotak.vypnuty, isTrue);
    expect(dotazy, [isbn]);
    await klepni(t, find.text('Kytice'));
    expect(find.widgetWithText(TextField, isbn), findsOneWidget);
  });

  for (final prihlasit in [true, false]) {
    testWidgets('bez spojení ISBN zůstane i pro ruční vyplnění, server: $prihlasit', (t) async {
      await otevriSken(t, prihlasit: prihlasit);
      dostupny = false;
      fotak.ukaz([isbn]);
      await ustal(t);
      expect(find.widgetWithText(TextField, isbn), findsOneWidget);
      expect(find.textContaining('ISBN zůstalo vyplněné'), findsOneWidget);
      await klepni(t, find.text('Vyplnit ručně'));
      expect(find.widgetWithText(TextField, isbn), findsOneWidget);
      expect(find.text('Uložit knihu'), findsOneWidget);
    });
  }

  testWidgets('zamítnutý foťák jde zkusit znovu nebo ISBN napsat', (t) async {
    fotak.chyba = ChybaFotaku.povoleni;
    await otevriSken(t);
    expect(find.textContaining('Povol ho'), findsOneWidget);
    await klepni(t, find.text('Zkusit znovu'));
    expect(fotak.pokusu, 1);
    expect(find.textContaining('Povol ho'), findsNothing);

    fotak.zmenChybu(ChybaFotaku.zadny);
    await t.pumpAndSettle();
    await klepni(t, find.text('Napsat ručně'));
    expect(fotak.vypnuty, isTrue);
    expect(find.text('Název knihy nebo ISBN'), findsOneWidget);
    expect(dotazy, isEmpty);
  });

  testWidgets('licence přibalené čtečky kódů jsou v appce', (t) async {
    for (final (p, text) in [('zxing-cpp', 'Apache License'), ('libzint', 'Robin Stuart')]) {
      expect(await rootBundle.loadString('assets/licence/$p.txt'), contains(text));
    }
  });

  testWidgets('světlo a zavření', (t) async {
    fotak.svetlo = false;
    await otevriSken(t);
    await klepni(t, find.byTooltip('Rozsvítit světlo'));
    expect(fotak.svetlo, isTrue);
    await klepni(t, find.byTooltip('Zhasnout světlo'));
    expect(fotak.svetlo, isFalse);
    await klepni(t, find.byTooltip('Zavřít sken'));
    expect(fotak.vypnuty, isTrue);
  });

  for (final velikost in [const Size(360, 720), const Size(720, 360), const Size(1280, 800)]) {
    testWidgets('vejde se s dvojnásobným písmem na $velikost', (t) async {
      fotak.svetlo = false;
      await otevriSken(t, pismo: 2, velikost: velikost);
      fotak.ukaz([zbozi]);
      await t.pump();
      expect(t.takeException(), isNull);
      for (final c in ChybaFotaku.values) {
        fotak.zmenChybu(c);
        await t.pump();
        expect(t.takeException(), isNull);
      }
      await t.pump(const Duration(seconds: 6));
    });
  }
}
