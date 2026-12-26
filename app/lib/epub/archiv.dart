import 'dart:convert';
import 'dart:typed_data';

class ChybaEpub implements Exception {
  const ChybaEpub(this.text);
  final String text;

  @override
  String toString() => text;
}

const _poskozeny = ChybaEpub('Soubor je poškozený, knihu z něj nejde otevřít.');

typedef _Polozka = ({int hlavicka, int metoda, bool sifrovana, int crc, int stisknuto, int velikost});

/// Archiv ZIP jen pro čtení, celý v paměti. Nic se nerozbaluje na disk.
///
/// Knihy jsou cizí soubory, proto se nevěří ničemu, co o sobě archiv tvrdí: každá položka
/// se rozbaluje do předem omezeného místa a cesty vedoucí ven z archivu se zahodí.
class Archiv {
  Archiv(this._data) {
    _nactiSeznam();
  }

  static const maxPolozek = 20000;
  static const maxPolozka = 40 * 1024 * 1024;

  final Uint8List _data;
  late final _b = ByteData.sublistView(_data);
  final _polozky = <String, _Polozka>{};

  Iterable<String> get cesty => _polozky.keys;

  /// Velikost po rozbalení, nebo 0, když položka v archivu není.
  int velikost(String cesta) => _polozky[cesta]?.velikost ?? 0;

  void _nactiSeznam() {
    final konec = _najdiKonec();
    final pocet = _b.getUint16(konec + 10, Endian.little);
    final delka = _b.getUint32(konec + 12, Endian.little);
    final uvedeno = _b.getUint32(konec + 16, Endian.little);
    if (pocet == 0xffff || uvedeno == 0xffffffff || pocet > maxPolozek) {
      throw const ChybaEpub('Kniha je na čtečku moc velká.');
    }
    // Před archivem může být cizí začátek souboru, pozice se pak posunou.
    final posun = konec - delka - uvedeno;
    var p = uvedeno + posun;
    if (posun < 0 || p < 0) throw _poskozeny;
    for (var i = 0; i < pocet; i++) {
      if (p + 46 > konec || _b.getUint32(p, Endian.little) != 0x02014b50) throw _poskozeny;
      final nazev = _b.getUint16(p + 28, Endian.little);
      final navic = _b.getUint16(p + 30, Endian.little) + _b.getUint16(p + 32, Endian.little);
      if (p + 46 + nazev > konec) throw _poskozeny;
      final cesta = slozCestu(
        '',
        utf8.decode(Uint8List.sublistView(_data, p + 46, p + 46 + nazev), allowMalformed: true),
      );
      if (cesta != null) {
        _polozky.putIfAbsent(
          cesta,
          () => (
            hlavicka: _b.getUint32(p + 42, Endian.little) + posun,
            metoda: _b.getUint16(p + 10, Endian.little),
            sifrovana: _b.getUint16(p + 8, Endian.little) & 1 == 1,
            crc: _b.getUint32(p + 16, Endian.little),
            stisknuto: _b.getUint32(p + 20, Endian.little),
            velikost: _b.getUint32(p + 24, Endian.little),
          ),
        );
      }
      p += 46 + nazev + navic;
    }
  }

  int _najdiKonec() {
    for (var i = _data.length - 22; i >= 0 && i >= _data.length - 22 - 0xffff; i--) {
      if (_b.getUint32(i, Endian.little) == 0x06054b50) return i;
    }
    throw const ChybaEpub('Tenhle soubor není EPUB.');
  }

  /// Rozbalí položku. Vrátí null, když v archivu není, a vyhodí [ChybaEpub], když je vadná.
  Uint8List? cti(String cesta, {int nejvys = maxPolozka}) {
    final p = _polozky[cesta];
    if (p == null) return null;
    if (p.sifrovana) throw const ChybaEpub('Kniha je zamčená heslem.');
    if (p.velikost > nejvys) throw const ChybaEpub('Část knihy je na čtečku moc velká.');
    if (p.hlavicka + 30 > _data.length || _b.getUint32(p.hlavicka, Endian.little) != 0x04034b50) throw _poskozeny;
    final od =
        p.hlavicka + 30 + _b.getUint16(p.hlavicka + 26, Endian.little) + _b.getUint16(p.hlavicka + 28, Endian.little);
    if (od + p.stisknuto > _data.length) throw _poskozeny;
    final vstup = Uint8List.sublistView(_data, od, od + p.stisknuto);
    final Uint8List vystup;
    switch (p.metoda) {
      case 0 when p.stisknuto == p.velikost:
        vystup = vstup;
      case 8:
        vystup = rozbal(vstup, p.velikost);
      default:
        throw _poskozeny;
    }
    if (_crc32(vystup) != p.crc) throw _poskozeny;
    return vystup;
  }
}

/// Spojí odkaz se složkou souboru, ve kterém stojí. Vrátí null pro adresy na internetu
/// a pro cesty, které vedou ven z archivu.
String? slozCestu(String zeSouboru, String odkaz) {
  var o = odkaz.split('#').first;
  if (o.contains(':') || o.contains('\\') || o.contains('\x00') || o.startsWith('/')) return null;
  try {
    // Jména v archivu se nedekódují, v odkazech bývá %20.
    if (zeSouboru.isNotEmpty) o = Uri.decodeComponent(o);
  } on ArgumentError {
    // Samotné procento ve jméně souboru.
  }
  final casti = zeSouboru.split('/')..removeLast();
  for (final c in o.split('/')) {
    if (c.isEmpty || c == '.') continue;
    if (c != '..') {
      casti.add(c);
    } else if (casti.isEmpty) {
      return null;
    } else {
      casti.removeLast();
    }
  }
  return casti.isEmpty ? null : casti.join('/');
}

final _tabulkaCrc = Uint32List.fromList([
  for (var n = 0; n < 256; n++)
    () {
      var c = n;
      for (var k = 0; k < 8; k++) {
        c = c & 1 == 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
      }
      return c;
    }(),
]);

int _crc32(Uint8List data) {
  var c = 0xffffffff;
  for (final b in data) {
    c = _tabulkaCrc[(c ^ b) & 0xff] ^ (c >>> 8);
  }
  return (c ^ 0xffffffff) & 0xffffffff;
}

/// Rozbalí data metodou deflate do přesně [velikost] bajtů. Jakmile by jich mělo být víc,
/// skončí chybou, takže malý soubor nemůže zabrat celou paměť.
Uint8List rozbal(Uint8List vstup, int velikost) => _Deflate(vstup, velikost).rozbal();

/// Kód a jeho délka pro každou možnou kombinaci příštích [bitu] bitů.
typedef _Tabulka = ({Uint16List znaky, Uint8List delky, int bitu});

class _Deflate {
  _Deflate(this._vstup, int velikost) : _vystup = Uint8List(velikost);

  static const _zakladDelky = [
    3,
    4,
    5,
    6,
    7,
    8,
    9,
    10,
    11,
    13,
    15,
    17,
    19,
    23,
    27,
    31,
    35,
    43,
    51,
    59,
    67,
    83,
    99,
    115,
    131,
    163,
    195,
    227,
    258, //
  ];
  static const _bityDelky = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0];
  static const _zakladDalky = [
    1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, //
    6145, 8193, 12289, 16385, 24577,
  ];
  static const _bityDalky = [
    0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13, //
  ];
  static const _poradiDelek = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15];

  static final _pevneZnaky = _tabulka([
    for (var i = 0; i < 288; i++)
      i < 144
          ? 8
          : i < 256
          ? 9
          : i < 280
          ? 7
          : 8,
  ]);
  static final _pevneDalky = _tabulka(List.filled(30, 5));

  final Uint8List _vstup, _vystup;
  var _cteno = 0, _psano = 0, _zasoba = 0, _bitu = 0;

  Uint8List rozbal() {
    var posledni = false;
    while (!posledni) {
      posledni = _cisloZBitu(1) == 1;
      switch (_cisloZBitu(2)) {
        case 0:
          _nestisknuty();
        case 1:
          _blok(_pevneZnaky, _pevneDalky);
        case 2:
          final (znaky, dalky) = _vlastniTabulky();
          _blok(znaky, dalky);
        default:
          throw _poskozeny;
      }
    }
    if (_psano != _vystup.length) throw _poskozeny;
    return _vystup;
  }

  void _dopln(int n) {
    while (_bitu < n) {
      // Kód na úplném konci může být kratší než tabulka, chybějící bity jsou nuly.
      if (_cteno > _vstup.length + 4) throw _poskozeny;
      _zasoba |= (_cteno < _vstup.length ? _vstup[_cteno] : 0) << _bitu;
      _cteno++;
      _bitu += 8;
    }
  }

  void _zahod(int n) {
    _zasoba >>>= n;
    _bitu -= n;
  }

  int _cisloZBitu(int n) {
    if (n == 0) return 0;
    _dopln(n);
    final v = _zasoba & ((1 << n) - 1);
    _zahod(n);
    return v;
  }

  int _znak(_Tabulka t) {
    _dopln(t.bitu);
    final i = _zasoba & ((1 << t.bitu) - 1);
    final d = t.delky[i];
    if (d == 0) throw _poskozeny;
    _zahod(d);
    return t.znaky[i];
  }

  void _nestisknuty() {
    _zahod(_bitu % 8);
    final delka = _cisloZBitu(16);
    if (_cisloZBitu(16) != delka ^ 0xffff) throw _poskozeny;
    // V zásobě mohou zůstat celé bajty načtené dopředu.
    _cteno -= _bitu ~/ 8;
    _zasoba = _bitu = 0;
    if (_cteno + delka > _vstup.length || _psano + delka > _vystup.length) throw _poskozeny;
    _vystup.setRange(_psano, _psano + delka, _vstup, _cteno);
    _cteno += delka;
    _psano += delka;
  }

  void _blok(_Tabulka znaky, _Tabulka dalky) {
    while (true) {
      final z = _znak(znaky);
      if (z == 256) return;
      if (z < 256) {
        if (_psano >= _vystup.length) throw _poskozeny;
        _vystup[_psano++] = z;
        continue;
      }
      if (z > 285) throw _poskozeny;
      final delka = _zakladDelky[z - 257] + _cisloZBitu(_bityDelky[z - 257]);
      final d = _znak(dalky);
      if (d > 29) throw _poskozeny;
      final dalka = _zakladDalky[d] + _cisloZBitu(_bityDalky[d]);
      if (dalka > _psano || _psano + delka > _vystup.length) throw _poskozeny;
      for (var i = 0; i < delka; i++, _psano++) {
        _vystup[_psano] = _vystup[_psano - dalka];
      }
    }
  }

  (_Tabulka, _Tabulka) _vlastniTabulky() {
    final znaku = _cisloZBitu(5) + 257, dalek = _cisloZBitu(5) + 1, kodu = _cisloZBitu(4) + 4;
    final delkyKodu = List.filled(19, 0);
    for (var i = 0; i < kodu; i++) {
      delkyKodu[_poradiDelek[i]] = _cisloZBitu(3);
    }
    final kody = _tabulka(delkyKodu);
    final delky = <int>[];
    while (delky.length < znaku + dalek) {
      final k = _znak(kody);
      if (k < 16) {
        delky.add(k);
        continue;
      }
      if (k == 16 && delky.isEmpty) throw _poskozeny;
      final (co, kolikrat) = switch (k) {
        16 => (delky.last, 3 + _cisloZBitu(2)),
        17 => (0, 3 + _cisloZBitu(3)),
        _ => (0, 11 + _cisloZBitu(7)),
      };
      for (var i = 0; i < kolikrat; i++) {
        delky.add(co);
      }
    }
    if (delky.length != znaku + dalek) throw _poskozeny;
    return (_tabulka(delky.sublist(0, znaku)), _tabulka(delky.sublist(znaku)));
  }

  static _Tabulka _tabulka(List<int> delky) {
    var bitu = 1;
    final pocty = List.filled(16, 0);
    for (final d in delky) {
      pocty[d]++;
      if (d > bitu) bitu = d;
    }
    pocty[0] = 0;
    final dalsi = List.filled(16, 0);
    var kod = 0;
    for (var d = 1; d <= 15; d++) {
      kod = (kod + pocty[d - 1]) << 1;
      dalsi[d] = kod;
      if (kod + pocty[d] > 1 << d) throw _poskozeny;
    }
    final znaky = Uint16List(1 << bitu), delkyKodu = Uint8List(1 << bitu);
    for (final (znak, d) in delky.indexed) {
      if (d == 0) continue;
      // Bity kódu jsou v datech od nejvyššího, čtou se od nejnižšího.
      var obraceny = 0;
      for (var i = 0, k = dalsi[d]++; i < d; i++, k >>= 1) {
        obraceny = obraceny << 1 | k & 1;
      }
      for (var i = obraceny; i < 1 << bitu; i += 1 << d) {
        znaky[i] = znak;
        delkyKodu[i] = d;
      }
    }
    return (znaky: znaky, delky: delkyKodu, bitu: bitu);
  }
}
