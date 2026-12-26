import 'dart:typed_data';

import 'package:sembast/sembast.dart';

export 'platforma_io.dart' if (dart.library.js_interop) 'platforma_web.dart';

/// Co se liší mezi telefonem a prohlížečem.
abstract class Platforma {
  Database get db;

  /// Adresa serveru, dokud ji uživatel nezadá.
  String get vychoziServer;

  /// Soubory zůstávají v zařízení. V prohlížeči ne, tam se posílají rovnou na server.
  bool get uchovavaSoubory;

  Future<bool> maSoubor(String otisk);
  Future<Uint8List?> ctiSoubor(String otisk);
  Future<void> ulozSoubor(String otisk, Uint8List data);

  /// Nechá soubor v zařízení i po zavření appky. V telefonu tam zůstává každý.
  Future<void> podrzSoubor(String otisk, Uint8List data);

  /// Otevře soubor v jiné aplikaci. Vrátí text chyby, nebo null.
  Future<String?> otevriSoubor(String otisk, String nazev, Uint8List data);
}
