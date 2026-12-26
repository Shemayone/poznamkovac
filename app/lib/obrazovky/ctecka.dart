import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../data/cteni.dart';
import '../data/server.dart';
import '../data/sklad.dart';
import '../data/zaznam.dart';
import '../epub/epub.dart';
import '../main.dart';
import '../prvky/pozadi.dart';
import '../prvky/text_kapitoly.dart';
import '../prvky/vzhled.dart';
import 'uvod.dart';

/// Otevře e-knihu tam, kde čtenář skončil, nebo u poznámky.
void otevriCtecku(BuildContext context, Eknihy kniha, {String? poznamka}) =>
    otevri<void>(context, CteckaObrazovka(kniha: kniha, poznamka: poznamka));

/// Otevře místo v knize, ke kterému poznámka patří.
void otevriVTextu(BuildContext context, Zdroj poznamka) {
  final m = poznamka.misto;
  final kniha = m == null ? null : SkladScope.cti(context).eknihaMista(m);
  if (kniha == null) return hlaska(context, 'E-kniha k téhle poznámce už v appce není.');
  otevriCtecku(context, kniha, poznamka: poznamka.id);
}

class CteckaObrazovka extends StatefulWidget {
  const CteckaObrazovka({super.key, required this.kniha, this.poznamka});
  final Eknihy kniha;

  /// Id poznámky, u které se má kniha otevřít.
  final String? poznamka;

  @override
  State<CteckaObrazovka> createState() => _CteckaObrazovkaState();
}

/// Poznámka otevřená v dolním panelu. Nová ještě nemá id.
typedef _Rozepsana = ({String? id, Misto misto, Rozsah rozsah});

/// Kde v knize čtenář je.
typedef _Postup = ({Rozsah videt, double podil, String kapitola});

class _CteckaObrazovkaState extends State<CteckaObrazovka> {
  /// Delší kapitola se rozebírá mimo hlavní vlákno, aby se obrazovka nezasekla.
  static const _dlouha = 200 * 1024;

  late final Sklad _sklad = SkladScope.cti(context);
  late final AppLifecycleListener _pozastaveni;

  /// Nový s každým otevřením kapitoly, aby se text postavil znovu.
  var _text = GlobalKey<TextKapitolyState>();
  final _pole = TextEditingController();
  final _postup = ValueNotifier<_Postup>((videt: (od: 0, konec: 0), podil: 0, kapitola: ''));

  Epub? _epub;
  Kapitola? _kapitola;
  var _cast = 0;
  var _zacatek = 0;
  String? _chyba;
  VzhledCteni _vzhled = Cteni.vychoziVzhled;
  var _ukazVzhled = false;
  Rozsah? _vyber;
  _Rozepsana? _poznamka;

  /// Odkud se skočilo, aby se dalo vrátit.
  Misto? _odkud;
  Timer? _odklad;
  String? _ulozene;
  var _cteSe = false;

  String get _otisk => widget.kniha.soubor.otisk;
  MotivCteni get _motiv => motivyCteni[_vzhled.motiv] ?? motivyCteni.values.first;

  @override
  void initState() {
    super.initState();
    _pozastaveni = AppLifecycleListener(onInactive: _ulozMisto);
    _nacti();
  }

  @override
  void dispose() {
    _odklad?.cancel();
    _ulozMisto();
    _pozastaveni.dispose();
    _pole.dispose();
    _postup.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------- otevírání

  Future<void> _nacti() async {
    try {
      _vzhled = await _sklad.vzhledCteni();
      final epub = Epub.otevri(await _sklad.ctiAPodrz(_otisk));
      if (!mounted) return;
      _epub = epub;
      final poznamka = switch (widget.poznamka) {
        final id? => _sklad.zdroj(id),
        null => null,
      };
      final m = poznamka?.misto ?? _sklad.mistoCteni(_otisk);
      if (m != null && await _naMisto(m)) {
        if (poznamka != null) _otevriPoznamku(poznamka);
      } else {
        await _naCast(0);
      }
    } on ChybaEpub catch (e) {
      if (mounted) setState(() => _chyba = e.text);
    } on ChybaServeru catch (e) {
      if (mounted) setState(() => _chyba = e.text);
    } on Object catch (e, s) {
      debugPrint('$e\n$s');
      if (mounted) setState(() => _chyba = 'Knihu se nepodařilo otevřít.');
    }
  }

  Future<Kapitola> _rozeber(int cast) async {
    final podklady = _epub!.podklady(cast);
    return podklady.xhtml.length > _dlouha ? compute(Epub.rozeber, podklady) : Epub.rozeber(podklady);
  }

  /// Otevře část knihy. Vrátí false, když je poškozená.
  Future<bool> _naCast(int cast, {int Function(Kapitola)? kam}) async {
    final Kapitola k;
    try {
      k = cast == _cast && _kapitola != null ? _kapitola! : await _rozeber(cast);
    } on ChybaEpub catch (e) {
      if (_kapitola == null && cast + 1 < _epub!.casti.length) return _naCast(cast + 1);
      if (_kapitola == null) rethrow;
      if (mounted) hlaska(context, e.text);
      return false;
    }
    if (!mounted) return false;
    setState(() {
      _cast = cast;
      _kapitola = k;
      _zacatek = (kam?.call(k) ?? 0).clamp(0, k.text.length);
      _text = GlobalKey();
      _vyber = null;
      _poznamka = null;
    });
    _zmenPostup((od: _zacatek, konec: _zacatek), false);
    return true;
  }

  Future<bool> _naMisto(Misto m) async {
    final kniha = Kotva.zCfi(m.cfi)?.kniha;
    final cast = kniha == null ? null : _epub!.cast(kniha);
    return cast != null && await _naCast(cast, kam: (k) => k.najdi(m)?.od ?? 0);
  }

  Future<void> _otocNa(int cast) async {
    _cteSe = true;
    await _naCast(cast);
    _naplanujUlozeni();
  }

  /// Skočí jinam v knize a nabídne návrat.
  Future<void> _skoc(Future<bool> Function() kam) async {
    if (!await _smiZavritPoznamku()) return;
    _ulozMisto();
    final odkud = _mistoCteni();
    if (await kam() && mounted) setState(() => _odkud = odkud);
  }

  Future<void> _otevriOdkaz(String odkaz) async {
    final cil = _epub!.cilOdkazu(_epub!.casti[_cast].cesta, odkaz);
    if (cil == null) return hlaska(context, 'Odkaz vede mimo knihu, čtečka ho neotevírá.');
    await _skoc(() => _naCast(cil.cast, kam: (k) => k.znacky[cil.znacka] ?? 0));
  }

  // ------------------------------------------------------------- místo čtení

  void _posun(Rozsah videt, bool konec) {
    // První hlášení přijde hned po otevření, to ještě nikdo nečetl.
    if (videt.od != _postup.value.videt.od && _postup.value.videt.konec > _postup.value.videt.od) _cteSe = true;
    _zmenPostup(videt, konec);
    if (_cteSe) _naplanujUlozeni();
  }

  void _zmenPostup(Rozsah videt, bool konec) {
    final e = _epub!, k = _kapitola!;
    final delka = k.text.length;
    final vKapitole = konec || delka == 0 ? 1.0 : videt.od / delka;
    _postup.value = (videt: videt, podil: e.podil(_cast, vKapitole), kapitola: _nazevKapitoly(videt.od));
  }

  String _nazevKapitoly(int pozice) =>
      _epub!.polozkaObsahu(_cast, pozice, _kapitola!)?.nazev ??
      (_epub!.obsah.isEmpty ? 'Část ${_cast + 1}' : 'Začátek knihy');

  Misto? _mistoNa(Rozsah r, {double? podil}) => _kapitola?.misto(
    _epub!.casti[_cast].kroky,
    r,
    otisk: _otisk,
    kapitola: _nazevKapitoly(r.od),
    podil: podil ?? _epub!.podil(_cast, r.od / max(1, _kapitola!.text.length)),
  );

  Misto? _mistoCteni() {
    final od = _postup.value.videt.od;
    return _kapitola == null ? null : _mistoNa((od: od, konec: od), podil: _postup.value.podil);
  }

  void _naplanujUlozeni() {
    _odklad?.cancel();
    _odklad = Timer(const Duration(seconds: 2), _ulozMisto);
  }

  void _ulozMisto() {
    _odklad?.cancel();
    if (!_cteSe) return;
    final m = _mistoCteni();
    if (m == null || '${m.cfi} ${m.podil}' == _ulozene) return;
    _ulozene = '${m.cfi} ${m.podil}';
    unawaited(_sklad.ulozMistoCteni(m));
  }

  // --------------------------------------------------------- záložky a vzhled

  /// Záložky, které jsou zrovna na obrazovce.
  List<ZalozkaVKnize> _videtZalozky(List<ZalozkaVKnize> zalozky, Rozsah videt) => [
    for (final z in zalozky)
      if (_rozsahTady(z.misto) case final r? when r.od >= videt.od && r.od < max(videt.konec, videt.od + 1)) z,
  ];

  /// Úsek v otevřené kapitole, nebo null, když místo leží jinde.
  Rozsah? _rozsahTady(Misto m) {
    final kniha = Kotva.zCfi(m.cfi)?.kniha;
    if (kniha == null || _epub?.cast(kniha) != _cast) return null;
    return _kapitola?.najdi(m);
  }

  Future<void> _prepniZalozku() async {
    final videt = _postup.value.videt;
    final tady = _videtZalozky(_sklad.zalozky(_otisk), videt);
    if (tady.isNotEmpty) {
      for (final z in tady) {
        await _sklad.smazZalozku(z.id);
      }
      return;
    }
    // Záložka si pamatuje začátek textu, podle něj ji v seznamu čtenář pozná.
    final t = _kapitola!.text;
    final od = min(videt.od, t.length);
    final radek = t.indexOf('\n', od + 1);
    var konec = min(od + 80, radek < 0 ? t.length : radek);
    final slovo = t.lastIndexOf(' ', konec);
    if (konec == od + 80 && slovo > od) konec = slovo;
    final m = _mistoNa((od: od, konec: konec));
    if (m != null) await _sklad.pridejZalozku(m);
  }

  void _zmenVzhled(VzhledCteni v) {
    setState(() => _vzhled = v);
    unawaited(_sklad.ulozVzhledCteni(v));
  }

  // --------------------------------------------------------------- poznámky

  String _ulozenyText(String? id) => id == null ? '' : _sklad.zdroj(id)?.text ?? '';

  /// Rozepsaný text se nezahodí bez zeptání.
  Future<bool> _smiZavritPoznamku() async {
    final p = _poznamka;
    if (p == null || _pole.text.trim() == _ulozenyText(p.id).trim()) return true;
    return potvrdSmazani(context, 'Zahodit změny?', 'Text poznámky ještě není uložený.');
  }

  Future<void> _zavriPoznamku() async {
    if (await _smiZavritPoznamku() && mounted) setState(() => _poznamka = null);
  }

  void _novaPoznamka() {
    final r = _vyber;
    final m = r == null || r.konec <= r.od ? null : _mistoNa(r);
    if (r == null || m == null) return;
    _text.currentState?.zrusVyber();
    setState(() {
      _poznamka = (id: null, misto: m, rozsah: r);
      _pole.clear();
      _vyber = null;
    });
    _text.currentState?.ukaz(r);
  }

  void _otevriPoznamku(Zdroj z) {
    final r = switch (z.misto) {
      final m? => _rozsahTady(m),
      null => null,
    };
    if (r == null) {
      hlaska(context, 'Text, ke kterému poznámka patří, se v knize nenašel.');
      return;
    }
    setState(() {
      _poznamka = (id: z.id, misto: z.misto!, rozsah: r);
      _pole.text = z.text;
      _vyber = null;
    });
    _text.currentState?.ukaz(r);
  }

  Future<void> _naZvyrazneni(String id) async {
    if (id == _poznamka?.id || !await _smiZavritPoznamku()) return;
    final z = _sklad.zdroj(id);
    if (z != null && mounted) _otevriPoznamku(z);
  }

  Future<void> _ulozPoznamku() async {
    final p = _poznamka!;
    if (p.id == null && widget.kniha.zdroj.bloky.isEmpty) return;
    await _sklad.ulozPoznamkuKMistu(
      id: p.id,
      misto: p.misto,
      text: _pole.text,
      bloky: _sklad.zdroj(widget.kniha.zdroj.id)?.bloky ?? widget.kniha.zdroj.bloky,
    );
    if (mounted) setState(() => _poznamka = null);
  }

  Future<void> _smazPoznamku() async {
    final id = _poznamka?.id;
    if (id == null || !await potvrdSmazani(context, 'Smazat poznámku?', 'Zmizí ze všech zařízení.')) return;
    await _sklad.smazZdroj(id);
    if (mounted) setState(() => _poznamka = null);
  }

  // ---------------------------------------------------------------- obrazovka

  Future<void> _otevriObsah() async {
    final cil = await showModalBottomSheet<_Cil>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: _motiv.papir,
      builder: (context) => _Obsah(
        epub: _epub!,
        otisk: _otisk,
        motiv: _motiv,
        tady: _epub!.polozkaObsahu(_cast, _postup.value.videt.od, _kapitola!),
      ),
    );
    if (cil == null || !mounted) return;
    switch (cil) {
      case _NaKapitolu(:final cast, :final znacka):
        await _skoc(() => _naCast(cast, kam: (k) => k.znacky[znacka] ?? 0));
      case _NaMisto(:final misto):
        await _skoc(() => _naMisto(misto));
      case _NaPoznamku(:final poznamka):
        await _skoc(() => _naMisto(poznamka.misto!));
        if (mounted && _poznamka == null) _otevriPoznamku(poznamka);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final m = _motiv;
    final blok = widget.kniha.zdroj.bloky.map(sklad.blok).nonNulls.firstOrNull;
    final nazev = blok?.nazev ?? _epub?.nazev ?? widget.kniha.zdroj.nazev;
    final kapitola = _kapitola;
    final klavesnice = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope(
      canPop: _poznamka == null,
      onPopInvokedWithResult: (odeslo, _) async {
        if (odeslo || !await _smiZavritPoznamku() || !context.mounted) return;
        Navigator.pop(context);
      },
      child: Scaffold(
        backgroundColor: m.papir,
        body: IconTheme(
          data: IconThemeData(color: m.inkoust),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: m.inkoust),
            child: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  _hlavicka(sklad, nazev, kapitola != null),
                  if (_ukazVzhled && !klavesnice) _VzhledTextu(vzhled: _vzhled, motiv: m, onZmena: _zmenVzhled),
                  Expanded(
                    child: _chyba != null
                        ? _Zprava(_chyba!, motiv: m)
                        : kapitola == null
                        ? Center(child: CircularProgressIndicator(color: m.akcent))
                        : _telo(sklad, kapitola),
                  ),
                  if (_poznamka != null)
                    _panel(sklad)
                  else if (_vyber != null)
                    _pruhVyberu(m)
                  else if (_odkud != null)
                    _pruhNavratu(m),
                  if (kapitola != null && !klavesnice) _paticka(m),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _hlavicka(Sklad sklad, String nazev, bool otevrena) {
    final m = _motiv;
    ButtonStyle styl({bool plny = false}) => IconButton.styleFrom(
      foregroundColor: m.inkoust,
      backgroundColor: plny ? m.plocha : null,
      minimumSize: const Size.square(48),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.maybePop(context),
            tooltip: 'Zpět na knihu',
            style: styl(),
            icon: const Icon(Icons.arrow_back),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                nazev,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: nadpis.copyWith(fontSize: 18, color: m.inkoust),
              ),
            ),
          ),
          if (otevrena) ...[
            IconButton(
              onPressed: _otevriObsah,
              tooltip: 'Obsah, záložky a poznámky',
              style: styl(),
              icon: const Icon(Icons.format_list_bulleted),
            ),
            Semantics(
              expanded: _ukazVzhled,
              child: IconButton(
                onPressed: () => setState(() => _ukazVzhled = !_ukazVzhled),
                tooltip: 'Vzhled textu',
                style: styl(plny: true),
                icon: ExcludeSemantics(
                  child: Text(
                    'Aa',
                    textScaler: TextScaler.noScaling,
                    style: nadpis.copyWith(fontSize: 17, color: m.inkoust),
                  ),
                ),
              ),
            ),
            ValueListenableBuilder(
              valueListenable: _postup,
              builder: (context, p, _) {
                final je = _videtZalozky(sklad.zalozky(_otisk), p.videt).isNotEmpty;
                return IconButton(
                  onPressed: _prepniZalozku,
                  isSelected: je,
                  tooltip: je ? 'Odebrat záložku' : 'Přidat záložku',
                  style: IconButton.styleFrom(
                    foregroundColor: m.akcent,
                    backgroundColor: Colors.transparent,
                    minimumSize: const Size.square(48),
                  ),
                  icon: Icon(je ? Icons.bookmark : Icons.bookmark_border),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _telo(Sklad sklad, Kapitola kapitola) {
    final e = _epub!, m = _motiv;
    final p = _poznamka;
    final styl = OutlinedButton.styleFrom(
      foregroundColor: m.akcent,
      side: BorderSide(color: m.linka, width: 2),
    );
    return TextKapitoly(
      key: _text,
      kapitola: kapitola,
      zacatek: _zacatek,
      motiv: m,
      pismo: _vzhled.pismo,
      zvyrazneni: [
        for (final z in sklad.poznamkyVKnize(_otisk))
          if (_rozsahTady(z.misto!) case final r? when r.konec > r.od) (id: z.id, rozsah: r),
        if (p != null && p.id == null) (id: '', rozsah: p.rozsah),
      ],
      obrazek: e.obrazek,
      onPosun: _posun,
      onVyber: (r) {
        if (r != _vyber) setState(() => _vyber = r);
      },
      onZvyrazneni: (id) {
        if (id.isNotEmpty) _naZvyrazneni(id);
      },
      onOdkaz: _otevriOdkaz,
      nahore: _cast == 0
          ? null
          : OutlinedButton(onPressed: () => _otocNa(_cast - 1), style: styl, child: const Text('Předchozí část')),
      dole: _cast + 1 < e.casti.length
          ? OutlinedButton(onPressed: () => _otocNa(_cast + 1), style: styl, child: const Text('Další část'))
          : Text(
              'Konec knihy',
              textAlign: TextAlign.center,
              style: TextStyle(color: m.inkoust, fontWeight: FontWeight.w600),
            ),
    );
  }

  Widget _pruh(MotivCteni m, List<Widget> deti) => Container(
    color: m.plocha,
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: deti,
    ),
  );

  Widget _pruhVyberu(MotivCteni m) => _pruh(m, [
    FilledButton.icon(
      onPressed: _novaPoznamka,
      icon: const Icon(Icons.edit_note),
      label: const Text('Poznámka k označenému'),
    ),
  ]);

  Widget _pruhNavratu(MotivCteni m) => _pruh(m, [
    TextButton.icon(
      onPressed: () async {
        final kam = _odkud!;
        setState(() => _odkud = null);
        await _naMisto(kam);
        _naplanujUlozeni();
      },
      style: TextButton.styleFrom(foregroundColor: m.akcent),
      icon: const Icon(Icons.undo, size: 20),
      label: const Text('Zpět na místo čtení'),
    ),
    IconButton(
      onPressed: () => setState(() => _odkud = null),
      tooltip: 'Zůstat tady',
      icon: Icon(Icons.close, color: m.inkoust, size: 20),
    ),
  ]);

  Widget _paticka(MotivCteni m) => Container(
    color: m.plocha,
    width: double.infinity,
    padding: EdgeInsets.fromLTRB(24, 12, 24, 18 + MediaQuery.viewPaddingOf(context).bottom),
    child: ValueListenableBuilder(
      valueListenable: _postup,
      builder: (context, p, _) {
        final procent = '${(p.podil * 100).round()} %';
        const styl = TextStyle(fontSize: 13, fontWeight: FontWeight.w600);
        return Semantics(
          container: true,
          label: '${p.kapitola}, přečteno $procent',
          excludeSemantics: true,
          child: Column(
            children: [
              _Lista(podil: p.podil, motiv: m),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(p.kapitola, maxLines: 1, overflow: TextOverflow.ellipsis, style: styl),
                  ),
                  const SizedBox(width: 12),
                  Text(procent, style: styl),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );

  Widget _panel(Sklad sklad) {
    final p = _poznamka!;
    final bloky = [for (final id in sklad.zdroj(p.id ?? '')?.bloky ?? widget.kniha.zdroj.bloky) ?sklad.blok(id)?.nazev];
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.55),
      child: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          color: Barvy.tmava,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const SizedBox(width: 4),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text('Poznámka k textu', style: nadpis.copyWith(color: Colors.white)),
                        ),
                      ),
                      if (p.id != null)
                        IconButton(
                          onPressed: _smazPoznamku,
                          tooltip: 'Smazat poznámku',
                          icon: const Icon(Icons.delete_outline, color: Colors.white),
                        ),
                      IconButton(
                        onPressed: _zavriPoznamku,
                        tooltip: 'Zavřít poznámku',
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.14),
                          minimumSize: const Size.square(44),
                        ),
                        icon: const Icon(Icons.close, color: Colors.white),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const ValueKey('text-poznamky-v-knize'),
                    controller: _pole,
                    minLines: 2,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(hintText: 'Co si chceš zapamatovat?'),
                    style: const TextStyle(fontSize: 15, height: 1.45, color: Barvy.text),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      Text(
                        'Uloží se u bloku ${bloky.join(', ')}',
                        style: drobny.copyWith(color: const Color(0xFFEDE9FE)),
                      ),
                      FilledButton(onPressed: _ulozPoznamku, child: const Text('Uložit')),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Zprava extends StatelessWidget {
  const _Zprava(this.text, {required this.motiv});
  final String text;
  final MotivCteni motiv;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          KociciHlava(velikost: 56, barva: motiv.akcent),
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, height: 1.5, color: motiv.inkoust),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Postup knihou s kočičí hlavou na místě, kde čtenář je.
class _Lista extends StatelessWidget {
  const _Lista({required this.podil, required this.motiv});
  final double podil;
  final MotivCteni motiv;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 28,
    child: LayoutBuilder(
      builder: (context, o) {
        Widget cara(double sirka, Color barva) => Positioned(
          left: 0,
          top: 12,
          width: sirka,
          height: 4,
          child: DecoratedBox(
            decoration: BoxDecoration(color: barva, borderRadius: BorderRadius.circular(2)),
          ),
        );
        return Stack(
          children: [
            cara(o.maxWidth, motiv.linka),
            cara(o.maxWidth * podil, motiv.akcent),
            Positioned(
              left: (o.maxWidth - 28) * podil,
              child: KociciHlava(velikost: 28, barva: motiv.akcent, vypln: motiv.papir),
            ),
          ],
        );
      },
    ),
  );
}

class _VzhledTextu extends StatelessWidget {
  const _VzhledTextu({required this.vzhled, required this.motiv, required this.onZmena});
  final VzhledCteni vzhled;
  final MotivCteni motiv;
  final ValueChanged<VzhledCteni> onZmena;

  @override
  Widget build(BuildContext context) {
    Widget pismo(String popisek, double velikost, double zmena) {
      final nove = vzhled.pismo + zmena;
      final jde = nove >= Cteni.nejmensiPismo && nove <= Cteni.nejvetsiPismo;
      return IconButton(
        onPressed: jde ? () => onZmena((motiv: vzhled.motiv, pismo: nove)) : null,
        tooltip: popisek,
        style: IconButton.styleFrom(
          backgroundColor: motiv.papir,
          disabledBackgroundColor: motiv.papir,
          visualDensity: VisualDensity.standard,
          fixedSize: const Size(48, 44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        icon: ExcludeSemantics(
          child: Text(
            'A',
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontFamily: 'Literata',
              fontWeight: FontWeight.w700,
              fontSize: velikost,
              height: 1,
              color: motiv.inkoust.withValues(alpha: jde ? 1 : 0.4),
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: motiv.plocha, borderRadius: BorderRadius.circular(22)),
      constraints: const BoxConstraints(maxWidth: 640),
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        runSpacing: 6,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [pismo('Menší písmo', 15, -2), pismo('Větší písmo', 23, 2)],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final MapEntry(key: nazev, value: m) in motivyCteni.entries)
                Semantics(
                  selected: nazev == vzhled.motiv,
                  child: OutlinedButton(
                    onPressed: () => onZmena((motiv: nazev, pismo: vzhled.pismo)),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: m.papir,
                      foregroundColor: m.inkoust,
                      visualDensity: VisualDensity.standard,
                      minimumSize: const Size(48, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      side: BorderSide(color: nazev == vzhled.motiv ? Barvy.ruzova : m.linka, width: 2),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    child: Text(nazev),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------- obsah, záložky a poznámky

sealed class _Cil {
  const _Cil();
}

class _NaKapitolu extends _Cil {
  const _NaKapitolu(this.cast, this.znacka);
  final int cast;
  final String znacka;
}

class _NaMisto extends _Cil {
  const _NaMisto(this.misto);
  final Misto misto;
}

class _NaPoznamku extends _Cil {
  const _NaPoznamku(this.poznamka);
  final Zdroj poznamka;
}

class _Obsah extends StatefulWidget {
  const _Obsah({required this.epub, required this.otisk, required this.motiv, required this.tady});
  final Epub epub;
  final String otisk;
  final MotivCteni motiv;
  final PolozkaObsahu? tady;

  @override
  State<_Obsah> createState() => _ObsahState();
}

class _ObsahState extends State<_Obsah> {
  var _list = 0;

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final m = widget.motiv;
    final radky = switch (_list) {
      0 => _kapitoly(),
      1 => [
        for (final z in sklad.zalozky(widget.otisk))
          _radek(
            '„${z.misto.citat}“',
            podnadpis: _popis(z.misto),
            cil: _NaMisto(z.misto),
            odebrat: () => sklad.smazZalozku(z.id),
          ),
      ],
      _ => [
        for (final z in sklad.poznamkyVKnize(widget.otisk))
          _radek(z.text.isEmpty ? '„${z.misto!.citat}“' : z.text, podnadpis: _popis(z.misto!), cil: _NaPoznamku(z)),
      ],
    };
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.8,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, nazev) in const ['Obsah', 'Záložky', 'Poznámky'].indexed)
                  Semantics(
                    selected: i == _list,
                    child: TextButton(
                      onPressed: () => setState(() => _list = i),
                      style: TextButton.styleFrom(
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        backgroundColor: i == _list ? m.akcent : m.plocha,
                        foregroundColor: i == _list ? m.papir : m.inkoust,
                      ),
                      child: Text(nazev),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: radky.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        _list == 1
                            ? 'Zatím žádná záložka. Přidáš ji ikonou nahoře vpravo.'
                            : 'Zatím žádná poznámka. Označ v knize text a napiš ji k němu.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: m.inkoust, height: 1.5),
                      ),
                    ),
                  )
                : ListView(padding: const EdgeInsets.only(bottom: 24), children: radky),
          ),
        ],
      ),
    );
  }

  static String _popis(Misto m) => '${m.kapitola} · ${(m.podil * 100).round()} %';

  List<Widget> _kapitoly() {
    final e = widget.epub;
    if (e.obsah.isEmpty) {
      return [for (var i = 0; i < e.casti.length; i++) _radek('Část ${i + 1}', cil: _NaKapitolu(i, ''))];
    }
    return [
      for (final p in e.obsah)
        _radek(p.nazev, cil: _NaKapitolu(p.cast, p.znacka), uroven: p.uroven, tady: p == widget.tady),
    ];
  }

  Widget _radek(
    String text, {
    String? podnadpis,
    required _Cil cil,
    int uroven = 0,
    bool tady = false,
    VoidCallback? odebrat,
  }) {
    final m = widget.motiv;
    return Material(
      color: tady ? m.plocha : m.papir,
      child: ListTile(
        selected: tady,
        contentPadding: EdgeInsets.only(left: 20 + min(uroven, 5) * 16, right: odebrat == null ? 20 : 8),
        title: Text(
          text,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontWeight: FontWeight.w600, color: tady ? m.akcent : m.inkoust),
        ),
        subtitle: podnadpis == null
            ? null
            : Text(podnadpis, style: TextStyle(fontSize: 13, color: m.inkoust.withValues(alpha: 0.8))),
        trailing: odebrat == null
            ? null
            : IconButton(
                onPressed: odebrat,
                tooltip: 'Smazat záložku',
                icon: Icon(Icons.close, size: 20, color: m.inkoust),
              ),
        onTap: () => Navigator.pop(context, cil),
      ),
    );
  }
}
