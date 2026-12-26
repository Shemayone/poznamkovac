import 'dart:convert';
import 'dart:typed_data';

import 'package:html/dom.dart';
import 'package:xml/xml.dart';

import 'archiv.dart';
import 'kapitola.dart';
import 'styly.dart';

export 'archiv.dart' show ChybaEpub;
export 'kapitola.dart';
export 'kotva.dart';

/// Jeden soubor s textem v pořadí, v jakém se čte.
typedef CastKnihy = ({String cesta, int velikost, List<int> kroky});

/// Řádek obsahu knihy. [znacka] je místo uvnitř souboru, nebo prázdný text.
typedef PolozkaObsahu = ({String nazev, int cast, String znacka, int uroven});

/// Otevřená kniha. Z archivu se čte jen to, co je zrovna potřeba. Skripty se nikdy
/// nespouštějí a nic se nenačítá z internetu, protože čtečka z knihy bere jen text a obrázky.
class Epub {
  Epub._(this._archiv, this.nazev, this.autori, this.casti, this.obsah, this._styly);

  static const _maxKapitola = 12 * 1024 * 1024;
  static const _maxObrazek = 24 * 1024 * 1024;
  static const _maxStyly = 512 * 1024;

  final Archiv _archiv;
  final String nazev;
  final List<String> autori;
  final List<CastKnihy> casti;
  final List<PolozkaObsahu> obsah;
  final Styly _styly;

  late final int _celkem = casti.fold(0, (s, c) => s + c.velikost);

  /// Vyhodí [ChybaEpub] s vysvětlením, když soubor není kniha, kterou jde číst.
  factory Epub.otevri(Uint8List data) {
    try {
      return _otevri(Archiv(data));
    } on XmlException {
      throw const ChybaEpub('Soubor je poškozený, knihu z něj nejde otevřít.');
    }
  }

  static Epub _otevri(Archiv archiv) {
    _overZamek(archiv);
    final obal = _xml(archiv, 'META-INF/container.xml');
    final cestaKnihy = _prvky(obal, 'rootfile').map((e) => e.getAttribute('full-path')).nonNulls.firstOrNull;
    final hlavni = cestaKnihy == null ? null : slozCestu('', cestaKnihy);
    final kniha = hlavni == null ? null : _xml(archiv, hlavni)?.rootElement;
    if (hlavni == null || kniha == null) throw const ChybaEpub('Tenhle soubor není EPUB.');

    final soubory = <String, ({String cesta, String typ, String vlastnosti})>{};
    for (final e in _prvky(kniha, 'item')) {
      final cesta = slozCestu(hlavni, e.getAttribute('href') ?? '');
      if (cesta == null) continue;
      soubory[e.getAttribute('id') ?? ''] = (
        cesta: cesta,
        typ: e.getAttribute('media-type') ?? '',
        vlastnosti: e.getAttribute('properties') ?? '',
      );
    }

    final casti = <CastKnihy>[];
    String? idObsahu;
    for (final (i, e) in kniha.childElements.indexed) {
      if (e.name.local != 'spine') continue;
      idObsahu = e.getAttribute('toc');
      for (final (j, odkaz) in e.childElements.indexed) {
        final s = soubory[odkaz.getAttribute('idref')];
        if (s == null || archiv.velikost(s.cesta) == 0) continue;
        if (!s.typ.contains('html') && !s.typ.contains('dtbook')) continue;
        casti.add((cesta: s.cesta, velikost: archiv.velikost(s.cesta), kroky: [(i + 1) * 2, (j + 1) * 2]));
      }
    }
    if (casti.isEmpty) throw const ChybaEpub('V knize není žádný text, který by šel číst.');

    String udaj(XmlElement e) => e.innerText.replaceAll(RegExp(r'\s+'), ' ').trim();
    final navigace = soubory.values.where((s) => s.vlastnosti.split(' ').contains('nav')).firstOrNull;
    final ncx = soubory[idObsahu] ?? soubory.values.where((s) => s.typ == 'application/x-dtbncx+xml').firstOrNull;
    var obsah = navigace == null ? const <PolozkaObsahu>[] : _obsahZNavigace(archiv, navigace.cesta, casti);
    if (obsah.isEmpty && ncx != null) obsah = _obsahZNcx(archiv, ncx.cesta, casti);

    final css = StringBuffer();
    for (final s in soubory.values.where((s) => s.typ == 'text/css')) {
      if (css.length + archiv.velikost(s.cesta) > _maxStyly) break;
      try {
        css.writeln(_text(archiv.cti(s.cesta) ?? Uint8List(0)));
      } on ChybaEpub {
        // Bez vzhledu se kniha číst dá.
        continue;
      }
    }

    return Epub._(
      archiv,
      _prvky(kniha, 'title').map(udaj).firstOrNull ?? '',
      [
        for (final e in _prvky(kniha, 'creator'))
          if (udaj(e).isNotEmpty) udaj(e),
      ],
      casti,
      obsah,
      Styly.zCss('$css'),
    );
  }

  /// Písma bývají zakódovaná i v nezamčených knihách, cokoli jiného znamená ochranu.
  static void _overZamek(Archiv archiv) {
    final sifry = _xml(archiv, 'META-INF/encryption.xml');
    const pisma = {'http://www.idpf.org/2008/embedding', 'http://ns.adobe.com/pdf/enc#RC'};
    if (_prvky(sifry, 'EncryptionMethod').any((e) => !pisma.contains(e.getAttribute('Algorithm')))) {
      throw const ChybaEpub('Kniha je zamčená ochranou proti kopírování, čtečka ji neumí otevřít.');
    }
  }

  static String _text(Uint8List data) {
    if (data.length >= 2) {
      final velky = data[0] == 0xfe && data[1] == 0xff;
      if (velky || (data[0] == 0xff && data[1] == 0xfe)) {
        final b = ByteData.sublistView(data);
        return String.fromCharCodes([
          for (var i = 2; i + 1 < data.length; i += 2) b.getUint16(i, velky ? Endian.big : Endian.little),
        ]);
      }
    }
    return utf8.decode(data, allowMalformed: true);
  }

  static XmlDocument? _xml(Archiv archiv, String cesta) {
    final data = archiv.cti(cesta, nejvys: _maxKapitola);
    return data == null ? null : XmlDocument.parse(_text(data));
  }

  static Iterable<XmlElement> _prvky(XmlNode? kde, String jmeno) =>
      kde == null ? const [] : kde.descendantElements.where((e) => e.name.local == jmeno);

  static PolozkaObsahu? _polozka(String obsah, String nazev, String odkaz, int uroven, List<CastKnihy> casti) {
    final cesta = slozCestu(obsah, odkaz);
    final cast = casti.indexWhere((c) => c.cesta == cesta);
    final cisty = nazev.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cast < 0 || cisty.isEmpty) return null;
    return (nazev: cisty, cast: cast, znacka: znackaOdkazu(odkaz), uroven: uroven);
  }

  static List<PolozkaObsahu> _obsahZNcx(Archiv archiv, String cesta, List<CastKnihy> casti) {
    final vysledek = <PolozkaObsahu>[];
    void projdi(XmlElement rodic, int uroven) {
      for (final bod in rodic.childElements.where((e) => e.name.local == 'navPoint')) {
        final nazev = bod.childElements.where((e) => e.name.local == 'navLabel').firstOrNull?.innerText ?? '';
        final odkaz = bod.childElements.where((e) => e.name.local == 'content').firstOrNull?.getAttribute('src') ?? '';
        final p = _polozka(cesta, nazev, odkaz, uroven, casti);
        if (p != null) vysledek.add(p);
        if (uroven < 8) projdi(bod, uroven + 1);
      }
    }

    try {
      final mapa = _prvky(_xml(archiv, cesta), 'navMap').firstOrNull;
      if (mapa != null) projdi(mapa, 0);
    } on XmlException {
      // Bez obsahu se kniha číst dá.
    } on ChybaEpub {
      // Totéž.
    }
    return vysledek;
  }

  static List<PolozkaObsahu> _obsahZNavigace(Archiv archiv, String cesta, List<CastKnihy> casti) {
    final vysledek = <PolozkaObsahu>[];
    void projdi(Element seznam, int uroven) {
      for (final li in seznam.children.where((e) => e.localName == 'li')) {
        final a = li.children.where((e) => e.localName == 'a').firstOrNull;
        if (a != null) {
          final p = _polozka(cesta, a.text, a.attributes['href'] ?? '', uroven, casti);
          if (p != null) vysledek.add(p);
        }
        for (final ol in li.children.where((e) => e.localName == 'ol')) {
          if (uroven < 8) projdi(ol, uroven + 1);
        }
      }
    }

    try {
      final data = archiv.cti(cesta, nejvys: _maxKapitola);
      if (data == null) return vysledek;
      final seznamy = rozeberDokument(_text(data)).getElementsByTagName('nav');
      final nav =
          seznamy.where((n) => (n.attributes['epub:type'] ?? '').split(' ').contains('toc')).firstOrNull ??
          seznamy.firstOrNull;
      for (final ol in nav?.getElementsByTagName('ol').take(1) ?? const <Element>[]) {
        projdi(ol, 0);
      }
    } on ChybaEpub {
      // Bez obsahu se kniha číst dá.
    }
    return vysledek;
  }

  /// Podklady pro [rozeber]. Rozbor je zvlášť, aby u dlouhé kapitoly mohl běžet mimo hlavní vlákno.
  ({String xhtml, String cesta, Styly styly}) podklady(int cast) => (
    xhtml: _text(_archiv.cti(casti[cast].cesta, nejvys: _maxKapitola) ?? Uint8List(0)),
    cesta: casti[cast].cesta,
    styly: _styly,
  );

  static Kapitola rozeber(({String xhtml, String cesta, Styly styly}) p) =>
      rozeberKapitolu(p.xhtml, cesta: p.cesta, styly: p.styly);

  /// Obrázek z archivu, nebo null, když chybí nebo je vadný.
  Uint8List? obrazek(String cesta) {
    try {
      return _archiv.cti(cesta, nejvys: _maxObrazek);
    } on ChybaEpub {
      return null;
    }
  }

  /// Kam vede odkaz ze souboru [zeSouboru]. Odkazy ven z knihy vrátí null.
  ({int cast, String znacka})? cilOdkazu(String zeSouboru, String odkaz) {
    final cesta = odkaz.startsWith('#') ? zeSouboru : slozCestu(zeSouboru, odkaz);
    final cast = casti.indexWhere((c) => c.cesta == cesta);
    return cast < 0 ? null : (cast: cast, znacka: znackaOdkazu(odkaz));
  }

  /// Kolik z knihy je přečteno, když je z části [cast] přečteno [vKapitole] (0 až 1).
  double podil(int cast, double vKapitole) {
    if (_celkem == 0) return 0;
    final pred = casti.take(cast).fold(0, (s, c) => s + c.velikost);
    return ((pred + casti[cast].velikost * vKapitole) / _celkem).clamp(0, 1);
  }

  /// Pořadí části podle kroků z CFI, nebo null, když v knize není.
  int? cast(List<int> kroky) {
    final i = casti.indexWhere((c) => c.kroky.last == kroky.last && c.kroky.length == kroky.length);
    return i < 0 ? null : i;
  }

  /// Položka obsahu, do které místo patří.
  PolozkaObsahu? polozkaObsahu(int cast, int pozice, Kapitola kapitola) {
    PolozkaObsahu? vysledek;
    for (final p in obsah) {
      final tady = p.cast < cast || (p.cast == cast && (kapitola.znacky[p.znacka] ?? 0) <= pozice);
      if (tady && (vysledek == null || p.cast >= vysledek.cast)) vysledek = p;
    }
    return vysledek;
  }
}

String znackaOdkazu(String odkaz) {
  final i = odkaz.indexOf('#');
  if (i < 0) return '';
  try {
    return Uri.decodeComponent(odkaz.substring(i + 1));
  } on ArgumentError {
    return odkaz.substring(i + 1);
  }
}
