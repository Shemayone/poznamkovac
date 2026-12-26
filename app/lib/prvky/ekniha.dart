import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/cteni.dart';
import '../data/server.dart';
import '../data/sklad.dart';
import '../data/zaznam.dart';
import '../epub/epub.dart';
import '../main.dart';
import '../obrazovky/ctecka.dart';
import '../obrazovky/zdroj.dart';
import 'vzhled.dart';

/// Tlačítko ke čtení na stránce knihy, a dokud kniha EPUB nemá, k jeho přidání.
class CteniKnihy extends StatefulWidget {
  const CteniKnihy(this.blok, {super.key});
  final Blok blok;

  @override
  State<CteniKnihy> createState() => _CteniKnihyState();
}

class _CteniKnihyState extends State<CteniKnihy> {
  var _uklada = false;

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final kniha = sklad.eknihyBloku(widget.blok.id).firstOrNull;
    if (kniha == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: OutlinedButton.icon(
          onPressed: _uklada ? null : _pridejEpub,
          icon: const Icon(Icons.menu_book_outlined),
          label: Text(_uklada ? 'Ukládám…' : 'Přidat EPUB ke čtení'),
        ),
      );
    }
    final rozectena = sklad.mistoCteni(kniha.soubor.otisk) != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            onPressed: () => otevriCtecku(context, kniha),
            style: FilledButton.styleFrom(
              backgroundColor: Barvy.fialova,
              minimumSize: const Size(64, 56),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700, fontSize: 16),
            ),
            icon: const Icon(Icons.menu_book_outlined),
            label: Text(rozectena ? 'Číst dál' : 'Číst'),
          ),
          FutureBuilder(
            future: sklad.maSoubor(kniha.soubor.otisk),
            builder: (context, s) => s.data == null
                ? const SizedBox(height: 10)
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(s.data! ? Icons.check : Icons.cloud_download_outlined, size: 16, color: Barvy.zelena),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            s.data! ? 'EPUB je stažený, jde číst i offline' : 'EPUB se stáhne při otevření',
                            style: drobny.copyWith(fontWeight: FontWeight.w600, color: Barvy.zelena),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _pridejEpub() async {
    final sklad = SkladScope.cti(context);
    final vybrane = await FilePicker.pickFiles(type: FileType.any);
    if (vybrane.isEmpty || !mounted) return;
    setState(() => _uklada = true);
    try {
      final f = vybrane.first;
      if ((f.lengthSync() ?? await f.length() ?? 0) > Sklad.maxSoubor) {
        throw ChybaServeru('Soubor ${f.name} je větší než 100 MB.');
      }
      await pridejEpub(sklad, widget.blok, (nazev: f.name, data: await f.readAsBytes()));
    } on ChybaEpub catch (e) {
      if (mounted) hlaska(context, e.text);
    } on ChybaServeru catch (e) {
      if (mounted) hlaska(context, e.text);
    } on Exception {
      if (mounted) hlaska(context, 'Soubor se nepodařilo přečíst. Zkus ho vybrat znovu.');
    } finally {
      if (mounted) setState(() => _uklada = false);
    }
  }
}

/// Uloží EPUB ke knize. Soubor, který by nešel číst, odmítne chybou [ChybaEpub].
Future<void> pridejEpub(Sklad sklad, Blok blok, NovySoubor soubor) async {
  final epub = Epub.otevri(soubor.data);
  final jeEpub = soubor.nazev.toLowerCase().endsWith('.epub');
  await sklad.ulozZdroj(
    druh: DruhZdroje.soubor,
    nazev: 'E-kniha ${epub.nazev.isEmpty ? blok.nazev : epub.nazev}',
    bloky: [blok.id],
    nove: [(nazev: jeEpub ? soubor.nazev : '${soubor.nazev}.epub', data: soubor.data)],
  );
}

enum _Filtr { vse, ekniha, tistena }

/// Poznámky z e-knihy i tištěné knihy v jednom seznamu.
class PoznamkyKnihy extends StatefulWidget {
  const PoznamkyKnihy(this.poznamky, {super.key});
  final List<Zdroj> poznamky;

  @override
  State<PoznamkyKnihy> createState() => _PoznamkyKnihyState();
}

class _PoznamkyKnihyState extends State<PoznamkyKnihy> {
  var _filtr = _Filtr.vse;

  /// Podle stran, bez strany až na konec.
  static int _strana(Zdroj z) => int.tryParse(RegExp(r'\d+').firstMatch(z.strana)?.group(0) ?? '') ?? 1 << 30;

  @override
  Widget build(BuildContext context) {
    final eknihy = [
      for (final z in widget.poznamky)
        if (z.misto != null) z,
    ]..sort(Cteni.podleMista);
    final tistene = [
      for (final z in widget.poznamky)
        if (z.misto == null) z,
    ]..sort((a, b) => _strana(a).compareTo(_strana(b)));
    // Bez obou druhů není co filtrovat, a po smazání poslední poznámky by filtr zůstal prázdný.
    final filtrovat = eknihy.isNotEmpty && tistene.isNotEmpty;
    final filtr = filtrovat ? _filtr : _Filtr.vse;
    if (widget.poznamky.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(4),
        child: Text('Zatím žádná. Přidej ji tlačítkem dole, nebo při čtení označ text.', style: drobny),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (filtrovat)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (f, nazev) in const [
                  (_Filtr.vse, 'Vše'),
                  (_Filtr.ekniha, 'E-kniha'),
                  (_Filtr.tistena, 'Tištěná'),
                ])
                  Semantics(
                    selected: f == filtr,
                    child: TextButton(
                      onPressed: () => setState(() => _filtr = f),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        shape: const StadiumBorder(),
                        backgroundColor: f == filtr ? Barvy.fialova : const Color(0xFFEDE9FE),
                        foregroundColor: f == filtr ? Colors.white : Barvy.tmava,
                      ),
                      child: Text(nazev),
                    ),
                  ),
              ],
            ),
          ),
        for (final z in [if (filtr != _Filtr.tistena) ...eknihy, if (filtr != _Filtr.ekniha) ...tistene])
          Padding(padding: const EdgeInsets.only(bottom: 10), child: _Poznamka(z)),
      ],
    );
  }
}

class _Poznamka extends StatelessWidget {
  const _Poznamka(this.z);
  final Zdroj z;

  @override
  Widget build(BuildContext context) {
    final m = z.misto;
    final barva = m == null ? Barvy.chyba : const Color(0xFF5B21B6);
    final styl = drobny.copyWith(fontWeight: FontWeight.w600, color: barva);
    final vlastniNazev = z.nazev != nazevPoznamky(z.text, m?.citat ?? '');
    return Material(
      color: m == null ? const Color(0xFFFDF2F8) : Barvy.svetla,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => m == null ? otevriZdroj(context, z) : otevriVTextu(context, z),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              if (m == null)
                Text(z.strana.isEmpty ? 'Tištěná' : 'Tištěná, s. ${z.strana}', style: styl)
              else
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    children: [
                      Text('E-kniha, ${m.kapitola}', style: styl),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(child: Text('otevřít v textu ', style: styl)),
                          Icon(Icons.arrow_forward, size: 14, color: barva),
                        ],
                      ),
                    ],
                  ),
                ),
              if (m != null && m.citat.isNotEmpty)
                Text(
                  '„${m.citat}“',
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: drobny.copyWith(fontSize: 14, fontStyle: FontStyle.italic),
                ),
              if (vlastniNazev) Text(z.nazev, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              if (z.text.isNotEmpty)
                Text(
                  z.text,
                  maxLines: 8,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, height: 1.45),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
