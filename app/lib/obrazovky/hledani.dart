import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../prvky/pozadi.dart';
import '../prvky/prvky.dart';
import '../prvky/vzhled.dart';
import 'blok.dart';
import 'uvod.dart';
import 'zdroj.dart';

class HledaniObrazovka extends StatefulWidget {
  const HledaniObrazovka({super.key});

  @override
  State<HledaniObrazovka> createState() => _HledaniObrazovkaState();
}

class _HledaniObrazovkaState extends State<HledaniObrazovka> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final hledano = _text.text.trim();
    final (:bloky, :zdroje) = sklad.hledej(hledano);
    final prazdne = hledano.isNotEmpty && bloky.isEmpty && zdroje.isEmpty;
    Widget titulek(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Text(t, style: nadpis.copyWith(color: Colors.white)),
    );
    return Scaffold(
      body: Pozadi(
        zavoj: 0.64,
        child: SafeArea(
          bottom: false,
          child: Obsah(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: TextField(
                    controller: _text,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Hledat',
                      prefixIcon: IconButton(
                        onPressed: () => Navigator.pop(context),
                        tooltip: 'Zpět',
                        icon: const Icon(Icons.arrow_back, color: Barvy.fialova),
                      ),
                      suffixIcon: hledano.isEmpty
                          ? null
                          : IconButton(
                              onPressed: () => setState(_text.clear),
                              tooltip: 'Vymazat',
                              icon: const Icon(Icons.close, color: Barvy.chyba),
                            ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                    children: [
                      if (bloky.isNotEmpty) titulek('Bloky · ${bloky.length}'),
                      if (bloky.isNotEmpty)
                        Material(
                          color: Colors.white.withValues(alpha: 0.96),
                          borderRadius: BorderRadius.circular(20),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              for (final b in bloky)
                                ListTile(
                                  title: Text(b.nazev, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  trailing: StitekTypu(sklad.typ(b.typ)),
                                  onTap: () => otevri(context, BlokObrazovka(b.id)),
                                ),
                            ],
                          ),
                        ),
                      if (zdroje.isNotEmpty) titulek('Zdroje · ${zdroje.length}'),
                      for (final z in zdroje)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: RadekZdroje(
                            zdroj: z,
                            uBloku: z.bloky.map(sklad.blok).nonNulls.firstOrNull,
                            onTap: () => otevriZdroj(context, z),
                          ),
                        ),
                      if (prazdne)
                        Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text(
                            'Nic jsem nenašel. Zkus kratší slovo, na háčcích a čárkách nezáleží.',
                            textAlign: TextAlign.center,
                            style: drobny.copyWith(color: Colors.white, fontSize: 15),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
