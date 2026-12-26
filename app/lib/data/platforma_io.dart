import 'dart:io';
import 'dart:typed_data';

import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sembast/sembast_io.dart';

import 'platforma.dart';

Future<Platforma> otevriPlatformu() async {
  final slozka = await getApplicationSupportDirectory();
  final soubory = await Directory(p.join(slozka.path, 'soubory')).create(recursive: true);
  final db = await databaseFactoryIo.openDatabase(p.join(slozka.path, 'poznamkovac.db'));
  return _Telefon(db, soubory);
}

class _Telefon implements Platforma {
  _Telefon(this.db, this._slozka);

  @override
  final Database db;
  final Directory _slozka;

  @override
  String get vychoziServer => '';

  @override
  bool get uchovavaSoubory => true;

  File _soubor(String otisk) => File(p.join(_slozka.path, otisk));

  @override
  Future<bool> maSoubor(String otisk) => _soubor(otisk).exists();

  @override
  Future<Uint8List?> ctiSoubor(String otisk) async {
    final f = _soubor(otisk);
    return await f.exists() ? f.readAsBytes() : null;
  }

  @override
  Future<void> ulozSoubor(String otisk, Uint8List data) async {
    if (await maSoubor(otisk)) return;
    // Přejmenování až po zápisu: při pádu nezůstane pod otiskem kus souboru.
    final cast = await File('${_soubor(otisk).path}.cast').writeAsBytes(data, flush: true);
    await cast.rename(_soubor(otisk).path);
  }

  @override
  Future<void> podrzSoubor(String otisk, Uint8List data) => ulozSoubor(otisk, data);

  @override
  Future<String?> otevriSoubor(String otisk, String nazev, Uint8List data) async {
    final docasne = Directory(p.join((await getTemporaryDirectory()).path, 'otevrene', otisk));
    await docasne.create(recursive: true);
    final jmeno = nazev.replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1f]'), '_');
    final f = await File(p.join(docasne.path, jmeno.isEmpty ? 'soubor' : jmeno)).writeAsBytes(data);
    final vysledek = await OpenFilex.open(f.path);
    return switch (vysledek.type) {
      ResultType.done => null,
      ResultType.noAppToOpen => 'V telefonu není aplikace, která tenhle soubor otevře.',
      _ => 'Soubor se nepodařilo otevřít.',
    };
  }
}
