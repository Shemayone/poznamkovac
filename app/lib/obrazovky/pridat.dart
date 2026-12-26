import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/isbn.dart';
import '../data/pocitac.dart';
import '../data/server.dart';
import '../data/sklad.dart';
import '../data/zaznam.dart';
import '../main.dart';
import '../pocitac/okno.dart';
import '../pocitac/rozlozeni.dart';
import '../prvky/pozadi.dart';
import '../prvky/prvky.dart';
import '../prvky/vzhled.dart';
import 'blok.dart';
import 'eknihy.dart';
import 'sken.dart';
import 'trasy.dart';

enum Zalozka { zdroj, kniha, blok }

class PridatObrazovka extends StatefulWidget {
  const PridatObrazovka({
    super.key,
    this.zalozka = Zalozka.zdroj,
    this.blok,
    this.typ,
    this.druh = DruhZdroje.soubor,
    this.soubory = const [],
  });
  final Zalozka zalozka;

  /// Blok, ze kterého uživatel přišel. Zdroj se k němu předvyplní.
  final String? blok;

  /// Předvybraný typ nového bloku.
  final String? typ;
  final DruhZdroje druh;

  /// Soubory přetažené do okna.
  final List<VybranySoubor> soubory;

  @override
  State<PridatObrazovka> createState() => _PridatObrazovkaState();
}

class _PridatObrazovkaState extends State<PridatObrazovka> {
  late var _zalozka = widget.zalozka;

  void _naBlok(String id) => Navigator.pushReplacement<void, void>(context, trasa(context, BlokObrazovka(id)));

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Pozadi(
      zavoj: 0.64,
      child: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 24 + MediaQuery.viewPaddingOf(context).bottom),
          child: Obsah(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    KulateTlacitko(
                      ikona: jePocitac(context) ? Icons.close : Icons.arrow_back,
                      popisek: jePocitac(context) ? 'Zavřít' : 'Zpět',
                      onTap: () => Navigator.maybePop(context),
                    ),
                    const SizedBox(width: 12),
                    Text('Přidat', style: nadpis.copyWith(color: Colors.white, fontSize: 26)),
                  ],
                ),
                const SizedBox(height: 12),
                _Zalozky(vybrana: _zalozka, onZmena: (z) => setState(() => _zalozka = z)),
                const SizedBox(height: 14),
                Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: switch (_zalozka) {
                      Zalozka.zdroj => ZdrojFormular(
                        blok: widget.blok,
                        druh: widget.druh,
                        soubory: widget.soubory,
                        hotovo: (bloky) {
                          final puvodni = widget.blok;
                          if (puvodni != null && bloky.contains(puvodni)) {
                            Navigator.pop(context);
                          } else {
                            _naBlok(bloky.first);
                          }
                        },
                      ),
                      Zalozka.kniha => KnihaFormular(hotovo: _naBlok),
                      Zalozka.blok => BlokFormular(vychoziTyp: widget.typ, hotovo: _naBlok),
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Zalozky extends StatelessWidget {
  const _Zalozky({required this.vybrana, required this.onZmena});
  final Zalozka vybrana;
  final ValueChanged<Zalozka> onZmena;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white.withValues(alpha: 0.95),
    shape: const StadiumBorder(),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          for (final (z, nazev) in [(Zalozka.zdroj, 'Zdroj'), (Zalozka.kniha, 'Knihu'), (Zalozka.blok, 'Blok')])
            Expanded(
              child: Semantics(
                selected: z == vybrana,
                child: TextButton(
                  onPressed: () => onZmena(z),
                  style: TextButton.styleFrom(
                    shape: const StadiumBorder(),
                    backgroundColor: z == vybrana ? Barvy.ruzova : null,
                    foregroundColor: z == vybrana ? Colors.white : Barvy.tmava,
                  ),
                  child: Text(nazev),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _Popisek extends StatelessWidget {
  const _Popisek(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: nadpis.copyWith(fontSize: 16)),
  );
}

class _Chyba extends StatelessWidget {
  const _Chyba(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: const Color(0xFFFCE7F3), borderRadius: BorderRadius.circular(14)),
      child: Text(
        text,
        style: const TextStyle(color: Barvy.chyba, fontWeight: FontWeight.w600, height: 1.4),
      ),
    ),
  );
}

// -------------------------------------------------------------------- zdroj

class ZdrojFormular extends StatefulWidget {
  const ZdrojFormular({
    super.key,
    this.blok,
    this.druh = DruhZdroje.soubor,
    this.soubory = const [],
    this.zdroj,
    required this.hotovo,
  });
  final String? blok;
  final DruhZdroje druh;
  final List<VybranySoubor> soubory;

  /// Existující zdroj, když se upravuje. Jeho druh a soubory se nemění.
  final Zdroj? zdroj;
  final ValueChanged<List<String>> hotovo;

  @override
  State<ZdrojFormular> createState() => _ZdrojFormularState();
}

class _ZdrojFormularState extends State<ZdrojFormular> with Rozepsane {
  late var _druh = widget.zdroj?.druh ?? widget.druh;
  late final _nazev = TextEditingController(text: widget.zdroj?.nazev);
  late final _url = TextEditingController(text: widget.zdroj?.url);
  late final _text = TextEditingController(text: widget.zdroj?.text);
  late final _strana = TextEditingController(text: widget.zdroj?.strana);
  late final _bloky = widget.zdroj?.bloky.toList() ?? [?widget.blok];
  var _soubory = <VybranySoubor>[];
  String? _chyba;
  var _uklada = false;
  late final String _puvodne;
  StreamSubscription<List<VybranySoubor>>? _pretazene;

  String _obsah() => [_nazev.text, _url.text, _text.text, _strana.text, ..._bloky].join('\n');

  @override
  bool rozepsano() => _soubory.isNotEmpty || _obsah() != _puvodne;

  @override
  void initState() {
    super.initState();
    _puvodne = _obsah();
    if (widget.zdroj != null) return;
    if (widget.soubory.isNotEmpty) _prevezmi(widget.soubory);
    _pretazene = pretazene.listen((s) {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) setState(() => _prevezmi(s));
    });
  }

  /// Soubory přetažené myší. Samé obrázky se uloží jako fotky.
  void _prevezmi(List<VybranySoubor> soubory) {
    final druh = soubory.every((s) => jeObrazek(s.nazev)) ? DruhZdroje.fotky : DruhZdroje.soubor;
    _soubory = [if (druh == _druh) ..._soubory, ...soubory];
    _druh = druh;
    _chyba = null;
    _doplnNazev();
  }

  void _doplnNazev() {
    if (_druh != DruhZdroje.soubor || _nazev.text.trim().isNotEmpty) return;
    _nazev.text = _soubory.first.nazev.replaceFirst(RegExp(r'\.[^.]+$'), '').replaceAll('_', ' ');
  }

  @override
  void dispose() {
    _pretazene?.cancel();
    for (final c in [_nazev, _url, _text, _strana]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final bloky = _bloky.map(sklad.blok).nonNulls.toList();
    final uKnihy = bloky.any((b) => b.jeKniha);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.zdroj == null) ...[
          const _Popisek('Co přidáváš?'),
          _VyberDruhu(
            vybrany: _druh,
            onZmena: (d) => setState(() {
              _druh = d;
              _soubory = [];
              _chyba = null;
            }),
          ),
          const SizedBox(height: 18),
          if (_druh == DruhZdroje.soubor || _druh == DruhZdroje.fotky) ...[
            _Nahrat(fotky: _druh == DruhZdroje.fotky, vybrane: _soubory, onTap: _vyber),
            const SizedBox(height: 18),
          ],
        ],
        if (_druh == DruhZdroje.odkaz) ...[
          const _Popisek('Adresa stránky'),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(hintText: 'https://…'),
          ),
          const SizedBox(height: 18),
        ],
        if (_druh == DruhZdroje.poznamka) ...[
          const _Popisek('Text poznámky'),
          TextField(
            key: const ValueKey('text-poznamky'),
            controller: _text,
            minLines: 5,
            maxLines: null,
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: 18),
          if (uKnihy && widget.zdroj?.misto == null) ...[
            const _Popisek('Strana'),
            TextField(
              controller: _strana,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(hintText: 'Třeba 24'),
            ),
            const SizedBox(height: 18),
          ],
        ],
        const _Popisek('Název'),
        TextField(
          key: const ValueKey('nazev-zdroje'),
          controller: _nazev,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: _druh == DruhZdroje.poznamka
                ? 'Když zůstane prázdný, vezme se začátek textu'
                : 'Třeba Pracovní list, 2. ročník',
            hintMaxLines: 2,
          ),
        ),
        const SizedBox(height: 18),
        const _Popisek('Ke kterým blokům patří'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final b in bloky)
              CipBloku(blok: b, onTap: null, onOdebrat: () => setState(() => _bloky.remove(b.id))),
            CipPridat(text: bloky.isEmpty ? 'Vybrat blok' : 'Další blok', onTap: _pridejBlok),
          ],
        ),
        const SizedBox(height: 20),
        if (_chyba != null) _Chyba(_chyba!),
        FilledButton(
          onPressed: _uklada ? null : _uloz,
          child: Text(_uklada ? 'Ukládám…' : 'Uložit zdroj'),
        ),
      ],
    );
  }

  Future<void> _vyber() async {
    final vybrane = await FilePicker.pickFiles(type: _druh == DruhZdroje.fotky ? FileType.image : FileType.any);
    final soubory = [
      for (final f in vybrane)
        (nazev: f.name, velikost: f.lengthSync() ?? await f.length() ?? 0, cti: f.readAsBytes),
    ];
    if (soubory.isEmpty || !mounted) return;
    setState(() {
      _soubory = soubory;
      _chyba = null;
      _doplnNazev();
    });
  }

  Future<void> _pridejBlok() async {
    final id = await vyberBlok(context, nadpisek: 'Ke kterému bloku', vynech: (b) => _bloky.contains(b.id));
    if (id != null && mounted) setState(() => _bloky.add(id));
  }

  /// Doplní chybějící https:// a vrátí null, když text není adresa stránky.
  static String? adresa(String text) {
    final t = text.trim();
    final u = Uri.tryParse(t.contains('://') ? t : 'https://$t');
    final plati = u != null && (u.scheme == 'https' || u.scheme == 'http') && u.host.contains('.') && !t.contains(' ');
    return plati ? u.toString() : null;
  }

  Future<void> _uloz() async {
    final sklad = SkladScope.cti(context);
    final text = _druh == DruhZdroje.poznamka ? _text.text.trim() : '';
    final url = _druh == DruhZdroje.odkaz ? adresa(_url.text) : '';
    var nazev = _nazev.text.trim();
    if (nazev.isEmpty && text.isNotEmpty) {
      final radek = text.split('\n').first;
      nazev = radek.characters.length > 60 ? '${radek.characters.take(60)}…' : radek;
    }
    final bloky = [for (final b in _bloky) if (sklad.blok(b) != null) b];
    final chyba = switch (_druh) {
      DruhZdroje.soubor when widget.zdroj == null && _soubory.isEmpty => 'Vyber soubor.',
      DruhZdroje.fotky when widget.zdroj == null && _soubory.isEmpty => 'Vyber aspoň jednu fotku.',
      DruhZdroje.odkaz when url == null => 'Zadej adresu stránky, třeba www.priklad.cz.',
      DruhZdroje.poznamka when text.isEmpty => 'Napiš text poznámky.',
      _ when nazev.isEmpty => 'Doplň název, ať se zdroj dá najít.',
      _ when bloky.isEmpty => 'Vyber aspoň jeden blok, ke kterému zdroj patří.',
      _ => null,
    };
    if (chyba != null) {
      setState(() => _chyba = chyba);
      return;
    }
    setState(() {
      _uklada = true;
      _chyba = null;
    });
    try {
      final nove = <NovySoubor>[];
      for (final f in _soubory) {
        if (f.velikost > Sklad.maxSoubor) throw ChybaServeru('Soubor ${f.nazev} je větší než 100 MB.');
        nove.add((nazev: f.nazev, data: await f.cti()));
      }
      await sklad.ulozZdroj(
        id: widget.zdroj?.id,
        druh: _druh,
        nazev: nazev,
        bloky: bloky,
        nove: nove,
        url: url ?? '',
        text: text,
        strana: _druh == DruhZdroje.poznamka && bloky.any((b) => sklad.blok(b)!.jeKniha) ? _strana.text.trim() : '',
      );
      if (mounted) widget.hotovo(bloky);
    } on ChybaServeru catch (e) {
      if (mounted) setState(() => _chyba = e.text);
    } on Exception {
      if (mounted) setState(() => _chyba = 'Soubor se nepodařilo přečíst. Zkus ho vybrat znovu.');
    } finally {
      if (mounted) setState(() => _uklada = false);
    }
  }
}

class _VyberDruhu extends StatelessWidget {
  const _VyberDruhu({required this.vybrany, required this.onZmena});
  final DruhZdroje vybrany;
  final ValueChanged<DruhZdroje> onZmena;

  static const _druhy = [
    (DruhZdroje.soubor, 'Soubor', Icons.insert_drive_file_outlined),
    (DruhZdroje.fotky, 'Fotku', Icons.photo_camera_outlined),
    (DruhZdroje.odkaz, 'Odkaz', Icons.link),
    (DruhZdroje.poznamka, 'Poznámku', Icons.edit_note),
  ];

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final i in [0, 2]) ...[
        if (i > 0) const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _tlacitko(_druhy[i])),
            const SizedBox(width: 8),
            Expanded(child: _tlacitko(_druhy[i + 1])),
          ],
        ),
      ],
    ],
  );

  Widget _tlacitko((DruhZdroje, String, IconData) d) {
    final ano = d.$1 == vybrany;
    return Semantics(
      selected: ano,
      child: OutlinedButton.icon(
        onPressed: () => onZmena(d.$1),
        icon: Icon(d.$3, size: 22),
        label: FittedBox(fit: BoxFit.scaleDown, child: Text(d.$2)),
        style: OutlinedButton.styleFrom(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          backgroundColor: ano ? Barvy.fialova : null,
          foregroundColor: ano ? Colors.white : Barvy.tmava,
          side: BorderSide(color: ano ? Barvy.fialova : Barvy.okraj, width: 2),
        ),
      ),
    );
  }
}

class _Nahrat extends StatelessWidget {
  const _Nahrat({required this.fotky, required this.vybrane, required this.onTap});
  final bool fotky;
  final List<VybranySoubor> vybrane;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      backgroundColor: Barvy.svetleZelena,
      foregroundColor: const Color(0xFF115E59),
      padding: const EdgeInsets.all(18),
    ),
    child: Column(
      children: [
        Text(
          vybrane.isEmpty
              ? (fotky ? 'Vybrat fotky' : 'Vybrat soubor')
              : fotky
              ? 'Vybráno: ${pocetFotek(vybrane.length)}'
              : vybrane.map((f) => f.nazev).join(', '),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16),
        ),
        const SizedBox(height: 4),
        Text(
          vybrane.isNotEmpty
              ? 'Klepnutím vybereš jiné'
              : fotky
              ? 'Třeba stránky pracovního sešitu, klidně víc najednou'
              : 'PDF, Word, prezentace…',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400),
        ),
      ],
    ),
  );
}

// --------------------------------------------------------------------- blok

class BlokFormular extends StatefulWidget {
  const BlokFormular({
    super.key,
    this.blok,
    this.typ,
    this.vychoziTyp,
    this.nazev = '',
    this.hodnoty = const {},
    required this.hotovo,
  });
  final Blok? blok;

  /// Pevný typ, který se ve formuláři nenabízí ke změně.
  final String? typ;

  /// Typ, který je na začátku vybraný.
  final String? vychoziTyp;
  final String nazev;
  final Map<String, String> hodnoty;
  final ValueChanged<String> hotovo;

  @override
  State<BlokFormular> createState() => _BlokFormularState();
}

class _BlokFormularState extends State<BlokFormular> with Rozepsane {
  late String? _typ = widget.blok?.typ ?? widget.typ ?? widget.vychoziTyp;
  late final _nazev = TextEditingController(text: widget.blok?.nazev ?? widget.nazev);
  late final _popis = TextEditingController(text: widget.blok?.popis);
  late final Map<String, String> _puvodni = widget.blok?.hodnoty ?? widget.hodnoty;
  final _pole = <String, TextEditingController>{};
  String? _chyba;

  @override
  bool rozepsano() =>
      _nazev.text != (widget.blok?.nazev ?? widget.nazev) ||
      _popis.text != (widget.blok?.popis ?? '') ||
      _pole.entries.any((p) => p.value.text != (_puvodni[p.key] ?? '')) ||
      (widget.blok != null && _typ != widget.blok!.typ);

  TextEditingController _ovladac(String id) =>
      _pole.putIfAbsent(id, () => TextEditingController(text: _puvodni[id]));

  @override
  void dispose() {
    for (final c in [_nazev, _popis, ..._pole.values]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final typ = _typ == null ? null : sklad.typ(_typ!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.typ == null && !(widget.blok?.jeKniha ?? false)) ...[
          const _Popisek('Typ'),
          VyberTypu(
            typy: [for (final t in sklad.typy) if (!t.jeKniha) t],
            vybrany: _typ,
            onZmena: (t) => setState(() => _typ = t),
          ),
          const SizedBox(height: 18),
        ],
        const _Popisek('Název'),
        TextField(
          key: const ValueKey('nazev-bloku'),
          controller: _nazev,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Třeba Karel Hynek Mácha'),
        ),
        const SizedBox(height: 18),
        for (final p in typ?.pole ?? const <Pole>[]) ...[
          _Popisek(p.nazev),
          TextField(key: ValueKey('pole-${p.id}'), controller: _ovladac(p.id)),
          const SizedBox(height: 18),
        ],
        const _Popisek('Popis'),
        TextField(
          controller: _popis,
          minLines: 3,
          maxLines: null,
          textCapitalization: TextCapitalization.sentences,
        ),
        const SizedBox(height: 20),
        if (_chyba != null) _Chyba(_chyba!),
        FilledButton(
          onPressed: () => _uloz(sklad),
          child: Text(_typ == typKniha ? 'Uložit knihu' : 'Uložit blok'),
        ),
      ],
    );
  }

  Future<void> _uloz(Sklad sklad) async {
    final nazev = _nazev.text.trim();
    final stejny = _typ == null ? null : sklad.najdiBlok(_typ!, nazev);
    final chyba = _typ == null
        ? 'Vyber typ bloku.'
        : nazev.isEmpty
        ? 'Doplň název.'
        : stejny != null && stejny.id != widget.blok?.id && _typ != typKniha
        ? '${stejny.nazev} už existuje.'
        : null;
    if (chyba != null) {
      setState(() => _chyba = chyba);
      return;
    }
    final id = await sklad.ulozBlok(
      id: widget.blok?.id,
      typ: _typ!,
      nazev: nazev,
      popis: _popis.text,
      hodnoty: {...widget.hodnoty, for (final MapEntry(:key, :value) in _pole.entries) key: value.text.trim()},
    );
    if (widget.blok == null && _typ == typKniha) await _pripojKnihu(sklad, id, nazev);
    if (mounted) widget.hotovo(id);
  }

  /// Knihu zařadí pod dílo a autory se stejným jménem, pokud už v appce jsou.
  Future<void> _pripojKnihu(Sklad sklad, String id, String nazev) async {
    final autori = _ovladac(poleAutor).text.split(',');
    for (final b in [sklad.najdiBlok('dilo', nazev), for (final a in autori) sklad.najdiBlok('autor', a)].nonNulls) {
      await sklad.spoj(nad: b.id, pod: id);
    }
  }
}

// -------------------------------------------------------------------- kniha

class KnihaFormular extends StatefulWidget {
  const KnihaFormular({super.key, required this.hotovo});
  final ValueChanged<String> hotovo;

  @override
  State<KnihaFormular> createState() => _KnihaFormularState();
}

class _KnihaFormularState extends State<KnihaFormular> {
  final _dotaz = TextEditingController();
  List<NalezenaKniha>? _nalezene;
  List<String> _nedostupne = const [];
  NalezenaKniha? _vybrana;
  var _rucne = false;
  var _iEknihu = true;
  var _stahuje = false;
  var _hleda = false;
  String? _chyba;

  @override
  void dispose() {
    _dotaz.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_rucne || _vybrana != null) return _udaje();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Popisek('Název knihy nebo ISBN'),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _dotaz,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _hledej(),
                decoration: InputDecoration(
                  hintText: 'Třeba Kytice Erben',
                  suffixIcon: IconButton(
                    onPressed: _hleda ? null : _hledej,
                    tooltip: 'Hledat',
                    icon: const Icon(Icons.search, color: Barvy.zelena),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            TlacitkoSkenu(precteno: _hleda ? null : _naskenovano),
          ],
        ),
        const SizedBox(height: 14),
        if (_hleda) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        if (_chyba != null) ...[
          _Chyba(_chyba!),
          if (isbnZTextu(_dotaz.text) != null)
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 0, 4, 14),
              child: Text('ISBN zůstalo vyplněné. Hledání můžeš zkusit později, nebo knihu vyplň ručně.', style: drobny),
            ),
        ],
        if (!_hleda && _nalezene != null) ...[
          if (_nalezene!.isEmpty && _nedostupne.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 0, 4, 14),
              child: Text('Nic se nenašlo. Starší knihy ISBN nemají, zkus název a autora.', style: drobny),
            ),
          if (_nedostupne.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
              child: Text(
                '${_nalezene!.isEmpty ? 'Nic se nenašlo, ale hledání není úplné. ' : ''}'
                'Teď neodpovídá: ${_nedostupne.join(', ')}.',
                style: drobny,
              ),
            ),
          for (final k in _nalezene!) _Nalezena(k, onTap: () => setState(() => _vybrana = k)),
        ],
        OutlinedButton(onPressed: () => setState(() => _rucne = true), child: const Text('Vyplnit ručně')),
      ],
    );
  }

  Widget _udaje() {
    final k = _vybrana;
    final e = k?.ekniha;
    if (_stahuje) {
      return Semantics(
        liveRegion: true,
        child: const Padding(padding: EdgeInsets.all(24), child: Text('Kniha je uložená. Stahuji k ní EPUB…')),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() {
              _vybrana = null;
              _rucne = false;
            }),
            icon: const Icon(Icons.arrow_back, size: 18),
            label: const Text('Zpět na hledání'),
          ),
        ),
        const SizedBox(height: 8),
        if (e != null && e.keStazeni)
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Material(
              color: Barvy.svetleZelena,
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: CheckboxListTile(
                value: _iEknihu,
                onChanged: (v) => setState(() => _iEknihu = v ?? false),
                title: const Text('Stáhnout i EPUB zdarma', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${e.nazev}, ${e.zdroj}', style: drobny),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ),
          ),
        BlokFormular(
          typ: typKniha,
          nazev: k?.nazev ?? '',
          hodnoty: {
            poleAutor: k?.autori.join(', ') ?? '',
            poleNakladatel: k?.nakladatel ?? '',
            poleRok: k?.rok ?? '',
            poleIsbn: k?.isbn ?? isbnZTextu(_dotaz.text) ?? '',
          },
          hotovo: (id) => e != null && e.keStazeni && _iEknihu ? _stahniEknihu(id, e) : widget.hotovo(id),
        ),
      ],
    );
  }

  /// Kniha už je uložená, takže nepovedené stažení nic nepokazí. Zkusit znovu jde na její stránce.
  Future<void> _stahniEknihu(String id, Ekniha e) async {
    setState(() => _stahuje = true);
    var zprava = 'E-kniha je stažená.';
    try {
      await SkladScope.cti(context).stahniEknihu(id, e.id);
    } on ChybaServeru catch (x) {
      zprava = x.text;
    }
    if (!mounted) return;
    hlaska(context, zprava);
    widget.hotovo(id);
  }

  void _naskenovano(String isbn) {
    if (!mounted) return;
    _dotaz.text = isbn;
    _hledej();
  }

  Future<void> _hledej() async {
    final dotaz = _dotaz.text.trim();
    final server = SkladScope.cti(context).server;
    if (dotaz.isEmpty) return;
    if (server == null) {
      setState(() {
        _nalezene = null;
        _chyba = 'V katalozích hledá server. Nastav ho v nastavení, nebo knihu vyplň ručně.';
      });
      return;
    }
    setState(() {
      _hleda = true;
      _chyba = null;
      _nalezene = null;
    });
    try {
      final v = await server.hledejKnihy(dotaz);
      if (mounted) {
        setState(() {
          _nalezene = v.knihy;
          _nedostupne = v.nedostupne;
        });
      }
    } on ChybaServeru catch (e) {
      if (mounted) setState(() => _chyba = e.text);
    } finally {
      if (mounted) setState(() => _hleda = false);
    }
  }
}

class _Nalezena extends StatelessWidget {
  const _Nalezena(this.kniha, {required this.onTap});
  final NalezenaKniha kniha;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final vydani = [kniha.nakladatel, kniha.rok, if (kniha.isbn.isNotEmpty) 'ISBN ${kniha.isbn}'];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Barvy.svetla,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(kniha.nazev, style: nadpis.copyWith(color: Barvy.text)),
                if (kniha.autori.isNotEmpty) Text(kniha.autori.join(', ')),
                Text([...vydani.where((v) => v.isNotEmpty), kniha.zdroj].join(' · '), style: drobny),
                if (kniha.ekniha case final e?) StitekEknihy(e),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
