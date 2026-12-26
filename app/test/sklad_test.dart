import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:poznamkovac/data/server.dart';
import 'package:poznamkovac/data/sklad.dart';
import 'package:poznamkovac/data/zaznam.dart';

import 'pomocne.dart';

void main() {
  late ZkusebniServer server;
  setUp(() => server = ZkusebniServer());

  Future<(Sklad, ZkusebniPlatforma)> zarizeni({bool pripojit = true}) async {
    final p = await ZkusebniPlatforma.nova();
    final s = await Sklad.otevri(p, klient: server.klient);
    addTearDown(s.dispose);
    if (pripojit) await s.prihlas(ZkusebniServer.adresa, ZkusebniServer.heslo);
    return (s, p);
  }

  NovySoubor soubor(String nazev) => (nazev: nazev, data: utf8.encode('obsah $nazev'));

  group('bez serveru', () {
    test('začíná s výchozími typy a po restartu má svoje data', () async {
      final (s, p) = await zarizeni(pripojit: false);
      expect(s.typy.map((t) => t.nazev), containsAllInOrder(['Autor', 'Dílo', 'Směr', 'Kniha']));
      final id = await s.ulozBlok(typ: 'dilo', nazev: ' Máj ', hodnoty: {'rok': '1836', 'druh': ' '});
      final znovu = await Sklad.otevri(p);
      addTearDown(znovu.dispose);
      expect(znovu.blok(id)!.nazev, 'Máj');
      expect(znovu.blok(id)!.hodnoty, {'rok': '1836'});
      expect(znovu.typy.length, s.typy.length);
    });

    test('vazby neudělají kruh', () async {
      final (s, _) = await zarizeni(pripojit: false);
      final a = await s.ulozBlok(typ: 'smer', nazev: 'A');
      final b = await s.ulozBlok(typ: 'autor', nazev: 'B');
      final c = await s.ulozBlok(typ: 'dilo', nazev: 'C');
      await s.spoj(nad: a, pod: b);
      await s.spoj(nad: b, pod: c);
      await s.spoj(nad: c, pod: a);
      await s.spoj(nad: a, pod: a);
      expect(s.nadbloky(a), isEmpty);
      expect(s.podbloky(a).map((x) => x.nazev), ['B']);
    });

    test('zdroje z podbloků jdou přes všechny úrovně a nezdvojí se', () async {
      final (s, _) = await zarizeni(pripojit: false);
      final a = await s.ulozBlok(typ: 'smer', nazev: 'A');
      final b = await s.ulozBlok(typ: 'autor', nazev: 'B');
      final c = await s.ulozBlok(typ: 'dilo', nazev: 'C');
      await s.spoj(nad: a, pod: b);
      await s.spoj(nad: b, pod: c);
      await s.spoj(nad: a, pod: c);
      await s.ulozZdroj(druh: DruhZdroje.poznamka, nazev: 'hluboko', text: 'x', bloky: [c]);
      await s.ulozZdroj(druh: DruhZdroje.poznamka, nazev: 'i nahoře', text: 'x', bloky: [a, b]);
      expect(s.zdrojeZPodbloku(a).map((x) => x.$1.nazev), ['hluboko']);
    });

    test('smazání bloku nechá zdroje, které patří i jinam', () async {
      final (s, _) = await zarizeni(pripojit: false);
      final a = await s.ulozBlok(typ: 'autor', nazev: 'A');
      final b = await s.ulozBlok(typ: 'dilo', nazev: 'B');
      await s.spoj(nad: a, pod: b);
      await s.ulozZdroj(druh: DruhZdroje.poznamka, nazev: 'jen A', text: 'x', bloky: [a]);
      await s.ulozZdroj(druh: DruhZdroje.poznamka, nazev: 'oba', text: 'x', bloky: [a, b]);
      await s.smazBlok(a);
      expect(s.zdroje.map((z) => z.nazev), ['oba']);
      expect(s.zdroje.single.bloky, [b]);
      expect(s.nadbloky(b), isEmpty);
    });

    test('hledání nehledí na háčky a řadí podle shody názvu', () async {
      final (s, _) = await zarizeni(pripojit: false);
      await s.ulozBlok(typ: 'zanr', nazev: 'Psychologický román');
      await s.ulozBlok(typ: 'smer', nazev: 'Romantismus');
      final m = await s.ulozBlok(typ: 'autor', nazev: 'Mácha', popis: 'Český romantik');
      await s.ulozZdroj(druh: DruhZdroje.poznamka, nazev: 'Otázky', text: 'Čím je Máj romantický?', bloky: [m]);
      final v = s.hledej('ROMAN');
      expect(v.bloky.map((b) => b.nazev), ['Romantismus', 'Psychologický román', 'Mácha']);
      expect(v.zdroje.single.nazev, 'Otázky');
      expect(s.hledej('cesky macha').bloky.single.nazev, 'Mácha');
      expect(s.hledej('  ').bloky, isEmpty);
    });

    test('typ jde smazat, jen když ho nic nepoužívá', () async {
      final (s, _) = await zarizeni(pripojit: false);
      final id = await s.ulozTyp(nazev: 'Období', barva: 'modra', pole: [(id: 'od', nazev: 'Od'), (id: 'x', nazev: ' ')]);
      expect(s.typ(id)!.pole.map((p) => p.nazev), ['Od']);
      final b = await s.ulozBlok(typ: id, nazev: 'Obrození');
      await s.smazTyp(id);
      expect(s.typ(id), isNotNull);
      await s.smazBlok(b);
      await s.smazTyp(id);
      await s.smazTyp(typKniha);
      expect(s.typ(id), isNull);
      expect(s.typ(typKniha), isNotNull);
    });
  });

  group('server', () {
    test('data i soubory se přenesou na druhé zařízení', () async {
      final (a, _) = await zarizeni(pripojit: false);
      final maj = await a.ulozBlok(typ: 'dilo', nazev: 'Máj');
      await a.ulozZdroj(druh: DruhZdroje.soubor, nazev: 'List', bloky: [maj], nove: [soubor('list.pdf')]);
      expect(a.cekaNaOdeslani, greaterThan(0));
      await a.prihlas(ZkusebniServer.adresa, ZkusebniServer.heslo);
      expect(a.cekaNaOdeslani, 0);

      final (b, telefonB) = await zarizeni();
      expect(b.blok(maj)!.nazev, 'Máj');
      final s = b.zdrojeBloku(maj).single.soubory.single;
      expect(telefonB.soubory.keys, contains(s.otisk));
      server.dostupny = false;
      expect(await b.otevriSoubor(s), isNull);
      expect(telefonB.otevrene, ['list.pdf']);
    });

    test('offline úprava zůstane a odešle se po připojení', () async {
      final (a, _) = await zarizeni();
      server.dostupny = false;
      final id = await a.ulozBlok(typ: 'autor', nazev: 'Erben');
      await a.synchronizuj();
      expect(a.stav, StavSynchronizace.chyba);
      expect(a.blok(id)!.nazev, 'Erben');
      server.dostupny = true;
      await a.synchronizuj();
      expect(a.stav, StavSynchronizace.hotovo);
      expect(server.zaznamy.keys, contains('blok:$id'));
    });

    test('vyhraje pozdější úprava, na obou zařízeních stejně', () async {
      final (a, _) = await zarizeni();
      final id = await a.ulozBlok(typ: 'dilo', nazev: 'původní');
      await a.synchronizuj();
      final (b, _) = await zarizeni();
      await a.ulozBlok(id: id, typ: 'dilo', nazev: 'dřívější');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await b.ulozBlok(id: id, typ: 'dilo', nazev: 'pozdější');
      await b.synchronizuj();
      await a.synchronizuj();
      await b.synchronizuj();
      expect([a.blok(id)!.nazev, b.blok(id)!.nazev], ['pozdější', 'pozdější']);
    });

    test('úprava během synchronizace se neztratí', () async {
      final (a, _) = await zarizeni();
      final id = await a.ulozBlok(typ: 'dilo', nazev: 'první');
      server.behemSynchronizace = () => a.ulozBlok(id: id, typ: 'dilo', nazev: 'druhá');
      await a.synchronizuj();
      expect(a.blok(id)!.nazev, 'druhá');
      await a.synchronizuj();
      expect((server.zaznamy['blok:$id']!.z['data']! as Map)['nazev'], 'druhá');
      expect(a.cekaNaOdeslani, 0);
    });

    test('smazání se projeví i jinde', () async {
      final (a, _) = await zarizeni();
      final id = await a.ulozBlok(typ: 'dilo', nazev: 'Omyl');
      await a.synchronizuj();
      final (b, _) = await zarizeni();
      expect(b.blok(id), isNotNull);
      await a.smazBlok(id);
      await a.synchronizuj();
      await b.synchronizuj();
      expect(b.blok(id), isNull);
    });

    test('upravený výchozí typ nepřepíše čerstvě připojené zařízení', () async {
      final (a, _) = await zarizeni();
      await a.ulozTyp(id: 'autor', nazev: 'Spisovatel', barva: 'modra', pole: const []);
      await a.synchronizuj();
      final (b, _) = await zarizeni();
      await a.synchronizuj();
      expect([a.typ('autor')!.nazev, b.typ('autor')!.nazev], ['Spisovatel', 'Spisovatel']);
    });

    test('špatné heslo ani nešifrovaná adresa se neuloží', () async {
      final (s, _) = await zarizeni(pripojit: false);
      await expectLater(s.prihlas(ZkusebniServer.adresa, 'spatne'), throwsA(isA<ChybaServeru>()));
      await expectLater(s.prihlas('http://server.test', ZkusebniServer.heslo), throwsA(isA<ChybaServeru>()));
      expect(s.maServer, isFalse);
      expect(Server.chybaAdresy('http://localhost:8080'), isNull);
    });
  });
}
