import 'package:flutter/foundation.dart';

export 'pocitac_io.dart' if (dart.library.js_interop) 'pocitac_web.dart';

/// Soubor vybraný ve formuláři nebo přetažený myší. Přečte se, až když je potřeba.
typedef VybranySoubor = ({String nazev, int velikost, Future<Uint8List> Function() cti});

const _obrazky = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'heic', 'heif'};

String pripona(String nazev) => nazev.contains('.') ? nazev.split('.').last.toLowerCase() : '';
bool jeObrazek(String nazev) => _obrazky.contains(pripona(nazev));
