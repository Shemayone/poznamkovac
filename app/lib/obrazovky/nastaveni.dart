import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/server.dart';
import '../data/sklad.dart';
import '../main.dart';
import '../prvky/prvky.dart';
import '../prvky/vzhled.dart';
import 'typy.dart';
import 'uvod.dart';
import 'zdroj.dart';

class NastaveniObrazovka extends StatefulWidget {
  const NastaveniObrazovka({super.key});

  @override
  State<NastaveniObrazovka> createState() => _NastaveniObrazovkaState();
}

class _NastaveniObrazovkaState extends State<NastaveniObrazovka> {
  late final _adresa = TextEditingController(text: SkladScope.cti(context).adresaServeru);
  final _heslo = TextEditingController();
  String? _chyba;
  var _overuje = false;

  @override
  void dispose() {
    _adresa.dispose();
    _heslo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Nastavení')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        child: Obsah(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Server', style: nadpis),
              const SizedBox(height: 6),
              Text(_popisStavu(sklad), style: const TextStyle(height: 1.5)),
              const SizedBox(height: 14),
              TextField(
                controller: _adresa,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Adresa serveru', hintText: 'https://…'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _heslo,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'Heslo',
                  hintText: sklad.maServer ? 'Uložené, vyplň jen při změně' : null,
                  errorText: _chyba,
                ),
                onSubmitted: (_) => _prihlas(sklad),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _overuje ? null : () => _prihlas(sklad),
                child: Text(_overuje ? 'Ověřuju…' : 'Připojit'),
              ),
              if (sklad.maServer) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: sklad.stav == StavSynchronizace.bezi ? null : sklad.synchronizuj,
                  child: const Text('Synchronizovat teď'),
                ),
              ],
              const SizedBox(height: 32),
              const Text('Typy bloků', style: nadpis),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: () => otevri(context, const TypyObrazovka()),
                child: const Text('Upravit typy a jejich pole'),
              ),
              const SizedBox(height: 32),
              const Text('Fotky na pozadí', style: nadpis),
              const SizedBox(height: 6),
              const Text('Vyber svoje fotky, nejlíp koček. Budou se na pozadí prolínat.', style: TextStyle(height: 1.5)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final o in sklad.fotkyPozadi)
                    SizedBox.square(
                      dimension: 104,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Fotka(o, key: ValueKey(o), fit: BoxFit.cover, sirka: 320),
                          ),
                          Align(
                            alignment: Alignment.topRight,
                            child: IconButton.filled(
                              onPressed: () => sklad.nastavPozadi([for (final x in sklad.fotkyPozadi) if (x != o) x]),
                              tooltip: 'Odebrat fotku',
                              iconSize: 18,
                              icon: const Icon(Icons.close),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              if (sklad.fotkyPozadi.isNotEmpty) const SizedBox(height: 12),
              OutlinedButton(onPressed: () => _pridejFotky(sklad), child: const Text('Přidat fotky')),
              const SizedBox(height: 32),
              TextButton(
                onPressed: () => showLicensePage(context: context, applicationName: 'Poznámkovač'),
                child: const Text('Licence'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _popisStavu(Sklad s) {
    final ceka = s.cekaNaOdeslani;
    final zbyva = ceka == 0 ? '' : ' Na odeslání čeká $ceka.';
    return switch (s.stav) {
      StavSynchronizace.bezServeru => 'Všechno je zatím jen v tomhle zařízení. Se serverem se data zálohují a uvidíš je i jinde.',
      StavSynchronizace.bezi => 'Synchronizuje se…$zbyva',
      StavSynchronizace.chyba => '${s.chyba ?? 'Synchronizace selhala.'} Data jsou uložená v zařízení.$zbyva',
      StavSynchronizace.hotovo =>
        s.posledniSynchronizace == null
            ? 'Připojeno.$zbyva'
            : 'Synchronizováno ${kdy(s.posledniSynchronizace!.millisecondsSinceEpoch)}.$zbyva',
    };
  }

  Future<void> _prihlas(Sklad sklad) async {
    if (_heslo.text.isEmpty) {
      setState(() => _chyba = 'Zadej heslo.');
      return;
    }
    setState(() {
      _overuje = true;
      _chyba = null;
    });
    try {
      await sklad.prihlas(_adresa.text, _heslo.text);
      if (mounted) {
        _heslo.clear();
        hlaska(context, 'Připojeno');
      }
    } on ChybaServeru catch (e) {
      if (mounted) setState(() => _chyba = e.text);
    } finally {
      if (mounted) setState(() => _overuje = false);
    }
  }

  Future<void> _pridejFotky(Sklad sklad) async {
    final fotky = await FilePicker.pickFiles(type: FileType.image);
    if (fotky.isEmpty) return;
    try {
      await sklad.pridejPozadi([for (final f in fotky) (nazev: f.name, data: await f.readAsBytes())]);
    } on ChybaServeru catch (e) {
      if (mounted) hlaska(context, e.text);
    } on Exception {
      if (mounted) hlaska(context, 'Fotku se nepodařilo přečíst.');
    }
  }
}
