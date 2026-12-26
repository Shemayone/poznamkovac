import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/cteni.dart';
import '../data/server.dart';
import '../data/zaznam.dart';
import '../main.dart';
import '../prvky/prvky.dart';
import '../prvky/vzhled.dart';
import 'blok.dart';
import 'ctecka.dart';
import 'pridat.dart';
import 'uvod.dart';

void otevriZdroj(BuildContext context, Zdroj z) => otevri<void>(context, ZdrojObrazovka(z.id));

class ZdrojObrazovka extends StatelessWidget {
  const ZdrojObrazovka(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final z = sklad.zdroj(id);
    if (z == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Tenhle zdroj už neexistuje.')),
      );
    }
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            onPressed: () => otevri(context, UpravaZdroje(id)),
            tooltip: 'Upravit zdroj',
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            onPressed: () async {
              if (!await potvrdSmazani(context, 'Smazat zdroj?', '„${z.nazev}“ zmizí ze všech zařízení.')) return;
              if (context.mounted) Navigator.pop(context);
              await sklad.smazZdroj(id);
            },
            tooltip: 'Smazat zdroj',
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
        child: Obsah(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(z.nazev, style: nadpis.copyWith(fontSize: 26, color: Barvy.text, height: 1.2)),
              const SizedBox(height: 4),
              Text(RadekZdroje.popis(z), style: drobny),
              const SizedBox(height: 16),
              if (z.misto case final m?) ...[
                if (m.citat.isNotEmpty) ...[
                  Text('„${m.citat}“', style: drobny.copyWith(fontSize: 16, fontStyle: FontStyle.italic)),
                  const SizedBox(height: 12),
                ],
                OutlinedButton.icon(
                  onPressed: () => otevriVTextu(context, z),
                  icon: const Icon(Icons.menu_book_outlined),
                  label: const Text('Otevřít v textu'),
                ),
                const SizedBox(height: 16),
              ],
              for (final s in z.soubory)
                if (s.jeEpub)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: FilledButton.icon(
                      onPressed: () => otevriCtecku(context, (zdroj: z, soubor: s)),
                      icon: const Icon(Icons.menu_book_outlined),
                      label: Text(sklad.mistoCteni(s.otisk) == null ? 'Číst' : 'Číst dál'),
                    ),
                  ),
              if (z.text.isNotEmpty) SelectableText(z.text, style: const TextStyle(fontSize: 16, height: 1.6)),
              if (z.druh == DruhZdroje.odkaz) ...[
                SelectableText(z.url, style: const TextStyle(fontSize: 15)),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => otevriOdkaz(context, z.url),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Otevřít stránku'),
                ),
              ],
              if (z.druh == DruhZdroje.fotky)
                for (final (i, s) in z.soubory.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Semantics(
                      label: 'Fotka ${i + 1} z ${z.soubory.length}',
                      button: true,
                      child: GestureDetector(
                        onTap: () => otevri(context, ProhlizecFotek(z.soubory, i)),
                        child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Fotka(s.otisk)),
                      ),
                    ),
                  )
              else
                for (final s in z.soubory) _RadekSouboru(s),
              const SizedBox(height: 24),
              const Text('Patří k blokům', style: nadpis),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final b in z.bloky.map(sklad.blok).nonNulls)
                    CipBloku(blok: b, onTap: () => otevri(context, BlokObrazovka(b.id))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> otevriOdkaz(BuildContext context, String url) async {
  final u = Uri.tryParse(url);
  final jde = u != null && (u.scheme == 'https' || u.scheme == 'http');
  if (!jde || !await launchUrl(u, mode: LaunchMode.externalApplication)) {
    if (context.mounted) hlaska(context, 'Stránku se nepodařilo otevřít.');
  }
}

class _RadekSouboru extends StatefulWidget {
  const _RadekSouboru(this.soubor);
  final Soubor soubor;

  @override
  State<_RadekSouboru> createState() => _RadekSouboruState();
}

class _RadekSouboruState extends State<_RadekSouboru> {
  var _otevira = false;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: OutlinedButton(
      onPressed: _otevira ? null : _otevriSoubor,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Text(widget.soubor.nazev), Text(velikost(widget.soubor.velikost), style: drobny)],
              ),
            ),
            if (_otevira)
              const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
            else
              const Text('Otevřít'),
          ],
        ),
      ),
    ),
  );

  Future<void> _otevriSoubor() async {
    setState(() => _otevira = true);
    final chyba = await SkladScope.cti(context).otevriSoubor(widget.soubor);
    if (!mounted) return;
    setState(() => _otevira = false);
    if (chyba != null) hlaska(context, chyba);
  }
}

/// Fotka ze zařízení nebo ze serveru.
class Fotka extends StatefulWidget {
  const Fotka(this.otisk, {super.key, this.fit = BoxFit.fitWidth, this.sirka = 1200});
  final String otisk;
  final BoxFit fit;
  final int sirka;

  @override
  State<Fotka> createState() => _FotkaState();
}

class _FotkaState extends State<Fotka> {
  late final Future<Uint8List> _data = SkladScope.cti(context).ctiSoubor(widget.otisk);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _data,
    builder: (context, s) {
      Widget misto(Widget w) => Container(
        constraints: const BoxConstraints(minHeight: 96),
        color: Barvy.svetla,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(12),
        child: w,
      );
      if (s.hasData) {
        return Image.memory(
          s.data!,
          fit: widget.fit,
          cacheWidth: widget.sirka,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => misto(const Text('Tenhle formát fotky neumím zobrazit.', style: drobny)),
        );
      }
      if (s.hasError) {
        final e = s.error;
        return misto(Text(e is ChybaServeru ? e.text : 'Fotku se nepodařilo načíst.', style: drobny));
      }
      return misto(const CircularProgressIndicator());
    },
  );
}

class ProhlizecFotek extends StatelessWidget {
  const ProhlizecFotek(this.fotky, this.prvni, {super.key});
  final List<Soubor> fotky;
  final int prvni;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
    body: PageView(
      controller: PageController(initialPage: prvni),
      children: [
        for (final f in fotky)
          InteractiveViewer(
            maxScale: 6,
            child: Center(child: Fotka(f.otisk, fit: BoxFit.contain, sirka: 2400)),
          ),
      ],
    ),
  );
}

class UpravaZdroje extends StatelessWidget {
  const UpravaZdroje(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Upravit zdroj')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      child: Obsah(
        child: ZdrojFormular(zdroj: SkladScope.cti(context).zdroj(id), hotovo: (_) => Navigator.pop(context)),
      ),
    ),
  );
}
