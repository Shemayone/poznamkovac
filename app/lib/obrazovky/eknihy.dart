import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/server.dart';
import '../data/zaznam.dart';
import '../main.dart';
import '../prvky/vzhled.dart';
import 'pridat.dart';
import 'uvod.dart';

/// Otevře stránku v prohlížeči, a když to nejde, řekne to.
Future<void> otevriStranku(BuildContext context, String url) async {
  final u = Uri.tryParse(url);
  final jde = u != null && (u.scheme == 'https' || u.scheme == 'http');
  if (!jde || !await launchUrl(u, mode: LaunchMode.externalApplication)) {
    if (context.mounted) hlaska(context, 'Stránku se nepodařilo otevřít.');
  }
}

/// Malý štítek, který u knihy říká, jestli k ní je e-kniha.
class StitekEknihy extends StatelessWidget {
  const StitekEknihy(this.ekniha, {super.key});
  final Ekniha ekniha;

  @override
  Widget build(BuildContext context) {
    final (text, plocha, barva) = !ekniha.keStazeni
        ? ('Jen na stránce knihovny', const Color(0xFFEDE9FE), const Color(0xFF5B21B6))
        : ekniha.presna
        ? ('EPUB zdarma ke stažení', const Color(0xFFCCFBF1), const Color(0xFF115E59))
        : ('Podobný titul, EPUB zdarma', const Color(0xFFFCE7F3), const Color(0xFF9D174D));
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: plocha, borderRadius: BorderRadius.circular(10)),
      child: Text(
        text,
        style: TextStyle(color: barva, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Odkud e-kniha je a jak se s ní smí zacházet.
class PuvodEknihy extends StatelessWidget {
  const PuvodEknihy(this.puvod, {super.key});
  final Puvod puvod;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
    decoration: BoxDecoration(color: Barvy.svetla, borderRadius: BorderRadius.circular(14)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Odkud je e-kniha', style: drobny.copyWith(fontSize: 12)),
        Text(puvod.nazev, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.3)),
        const SizedBox(height: 4),
        Text(puvod.licence, style: drobny),
        TextButton.icon(
          onPressed: () => otevriStranku(context, puvod.stranka),
          icon: const Icon(Icons.open_in_new, size: 18),
          label: const Text('Stránka knihy'),
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
        ),
      ],
    ),
  );
}

/// Část stránky knihy: nabídne volnou e-knihu, nebo ukáže, odkud je ta stažená.
class EknihaUKnihy extends StatefulWidget {
  const EknihaUKnihy(this.blok, {super.key});
  final Blok blok;

  @override
  State<EknihaUKnihy> createState() => _EknihaUKnihyState();
}

class _EknihaUKnihyState extends State<EknihaUKnihy> {
  List<Ekniha> _nalezene = const [];
  var _pripravujeSe = false;
  var _jinde = false;
  String? _stahuje;
  String? _chyba;

  String get _autor => widget.blok.hodnoty[poleAutor] ?? '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _hledej());
  }

  @override
  void didUpdateWidget(EknihaUKnihy stary) {
    super.didUpdateWidget(stary);
    if (stary.blok.nazev != widget.blok.nazev || stary.blok.hodnoty[poleAutor] != _autor) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _hledej());
    }
  }

  Zdroj? _stazena() => SkladScope.cti(context).zdrojeBloku(widget.blok.id).where((z) => z.jeEpub).firstOrNull;

  Future<void> _hledej() async {
    if (!mounted || _stazena() != null) return;
    final nazev = widget.blok.nazev, autor = _autor;
    final server = SkladScope.cti(context).server;
    if (server == null) return;
    try {
      final v = await server.hledejEknihy(nazev, autor);
      if (!mounted || nazev != widget.blok.nazev || autor != _autor) return;
      setState(() {
        _nalezene = v.eknihy;
        _pripravujeSe = v.pripravujeSe;
      });
    } on ChybaServeru {
      // Bez připojení se nic nenabídne. Vložit vlastní soubor jde pořád.
    }
  }

  Future<void> _stahni(Ekniha e) async {
    setState(() {
      _stahuje = e.id;
      _chyba = null;
    });
    try {
      await SkladScope.cti(context).stahniEknihu(widget.blok.id, e.id);
      if (mounted) hlaska(context, 'E-kniha je stažená.');
    } on ChybaServeru catch (x) {
      if (!mounted) return;
      // Kniha už může být uložená a chybí jen soubor v zařízení.
      _stazena() == null ? setState(() => _chyba = x.text) : hlaska(context, x.text);
    } finally {
      if (mounted) setState(() => _stahuje = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    SkladScope.of(context);
    final stazena = _stazena();
    if (stazena != null) {
      final puvod = stazena.puvod;
      return puvod == null
          ? const SizedBox.shrink()
          : Padding(padding: const EdgeInsets.only(bottom: 22), child: PuvodEknihy(puvod));
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final e in _nalezene) _karta(e),
          if (_pripravujeSe)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Server si teprve stahuje seznam volných e-knih. Trvá to pár minut, kniha v něm ještě může přibýt.',
                    style: drobny,
                  ),
                  TextButton(onPressed: _hledej, child: const Text('Zkusit znovu')),
                ],
              ),
            ),
          if (_chyba != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                child: Text(
                  _chyba!,
                  style: const TextStyle(color: Barvy.chyba, fontWeight: FontWeight.w600, height: 1.4),
                ),
              ),
            ),
          Semantics(
            expanded: _jinde,
            child: OutlinedButton(
              onPressed: () => setState(() => _jinde = !_jinde),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(child: Text(_nalezene.isEmpty ? 'Najít nebo vložit e-knihu' : 'Najít e-knihu jinde')),
                  Icon(_jinde ? Icons.expand_less : Icons.expand_more),
                ],
              ),
            ),
          ),
          if (_jinde) _rucne(),
        ],
      ),
    );
  }

  Widget _karta(Ekniha e) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: Barvy.svetleZelena, borderRadius: BorderRadius.circular(18)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(e.nazev, style: nadpis.copyWith(color: Barvy.text)),
        if (e.autori.isNotEmpty) Text(e.autori.join(', ')),
        Text(e.zdroj, style: drobny),
        StitekEknihy(e),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: e.keStazeni
              ? FilledButton.icon(
                  onPressed: _stahuje == null ? () => _stahni(e) : null,
                  icon: const Icon(Icons.download),
                  label: Text(_stahuje == e.id ? 'Stahuji…' : 'Stáhnout EPUB'),
                )
              : OutlinedButton.icon(
                  onPressed: () => otevriStranku(context, e.stranka),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Otevřít u knihovny'),
                ),
        ),
      ],
    ),
  );

  /// Náhradní cesta: knihu si uživatel stáhne v prohlížeči a pak ji vloží.
  Widget _rucne() {
    final hledat = [widget.blok.nazev.split(':').first.trim(), _autor].where((s) => s.isNotEmpty).join(' ');
    Widget odkaz(String text, Uri url) => TextButton.icon(
      onPressed: () => otevriStranku(context, url.toString()),
      icon: const Icon(Icons.open_in_new, size: 18),
      label: Text(text),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Text('Stáhni si EPUB v prohlížeči a pak ho vlož ke knize.', style: drobny),
          ),
          odkaz('Hledat v Městské knihovně', Uri.https('www.mlp.cz', '/katalog/search', {'q': hledat})),
          odkaz('Hledat na Wikizdrojích', Uri.https('cs.wikisource.org', '/w/index.php', {'search': hledat})),
          TextButton.icon(
            onPressed: () => otevri(context, PridatObrazovka(blok: widget.blok.id)),
            icon: const Icon(Icons.upload_file, size: 18),
            label: const Text('Vložit stažený EPUB'),
          ),
        ],
      ),
    );
  }
}
