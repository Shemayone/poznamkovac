import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import 'archiv.dart';
import 'kotva.dart';
import 'styly.dart';

enum DruhOdstavce { text, nadpis, predformatovany, cara, obrazek }

/// Kus textu se stejným vzhledem, který v knize leží v jednom kuse vedle sebe.
class Usek {
  const Usek({
    required this.od,
    required this.delka,
    required this.cesta,
    required this.posun,
    this.tucne = false,
    this.kurziva = false,
    this.index = 0,
    this.odkaz,
  });

  /// Začátek v textu odstavce.
  final int od;
  final int delka;

  /// Kde text leží v dokumentu: cesta k textu a pozice prvního znaku v něm.
  final List<int> cesta;
  final int posun;
  final bool tucne, kurziva;
  final int index;
  final String? odkaz;

  int get konec => od + delka;
}

class Odstavec {
  const Odstavec({
    required this.druh,
    required this.zacatek,
    required this.text,
    required this.useky,
    required this.cesta,
    this.uroven = 0,
    this.odsazeni = 0,
    this.odrazka,
    this.zarovnani,
    this.pokracovani = false,
    this.obrazek,
  });

  final DruhOdstavce druh;

  /// Pozice prvního znaku v textu celé kapitoly.
  final int zacatek;

  /// Text odstavce, u obrázku jeho popis.
  final String text;
  final List<Usek> useky;

  /// Cesta k prvku, pro místa bez textu.
  final List<int> cesta;

  /// Úroveň nadpisu od 1 do 6.
  final int uroven;
  final int odsazeni;
  final String? odrazka;
  final Zarovnani? zarovnani;

  /// Druhá a další část rozděleného odstavce.
  final bool pokracovani;

  /// Cesta k obrázku v archivu.
  final String? obrazek;

  int get delka => useky.isEmpty ? 0 : text.length;
  int get konec => zacatek + delka;
}

typedef Rozsah = ({int od, int konec});

/// Kapitola rozebraná na odstavce. Místa v ní se počítají jako pozice v [text].
class Kapitola {
  Kapitola(this.odstavce, this.znacky) : text = [for (final o in odstavce) o.useky.isEmpty ? '' : o.text].join('\n');

  final List<Odstavec> odstavce;
  final String text;

  /// Pozice prvků, na které míří odkazy.
  final Map<String, int> znacky;

  /// Pořadí odstavce, ve kterém pozice leží.
  int odstavecNa(int pozice) {
    var a = 0, b = odstavce.length - 1;
    while (a < b) {
      final m = (a + b + 1) ~/ 2;
      odstavce[m].zacatek <= pozice ? a = m : b = m - 1;
    }
    return a;
  }

  /// Místo v dokumentu. U konce úseku ([konec]) se bere znak před pozicí.
  Bod? bod(int pozice, {bool konec = false}) {
    if (odstavce.isEmpty) return null;
    final o = odstavce[odstavecNa(konec && pozice > 0 ? pozice - 1 : pozice)];
    if (o.useky.isEmpty) return (cesta: o.cesta, znak: null);
    final v = pozice - o.zacatek;
    if (konec) {
      final u = o.useky.lastWhere((u) => u.od < v, orElse: () => o.useky.first);
      return (cesta: u.cesta, znak: u.posun + (v - u.od).clamp(0, u.delka));
    }
    final u = o.useky.firstWhere((u) => v < u.konec, orElse: () => o.useky.last);
    return (cesta: u.cesta, znak: u.posun + (v - u.od).clamp(0, u.delka));
  }

  /// Pozice místa v dokumentu. Když tam text není, vrátí nejbližší další.
  int pozice(Bod b, {bool konec = false}) {
    int? posledni;
    for (final o in odstavce) {
      if (o.useky.isEmpty && porovnejCesty(o.cesta, b.cesta) >= 0) return o.zacatek;
      for (final u in o.useky) {
        final c = porovnejCesty(u.cesta, b.cesta);
        final znak = b.znak ?? 0;
        if (c == 0) {
          final v = znak - u.posun;
          if (v >= 0 && (konec ? v <= u.delka : v < u.delka)) return o.zacatek + u.od + v;
          if (v < 0) return konec && posledni != null ? posledni : o.zacatek + u.od;
        } else if (c > 0) {
          return konec && posledni != null ? posledni : o.zacatek + u.od;
        }
        posledni = o.zacatek + u.konec;
      }
    }
    return posledni ?? 0;
  }

  static const _okoli = 40;

  /// Popíše úsek tak, aby se dal najít znovu. Prázdný úsek je jen místo.
  Misto? misto(List<int> kniha, Rozsah r, {required String otisk, String kapitola = '', double podil = 0}) {
    final od = bod(r.od);
    if (od == null) return null;
    final konec = r.konec > r.od ? bod(r.konec, konec: true) : null;
    return Misto(
      otisk: otisk,
      cfi: Kotva(kniha: kniha, od: od, konec: konec).cfi,
      citat: text.substring(r.od, r.konec),
      pred: text.substring((r.od - _okoli).clamp(0, r.od), r.od),
      po: text.substring(r.konec, (r.konec + _okoli).clamp(r.konec, text.length)),
      kapitola: kapitola,
      podil: podil,
    );
  }

  /// Najde úsek podle kotvy. Když na jejím místě stojí jiný text, hledá se citát v celé kapitole
  /// a vybere se výskyt se stejným okolím. Vrátí null, když v kapitole není.
  Rozsah? najdi(Misto m) {
    final k = Kotva.zCfi(m.cfi);
    final od = k == null ? 0 : pozice(k.od);
    if (m.citat.isEmpty) return k == null ? null : (od: od, konec: od);
    final konec = k?.konec;
    if (konec != null) {
      final d = pozice(konec, konec: true);
      if (d > od && text.substring(od, d) == m.citat) return (od: od, konec: d);
    }
    Rozsah? nejlepsi;
    var skore = -1, vzdalenost = 0;
    for (var i = text.indexOf(m.citat); i >= 0; i = text.indexOf(m.citat, i + 1)) {
      final d = i + m.citat.length;
      final s = _shodaPred(text, i, m.pred) + _shodaPo(text, d, m.po);
      if (s > skore || (s == skore && (i - od).abs() < vzdalenost)) {
        nejlepsi = (od: i, konec: d);
        skore = s;
        vzdalenost = (i - od).abs();
      }
    }
    return nejlepsi;
  }

  static int _shodaPred(String text, int i, String pred) {
    var n = 0;
    while (n < pred.length && n < i && text[i - 1 - n] == pred[pred.length - 1 - n]) {
      n++;
    }
    return n;
  }

  static int _shodaPo(String text, int i, String po) {
    var n = 0;
    while (n < po.length && i + n < text.length && text[i + n] == po[n]) {
      n++;
    }
    return n;
  }
}

/// Přečte XHTML i s chybami, které by přísný rozbor XML odmítl.
Document rozeberDokument(String xhtml) => html.parse(
  // V HTML se <title/> nebo <a id="x"/> neuzavírá, v XHTML ano.
  xhtml.replaceAllMapped(_samouzaviraci, (m) => '<${m[1]}${m[2]}></${m[1]}>'),
);
final _samouzaviraci = RegExp(
  r'<(?!(?:area|base|br|col|embed|hr|img|input|link|meta|param|source|track|wbr)\b)([a-zA-Z][\w:-]*)((?:\s[^<>]*)?)/>',
  caseSensitive: false,
);

/// [cesta] je soubor kapitoly v archivu, podle ní se skládají odkazy.
Kapitola rozeberKapitolu(String xhtml, {String cesta = '', Styly styly = const Styly()}) {
  final koren = rozeberDokument(xhtml).documentElement;
  final s = _Stavitel(cesta, styly);
  if (koren != null) s.deti(koren, const [], const _Stav(), 0);
  s.uzavri();
  return Kapitola(s.odstavce, s.znacky);
}

/// Co odstavec zdědil od prvků okolo.
class _Stav {
  const _Stav({this.vlastnosti = const Vlastnosti(), this.nadpis = 0, this.odsazeni = 0, this.odkaz, this.pre = false});
  final Vlastnosti vlastnosti;
  final int nadpis, odsazeni;
  final String? odkaz;
  final bool pre;
}

class _Stavitel {
  _Stavitel(this._soubor, this._styly);

  static const _maxHloubka = 120;

  /// Delší odstavec by se při každém překreslení sázel celý.
  static const _maxOdstavec = 4000;

  static const _preskocit = {
    'head', 'script', 'style', 'template', 'iframe', 'object', 'embed', 'audio', 'video', 'canvas', //
    'noscript', 'rt', 'rp',
  };
  static const _bloky = {
    'address', 'article', 'aside', 'blockquote', 'body', 'caption', 'center', 'dd', 'details', 'div', 'dl', 'dt', //
    'fieldset', 'figcaption', 'figure', 'footer', 'form', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'header', 'li', 'main', //
    'nav', 'ol', 'p', 'pre', 'section', 'summary', 'table', 'tbody', 'tfoot', 'thead', 'tr', 'ul',
  };

  final String _soubor;
  final Styly _styly;
  final odstavce = <Odstavec>[];
  final znacky = <String, int>{};

  var _delkaKapitoly = 0;
  final _text = StringBuffer();
  var _useky = <Usek>[];
  var _stav = const _Stav();
  var _cesta = const <int>[];
  String? _odrazka;
  var _pokracovani = false;

  int get _zacatek => odstavce.isEmpty ? 0 : _delkaKapitoly + 1;

  void deti(Node rodic, List<int> cesta, _Stav stav, int hloubka) {
    if (hloubka > _maxHloubka) return;
    var prvku = 0, posun = 0;
    for (final n in rodic.nodes) {
      if (n is Text) {
        _pridej(n.data, [...cesta, prvku * 2 + 1], posun, stav);
        posun += n.data.length;
      } else if (n is Element) {
        prvku++;
        posun = 0;
        _prvek(n, [...cesta, prvku * 2], stav, hloubka + 1);
      }
    }
  }

  void _prvek(Element e, List<int> cesta, _Stav stav, int hloubka) {
    final znacka = e.localName ?? '';
    if (_preskocit.contains(znacka) || e.attributes.containsKey('hidden')) return;
    final v = _styly.pro(znacka, e.classes, e.attributes['style']);
    if (v.skryte) return;
    final blok = _bloky.contains(znacka);
    if (blok) uzavri();
    for (final id in [e.id, if (znacka == 'a') e.attributes['name'] ?? '']) {
      if (id.isNotEmpty) znacky.putIfAbsent(id, () => _zacatek + _text.length);
    }
    switch (znacka) {
      case 'br':
        if (_text.isNotEmpty) _text.write('\n');
        _posledniMezera = true;
        return;
      case 'hr':
        uzavri();
        _uloz(DruhOdstavce.cara, '', const [], cesta);
        return;
      case 'img' || 'image':
        final odkaz = [
          for (final MapEntry(:key, :value) in e.attributes.entries)
            if ('$key' == 'src' || '$key'.split(':').last == 'href') value,
        ].firstOrNull;
        final obrazek = odkaz == null ? null : slozCestu(_soubor, odkaz);
        final popis = (e.attributes['alt'] ?? '').trim();
        if (obrazek == null && popis.isEmpty) return;
        uzavri();
        _uloz(DruhOdstavce.obrazek, popis, const [], cesta, obrazek: obrazek);
        return;
      case 'td' || 'th':
        if (_text.isNotEmpty) _text.write('   ');
        _posledniMezera = true;
    }

    final zdedeno = Vlastnosti(
      tucne: stav.vlastnosti.tucne,
      kurziva: stav.vlastnosti.kurziva,
      zarovnani: stav.vlastnosti.zarovnani,
      posun: stav.vlastnosti.posun,
    );
    final znackou = switch (znacka) {
      'b' || 'strong' || 'th' || 'dt' => const Vlastnosti(tucne: true),
      'i' || 'em' || 'cite' || 'dfn' || 'var' => const Vlastnosti(kurziva: true),
      'sup' => const Vlastnosti(posun: 1),
      'sub' => const Vlastnosti(posun: -1),
      'center' => const Vlastnosti(zarovnani: Zarovnani.stred),
      _ => const Vlastnosti(),
    };
    final cil = znacka == 'a' ? e.attributes['href'] : null;
    final nadpis = RegExp(r'^h[1-6]$').hasMatch(znacka) ? int.parse(znacka[1]) : stav.nadpis;
    final odsadit = const {'blockquote', 'ul', 'ol', 'dd'}.contains(znacka);
    final novy = _Stav(
      vlastnosti: zdedeno.pres(znackou).pres(v),
      nadpis: nadpis,
      odsazeni: (stav.odsazeni + (odsadit ? 1 : 0)).clamp(0, 4),
      odkaz: cil ?? stav.odkaz,
      pre: stav.pre || znacka == 'pre' || v.zachovatMezery,
    );
    if (blok) {
      _stav = novy;
      _cesta = cesta;
      if (znacka == 'li') _odrazka = _znackaPolozky(e);
    }
    deti(e, cesta, novy, hloubka);
    if (blok) {
      uzavri();
      _odrazka = null;
      _stav = stav;
      _cesta = cesta.sublist(0, cesta.length - 1);
    }
  }

  /// Poslední použité číslo v každém číslovaném seznamu.
  final _cisla = <Element, int>{};

  String _znackaPolozky(Element li) {
    final seznam = li.parent;
    if (seznam == null || seznam.localName != 'ol') return '•';
    final cislo = (_cisla[seznam] ?? (int.tryParse(seznam.attributes['start'] ?? '') ?? 1) - 1) + 1;
    _cisla[seznam] = cislo;
    return '$cislo.';
  }

  static bool _mezera(int z) => z == 0x20 || z == 0x0a || z == 0x09 || z == 0x0d || z == 0x0c;

  void _pridej(String data, List<int> cesta, int posun, _Stav stav) {
    final v = stav.vlastnosti;
    // Souvislý úsek původního textu, který se jen přepíše.
    var odTextu = _text.length, odDat = 0, delka = 0;
    void uloz() {
      if (delka > 0) {
        _useky.add(
          Usek(
            od: odTextu,
            delka: delka,
            cesta: cesta,
            posun: posun + odDat,
            tucne: v.tucne ?? false,
            kurziva: v.kurziva ?? false,
            index: v.posun,
            odkaz: stav.odkaz,
          ),
        );
      }
      delka = 0;
    }

    void pis(int znak, int i) {
      if (delka == 0) {
        odTextu = _text.length;
        odDat = i;
      }
      _text.writeCharCode(znak);
      delka++;
    }

    for (var i = 0; i < data.length; i++) {
      final z = data.codeUnitAt(i);
      if (z == 0xad || (z < 0x20 && !_mezera(z))) {
        // Měkké spojovníky by překážely v citátech i při hledání.
        uloz();
      } else if (!_mezera(z)) {
        pis(z, i);
        _posledniMezera = false;
      } else if (stav.pre) {
        pis(z == 0x0d || z == 0x0c ? 0x20 : z, i);
        _posledniMezera = false;
      } else if (_text.length > _maxOdstavec) {
        uloz();
        uzavri();
        _pokracovani = true;
      } else if (_text.isEmpty || _posledniMezera) {
        uloz();
      } else {
        pis(0x20, i);
        _posledniMezera = true;
      }
    }
    uloz();
  }

  var _posledniMezera = false;

  /// Ukončí rozepsaný odstavec.
  void uzavri() {
    final cely = _text.toString();
    final text = cely.trimRight();
    if (text.isNotEmpty) {
      final useky = [
        for (final u in _useky)
          if (u.konec <= text.length)
            u
          else if (u.od < text.length)
            Usek(
              od: u.od,
              delka: text.length - u.od,
              cesta: u.cesta,
              posun: u.posun,
              tucne: u.tucne,
              kurziva: u.kurziva,
              index: u.index,
              odkaz: u.odkaz,
            ),
      ];
      final druh = _stav.nadpis > 0
          ? DruhOdstavce.nadpis
          : _stav.pre
          ? DruhOdstavce.predformatovany
          : DruhOdstavce.text;
      if (useky.isNotEmpty) _uloz(druh, text, useky, _cesta);
    }
    _text.clear();
    _useky = [];
    _posledniMezera = false;
    _pokracovani = false;
  }

  void _uloz(DruhOdstavce druh, String text, List<Usek> useky, List<int> cesta, {String? obrazek}) {
    final o = Odstavec(
      druh: druh,
      zacatek: _zacatek,
      text: text,
      useky: useky,
      cesta: cesta,
      uroven: _stav.nadpis,
      odsazeni: _stav.odsazeni,
      odrazka: useky.isEmpty ? null : _odrazka,
      zarovnani: _stav.vlastnosti.zarovnani,
      pokracovani: _pokracovani,
      obrazek: obrazek,
    );
    if (useky.isNotEmpty) _odrazka = null;
    odstavce.add(o);
    _delkaKapitoly = o.konec;
  }
}
