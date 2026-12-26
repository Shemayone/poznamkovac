import 'package:material_ui/material_ui.dart';

import '../data/sklad.dart';
import '../data/zaznam.dart';
import '../main.dart';
import 'vzhled.dart';

class StitekTypu extends StatelessWidget {
  const StitekTypu(this.typ, {super.key, this.maly = false});
  final Typ? typ;
  final bool maly;

  @override
  Widget build(BuildContext context) {
    final b = barvaTypu(typ);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: maly ? 8 : 10, vertical: 3),
      decoration: BoxDecoration(color: b.plocha, borderRadius: BorderRadius.circular(10)),
      child: Text(
        typ?.nazev ?? 'Bez typu',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: maly ? 11 : 12, fontWeight: FontWeight.w700, color: b.text),
      ),
    );
  }
}

/// Zaoblený odkaz na blok.
class CipBloku extends StatelessWidget {
  const CipBloku({super.key, required this.blok, required this.onTap, this.onOdebrat});
  final Blok blok;
  final VoidCallback? onTap;
  final VoidCallback? onOdebrat;

  @override
  Widget build(BuildContext context) {
    final typ = SkladScope.of(context).typ(blok.typ);
    return Material(
      color: Colors.white,
      shape: StadiumBorder(side: BorderSide(color: barvaTypu(typ).okraj, width: 2)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(6, 0, onOdebrat == null ? 14 : 0, 0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                StitekTypu(typ, maly: true),
                const SizedBox(width: 8),
                Flexible(child: Text(blok.nazev, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                if (onOdebrat != null)
                  IconButton(
                    onPressed: onOdebrat,
                    tooltip: 'Odebrat ${blok.nazev}',
                    icon: const Icon(Icons.close, size: 18, color: Barvy.tlumeny),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CipPridat extends StatelessWidget {
  const CipPridat({super.key, required this.text, required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: onTap,
    icon: const Icon(Icons.add, size: 18),
    label: Text(text),
    style: TextButton.styleFrom(
      foregroundColor: Barvy.zelena,
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      shape: const StadiumBorder(side: BorderSide(color: Color(0xFF5EEAD4), width: 2)),
    ),
  );
}

class RadekZdroje extends StatelessWidget {
  const RadekZdroje({super.key, required this.zdroj, required this.onTap, this.uBloku});
  final Zdroj zdroj;
  final VoidCallback onTap;
  final Blok? uBloku;

  static String popis(Zdroj z) => switch (z.druh) {
    DruhZdroje.soubor => velikost(z.soubory.fold(0, (s, f) => s + f.velikost)),
    DruhZdroje.fotky => pocetFotek(z.soubory.length),
    DruhZdroje.odkaz => Uri.tryParse(z.url)?.host ?? z.url,
    DruhZdroje.poznamka when z.misto != null => 'e-kniha, ${z.misto!.kapitola}',
    DruhZdroje.poznamka => z.strana.isEmpty ? 'poznámka' : 'strana ${z.strana}',
  };

  @override
  Widget build(BuildContext context) {
    final pripona = zdroj.soubory.isEmpty || !zdroj.soubory.first.nazev.contains('.')
        ? ''
        : zdroj.soubory.first.nazev.split('.').last.toUpperCase();
    final (barva, plocha, ikona) = switch (zdroj.druh) {
      DruhZdroje.soubor => (Barvy.ruzova, const Color(0xFFFDF2F8), Icons.insert_drive_file_outlined),
      DruhZdroje.fotky => (const Color(0xFF7C3AED), Barvy.svetla, Icons.photo_outlined),
      DruhZdroje.odkaz => (Barvy.zelena, Barvy.svetleZelena, Icons.link),
      DruhZdroje.poznamka => (Barvy.fialova, Barvy.svetla, Icons.notes),
    };
    final ukazPriponu = zdroj.druh == DruhZdroje.soubor && pripona.isNotEmpty && pripona.length <= 4;
    return Material(
      color: plocha,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: barva, borderRadius: BorderRadius.circular(14)),
                child: ukazPriponu
                    ? Text(
                        pripona,
                        textScaler: TextScaler.noScaling,
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                      )
                    : Icon(ikona, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(zdroj.nazev, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                      uBloku == null ? popis(zdroj) : 'u bloku ${uBloku!.nazev}',
                      style: drobny,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bílý list přes fialové pozadí, na široké obrazovce uprostřed.
class Obsah extends StatelessWidget {
  const Obsah({super.key, required this.child, this.sirka = 760});
  final Widget child;
  final double sirka;

  @override
  Widget build(BuildContext context) => Center(
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: sirka),
      child: child,
    ),
  );
}

class KulateTlacitko extends StatelessWidget {
  const KulateTlacitko({super.key, required this.ikona, required this.popisek, required this.onTap});
  final IconData ikona;
  final String popisek;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: popisek,
    icon: Icon(ikona),
    style: IconButton.styleFrom(
      backgroundColor: Colors.white.withValues(alpha: 0.92),
      foregroundColor: Barvy.tmava,
      minimumSize: const Size.square(48),
    ),
  );
}

/// Nabídne bloky k výběru. [vynech] jsou id, která nedávají smysl.
Future<String?> vyberBlok(BuildContext context, {required String nadpisek, required bool Function(Blok) vynech}) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _VyberBloku(nadpisek: nadpisek, vynech: vynech),
    );

class _VyberBloku extends StatefulWidget {
  const _VyberBloku({required this.nadpisek, required this.vynech});
  final String nadpisek;
  final bool Function(Blok) vynech;

  @override
  State<_VyberBloku> createState() => _VyberBlokuState();
}

class _VyberBlokuState extends State<_VyberBloku> {
  var _hledano = '';
  String? _typ;

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final nazev = _hledano.trim();
    final bloky = [
      for (final b in nazev.isEmpty ? sklad.bloky : sklad.hledej(nazev).bloky)
        if (!widget.vynech(b)) b,
    ];
    final typy = [for (final t in sklad.typy) if (!t.jeKniha) t];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
              child: Text(widget.nadpisek, style: nadpis.copyWith(fontSize: 20, color: Barvy.text)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Hledat nebo napsat nový název'),
                onChanged: (t) => setState(() => _hledano = t),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  for (final b in bloky)
                    ListTile(
                      title: Text(b.nazev, style: const TextStyle(fontWeight: FontWeight.w600)),
                      trailing: StitekTypu(sklad.typ(b.typ), maly: true),
                      onTap: () => Navigator.pop(context, b.id),
                    ),
                  if (nazev.isNotEmpty && typy.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Nový blok „$nazev“', style: nadpis),
                          const SizedBox(height: 8),
                          VyberTypu(
                            typy: typy,
                            vybrany: _typ,
                            onZmena: (t) => setState(() => _typ = t),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _typ == null ? null : () => _vytvor(sklad, nazev),
                            child: const Text('Vytvořit a vybrat'),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _vytvor(Sklad sklad, String nazev) async {
    final id = await sklad.ulozBlok(typ: _typ!, nazev: nazev);
    if (mounted) Navigator.pop(context, id);
  }
}

class VyberTypu extends StatelessWidget {
  const VyberTypu({super.key, required this.typy, required this.vybrany, required this.onZmena});
  final List<Typ> typy;
  final String? vybrany;
  final ValueChanged<String> onZmena;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final t in typy)
        ChoiceChip(
          label: Text(t.nazev),
          selected: t.id == vybrany,
          showCheckmark: false,
          onSelected: (_) => onZmena(t.id),
          selectedColor: Barvy.fialova,
          backgroundColor: barvaTypu(t).plocha,
          side: BorderSide.none,
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          labelStyle: TextStyle(
            fontWeight: FontWeight.w600,
            color: t.id == vybrany ? Colors.white : barvaTypu(t).text,
          ),
        ),
    ],
  );
}
