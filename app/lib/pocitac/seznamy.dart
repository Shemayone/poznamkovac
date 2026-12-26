import 'package:material_ui/material_ui.dart';

import '../data/zaznam.dart';
import '../main.dart';
import '../obrazovky/pridat.dart';
import '../obrazovky/typy.dart';
import '../obrazovky/uvod.dart';
import '../prvky/prvky.dart';
import '../prvky/vzhled.dart';
import 'rozlozeni.dart';

/// Bílá karta, ze kterých se skládá rozložení pro PC. Tab ji projde celou, než skočí na další.
class Karta extends StatelessWidget {
  const Karta({super.key, required this.child, this.okraj = const EdgeInsets.all(16)});
  final Widget child;
  final EdgeInsets okraj;

  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
    child: Material(
      color: Colors.white.withValues(alpha: 0.96),
      borderRadius: BorderRadius.circular(24),
      child: Padding(padding: okraj, child: child),
    ),
  );
}

/// Odkaz na blok uprostřed textu. Na výšku má 44 px, aby šel trefit i prstem.
class OdkazNaBlok extends StatelessWidget {
  const OdkazNaBlok(this.blok, {super.key, this.velikost = 14, this.barva = Barvy.zelena});
  final Blok blok;
  final double velikost;
  final Color barva;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => otevriBlok(context, blok.id),
    borderRadius: BorderRadius.circular(8),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
      child: Align(
        alignment: Alignment.centerLeft,
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          blok.nazev,
          style: TextStyle(fontSize: velikost, fontWeight: FontWeight.w600, color: barva, height: 1.3),
        ),
      ),
    ),
  );
}

/// Dlaždice bloků vedle sebe, kolik se jich vejde.
class MrizkaBloku extends StatelessWidget {
  const MrizkaBloku(this.bloky, {super.key});
  final List<Blok> bloky;

  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
    child: GridView.builder(
      shrinkWrap: true,
      primary: false,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 240 * zvetseni(context).clamp(1, 1.6),
        mainAxisExtent: 66 + MediaQuery.textScalerOf(context).scale(62),
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
      ),
      itemCount: bloky.length,
      itemBuilder: (context, i) => DlazdiceBloku(bloky[i]),
    ),
  );
}

/// Úvod v rozložení pro PC.
class UvodPocitac extends StatelessWidget {
  const UvodPocitac({super.key});

  @override
  Widget build(BuildContext context) {
    final bloky = SkladScope.of(context).posledni.take(24).toList();
    if (bloky.isEmpty) return const ZatimPrazdno();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 0, 8),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('Naposled otevřené', style: nadpis.copyWith(color: Colors.white, fontSize: 22)),
                ),
              ),
              TextButton(
                onPressed: () => otevri<void>(context, const VsechnyBloky()),
                style: TextButton.styleFrom(foregroundColor: const Color(0xFF99F6E4)),
                child: const Text('Všechny bloky'),
              ),
            ],
          ),
        ),
        MrizkaBloku(bloky),
      ],
    );
  }
}

/// Všechny bloky jednoho typu v rozložení pro PC.
class StrankaTypu extends StatelessWidget {
  const StrankaTypu(this.typ, {super.key});
  final Typ typ;

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final bloky = [for (final b in sklad.bloky) if (b.typ == typ.id) b];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Karta(
          okraj: const EdgeInsets.fromLTRB(28, 20, 28, 20),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 12,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(header: true, child: Text(typ.nazev, style: nadpisStranky)),
                  Text(sklonuj(bloky.length, 'blok', 'bloky', 'bloků'), style: drobny.copyWith(fontSize: 15)),
                ],
              ),
              TlacitkoUpravit('Upravit typ', onTap: () => otevri<void>(context, UpravaTypu(id: typ.id))),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (bloky.isEmpty)
          Karta(
            okraj: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Zatím tu žádný blok není.', style: TextStyle(fontSize: 15)),
                const SizedBox(height: 16),
                FilledButton(onPressed: () => pridejTypu(context, typ), child: const Text('Přidat první')),
              ],
            ),
          )
        else
          MrizkaBloku(bloky),
      ],
    );
  }
}

void pridejTypu(BuildContext context, Typ typ) => otevri<void>(
  context,
  PridatObrazovka(zalozka: typ.jeKniha ? Zalozka.kniha : Zalozka.blok, typ: typ.jeKniha ? null : typ.id),
);

const nadpisStranky = TextStyle(
  fontFamily: 'Nunito',
  fontWeight: FontWeight.w900,
  fontSize: 40,
  height: 1.1,
  color: Barvy.text,
);

class TlacitkoUpravit extends StatelessWidget {
  const TlacitkoUpravit(this.text, {super.key, required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      foregroundColor: Barvy.tmava,
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      side: const BorderSide(color: Barvy.okraj, width: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 14),
    ),
    child: Text(text),
  );
}
