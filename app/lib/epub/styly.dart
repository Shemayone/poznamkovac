/// Co čtečka z vlastního vzhledu knihy převezme. Ostatní si řídí čtenář.
enum Zarovnani { vlevo, stred, vpravo }

class Vlastnosti {
  const Vlastnosti({
    this.tucne,
    this.kurziva,
    this.zarovnani,
    this.skryte = false,
    this.zachovatMezery = false,
    this.posun = 0,
  });

  factory Vlastnosti.zTextu(String deklarace) {
    bool? tucne, kurziva;
    Zarovnani? zarovnani;
    var skryte = false, mezery = false, posun = 0;
    for (final d in deklarace.split(';')) {
      final dvojtecka = d.indexOf(':');
      if (dvojtecka < 0) continue;
      final hodnota = d.substring(dvojtecka + 1).replaceFirst('!important', '').trim().toLowerCase();
      switch (d.substring(0, dvojtecka).trim().toLowerCase()) {
        case 'font-weight':
          tucne = switch (hodnota) {
            'bold' || 'bolder' => true,
            'normal' || 'lighter' => false,
            _ => switch (int.tryParse(hodnota)) {
              final n? => n >= 600,
              null => tucne,
            },
          };
        case 'font-style':
          kurziva = hodnota == 'italic' || hodnota == 'oblique';
        case 'text-align':
          zarovnani = switch (hodnota) {
            'center' => Zarovnani.stred,
            'right' || 'end' => Zarovnani.vpravo,
            _ => Zarovnani.vlevo,
          };
        case 'display':
          skryte = hodnota == 'none';
        case 'white-space':
          mezery = hodnota.startsWith('pre');
        case 'vertical-align':
          posun = switch (hodnota) {
            'super' => 1,
            'sub' => -1,
            _ => 0,
          };
      }
    }
    return Vlastnosti(
      tucne: tucne,
      kurziva: kurziva,
      zarovnani: zarovnani,
      skryte: skryte,
      zachovatMezery: mezery,
      posun: posun,
    );
  }

  final bool? tucne, kurziva;
  final Zarovnani? zarovnani;
  final bool skryte, zachovatMezery;

  /// 1 je horní index, -1 dolní.
  final int posun;

  Vlastnosti pres(Vlastnosti v) => Vlastnosti(
    tucne: v.tucne ?? tucne,
    kurziva: v.kurziva ?? kurziva,
    zarovnani: v.zarovnani ?? zarovnani,
    skryte: v.skryte || skryte,
    zachovatMezery: v.zachovatMezery || zachovatMezery,
    posun: v.posun != 0 ? v.posun : posun,
  );
}

/// Pravidla podle značky a třídy. Složitější selektory a odkazy na jiné soubory se přeskočí.
class Styly {
  const Styly([this._pravidla = const {}]);

  factory Styly.zCss(String css) {
    final pravidla = <String, Vlastnosti>{};
    final cisty = _bezKomentaru(css);
    var od = 0;
    while (true) {
      final otevreno = cisty.indexOf('{', od);
      if (otevreno < 0) break;
      final zavreno = cisty.indexOf('}', otevreno);
      if (zavreno < 0) break;
      // Uvnitř @media stojí selektor až za další závorkou.
      final telo = cisty.lastIndexOf('{', zavreno);
      final zacatek = telo == otevreno ? od : otevreno + 1;
      // Před pravidlem může stát i @import nebo @charset ukončený středníkem.
      final selektory = cisty.substring(zacatek, telo).split(RegExp('[;}]')).last;
      final v = Vlastnosti.zTextu(cisty.substring(telo + 1, zavreno));
      for (final s in selektory.split(',')) {
        final klic = s.trim();
        if (!_jednoduchy.hasMatch(klic)) continue;
        final stare = pravidla[_klic(klic)];
        pravidla[_klic(klic)] = stare == null ? v : stare.pres(v);
      }
      od = zavreno + 1;
    }
    return Styly(pravidla);
  }

  static final _jednoduchy = RegExp(r'^[a-zA-Z0-9]*(\.[\w-]+)?$');
  static String _klic(String s) {
    final tecka = s.indexOf('.');
    return tecka < 0 ? s.toLowerCase() : s.substring(0, tecka).toLowerCase() + s.substring(tecka);
  }

  static String _bezKomentaru(String css) {
    final vysledek = StringBuffer();
    var od = 0;
    while (true) {
      final zacatek = css.indexOf('/*', od);
      if (zacatek < 0) break;
      vysledek.write(css.substring(od, zacatek));
      final konec = css.indexOf('*/', zacatek + 2);
      if (konec < 0) return vysledek.toString();
      od = konec + 2;
    }
    return (vysledek..write(css.substring(od))).toString();
  }

  final Map<String, Vlastnosti> _pravidla;

  Vlastnosti pro(String znacka, Iterable<String> tridy, String? primo) {
    var v = _pravidla[znacka] ?? const Vlastnosti();
    for (final t in tridy) {
      if (_pravidla['.$t'] case final p?) v = v.pres(p);
    }
    for (final t in tridy) {
      if (_pravidla['$znacka.$t'] case final p?) v = v.pres(p);
    }
    return primo == null ? v : v.pres(Vlastnosti.zTextu(primo));
  }
}
