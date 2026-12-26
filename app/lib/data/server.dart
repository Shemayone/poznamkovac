import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'zaznam.dart';

class ChybaServeru implements Exception {
  const ChybaServeru(this.text);
  final String text;

  @override
  String toString() => text;
}

typedef Zmeny = ({int rev, List<Zaznam> zmeny, bool dalsi});
typedef NalezenaKniha = ({
  String nazev,
  List<String> autori,
  String nakladatel,
  String rok,
  String isbn,
  String zdroj,
  Ekniha? ekniha,
});

/// E-kniha, kterou nabízí knihovna. Když [keStazeni] neplatí, jde jen otevřít její [stranka].
typedef Ekniha = ({
  String id,
  String nazev,
  List<String> autori,
  String zdroj,
  String stranka,
  bool keStazeni,
  bool presna,
});

/// E-kniha stažená na server.
typedef StazenaEkniha = ({Soubor soubor, Puvod puvod});

String _t(Object? x) => x is String ? x : '';
List<String> _seznam(Object? x) => [if (x is List) ...x.whereType<String>()];

Ekniha? _ekniha(Object? x) => x is! Map
    ? null
    : (
        id: _t(x['id']),
        nazev: _t(x['nazev']),
        autori: _seznam(x['autori']),
        zdroj: _t(x['zdroj']),
        stranka: _t(x['stranka']),
        keStazeni: x['ke_stazeni'] == true,
        presna: x['presna'] == true,
      );

class Server {
  Server(this.adresa, this._heslo, this._http);

  final Uri adresa;
  final String _heslo;
  final http.Client _http;

  /// Ověří adresu. Heslo se smí posílat jen šifrovaně, výjimkou je tenhle počítač.
  static String? chybaAdresy(String text) {
    final u = Uri.tryParse(text.trim());
    if (u == null || u.host.isEmpty) return 'Zadej celou adresu, třeba https://poznamky.priklad.cz';
    final mistni = u.host == 'localhost' || u.host == '127.0.0.1';
    if (u.scheme == 'https' || (u.scheme == 'http' && mistni)) return null;
    return 'Adresa musí začínat https://';
  }

  Map<String, String> get _hlavicky => {'authorization': 'Bearer $_heslo'};

  Uri _url(String cesta, [Map<String, String>? dotaz]) => adresa.replace(
    path: '${adresa.path.replaceFirst(RegExp(r'/+$'), '')}/api/$cesta',
    queryParameters: dotaz,
  );

  Future<http.Response> _posli(
    Future<http.Response> dotaz, {
    int sekund = 30,
    Map<int, String> chyby = const {},
  }) async {
    final http.Response o;
    try {
      o = await dotaz.timeout(Duration(seconds: sekund));
    } on Exception {
      throw const ChybaServeru('Server není dostupný.');
    }
    if (o.statusCode < 300) return o;
    throw ChybaServeru(chyby[o.statusCode] ?? switch (o.statusCode) {
      401 => 'Server odmítl heslo.',
      404 => 'Na serveru to není.',
      413 => 'Je to na server moc velké.',
      _ => 'Server vrátil chybu ${o.statusCode}.',
    });
  }

  Map<String, Object?> _json(http.Response o) {
    try {
      return (jsonDecode(utf8.decode(o.bodyBytes)) as Map).cast();
    } on Object {
      throw const ChybaServeru('Na téhle adrese neběží Poznámkovač.');
    }
  }

  Future<void> over() async {
    final v = _json(await _posli(_http.get(_url('stav'), headers: _hlavicky), sekund: 15));
    if (v['verze'] is! String) throw const ChybaServeru('Na téhle adrese neběží Poznámkovač.');
  }

  Future<Zmeny> synchronizuj(int od, List<Zaznam> zmeny) async {
    final o = await _posli(
      _http.post(
        _url('sync'),
        headers: {..._hlavicky, 'content-type': 'application/json'},
        body: jsonEncode({
          'od': od,
          'zmeny': [for (final z in zmeny) z.doJson()],
        }),
      ),
    );
    final v = _json(o);
    return (
      rev: v['rev']! as int,
      zmeny: [for (final z in v['zmeny']! as List) Zaznam.zJson((z as Map).cast())],
      dalsi: v['dalsi']! as bool,
    );
  }

  Future<void> nahraj(String otisk, Uint8List data) =>
      _posli(_http.put(_url('soubory/$otisk'), headers: _hlavicky, body: data), sekund: 600);

  Future<Uint8List> stahni(String otisk) async =>
      (await _posli(_http.get(_url('soubory/$otisk'), headers: _hlavicky), sekund: 600)).bodyBytes;

  Future<({List<NalezenaKniha> knihy, List<String> nedostupne})> hledejKnihy(String dotaz) async {
    final v = _json(await _posli(_http.get(_url('knihy', {'q': dotaz}), headers: _hlavicky)));
    return (
      knihy: [
        for (final k in (v['knihy']! as List).cast<Map<Object?, Object?>>())
          (
            nazev: _t(k['nazev']),
            autori: _seznam(k['autori']),
            nakladatel: _t(k['nakladatel']),
            rok: _t(k['rok']),
            isbn: _t(k['isbn']),
            zdroj: _t(k['zdroj']),
            ekniha: _ekniha(k['ekniha']),
          ),
      ],
      nedostupne: _seznam(v['nedostupne']),
    );
  }

  /// Volné e-knihy se stejným nebo podobným názvem od stejného autora.
  Future<({List<Ekniha> eknihy, bool pripravujeSe})> hledejEknihy(String nazev, String autor) async {
    final v = _json(await _posli(_http.get(_url('eknihy', {'nazev': nazev, 'autor': autor}), headers: _hlavicky)));
    return (
      eknihy: [
        if (v['eknihy'] case final List<Object?> e)
          for (final x in e) ?_ekniha(x),
      ],
      pripravujeSe: v['pripravuje_se'] == true,
    );
  }

  /// Řekne serveru, ať si e-knihu stáhne z knihovny mezi svoje soubory.
  Future<StazenaEkniha> stahniEknihu(String id) async {
    final v = _json(
      await _posli(
        _http.post(_url('eknihy/$id'), headers: _hlavicky),
        sekund: 150,
        chyby: const {
          404: 'Tuhle e-knihu už knihovna volně nenabízí.',
          502: 'E-knihu se teď nepodařilo stáhnout z knihovny. Zkus to později.',
        },
      ),
    );
    final velikost = v['velikost'];
    return (
      soubor: (otisk: _t(v['otisk']), nazev: _t(v['soubor']), velikost: velikost is int ? velikost : 0),
      puvod: (nazev: _t(v['zdroj']), stranka: _t(v['stranka']), licence: _t(v['licence'])),
    );
  }
}
