import 'package:material_ui/material_ui.dart';

import '../data/sklad.dart';
import '../data/zaznam.dart';
import '../main.dart';
import '../pocitac/okno.dart';
import '../prvky/prvky.dart';
import '../prvky/vzhled.dart';
import 'uvod.dart';

class TypyObrazovka extends StatelessWidget {
  const TypyObrazovka({super.key});

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Typy bloků')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => otevri(context, const UpravaTypu()),
        backgroundColor: Barvy.ruzova,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Nový typ', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 100),
        children: [
          for (final t in sklad.typy)
            Obsah(
              child: ListTile(
                title: Align(alignment: Alignment.centerLeft, child: StitekTypu(t)),
                subtitle: Text(t.pole.isEmpty ? 'bez polí' : t.pole.map((p) => p.nazev).join(', ')),
                trailing: Text(sklonuj(sklad.pocetBloku(t.id), 'blok', 'bloky', 'bloků'), style: drobny),
                onTap: () => otevri(context, UpravaTypu(id: t.id)),
              ),
            ),
        ],
      ),
    );
  }
}

class UpravaTypu extends StatefulWidget {
  const UpravaTypu({super.key, this.id});
  final String? id;

  @override
  State<UpravaTypu> createState() => _UpravaTypuState();
}

class _UpravaTypuState extends State<UpravaTypu> with Rozepsane {
  late final Typ? _typ = widget.id == null ? null : SkladScope.cti(context).typ(widget.id!);
  late final _nazev = TextEditingController(text: _typ?.nazev);
  late var _barva = _typ?.barva ?? barvyTypu.keys.first;
  late final _pole = [
    for (final p in _typ?.pole ?? const <Pole>[]) (id: p.id, nazev: TextEditingController(text: p.nazev)),
  ];
  String? _chyba;
  late final String _puvodne;

  String _obsah() => [_nazev.text, _barva, for (final p in _pole) p.nazev.text].join('\n');

  @override
  void initState() {
    super.initState();
    _puvodne = _obsah();
  }

  @override
  bool rozepsano() => _obsah() != _puvodne;

  /// Pole knihy plní katalog, proto je nejde odebrat.
  bool _pevne(String pole) =>
      (_typ?.jeKniha ?? false) && const [poleAutor, poleNakladatel, poleRok, poleIsbn].contains(pole);

  @override
  void dispose() {
    _nazev.dispose();
    for (final p in _pole) {
      p.nazev.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final id = widget.id;
    final pouzito = id == null ? 0 : sklad.pocetBloku(id);
    return Scaffold(
      appBar: AppBar(title: Text(id == null ? 'Nový typ' : 'Upravit typ')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        child: Obsah(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _nazev,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: 'Název', hintText: 'Třeba Období', errorText: _chyba),
              ),
              const SizedBox(height: 20),
              const Text('Barva', style: nadpis),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final MapEntry(key: klic, value: b) in barvyTypu.entries)
                    ChoiceChip(
                      label: Text(b.nazev),
                      selected: klic == _barva,
                      onSelected: (_) => setState(() => _barva = klic),
                      backgroundColor: b.plocha,
                      selectedColor: b.plocha,
                      labelStyle: TextStyle(color: b.text, fontWeight: FontWeight.w600),
                      checkmarkColor: b.text,
                      side: BorderSide(color: klic == _barva ? b.text : b.okraj, width: 2),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              const Text('Pole', style: nadpis),
              const SizedBox(height: 6),
              const Text('Co se u bloku tohohle typu vyplňuje.', style: drobny),
              const SizedBox(height: 10),
              for (final p in _pole)
                Padding(
                  key: ValueKey(p.id),
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: p.nazev,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(hintText: 'Název pole'),
                        ),
                      ),
                      if (!_pevne(p.id))
                        IconButton(
                          onPressed: () => setState(() => _pole.remove(p)),
                          tooltip: 'Odebrat pole',
                          icon: const Icon(Icons.close),
                        ),
                    ],
                  ),
                ),
              OutlinedButton(
                onPressed: () => setState(() => _pole.add((id: Sklad.noveId(), nazev: TextEditingController()))),
                child: const Text('Přidat pole'),
              ),
              const SizedBox(height: 24),
              FilledButton(onPressed: () => _uloz(sklad), child: const Text('Uložit typ')),
              if (id != null && !(_typ?.jeKniha ?? false)) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: pouzito > 0
                      ? null
                      : () async {
                          await sklad.smazTyp(id);
                          if (context.mounted) Navigator.pop(context);
                        },
                  style: TextButton.styleFrom(foregroundColor: Barvy.chyba),
                  child: Text(
                    pouzito > 0 ? 'Smazat nejde, používá ho ${sklonuj(pouzito, 'blok', 'bloky', 'bloků')}' : 'Smazat typ',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _uloz(Sklad sklad) async {
    if (_nazev.text.trim().isEmpty) {
      setState(() => _chyba = 'Doplň název.');
      return;
    }
    await sklad.ulozTyp(
      id: widget.id,
      nazev: _nazev.text,
      barva: _barva,
      pole: [for (final p in _pole) (id: p.id, nazev: p.nazev.text)],
    );
    if (mounted) Navigator.pop(context);
  }
}
