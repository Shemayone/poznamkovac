import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../pocitac/ram.dart';
import '../pocitac/rozlozeni.dart';
import '../pocitac/seznamy.dart';
import '../prvky/prvky.dart';
import '../prvky/vzhled.dart';
import 'blok.dart';
import 'trasy.dart';

/// Bloky jednoho typu. Otevírá se z nabídky v rozložení pro PC, po zúžení okna zůstane obyčejný seznam.
class TypObrazovka extends StatelessWidget {
  const TypObrazovka(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final typ = sklad.typ(id);
    if (jePocitac(context)) {
      return NazevStranky(
        typ?.nazev,
        child: RamPocitace(typ: typ, child: typ == null ? const BlokNeniTu(co: 'typ') : StrankaTypu(typ)),
      );
    }
    return NazevStranky(
      typ?.nazev,
      child: Scaffold(
        appBar: AppBar(title: Text(typ?.nazev ?? '')),
        body: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            if (typ == null)
              const Padding(padding: EdgeInsets.all(24), child: Text('Tenhle typ už neexistuje.')),
            for (final b in sklad.bloky)
              if (b.typ == id)
                Obsah(
                  child: ListTile(
                    title: Text(b.nazev, style: const TextStyle(fontWeight: FontWeight.w600)),
                    trailing: Text(pocetZdroju(sklad.zdrojeBloku(b.id).length), style: drobny),
                    onTap: () => otevri<void>(context, BlokObrazovka(b.id)),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
