import 'package:material_ui/material_ui.dart';

import '../data/sklad.dart';
import '../data/zaznam.dart';
import '../main.dart';
import '../pocitac/ram.dart';
import '../pocitac/rozlozeni.dart';
import '../pocitac/stranka_bloku.dart';
import '../prvky/pozadi.dart';
import '../prvky/ekniha.dart';
import '../prvky/prvky.dart';
import '../prvky/vzhled.dart';
import 'eknihy.dart';
import 'pridat.dart';
import 'trasy.dart';
import 'zdroj.dart';

class BlokObrazovka extends StatefulWidget {
  const BlokObrazovka(this.id, {super.key});
  final String id;

  @override
  State<BlokObrazovka> createState() => _BlokObrazovkaState();
}

class _BlokObrazovkaState extends State<BlokObrazovka> {
  var _zPodbloku = false;

  /// Výběr a řazení v rozložení pro PC. Drží se tady, aby přežily zúžení okna.
  final _tabulka = StavTabulky();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) SkladScope.cti(context).otevrenBlok(widget.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final blok = sklad.blok(widget.id);
    return NazevStranky(blok?.nazev, child: jePocitac(context) ? _pocitac(blok) : _telefon(sklad, blok));
  }

  Widget _pocitac(Blok? blok) => RamPocitace(
    blok: blok,
    child: blok == null
        ? const BlokNeniTu()
        : StrankaBloku(
            blok: blok,
            stav: _tabulka,
            onUprav: () => _uprav(blok),
            onNadblok: () => _pridejNadblok(blok),
            onPodblok: () => _pridejPodblok(blok),
          ),
  );

  Widget _telefon(Sklad sklad, Blok? blok) {
    if (blok == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Tenhle blok už neexistuje.')),
      );
    }
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => otevri(
          context,
          PridatObrazovka(blok: blok.id, druh: blok.jeKniha ? DruhZdroje.poznamka : DruhZdroje.soubor),
        ),
        backgroundColor: Barvy.ruzova,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: Text(
          blok.jeKniha ? 'Přidat poznámku' : 'Přidat zdroj',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: Stack(
        children: [
          SizedBox(height: 340, child: Pozadi(zavoj: 0.5, child: const SizedBox.shrink())),
          ListView(
            padding: EdgeInsets.zero,
            children: [
              SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      KulateTlacitko(
                        ikona: Icons.arrow_back,
                        popisek: 'Zpět',
                        onTap: () => Navigator.maybePop(context),
                      ),
                      KulateTlacitko(
                        ikona: Icons.edit_outlined,
                        popisek: 'Upravit blok',
                        onTap: () => _uprav(blok),
                      ),
                    ],
                  ),
                ),
              ),
              Obsah(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(20, 80, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      StitekTypu(sklad.typ(blok.typ)),
                      const SizedBox(height: 8),
                      Semantics(
                        header: true,
                        child: Text(
                          blok.nazev,
                          style: TextStyle(
                            fontFamily: 'Nunito',
                            fontWeight: FontWeight.w900,
                            fontSize: blok.nazev.length > 12 ? 32 : 42,
                            height: 1.05,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: MediaQuery.sizeOf(context).height - 260),
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                  ),
                  child: Align(
                    alignment: Alignment.topCenter,
                    heightFactor: 1,
                    child: Obsah(child: _list(sklad, blok)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _list(Sklad sklad, Blok blok) {
    final typ = sklad.typ(blok.typ);
    final hodnoty = blok.hodnoty;
    final pole = [for (final p in typ?.pole ?? const <Pole>[]) if (hodnoty[p.id] case final h?) (p.nazev, h)];
    final vlastni = sklad.zdrojeBloku(blok.id);
    final poznamky = [
      if (blok.jeKniha)
        for (final z in vlastni)
          if (z.druh == DruhZdroje.poznamka) z,
    ];
    if (blok.jeKniha) vlastni.removeWhere((z) => z.druh == DruhZdroje.poznamka);
    final zPod = sklad.zdrojeZPodbloku(blok.id);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 120),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (blok.jeKniha) CteniKnihy(blok),
          if (blok.popis.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
              child: SelectableText(blok.popis, style: const TextStyle(fontSize: 15, height: 1.5)),
            ),
          if (pole.isNotEmpty) ...[_Pole(pole), const SizedBox(height: 22)],
          if (blok.jeKniha) EknihaUKnihy(blok),
          const _Titulek('Nadbloky', ikona: Icons.arrow_upward),
          _cipy(sklad.nadbloky(blok.id), 'Nadblok', () => _pridejNadblok(blok)),
          const _Titulek('Podbloky', ikona: Icons.arrow_downward),
          _cipy(sklad.podbloky(blok.id), 'Podblok', () => _pridejPodblok(blok)),
          if (blok.jeKniha) ...[
            _Titulek('Poznámky ke stránkám', pocet: poznamky.length),
            PoznamkyKnihy(poznamky),
            const SizedBox(height: 14),
          ],
          _Titulek('Soubory a zdroje', pocet: vlastni.length),
          if (vlastni.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Text(blok.jeKniha ? 'Zatím nic.' : 'Zatím nic. Přidej první tlačítkem dole.', style: drobny),
            ),
          for (final z in vlastni)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RadekZdroje(zdroj: z, onTap: () => otevriZdroj(context, z)),
            ),
          if (zPod.isNotEmpty) ...[
            const SizedBox(height: 4),
            Semantics(
              expanded: _zPodbloku,
              child: OutlinedButton(
                onPressed: () => setState(() => _zPodbloku = !_zPodbloku),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(child: Text('Z podbloků: ${pocetZdroju(zPod.length)}')),
                    Icon(_zPodbloku ? Icons.expand_less : Icons.expand_more),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (_zPodbloku)
              for (final (z, b) in zPod)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: RadekZdroje(zdroj: z, uBloku: b, onTap: () => otevriZdroj(context, z)),
                ),
          ],
        ],
      ),
    );
  }

  Widget _cipy(List<Blok> bloky, String novy, VoidCallback pridej) => Padding(
    padding: const EdgeInsets.only(bottom: 22),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final b in bloky)
          CipBloku(
            key: ValueKey('$novy-${b.id}'),
            blok: b,
            onTap: () => otevri(context, BlokObrazovka(b.id)),
          ),
        CipPridat(text: novy, onTap: pridej),
      ],
    ),
  );

  Future<void> _pridejNadblok(Blok blok) async {
    final sklad = SkladScope.cti(context);
    final uz = {for (final b in sklad.nadbloky(blok.id)) b.id};
    final id = await vyberBlok(
      context,
      nadpisek: 'Nadblok pro ${blok.nazev}',
      vynech: (b) => b.jeKniha || uz.contains(b.id) || sklad.udelaKruh(b.id, blok.id),
    );
    if (id != null) await sklad.spoj(nad: id, pod: blok.id);
  }

  Future<void> _pridejPodblok(Blok blok) async {
    final sklad = SkladScope.cti(context);
    final uz = {for (final b in sklad.podbloky(blok.id)) b.id};
    final id = await vyberBlok(
      context,
      nadpisek: 'Podblok pro ${blok.nazev}',
      vynech: (b) => uz.contains(b.id) || sklad.udelaKruh(blok.id, b.id),
    );
    if (id != null) await sklad.spoj(nad: blok.id, pod: id);
  }

  Future<void> _uprav(Blok blok) async {
    final smazano = await otevri<bool>(context, UpravaBloku(blok.id));
    if ((smazano ?? false) && mounted) Navigator.pop(context);
  }
}

class _Titulek extends StatelessWidget {
  const _Titulek(this.text, {this.pocet, this.ikona});
  final String text;
  final IconData? ikona;
  final int? pocet;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
    child: Row(
      children: [
        if (ikona != null)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Icon(ikona, size: 18, color: Barvy.fialova),
          ),
        Expanded(child: Semantics(header: true, child: Text(text, style: nadpis))),
        if (pocet != null) Text('$pocet', style: drobny.copyWith(fontSize: 14, fontWeight: FontWeight.w600)),
      ],
    ),
  );
}

class _Pole extends StatelessWidget {
  const _Pole(this.pole);
  final List<(String, String)> pole;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, o) {
      final sirka = (o.maxWidth - 8) / 2;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (nazev, hodnota) in pole)
            Container(
              width: sirka,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: Barvy.svetla, borderRadius: BorderRadius.circular(14)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(nazev, style: drobny.copyWith(fontSize: 12)),
                  Text(hodnota, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.3)),
                ],
              ),
            ),
        ],
      );
    },
  );
}

/// Úprava bloku, jeho vazeb a mazání. Vrací true, když se blok smazal.
class UpravaBloku extends StatelessWidget {
  const UpravaBloku(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final blok = sklad.blok(id);
    if (blok == null) return const Scaffold();
    final nad = sklad.nadbloky(id), pod = sklad.podbloky(id);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Upravit blok'),
        actions: [
          IconButton(
            onPressed: () => _smaz(context, sklad, blok),
            tooltip: 'Smazat blok',
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        child: Obsah(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BlokFormular(blok: blok, hotovo: (_) => Navigator.pop(context)),
              if (nad.isNotEmpty || pod.isNotEmpty) ...[
                const SizedBox(height: 28),
                const _Titulek('Vazby'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final b in nad)
                      CipBloku(blok: b, onTap: null, onOdebrat: () => sklad.rozpoj(nad: b.id, pod: id)),
                    for (final b in pod)
                      CipBloku(blok: b, onTap: null, onOdebrat: () => sklad.rozpoj(nad: id, pod: b.id)),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _smaz(BuildContext context, Sklad sklad, Blok blok) async {
    final jenTady = sklad.zdrojeBloku(id).where((z) => z.bloky.length == 1).length;
    final ano = await potvrdSmazani(
      context,
      'Smazat ${blok.nazev}?',
      jenTady == 0
          ? 'Blok zmizí ze všech zařízení. Vrátit to nejde.'
          : 'S blokem se smaže i ${pocetZdroju(jenTady)}, které nepatří nikam jinam. Vrátit to nejde.',
    );
    if (!ano) return;
    await sklad.smazBlok(id);
    if (context.mounted) Navigator.pop(context, true);
  }
}
