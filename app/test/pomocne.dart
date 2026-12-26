import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:poznamkovac/data/platforma.dart';
import 'package:sembast/sembast_memory.dart';

/// Zařízení, které má všechno v paměti.
class ZkusebniPlatforma implements Platforma {
  ZkusebniPlatforma._(this.db);
  static Future<ZkusebniPlatforma> nova() async =>
      ZkusebniPlatforma._(await newDatabaseFactoryMemory().openDatabase('test'));

  @override
  final Database db;
  final soubory = <String, Uint8List>{};
  final otevrene = <String>[];

  @override
  String get vychoziServer => '';
  @override
  bool get uchovavaSoubory => true;
  @override
  Future<bool> maSoubor(String otisk) async => soubory.containsKey(otisk);
  @override
  Future<Uint8List?> ctiSoubor(String otisk) async => soubory[otisk];
  @override
  Future<void> ulozSoubor(String otisk, Uint8List data) async => soubory[otisk] = data;
  @override
  Future<void> podrzSoubor(String otisk, Uint8List data) => ulozSoubor(otisk, data);
  @override
  Future<String?> otevriSoubor(String otisk, String nazev, Uint8List data) async {
    otevrene.add(nazev);
    return null;
  }
}

/// Napodobuje pravidla skutečného serveru: revize a vítězství pozdější úpravy.
class ZkusebniServer {
  static const adresa = 'https://server.test', heslo = 'spravne-heslo-123';
  final zaznamy = <String, ({Map<String, Object?> z, int rev})>{};
  final soubory = <String, Uint8List>{};
  var rev = 0;
  var dostupny = true;

  /// Odpověď na hledání e-knih a soubor, který server „stáhne z knihovny“.
  var eknihy = <Map<String, Object?>>[];
  Uint8List? eknihaVKnihovne;

  /// Zavolá se uprostřed synchronizace, než server odpoví.
  Future<void> Function()? behemSynchronizace;

  late final klient = MockClient((r) async {
    if (!dostupny) throw http.ClientException('offline');
    if (r.headers['authorization'] != 'Bearer $heslo') return http.Response('{}', 401);
    final cesta = r.url.path;
    if (cesta == '/api/stav') return http.Response('{"verze":"test"}', 200);
    if (cesta == '/api/sync') return _sync(jsonDecode(r.body) as Map<String, Object?>);
    http.Response json(Object o) => http.Response.bytes(utf8.encode(jsonEncode(o)), 200);
    if (cesta == '/api/eknihy') return json({'eknihy': eknihy, 'pripravuje_se': false, 'nedostupne': false});
    if (cesta == '/api/knihy') {
      return json({
        'knihy': [
          {
            'nazev': 'Máj',
            'autori': ['Karel Hynek Mácha'],
            'zdroj': 'Národní knihovna',
            'ekniha': eknihy.firstOrNull,
          },
        ],
        'nedostupne': <String>[],
      });
    }
    if (cesta.startsWith('/api/eknihy/')) {
      final data = eknihaVKnihovne;
      if (data == null) return http.Response('{}', 502);
      final otisk = sha256.convert(data).toString();
      soubory[otisk] = data;
      return json({
        'otisk': otisk,
        'soubor': 'Máj.epub',
        'velikost': data.length,
        'zdroj': 'Městská knihovna v Praze',
        'stranka': 'https://www.mlp.cz/katalog/titul/1',
        'licence': 'Volné dílo.',
      });
    }
    final otisk = cesta.split('/').last;
    if (r.method == 'PUT') {
      soubory[otisk] = r.bodyBytes;
      return http.Response('', 201);
    }
    final data = soubory[otisk];
    return data == null ? http.Response('{}', 404) : http.Response.bytes(data, 200);
  });

  Future<http.Response> _sync(Map<String, Object?> dotaz) async {
    for (final z in (dotaz['zmeny']! as List).cast<Map<String, Object?>>()) {
      final klic = '${z['druh']}:${z['id']}';
      final stary = zaznamy[klic];
      if (stary != null && (stary.z['upraveno']! as int) >= (z['upraveno']! as int)) continue;
      zaznamy[klic] = (z: z, rev: ++rev);
    }
    final nove = zaznamy.values.where((x) => x.rev > (dotaz['od']! as int)).toList()
      ..sort((a, b) => a.rev - b.rev);
    final telo = jsonEncode({
      'rev': nove.isEmpty ? dotaz['od'] : nove.last.rev,
      'zmeny': [for (final x in nove) x.z],
      'dalsi': false,
    });
    final behem = behemSynchronizace;
    behemSynchronizace = null;
    await behem?.call();
    return http.Response.bytes(utf8.encode(telo), 200);
  }
}
