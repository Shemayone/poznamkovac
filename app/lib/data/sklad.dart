import 'dart:async';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:sembast/sembast.dart';
import 'package:uuid/uuid.dart';

import '../epub/kotva.dart';
import 'hledani.dart';
import 'platforma.dart';
import 'server.dart';
import 'zaznam.dart';

typedef NovySoubor = ({String nazev, Uint8List data});

enum StavSynchronizace { bezServeru, bezi, hotovo, chyba }

/// Všechna data appky. Čte a zapisuje se do zařízení, server se dorovnává na pozadí,
/// takže appka funguje stejně i bez připojení.
class Sklad extends ChangeNotifier {
  Sklad._(this._platforma, this._http);

  static Future<Sklad> otevri(Platforma platforma, {http.Client? klient}) async {
    final s = Sklad._(platforma, klient ?? http.Client());
    await s._nacti();
    return s;
  }

  static final _zaznamy = stringMapStoreFactory.store('zaznamy');
  static final _mistni = StoreRef<String, Object>('mistni');
  static const maxSoubor = 100 * 1024 * 1024;

  final Platforma _platforma;
  final http.Client _http;
  final _vse = <String, Zaznam>{};
  final _neodeslane = <String>{};
  final _kNahrani = <String>{};
  var _otevreno = <String, int>{};
  var _rev = 0;
  var _adresa = '';
  var _heslo = '';
  var _zavreno = false;

  StavSynchronizace stav = StavSynchronizace.bezServeru;
  String? chyba;
  DateTime? posledniSynchronizace;
  Timer? _odklad;
  Future<void>? _bezi;
  var _znovu = false;

  String get adresaServeru => _adresa.isEmpty ? _platforma.vychoziServer : _adresa;
  bool get maServer => _heslo.isNotEmpty && adresaServeru.isNotEmpty;
  int get cekaNaOdeslani => _neodeslane.length + _kNahrani.length;
  Server? get server => maServer ? Server(Uri.parse(adresaServeru), _heslo, _http) : null;

  Future<void> _nacti() async {
    final db = _platforma.db;
    for (final r in await _zaznamy.find(db)) {
      final z = Zaznam.zJson(r.value);
      _vse[r.key] = z;
      if (r.value['neodeslano'] == true) _neodeslane.add(r.key);
    }
    Future<T?> cti<T>(String klic) async => await _mistni.record(klic).get(db) as T?;
    _rev = await cti<int>('rev') ?? 0;
    _adresa = await cti<String>('server') ?? '';
    _heslo = await cti<String>('heslo') ?? '';
    _otevreno = {...?(await cti<Map<Object?, Object?>>('otevreno'))?.cast<String, int>()};
    _kNahrani.addAll((await cti<List<Object?>>('kNahrani') ?? const []).cast<String>());
    final chybi = [
      for (final t in vychoziTypy)
        if (!_vse.containsKey(t.klic)) t,
    ];
    if (chybi.isNotEmpty) await _zapis(chybi);
    if (maServer) stav = StavSynchronizace.hotovo;
  }

  // ---------------------------------------------------------------- čtení

  Iterable<Zaznam> _druh(String druh) => _vse.values.where((z) => z.druh == druh && !z.smazano);
  Zaznam? _zaznam(String druh, String id) {
    final z = _vse['$druh:$id'];
    return z == null || z.smazano ? null : z;
  }

  static int _podleNazvu(Blok a, Blok b) => bezDiakritiky(a.nazev).compareTo(bezDiakritiky(b.nazev));

  List<Typ> get typy =>
      [for (final z in _druh('typ')) Typ(z)]..sort((a, b) => a.poradi != b.poradi ? a.poradi - b.poradi : a.nazev.compareTo(b.nazev));
  List<Blok> get bloky => [for (final z in _druh('blok')) Blok(z)]..sort(_podleNazvu);
  List<Zdroj> get zdroje => [for (final z in _druh('zdroj')) Zdroj(z)];

  Typ? typ(String id) => switch (_zaznam('typ', id)) { final z? => Typ(z), null => null };
  Blok? blok(String id) => switch (_zaznam('blok', id)) { final z? => Blok(z), null => null };
  Zdroj? zdroj(String id) => switch (_zaznam('zdroj', id)) { final z? => Zdroj(z), null => null };

  List<Blok> _spojene(String id, String odkud, String kam) => [
    for (final v in _druh('vazba'))
      if (v.data[odkud] == id) ?blok(v.data[kam]! as String),
  ]..sort(_podleNazvu);
  List<Blok> nadbloky(String id) => _spojene(id, 'pod', 'nad');
  List<Blok> podbloky(String id) => _spojene(id, 'nad', 'pod');

  /// Zdroje přímo u bloku, nejnovější první.
  List<Zdroj> zdrojeBloku(String id) =>
      [for (final z in zdroje) if (z.bloky.contains(id)) z]..sort((a, b) => b.upraveno - a.upraveno);

  /// Zdroje ze všech úrovní pod blokem, každý jen jednou.
  List<(Zdroj, Blok)> zdrojeZPodbloku(String id) {
    final videne = {for (final z in zdrojeBloku(id)) z.id};
    return [
      for (final b in _potomci(id))
        for (final z in zdrojeBloku(b.id))
          if (videne.add(z.id)) (z, b),
    ];
  }

  List<Blok> _potomci(String id) {
    final videne = {id};
    final fronta = [...podbloky(id)];
    final vysledek = <Blok>[];
    while (fronta.isNotEmpty) {
      final b = fronta.removeAt(0);
      if (!videne.add(b.id)) continue;
      vysledek.add(b);
      fronta.addAll(podbloky(b.id));
    }
    return vysledek;
  }

  /// Naposled otevřené bloky, za nimi ostatní podle poslední úpravy.
  List<Blok> get posledni {
    int cas(Blok b) => _otevreno[b.id] ?? b.zaznam.upraveno;
    return bloky..sort((a, b) => cas(b) - cas(a));
  }

  int casOtevreni(Blok b) => _otevreno[b.id] ?? b.zaznam.upraveno;

  List<String> get fotkyPozadi => [
    if (_zaznam('nastaveni', 'pozadi')?.data['fotky'] case final List<Object?> f) ...f.whereType<String>(),
  ];

  ({List<Blok> bloky, List<Zdroj> zdroje}) hledej(String text) {
    List<T> serad<T>(Iterable<(T, int?)> x) {
      final nalezene = [for (final (v, s) in x) if (s != null) (v, s)];
      nalezene.sort((a, b) => a.$2 - b.$2);
      return [for (final (v, _) in nalezene) v];
    }

    return (
      bloky: serad(
        bloky.map((b) => (b, shoda(text, b.nazev, [b.popis, typ(b.typ)?.nazev ?? '', ...b.hodnoty.values]))),
      ),
      zdroje: serad(
        zdroje.map((z) => (z, shoda(text, z.nazev, [z.text, z.url, ?z.misto?.citat, ?z.misto?.kapitola, for (final s in z.soubory) s.nazev]))),
      ),
    );
  }

  Blok? najdiBlok(String typ, String nazev) {
    final n = bezDiakritiky(nazev.trim());
    return bloky.where((b) => b.typ == typ && bezDiakritiky(b.nazev) == n).firstOrNull;
  }

  // ---------------------------------------------------------------- zápis

  static String noveId() => const Uuid().v4();

  Zaznam _uprav(String druh, String id, Map<String, Object?> data, {bool smazano = false}) {
    final ted = DateTime.now().millisecondsSinceEpoch;
    // Dvě rychlé úpravy po sobě musí mít různý čas, jinak by server druhou zahodil.
    final dosud = _vse['$druh:$id']?.upraveno ?? 0;
    return Zaznam(druh: druh, id: id, data: data, upraveno: max(ted, dosud + 1), smazano: smazano);
  }

  Zaznam _smaz(Zaznam z) => _uprav(z.druh, z.id, const {}, smazano: true);

  Future<void> _zapis(List<Zaznam> zmeny, {bool neodeslano = true}) async {
    await _platforma.db.transaction((t) async {
      for (final z in zmeny) {
        await _zaznamy.record(z.klic).put(t, {...z.doJson(), 'neodeslano': neodeslano});
      }
    });
    for (final z in zmeny) {
      _vse[z.klic] = z;
      neodeslano ? _neodeslane.add(z.klic) : _neodeslane.remove(z.klic);
    }
    if (_zavreno) return;
    notifyListeners();
    if (neodeslano) _naplanuj();
  }

  Future<void> _mistniHodnota(String klic, Object hodnota) => _mistni.record(klic).put(_platforma.db, hodnota);

  Future<void> otevrenBlok(String id) async {
    _otevreno[id] = DateTime.now().millisecondsSinceEpoch;
    _otevreno.removeWhere((k, _) => blok(k) == null);
    await _mistniHodnota('otevreno', Map<String, Object?>.of(_otevreno));
    if (!_zavreno) notifyListeners();
  }

  Future<String> ulozBlok({
    String? id,
    required String typ,
    required String nazev,
    String popis = '',
    Map<String, String> hodnoty = const {},
  }) async {
    id ??= noveId();
    // Hodnoty polí, která typ zrovna nemá, zůstávají: pole se může vrátit.
    final vsechny = {...?blok(id)?.hodnoty, ...hodnoty}..removeWhere((_, v) => v.trim().isEmpty);
    await _zapis([
      _uprav('blok', id, {'typ': typ, 'nazev': nazev.trim(), 'popis': popis.trim(), 'hodnoty': vsechny}),
    ]);
    return id;
  }

  /// Smaže blok i jeho vazby. Zdroje, které patří ještě jinam, zůstanou.
  Future<void> smazBlok(String id) async {
    final b = blok(id);
    if (b == null) return;
    await _zapis([
      _smaz(b.zaznam),
      for (final v in _druh('vazba'))
        if (v.data['nad'] == id || v.data['pod'] == id) _smaz(v),
      for (final z in zdrojeBloku(id))
        if (z.bloky.length == 1)
          _smaz(z.zaznam)
        else
          _uprav('zdroj', z.id, {...z.zaznam.data, 'bloky': [for (final i in z.bloky) if (i != id) i]}),
    ]);
  }

  /// Vazba by udělala kruh: `nad` už leží někde pod `pod`.
  bool udelaKruh(String nad, String pod) => nad == pod || _potomci(pod).any((b) => b.id == nad);

  Future<void> spoj({required String nad, required String pod}) async {
    if (udelaKruh(nad, pod)) return;
    await _zapis([
      _uprav('vazba', '${nad}_$pod', {'nad': nad, 'pod': pod}),
    ]);
  }

  Future<void> rozpoj({required String nad, required String pod}) async {
    final v = _zaznam('vazba', '${nad}_$pod');
    if (v != null) await _zapis([_smaz(v)]);
  }

  Future<String> ulozTyp({String? id, required String nazev, required String barva, required List<Pole> pole}) async {
    id ??= noveId();
    final poradi = typ(id)?.poradi ?? typy.fold(0, (m, t) => max(m, t.poradi)) + 1;
    await _zapis([
      _uprav('typ', id, {
        'nazev': nazev.trim(),
        'barva': barva,
        'poradi': poradi,
        'pole': [
          for (final p in pole)
            if (p.nazev.trim().isNotEmpty) {'id': p.id, 'nazev': p.nazev.trim()},
        ],
      }),
    ]);
    return id;
  }

  int pocetBloku(String typ) => _druh('blok').where((b) => b.data['typ'] == typ).length;

  Future<void> smazTyp(String id) async {
    final t = typ(id);
    if (t == null || t.jeKniha || pocetBloku(id) > 0) return;
    await _zapis([_smaz(t.zaznam)]);
  }

  /// Uloží zdroj. Nové soubory se nejdřív zapíšou do zařízení, na server odejdou později.
  Future<String> ulozZdroj({
    String? id,
    required DruhZdroje druh,
    required String nazev,
    required List<String> bloky,
    List<NovySoubor> nove = const [],
    String url = '',
    String text = '',
    String strana = '',
    Misto? misto,
  }) async {
    id ??= noveId();
    final puvodni = zdroj(id);
    final soubory = [...?puvodni?.soubory, for (final n in nove) await _ulozSoubor(n)];
    await _zapis([
      _uprav('zdroj', id, {
        // Údaje, které tahle verze nezná nebo teď nemění, zůstávají.
        for (final MapEntry(:key, :value) in (puvodni?.zaznam.data ?? const {}).entries)
          if (!const {'soubory', 'url', 'text', 'strana'}.contains(key)) key: value,
        'druh': druh.name,
        'nazev': nazev.trim(),
        'bloky': bloky,
        if (soubory.isNotEmpty)
          'soubory': [
            for (final s in soubory) {'otisk': s.otisk, 'nazev': s.nazev, 'velikost': s.velikost},
          ],
        if (url.isNotEmpty) 'url': url,
        if (text.isNotEmpty) 'text': text,
        if (strana.isNotEmpty) 'strana': strana,
        if (misto != null) 'misto': misto.doJson(),
      }),
    ]);
    return id;
  }

  /// Nechá server stáhnout e-knihu z knihovny a uloží ji ke knize i do zařízení.
  Future<void> stahniEknihu(String blok, String ekniha) async {
    final s = server;
    if (s == null) throw const ChybaServeru('E-knihy stahuje server. Nastav ho v nastavení.');
    final (:soubor, :puvod) = await s.stahniEknihu(ekniha);
    await _zapis([
      _uprav('zdroj', noveId(), {
        'druh': DruhZdroje.soubor.name,
        'nazev': soubor.nazev.replaceFirst(RegExp(r'\.epub$'), ''),
        'bloky': [blok],
        'soubory': [
          {'otisk': soubor.otisk, 'nazev': soubor.nazev, 'velikost': soubor.velikost},
        ],
        'puvod': {'nazev': puvod.nazev, 'stranka': puvod.stranka, 'licence': puvod.licence},
      }),
    ]);
    if (!_platforma.uchovavaSoubory) return;
    try {
      await ctiSoubor(soubor.otisk);
    } on ChybaServeru {
      throw const ChybaServeru('E-kniha je na serveru, do zařízení se stáhne při příští synchronizaci.');
    }
  }

  Future<void> smazZdroj(String id) async {
    final z = zdroj(id);
    if (z != null) await _zapis([_smaz(z.zaznam)]);
  }

  /// Drobné společné údaje, například místo čtení. Starší server zná jen druh `nastaveni`,
  /// proto nemají vlastní druh, ale jen předponu v id.
  Map<String, Object?>? nastaveni(String id) => _zaznam('nastaveni', id)?.data;

  Iterable<Zaznam> nastaveniOd(String predpona) => _druh('nastaveni').where((z) => z.id.startsWith(predpona));

  Future<void> ulozNastaveni(String id, Map<String, Object?> data) => _zapis([_uprav('nastaveni', id, data)]);

  Future<void> smazNastaveni(String id) async {
    final z = _zaznam('nastaveni', id);
    if (z != null) await _zapis([_smaz(z)]);
  }

  /// Hodnota, která platí jen v tomhle zařízení a nikam se neposílá.
  Future<Object?> mistni(String klic) => _mistni.record(klic).get(_platforma.db);
  Future<void> ulozMistni(String klic, Object hodnota) => _mistniHodnota(klic, hodnota);

  Future<void> nastavPozadi(List<String> otisky) => _zapis([
    _uprav('nastaveni', 'pozadi', {'fotky': otisky}),
  ]);

  Future<void> pridejPozadi(List<NovySoubor> nove) async =>
      nastavPozadi({...fotkyPozadi, for (final n in nove) (await _ulozSoubor(n)).otisk}.toList());

  Future<Soubor> _ulozSoubor(NovySoubor n) async {
    if (n.data.length > maxSoubor) throw ChybaServeru('Soubor ${n.nazev} je větší než 100 MB.');
    final otisk = sha256.convert(n.data).toString();
    if (_platforma.uchovavaSoubory) {
      await _platforma.ulozSoubor(otisk, n.data);
      _kNahrani.add(otisk);
      await _mistniHodnota('kNahrani', _kNahrani.toList());
    } else {
      final s = server;
      if (s == null) throw const ChybaServeru('V prohlížeči jde přidat soubor až po přihlášení k serveru.');
      await s.nahraj(otisk, n.data);
      await _platforma.ulozSoubor(otisk, n.data);
    }
    return (otisk: otisk, nazev: n.nazev, velikost: n.data.length);
  }

  /// Přečte soubor ze zařízení, a když tam není, stáhne ho ze serveru.
  Future<Uint8List> ctiSoubor(String otisk) async {
    final mistni = await _platforma.ctiSoubor(otisk);
    if (mistni != null) return mistni;
    final s = server;
    if (s == null) throw const ChybaServeru('Soubor v tomhle zařízení není a server není nastavený.');
    final data = await s.stahni(otisk);
    if (sha256.convert(data).toString() != otisk) throw const ChybaServeru('Soubor se nestáhl celý.');
    await _platforma.ulozSoubor(otisk, data);
    return data;
  }

  Future<bool> maSoubor(String otisk) => _platforma.maSoubor(otisk);

  /// Přečte soubor a nechá ho v zařízení, aby šel otevřít i bez připojení.
  Future<Uint8List> ctiAPodrz(String otisk) async {
    final data = await ctiSoubor(otisk);
    await _platforma.podrzSoubor(otisk, data);
    return data;
  }

  Future<String?> otevriSoubor(Soubor s) async {
    try {
      return await _platforma.otevriSoubor(s.otisk, s.nazev, await ctiSoubor(s.otisk));
    } on ChybaServeru catch (e) {
      return e.text;
    }
  }

  // ---------------------------------------------------------------- server

  /// Ověří a uloží přihlášení. Při chybě vyhodí [ChybaServeru] a nic nezmění.
  Future<void> prihlas(String adresa, String heslo) async {
    adresa = adresa.trim();
    final spatne = Server.chybaAdresy(adresa);
    if (spatne != null) throw ChybaServeru(spatne);
    await Server(Uri.parse(adresa), heslo, _http).over();
    await _bezi;
    final jiny = adresa != adresaServeru || !maServer;
    _adresa = adresa;
    _heslo = heslo;
    await _mistniHodnota('server', adresa);
    await _mistniHodnota('heslo', heslo);
    if (jiny) {
      // Nový server nic z tohohle zařízení nezná, takže se mu pošle všechno.
      _rev = 0;
      await _mistniHodnota('rev', 0);
      await _zapis(_vse.values.toList());
      if (_platforma.uchovavaSoubory) {
        for (final o in _pouziteSoubory) {
          if (await _platforma.maSoubor(o)) _kNahrani.add(o);
        }
        await _mistniHodnota('kNahrani', _kNahrani.toList());
      }
    }
    await synchronizuj();
  }

  Set<String> get _pouziteSoubory => {
    ...fotkyPozadi,
    for (final z in zdroje)
      for (final s in z.soubory) s.otisk,
  };

  void _naplanuj() {
    if (!maServer) return;
    _odklad?.cancel();
    _odklad = Timer(const Duration(seconds: 2), synchronizuj);
  }

  /// Dorovná zařízení se serverem. Když už synchronizace běží, pustí se po ní ještě jedna.
  Future<void> synchronizuj() {
    _odklad?.cancel();
    if (!maServer || _zavreno) return Future.value();
    if (_bezi != null) {
      _znovu = true;
      return _bezi!;
    }
    return _bezi = _synchronizuj().whenComplete(() => _bezi = null);
  }

  Future<void> _synchronizuj() async {
    do {
      _znovu = false;
      stav = StavSynchronizace.bezi;
      _oznam();
      try {
        await _nahrajSoubory();
        await _vymenZaznamy();
        await _stahniSoubory();
        stav = StavSynchronizace.hotovo;
        chyba = null;
        posledniSynchronizace = DateTime.now();
      } on ChybaServeru catch (e) {
        stav = StavSynchronizace.chyba;
        chyba = e.text;
        _znovu = false;
      } on Object catch (e, s) {
        stav = StavSynchronizace.chyba;
        chyba = 'Synchronizace selhala.';
        _znovu = false;
        debugPrint('$e\n$s');
      }
      _oznam();
    } while (_znovu && !_zavreno);
  }

  void _oznam() {
    if (!_zavreno) notifyListeners();
  }

  Future<void> _nahrajSoubory() async {
    for (final otisk in _kNahrani.toList()) {
      final data = await _platforma.ctiSoubor(otisk);
      if (data != null) await server!.nahraj(otisk, data);
      _kNahrani.remove(otisk);
      await _mistniHodnota('kNahrani', _kNahrani.toList());
    }
  }

  Future<void> _vymenZaznamy() async {
    var dalsi = true;
    while (dalsi) {
      final davka = [for (final k in _neodeslane.take(200)) _vse[k]!];
      final z = await server!.synchronizuj(_rev, davka);
      // Co se mezitím znovu upravilo, zůstává neodeslané.
      final prijate = [
        for (final o in davka)
          if (identical(_vse[o.klic], o)) o,
      ];
      final odeslane = {for (final o in prijate) o.klic};
      final zeServeru = [
        for (final n in z.zmeny)
          if (!_neodeslane.contains(n.klic) || odeslane.contains(n.klic) || _vse[n.klic]!.upraveno <= n.upraveno) n,
      ];
      final prepsane = {for (final n in zeServeru) n.klic};
      final zmeny = [...prijate.where((o) => !prepsane.contains(o.klic)), ...zeServeru];
      if (zmeny.isNotEmpty) await _zapis(zmeny, neodeslano: false);
      _rev = z.rev;
      await _mistniHodnota('rev', _rev);
      dalsi = z.dalsi || _neodeslane.isNotEmpty;
    }
  }

  /// Soubory z jiných zařízení se stáhnou předem, aby šly otevřít i bez připojení.
  Future<void> _stahniSoubory() async {
    if (!_platforma.uchovavaSoubory) return;
    for (final otisk in _pouziteSoubory) {
      if (_zavreno) return;
      if (await _platforma.maSoubor(otisk)) continue;
      try {
        await ctiSoubor(otisk);
      } on ChybaServeru {
        // Druhé zařízení ho možná ještě nenahrálo, příště se zkusí znovu.
        continue;
      }
    }
  }

  @override
  void dispose() {
    _zavreno = true;
    _odklad?.cancel();
    super.dispose();
  }
}
