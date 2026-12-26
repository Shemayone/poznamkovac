import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../data/pocitac.dart';
import '../data/server.dart';
import '../data/zaznam.dart';
import '../main.dart';
import '../obrazovky/ctecka.dart';
import '../obrazovky/eknihy.dart';
import '../obrazovky/uvod.dart';
import '../obrazovky/zdroj.dart';
import '../prvky/vzhled.dart';
import 'rozlozeni.dart';
import 'seznamy.dart';

bool _jePdf(Soubor s) => pripona(s.nazev) == 'pdf';

/// Náhled zdroje vybraného v tabulce.
class Nahled extends StatelessWidget {
  const Nahled(this.zdroj, {super.key});
  final Zdroj? zdroj;

  @override
  Widget build(BuildContext context) {
    final z = zdroj;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Náhled',
      child: Karta(
        okraj: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Semantics(header: true, child: Text('Náhled', style: nadpis.copyWith(fontSize: 18)))),
                if (z == null)
                  const SizedBox(height: 44)
                else
                  IconButton(
                    onPressed: () => otevriZdroj(context, z),
                    tooltip: 'Podrobnosti a úpravy',
                    style: IconButton.styleFrom(foregroundColor: Barvy.tmava, minimumSize: const Size.square(44)),
                    icon: const Icon(Icons.edit_outlined, size: 20),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            if (z == null)
              const Text('Vyber v tabulce zdroj a tady ho uvidíš.', style: drobny)
            else
              _Zdroj(z, key: ValueKey(z.id)),
          ],
        ),
      ),
    );
  }
}

class _Zdroj extends StatefulWidget {
  const _Zdroj(this.zdroj, {super.key});
  final Zdroj zdroj;

  @override
  State<_Zdroj> createState() => _ZdrojState();
}

class _ZdrojState extends State<_Zdroj> {
  var _index = 0;
  var _stahuje = false;

  Zdroj get _z => widget.zdroj;
  Soubor? get _soubor => _z.soubory.isEmpty ? null : _z.soubory[_index.clamp(0, _z.soubory.length - 1)];

  @override
  Widget build(BuildContext context) {
    final s = _soubor;
    final pocet = _z.soubory.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ukazka(context, s),
        const SizedBox(height: 10),
        Text(_z.nazev, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.3)),
        if (s != null)
          Text(
            pocet > 1 ? '${_index + 1} z $pocet · ${velikost(s.velikost)}' : '${s.nazev} · ${velikost(s.velikost)}',
            style: drobny,
          )
        else if (_z.strana.isNotEmpty)
          Text('strana ${_z.strana}', style: drobny),
        if (pocet > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: _index == 0 ? null : () => setState(() => _index--),
                tooltip: 'Předchozí',
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                onPressed: _index >= pocet - 1 ? null : () => setState(() => _index++),
                tooltip: 'Další',
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        const SizedBox(height: 12),
        _tlacitka(context, s),
      ],
    );
  }

  Widget _ukazka(BuildContext context, Soubor? s) {
    if (s != null && (_z.druh == DruhZdroje.fotky || jeObrazek(s.nazev))) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 420),
        child: Semantics(
          image: true,
          label: 'Fotka ${s.nazev}',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Fotka(s.otisk, key: ValueKey(s.otisk), fit: BoxFit.contain),
          ),
        ),
      );
    }
    if (s != null && _jePdf(s) && umiPdf && s.velikost <= PdfZeSkladu.nejvicSam) {
      return AspectRatio(
        aspectRatio: 1 / 1.3,
        // Rám prohlížeče by si bral klepnutí i skrz okno otevřené nad stránkou.
        child: (ModalRoute.isCurrentOf(context) ?? true)
            ? PdfZeSkladu(s, key: ValueKey(s.otisk))
            : const _Ramecek(child: SizedBox.expand()),
      );
    }
    if (s != null) {
      return _Ramecek(
        child: _Ikona(Icons.insert_drive_file_outlined, pripona(s.nazev).toUpperCase()),
      );
    }
    if (_z.druh == DruhZdroje.odkaz) {
      return _Ramecek(
        child: Column(
          children: [
            _Ikona(Icons.link, Uri.tryParse(_z.url)?.host ?? ''),
            const SizedBox(height: 8),
            SelectableText(_z.url, maxLines: 4, textAlign: TextAlign.center, style: drobny),
          ],
        ),
      );
    }
    return _Ramecek(
      child: Align(
        alignment: Alignment.topLeft,
        heightFactor: 1,
        child: Text(
          [if (_z.misto case final m? when m.citat.isNotEmpty) '„${m.citat}“', _z.text].join('\n\n'),
          maxLines: 18,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, height: 1.55),
        ),
      ),
    );
  }

  Widget _tlacitka(BuildContext context, Soubor? s) {
    // Prohlížeč umí soubory, které sám nezobrazí, jen stáhnout. Ostatní zařízení je otevřou v jiné aplikaci.
    final otevrit = switch (_z.druh) {
      DruhZdroje.odkaz => () => otevriStranku(context, _z.url),
      DruhZdroje.fotky when s != null => () => otevri<void>(context, ProhlizecFotek(_z.soubory, _index)),
      DruhZdroje.soubor when s != null && jeObrazek(s.nazev) => () => otevri<void>(context, ProhlizecFotek([s], 0)),
      DruhZdroje.soubor when s != null && _jePdf(s) && umiPdf => () => otevri<void>(context, ProhlizecPdf(s)),
      DruhZdroje.soubor when s != null && s.jeEpub => () => otevriCtecku(context, (zdroj: _z, soubor: s)),
      DruhZdroje.soubor when s != null && kIsWeb => null,
      DruhZdroje.soubor when s != null => () => _stahni(s),
      _ => () => otevriZdroj(context, _z),
    };
    const tvar = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12)));
    const pismo = TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700, fontSize: 14);
    final tlacitka = [
      if (otevrit != null)
        FilledButton(
          onPressed: _stahuje ? null : otevrit,
          style: FilledButton.styleFrom(minimumSize: const Size(44, 44), shape: tvar, textStyle: pismo),
          child: Text(_z.druh == DruhZdroje.odkaz ? 'Otevřít stránku' : 'Otevřít'),
        ),
      if (s != null && kIsWeb)
        OutlinedButton(
          onPressed: _stahuje ? null : () => _stahni(s),
          style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44), shape: tvar, textStyle: pismo),
          child: Text(_stahuje ? 'Stahuju…' : 'Stáhnout'),
        ),
    ];
    return LayoutBuilder(
      builder: (context, o) {
        final vedle = o.maxWidth >= 220 * zvetseni(context) && tlacitka.length > 1;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in tlacitka) SizedBox(width: vedle ? (o.maxWidth - 8) / 2 : o.maxWidth, child: t),
          ],
        );
      },
    );
  }

  Future<void> _stahni(Soubor s) async {
    setState(() => _stahuje = true);
    final chyba = await SkladScope.cti(context).otevriSoubor(s);
    if (!mounted) return;
    setState(() => _stahuje = false);
    if (chyba != null) hlaska(context, chyba);
  }
}

class _Ramecek extends StatelessWidget {
  const _Ramecek({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 140),
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: const Color(0xFFE9D5FF)),
      borderRadius: BorderRadius.circular(14),
    ),
    child: child,
  );
}

class _Ikona extends StatelessWidget {
  const _Ikona(this.ikona, this.text);
  final IconData ikona;
  final String text;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Icon(ikona, size: 56, color: Barvy.fialova),
      const SizedBox(height: 8),
      Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Barvy.tmava),
      ),
    ],
  );
}

/// Načte PDF ze zařízení nebo ze serveru a ukáže ho.
class PdfZeSkladu extends StatefulWidget {
  const PdfZeSkladu(this.soubor, {super.key});
  final Soubor soubor;

  /// Větší soubory se do náhledu nestahují samy.
  static const nejvicSam = 20 * 1000 * 1000;

  @override
  State<PdfZeSkladu> createState() => _PdfZeSkladuState();
}

class _PdfZeSkladuState extends State<PdfZeSkladu> {
  late final Future<Uint8List> _data = SkladScope.cti(context).ctiSoubor(widget.soubor.otisk);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _data,
    builder: (context, s) {
      if (s.data case final data?) return nahledPdf(data);
      final e = s.error;
      return ColoredBox(
        color: Barvy.svetla,
        child: Center(
          child: s.hasError
              ? Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    e is ChybaServeru ? e.text : 'Soubor se nepodařilo načíst.',
                    textAlign: TextAlign.center,
                    style: drobny,
                  ),
                )
              : const CircularProgressIndicator(),
        ),
      );
    },
  );
}

/// PDF přes celou obrazovku.
class ProhlizecPdf extends StatelessWidget {
  const ProhlizecPdf(this.soubor, {super.key});
  final Soubor soubor;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(soubor.nazev)),
    body: PdfZeSkladu(soubor),
  );
}
