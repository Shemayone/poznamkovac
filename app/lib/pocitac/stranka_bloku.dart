import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../data/cteni.dart';
import '../data/hledani.dart';
import '../data/pocitac.dart';
import '../data/sklad.dart';
import '../data/zaznam.dart';
import '../main.dart';
import '../obrazovky/eknihy.dart';
import '../prvky/ekniha.dart';
import '../prvky/prvky.dart';
import '../prvky/vzhled.dart';
import 'nahled.dart';
import 'rozlozeni.dart';
import 'seznamy.dart';

enum Sloupec {
  nazev('Název'),
  druh('Druh'),
  blok('U bloku'),
  upraveno('Upraveno');

  const Sloupec(this.nadpis);
  final String nadpis;
}

/// Co má uživatel v tabulce vybrané a jak ji má seřazenou.
class StavTabulky {
  String? vybrany;
  Sloupec? podle;
  var vzestupne = true;
  var zPodbloku = true;
}

/// Nejdelší cesta z nadbloků k bloku, od nejvyššího. Při shodě rozhoduje abeceda.
List<Blok> cestaKBloku(Sklad sklad, String id) {
  final hotove = <String, List<Blok>>{};
  List<Blok> cesta(String id, Set<String> pod) => hotove[id] ??= () {
    var nejdelsi = const <Blok>[];
    for (final n in sklad.nadbloky(id)) {
      // Kruh může vzniknout, když se vazby přidají na dvou zařízeních zároveň.
      if (pod.contains(n.id)) continue;
      final c = [...cesta(n.id, {...pod, n.id}), n];
      if (c.length > nejdelsi.length) nejdelsi = c;
    }
    return nejdelsi;
  }();
  return cesta(id, {id});
}

typedef _Radek = ({Zdroj zdroj, Blok blok});

class StrankaBloku extends StatefulWidget {
  const StrankaBloku({
    super.key,
    required this.blok,
    required this.stav,
    required this.onUprav,
    required this.onNadblok,
    required this.onPodblok,
  });
  final Blok blok;
  final StavTabulky stav;
  final VoidCallback onUprav;
  final VoidCallback onNadblok;
  final VoidCallback onPodblok;

  @override
  State<StrankaBloku> createState() => _StrankaBlokuState();
}

class _StrankaBlokuState extends State<StrankaBloku> {
  final _nahled = GlobalKey();

  StavTabulky get _stav => widget.stav;
  Sloupec get _podle => _stav.podle ?? (widget.blok.jeKniha ? Sloupec.druh : Sloupec.upraveno);
  bool get _vzestupne => _stav.podle == null ? widget.blok.jeKniha : _stav.vzestupne;

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final blok = widget.blok;
    final maPodbloky = sklad.podbloky(blok.id).isNotEmpty;
    final radky = <_Radek>[
      for (final z in sklad.zdrojeBloku(blok.id)) (zdroj: z, blok: blok),
      if (_stav.zPodbloku)
        for (final (z, b) in sklad.zdrojeZPodbloku(blok.id)) (zdroj: z, blok: b),
    ];
    final smer = _vzestupne ? 1 : -1;
    radky.sort((a, b) => smer * _porovnej(a, b, _podle));
    final vybrany = radky.where((r) => r.zdroj.id == _stav.vybrany).firstOrNull ?? radky.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Hlavicka(widget),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, o) {
            final vedle = o.maxWidth >= 700 * max(1, zvetseni(context));
            final tabulka = _Tabulka(
              radky: radky,
              blok: blok,
              vybrany: vybrany?.zdroj.id,
              podle: _podle,
              vzestupne: _vzestupne,
              zPodbloku: maPodbloky ? _stav.zPodbloku : null,
              onZPodbloku: (v) => setState(() => _stav.zPodbloku = v),
              onSeradit: (s) => setState(() {
                _stav
                  ..vzestupne = s == _podle ? !_vzestupne : s != Sloupec.upraveno
                  ..podle = s;
              }),
              onVybrat: (id) {
                setState(() => _stav.vybrany = id);
                if (!vedle) _ukazNahled();
              },
            );
            final nahled = Nahled(vybrany?.zdroj, key: _nahled);
            if (!vedle) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [tabulka, const SizedBox(height: 20), nahled],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: tabulka),
                const SizedBox(width: 20),
                SizedBox(width: max(270, (o.maxWidth - 20) / 3), child: nahled),
              ],
            );
          },
        ),
      ],
    );
  }

  void _ukazNahled() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final c = _nahled.currentContext;
    if (c == null || !c.mounted) return;
    Scrollable.ensureVisible(
      c,
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 250),
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
  });

  static int _porovnej(_Radek a, _Radek b, Sloupec podle) {
    int text(String x, String y) => bezDiakritiky(x).compareTo(bezDiakritiky(y));
    if (podle == Sloupec.druh && a.zdroj.misto != null && b.zdroj.misto != null) {
      return Cteni.podleMista(a.zdroj, b.zdroj);
    }
    final v = switch (podle) {
      Sloupec.nazev => 0,
      Sloupec.druh => switch (a.zdroj.druh.index - b.zdroj.druh.index) {
        0 => switch (stranaZdroje(a.zdroj) - stranaZdroje(b.zdroj)) {
          0 => text(_popisDruhu(a.zdroj), _popisDruhu(b.zdroj)),
          final s => s,
        },
        final d => d,
      },
      Sloupec.blok => text(a.blok.nazev, b.blok.nazev),
      Sloupec.upraveno => a.zdroj.upraveno - b.zdroj.upraveno,
    };
    return v != 0 ? v : text(a.zdroj.nazev, b.zdroj.nazev);
  }
}

/// Poznámky podle stran, bez strany až na konec.
int stranaZdroje(Zdroj z) => int.tryParse(RegExp(r'\d+').firstMatch(z.strana)?.group(0) ?? '') ?? 1 << 30;

String _popisDruhu(Zdroj z) => switch (z.druh) {
  DruhZdroje.soubor when z.soubory.isNotEmpty && pripona(z.soubory.first.nazev).isNotEmpty =>
    pripona(z.soubory.first.nazev).toUpperCase(),
  DruhZdroje.soubor => 'soubor',
  DruhZdroje.fotky => pocetFotek(z.soubory.length),
  DruhZdroje.odkaz => 'odkaz',
  DruhZdroje.poznamka when z.misto != null => 'v e-knize',
  DruhZdroje.poznamka => z.strana.isEmpty ? 'poznámka' : 'strana ${z.strana}',
};

class _Hlavicka extends StatelessWidget {
  const _Hlavicka(this.w);
  final StrankaBloku w;

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final blok = w.blok;
    final typ = sklad.typ(blok.typ);
    final cesta = cestaKBloku(sklad, blok.id);
    final hodnoty = blok.hodnoty;
    final pole = [
      for (final p in typ?.pole ?? const <Pole>[])
        if (hodnoty[p.id] case final h?)
          _Policko(
            p.nazev,
            child: SelectableText(h, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.3)),
          ),
    ];
    return Karta(
      okraj: const EdgeInsets.fromLTRB(28, 12, 28, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (cesta.isEmpty)
            const SizedBox(height: 12)
          else
            Semantics(
              container: true,
              explicitChildNodes: true,
              label: 'Cesta z nadbloků',
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final b in cesta) ...[
                    OdkazNaBlok(b, velikost: 13),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(Icons.chevron_right, size: 16, color: Barvy.tlumeny),
                    ),
                  ],
                  Text(blok.nazev, style: drobny),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(blok.nazev, style: nadpisStranky.copyWith(fontSize: blok.nazev.length > 24 ? 30 : 40)),
                    ),
                    StitekTypu(typ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              TlacitkoUpravit('Upravit', onTap: w.onUprav),
            ],
          ),
          if (blok.popis.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SelectableText(blok.popis, style: const TextStyle(fontSize: 15, height: 1.5, color: Color(0xFF3B2A52))),
            ),
          const SizedBox(height: 16),
          if (blok.jeKniha)
            Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: CteniKnihy(blok)),
            ),
          if (pole.isNotEmpty) ...[_Mrizka(pole), const SizedBox(height: _Mrizka._mezera)],
          _Mrizka([
            _Vazby(
              'Nadbloky',
              ikona: Icons.arrow_upward,
              plocha: const Color(0xFFFDF2F8),
              bloky: sklad.nadbloky(blok.id),
              popisPridat: 'Přidat nadblok',
              onPridat: w.onNadblok,
            ),
            _Vazby(
              'Podbloky',
              ikona: Icons.arrow_downward,
              plocha: Barvy.svetleZelena,
              bloky: sklad.podbloky(blok.id),
              popisPridat: 'Přidat podblok',
              onPridat: w.onPodblok,
            ),
          ]),
          if (blok.jeKniha)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: EknihaUKnihy(blok)),
              ),
            ),
        ],
      ),
    );
  }
}

/// Políčka vedle sebe, stejně vysoká a co nejširší.
class _Mrizka extends StatelessWidget {
  const _Mrizka(this.policka);
  final List<Widget> policka;
  static const _mezera = 10.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, o) {
      final nejmin = 170 * zvetseni(context);
      final sloupcu = ((o.maxWidth + _mezera) / (nejmin + _mezera)).floor().clamp(1, policka.length);
      return Column(
        children: [
          for (var i = 0; i < policka.length; i += sloupcu)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : _mezera),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var j = i; j < i + sloupcu; j++) ...[
                      if (j > i) const SizedBox(width: _mezera),
                      Expanded(child: j < policka.length ? policka[j] : const SizedBox.shrink()),
                    ],
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _Policko extends StatelessWidget {
  const _Policko(this.nazev, {required this.child, this.plocha = Barvy.svetla, this.ikona, this.akce});
  final String nazev;
  final Color plocha;
  final IconData? ikona;
  final Widget? akce;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: plocha,
    borderRadius: BorderRadius.circular(14),
    child: Padding(
      padding: EdgeInsets.fromLTRB(14, akce == null ? 10 : 0, akce == null ? 14 : 4, akce == null ? 10 : 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (ikona != null)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(ikona, size: 14, color: Barvy.tlumeny),
                ),
              Expanded(child: Text(nazev, style: drobny.copyWith(fontSize: 12))),
              ?akce,
            ],
          ),
          child,
        ],
      ),
    ),
  );
}

class _Vazby extends StatelessWidget {
  const _Vazby(
    this.nazev, {
    required this.ikona,
    required this.plocha,
    required this.bloky,
    required this.popisPridat,
    required this.onPridat,
  });
  final String nazev;
  final IconData ikona;
  final Color plocha;
  final List<Blok> bloky;
  final String popisPridat;
  final VoidCallback onPridat;

  @override
  Widget build(BuildContext context) => _Policko(
    nazev,
    ikona: ikona,
    plocha: plocha,
    akce: IconButton(
      onPressed: onPridat,
      tooltip: popisPridat,
      iconSize: 18,
      style: IconButton.styleFrom(foregroundColor: Barvy.zelena, minimumSize: const Size.square(44)),
      icon: const Icon(Icons.add),
    ),
    child: bloky.isEmpty
        ? const Padding(
            padding: EdgeInsets.only(bottom: 6),
            child: Text('žádné', style: drobny),
          )
        : Wrap(
            spacing: 14,
            children: [for (final b in bloky) OdkazNaBlok(b, barva: Barvy.text)],
          ),
  );
}

// ------------------------------------------------------------------ tabulka

class _Tabulka extends StatelessWidget {
  const _Tabulka({
    required this.radky,
    required this.blok,
    required this.vybrany,
    required this.podle,
    required this.vzestupne,
    required this.zPodbloku,
    required this.onZPodbloku,
    required this.onSeradit,
    required this.onVybrat,
  });
  final List<_Radek> radky;
  final Blok blok;
  final String? vybrany;
  final Sloupec podle;
  final bool vzestupne;

  /// Null, když blok podbloky nemá a není z čeho vybírat.
  final bool? zPodbloku;
  final ValueChanged<bool> onZPodbloku;
  final ValueChanged<Sloupec> onSeradit;
  final ValueChanged<String> onVybrat;

  static const _sirky = {Sloupec.nazev: 132.0, Sloupec.druh: 90.0, Sloupec.blok: 96.0, Sloupec.upraveno: 86.0};

  @override
  Widget build(BuildContext context) => Karta(
    okraj: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Semantics(
                header: true,
                child: Text(
                  blok.jeKniha ? 'Poznámky a zdroje' : 'Soubory a zdroje',
                  style: nadpis.copyWith(fontSize: 18),
                ),
              ),
              if (zPodbloku case final z?)
                MergeSemantics(
                  child: InkWell(
                    onTap: () => onZPodbloku(!z),
                    canRequestFocus: false,
                    borderRadius: BorderRadius.circular(10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Checkbox(
                          value: z,
                          onChanged: (v) => onZPodbloku(v ?? false),
                          activeColor: Barvy.fialova,
                        ),
                        const Flexible(child: Text('i z podbloků', style: TextStyle(fontSize: 13))),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ),
                )
              else
                const SizedBox(height: 44),
            ],
          ),
        ),
        if (radky.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(8, 8, 8, 16),
            child: Text('Zatím nic. Klikni nahoře na Přidat, nebo sem přetáhni soubor.', style: drobny),
          )
        else
          LayoutBuilder(
            builder: (context, o) {
              final z = zvetseni(context);
              final sloupce = [
                for (final s in Sloupec.values)
                  if (s != Sloupec.blok || radky.any((r) => r.blok.id != blok.id)) s,
              ];
              final nejmin = sloupce.fold(0.0, (n, s) => n + _sirky[s]! * z);
              final sirky = {
                for (final s in sloupce)
                  s: _sirky[s]! * z + (s == Sloupec.nazev ? max(0.0, o.maxWidth - nejmin) : 0),
              };
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: max(o.maxWidth, nejmin),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          for (final s in sloupce)
                            SizedBox(
                              width: sirky[s],
                              child: _Nadpis(
                                s,
                                vzestupne: s == podle ? vzestupne : null,
                                onTap: () => onSeradit(s),
                              ),
                            ),
                        ],
                      ),
                      for (final r in radky)
                        _RadekTabulky(
                          key: ValueKey('radek-${r.zdroj.id}'),
                          radek: r,
                          domaci: r.blok.id == blok.id,
                          vybrany: r.zdroj.id == vybrany,
                          sirky: sirky,
                          onTap: () => onVybrat(r.zdroj.id),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    ),
  );
}

class _Nadpis extends StatelessWidget {
  const _Nadpis(this.sloupec, {required this.vzestupne, required this.onTap});
  final Sloupec sloupec;

  /// Null, když se podle sloupce zrovna neřadí.
  final bool? vzestupne;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: switch (vzestupne) {
      null => 'Seřadit podle sloupce ${sloupec.nadpis}',
      true => '${sloupec.nadpis}, seřazeno vzestupně',
      false => '${sloupec.nadpis}, seřazeno sestupně',
    },
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Row(
            children: [
              Flexible(
                child: Text(sloupec.nadpis, style: drobny.copyWith(fontSize: 12, fontWeight: FontWeight.w600)),
              ),
              if (vzestupne case final v?)
                Icon(v ? Icons.arrow_upward : Icons.arrow_downward, size: 14, color: Barvy.fialova),
            ],
          ),
        ),
      ),
    ),
  );
}

class _RadekTabulky extends StatelessWidget {
  const _RadekTabulky({
    super.key,
    required this.radek,
    required this.domaci,
    required this.vybrany,
    required this.sirky,
    required this.onTap,
  });
  final _Radek radek;
  final bool domaci;
  final bool vybrany;
  final Map<Sloupec, double> sirky;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final z = radek.zdroj;
    final cas = kdy(z.upraveno);
    return Semantics(
      selected: vybrany,
      child: Material(
        color: vybrany ? const Color(0xFFFDF2F8) : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          hoverColor: const Color(0xFFFDF2F8),
          child: DecoratedBox(
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFF3E8FF)))),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  for (final MapEntry(key: s, value: sirka) in sirky.entries)
                    SizedBox(
                      width: sirka,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        child: switch (s) {
                          Sloupec.nazev => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(z.nazev, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                          ),
                          Sloupec.druh => _Druh(z),
                          Sloupec.blok when domaci => Text(radek.blok.nazev, style: const TextStyle(fontSize: 14)),
                          Sloupec.blok => OdkazNaBlok(radek.blok),
                          Sloupec.upraveno => Text(
                            cas.startsWith('dnes') ? 'dnes' : cas,
                            style: drobny.copyWith(fontSize: 14),
                          ),
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Druh extends StatelessWidget {
  const _Druh(this.zdroj);
  final Zdroj zdroj;

  @override
  Widget build(BuildContext context) {
    final text = _popisDruhu(zdroj);
    if (zdroj.druh != DruhZdroje.soubor) return Text(text, style: const TextStyle(fontSize: 14));
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: Barvy.ruzova, borderRadius: BorderRadius.circular(6)),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
        ),
      ),
    );
  }
}
