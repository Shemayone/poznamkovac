import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:sembast_web/sembast_web.dart';
import 'package:web/web.dart' as web;

import 'platforma.dart';

Future<Platforma> otevriPlatformu() async {
  // Adresy bez #. Server na neznámé cestě vrací index.html.
  usePathUrlStrategy();
  return _Prohlizec(await databaseFactoryWeb.openDatabase('poznamkovac'));
}

class _Prohlizec implements Platforma {
  _Prohlizec(this.db);

  @override
  final Database db;
  final _pamet = <String, Uint8List>{};

  /// Webovou verzi posílá přímo server, takže adresa je stejná jako adresa stránky.
  @override
  String get vychoziServer => Uri.base.origin;

  @override
  bool get uchovavaSoubory => false;

  @override
  Future<bool> maSoubor(String otisk) async => _pamet.containsKey(otisk);

  @override
  Future<Uint8List?> ctiSoubor(String otisk) async => _pamet[otisk];

  @override
  Future<void> ulozSoubor(String otisk, Uint8List data) async => _pamet[otisk] = data;

  @override
  Future<String?> otevriSoubor(String otisk, String nazev, Uint8List data) async {
    // Vždy jen stažení: soubor otevřený v prohlížeči by běžel s právy téhle stránky.
    final blob = web.Blob([data.toJS].toJS, web.BlobPropertyBag(type: 'application/octet-stream'));
    final url = web.URL.createObjectURL(blob);
    final odkaz = web.HTMLAnchorElement()
      ..href = url
      ..download = nazev;
    web.document.body!.append(odkaz);
    odkaz
      ..click()
      ..remove();
    Future.delayed(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
    return null;
  }
}
