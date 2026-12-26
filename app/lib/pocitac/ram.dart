import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/pocitac.dart';
import '../data/sklad.dart';
import '../data/zaznam.dart';
import '../main.dart';
import '../obrazovky/blok.dart';
import '../obrazovky/nastaveni.dart';
import '../obrazovky/pridat.dart';
import '../obrazovky/trasy.dart';
import '../obrazovky/typ.dart';
import '../obrazovky/typy.dart';
import '../obrazovky/uvod.dart';
import '../obrazovky/zdroj.dart';
import '../prvky/pozadi.dart';
import '../prvky/prvky.dart';
import '../prvky/vzhled.dart';
import 'rozlozeni.dart';
import 'seznamy.dart';

/// Rám stránky v rozložení pro PC: nahoře lišta, vlevo typy a naposled otevřené, uprostřed [child].
class RamPocitace extends StatefulWidget {
  const RamPocitace({super.key, this.blok, this.typ, required this.child});

  /// Blok nebo typ, který je na stránce. Nové věci se přidávají k němu.
  final Blok? blok;
  final Typ? typ;
  final Widget child;

  @override
  State<RamPocitace> createState() => _RamPocitaceState();
}

class _RamPocitaceState extends State<RamPocitace> {
  final _text = TextEditingController();
  final _hledani = FocusNode();
  final _rolovani = ScrollController();
  late final StreamSubscription<List<VybranySoubor>> _pretazene;

  bool get _naVrchu => mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_klavesa);
    _pretazene = pretazene.listen((s) {
      if (_naVrchu) _pridej(s);
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_klavesa);
    _pretazene.cancel();
    _text.dispose();
    _hledani.dispose();
    _rolovani.dispose();
    super.dispose();
  }

  bool _klavesa(KeyEvent e) {
    if (e is KeyUpEvent || !_naVrchu) return false;
    final k = HardwareKeyboard.instance;
    if (e.logicalKey == LogicalKeyboardKey.keyK && (k.isControlPressed || k.isMetaPressed)) {
      if (_rolovani.hasClients) _rolovani.jumpTo(0);
      _hledani.requestFocus();
      _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
      return true;
    }
    if (e.logicalKey == LogicalKeyboardKey.escape && (_hledani.hasFocus || _text.text.isNotEmpty)) {
      _zrusHledani();
      return true;
    }
    return false;
  }

  void _zrusHledani() {
    setState(_text.clear);
    _hledani.unfocus();
  }

  void _pridej([List<VybranySoubor> soubory = const []]) {
    final blok = widget.blok, typ = widget.typ;
    if (typ != null && soubory.isEmpty) return pridejTypu(context, typ);
    otevri<void>(
      context,
      PridatObrazovka(
        blok: blok?.id,
        druh: blok != null && blok.jeKniha && soubory.isEmpty ? DruhZdroje.poznamka : DruhZdroje.soubor,
        soubory: soubory,
      ),
    );
  }

  void _otevriPrvni() {
    final (:bloky, :zdroje) = SkladScope.cti(context).hledej(_text.text);
    if (bloky.firstOrNull case final b?) {
      _zVysledku(() => otevriBlok(context, b.id));
    } else if (zdroje.firstOrNull case final z?) {
      _zVysledku(() => otevriZdroj(context, z));
    }
  }

  void _zVysledku(VoidCallback otevri) {
    _zrusHledani();
    otevri();
  }

  @override
  Widget build(BuildContext context) {
    final hleda = _text.text.trim().isNotEmpty;
    final sirka = MediaQuery.sizeOf(context).width;
    return Scaffold(
      body: Pozadi(
        zavoj: 0.6,
        child: Stack(
          fit: StackFit.expand,
          children: [
            SafeArea(
              bottom: false,
              child: SingleChildScrollView(
                controller: _rolovani,
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1360),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
                      child: Column(
                        children: [
                          _Lista(
                            text: _text,
                            zamereni: _hledani,
                            onZmena: () => setState(() {}),
                            onPotvrdit: _otevriPrvni,
                            onVymazat: _zrusHledani,
                            onPridat: _pridej,
                          ),
                          const SizedBox(height: 20),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: sirka < 1200 ? 220 : 280,
                                child: _Nabidka(typ: widget.typ?.id ?? widget.blok?.typ, blok: widget.blok?.id),
                              ),
                              const SizedBox(width: 20),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    if (hleda) _Vysledky(_text.text, onOtevrit: _zVysledku),
                                    // Stránka zůstává pod výsledky, po zrušení hledání je přesně tam, kde byla.
                                    Offstage(
                                      key: const ValueKey('stranka'),
                                      offstage: hleda,
                                      child: ExcludeFocus(excluding: hleda, child: widget.child),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            ValueListenableBuilder(
              valueListenable: tazeni,
              builder: (context, tahne, _) =>
                  tahne && (ModalRoute.isCurrentOf(context) ?? true) ? _Pust(widget.blok) : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

/// Otevře blok, pokud už není na obrazovce.
void otevriBlok(BuildContext context, String id) {
  if (context.findAncestorWidgetOfExactType<RamPocitace>()?.blok?.id == id) return;
  otevri<void>(context, BlokObrazovka(id));
}

class _Lista extends StatelessWidget {
  const _Lista({
    required this.text,
    required this.zamereni,
    required this.onZmena,
    required this.onPotvrdit,
    required this.onVymazat,
    required this.onPridat,
  });
  final TextEditingController text;
  final FocusNode zamereni;
  final VoidCallback onZmena;
  final VoidCallback onPotvrdit;
  final VoidCallback onVymazat;
  final VoidCallback onPridat;

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    OutlineInputBorder okraj(Color c) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(23), borderSide: BorderSide(color: c, width: 2));
    final hledat = TextField(
      controller: text,
      focusNode: zamereni,
      textInputAction: TextInputAction.search,
      onChanged: (_) => onZmena(),
      onSubmitted: (_) => onPotvrdit(),
      style: const TextStyle(fontSize: 15),
      decoration: InputDecoration(
        isDense: true,
        hintText: 'Hledat autora, dílo, směr, text poznámky…',
        hintMaxLines: 1,
        prefixIcon: const Icon(Icons.search, color: Barvy.zelena, size: 22),
        suffixIcon: text.text.isEmpty
            ? ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Align(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: Barvy.svetla, borderRadius: BorderRadius.circular(6)),
                      child: Text(
                        mac ? 'Cmd K' : 'Ctrl K',
                        style: drobny.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
              )
            : IconButton(
                onPressed: onVymazat,
                tooltip: 'Vymazat hledání',
                icon: const Icon(Icons.close, color: Barvy.chyba, size: 20),
              ),
        enabledBorder: okraj(Barvy.tyrkys),
        focusedBorder: okraj(Barvy.fialova),
      ),
    );
    final logo = Semantics(
      button: true,
      label: 'Poznámkovač, na úvod',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          if (ModalRoute.of(context)?.settings.name != Adresy.uvod) otevri<void>(context, const UvodObrazovka());
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: const Color(0xFFEC4899), borderRadius: BorderRadius.circular(14)),
              child: const KociciHlava(),
            ),
            const SizedBox(width: 10),
            const Flexible(
              child: Text(
                'Poznámkovač',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w900, fontSize: 22, color: Barvy.tmava),
              ),
            ),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
    final pridat = FilledButton.icon(
      onPressed: onPridat,
      style: FilledButton.styleFrom(
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.fromLTRB(14, 0, 18, 0),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700, fontSize: 14),
      ),
      icon: const Icon(Icons.add, size: 20),
      label: const Text('Přidat'),
    );
    return Karta(
      okraj: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: LayoutBuilder(
        builder: (context, o) => o.maxWidth / zvetseni(context) >= 780
            ? Row(
                children: [
                  logo,
                  const SizedBox(width: 12),
                  Expanded(child: hledat),
                  const SizedBox(width: 16),
                  _Stav(sklad),
                  const SizedBox(width: 12),
                  pridat,
                ],
              )
            : Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: Align(alignment: Alignment.centerLeft, child: logo)),
                      const SizedBox(width: 12),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: o.maxWidth * 0.4),
                        child: _Stav(sklad),
                      ),
                      const SizedBox(width: 12),
                      pridat,
                    ],
                  ),
                  const SizedBox(height: 12),
                  hledat,
                ],
              ),
      ),
    );
  }
}

/// Stav synchronizace, klepnutím se otevře nastavení.
class _Stav extends StatelessWidget {
  const _Stav(this.sklad);
  final Sklad sklad;

  @override
  Widget build(BuildContext context) {
    final (ikona, text) = switch (sklad.stav) {
      StavSynchronizace.bezServeru => (Icons.settings_outlined, 'Nastavení'),
      StavSynchronizace.bezi => (Icons.cloud_sync_outlined, 'Synchronizuje se'),
      StavSynchronizace.chyba => (Icons.cloud_off_outlined, 'Nesynchronizováno'),
      StavSynchronizace.hotovo => (Icons.cloud_done_outlined, 'Synchronizováno'),
    };
    final chyba = sklad.stav == StavSynchronizace.chyba;
    return Tooltip(
      message: chyba ? sklad.chyba ?? 'Chyba synchronizace' : 'Nastavení',
      child: TextButton.icon(
        onPressed: () => otevri<void>(context, const NastaveniObrazovka()),
        style: TextButton.styleFrom(
          backgroundColor: chyba ? const Color(0xFFFCE7F3) : const Color(0xFFCCFBF1),
          foregroundColor: chyba ? Barvy.chyba : const Color(0xFF115E59),
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 13),
        ),
        icon: Icon(ikona, size: 18),
        label: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

class _Nabidka extends StatelessWidget {
  const _Nabidka({required this.typ, required this.blok});
  final String? typ;
  final String? blok;

  static const _tecky = {
    'fialova': Color(0xFF7C3AED),
    'ruzova': Color(0xFFDB2777),
    'tyrkysova': Color(0xFF14B8A6),
    'fuchsie': Color(0xFFC026D3),
    'modra': Color(0xFF2563EB),
    'oranzova': Color(0xFFEA580C),
  };

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final posledni = sklad.posledni.take(5).toList();
    // S velkým písmem by se název a typ vedle sebe nevešly.
    final podSebou = zvetseni(context) > 1.3;

    Widget nadpisek(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 0, 8),
      child: Semantics(header: true, child: Text(t, style: nadpis.copyWith(fontSize: 15))),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Bloky',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Karta(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                nadpisek('Typy bloků'),
                for (final t in sklad.typy)
                  _Polozka(
                    key: ValueKey('typ-${t.id}'),
                    vybrana: t.id == typ,
                    onTap: () {
                      if (t.id != typ || blok != null) otevri<void>(context, TypObrazovka(t.id));
                    },
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        margin: const EdgeInsets.only(right: 10),
                        decoration: BoxDecoration(
                          color: _tecky[t.barva] ?? _tecky['fialova'],
                          shape: BoxShape.circle,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          t.nazev,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: t.id == typ ? FontWeight.w700 : FontWeight.w400,
                          ),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 6),
                TextButton.icon(
                  onPressed: () => otevri<void>(context, const UpravaTypu()),
                  style: TextButton.styleFrom(
                    foregroundColor: Barvy.zelena,
                    minimumSize: const Size(44, 44),
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: const BorderSide(color: Color(0xFF5EEAD4), width: 2),
                    ),
                    textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Nový typ bloku'),
                ),
              ],
            ),
          ),
          if (posledni.isNotEmpty) ...[
            const SizedBox(height: 16),
            Karta(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  nadpisek('Naposled otevřené'),
                  for (final b in posledni)
                    _Polozka(
                      key: ValueKey('posledni-${b.id}'),
                      vybrana: b.id == blok,
                      onTap: () => otevriBlok(context, b.id),
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                b.nazev,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                              ),
                              if (podSebou) Text(sklad.typ(b.typ)?.nazev ?? '', style: drobny.copyWith(fontSize: 12)),
                            ],
                          ),
                        ),
                        if (!podSebou) const SizedBox(width: 8),
                        if (!podSebou) ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 90),
                          child: Text(
                            sklad.typ(b.typ)?.nazev ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: drobny.copyWith(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Polozka extends StatelessWidget {
  const _Polozka({super.key, required this.vybrana, required this.onTap, required this.children});
  final bool vybrana;
  final VoidCallback onTap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: vybrana,
    child: Material(
      color: vybrana ? Barvy.svetla : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(children: children),
          ),
        ),
      ),
    ),
  );
}

class _Vysledky extends StatelessWidget {
  const _Vysledky(this.text, {required this.onOtevrit});
  final String text;
  final void Function(VoidCallback) onOtevrit;

  static const _nejvic = 30;

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final (:bloky, :zdroje) = sklad.hledej(text);
    Widget titulek(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Semantics(header: true, child: Text(t, style: nadpis.copyWith(fontSize: 18))),
    );
    return Karta(
      okraj: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (bloky.isEmpty && zdroje.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Nic jsem nenašel. Zkus kratší slovo, na háčcích a čárkách nezáleží.'),
            ),
          if (bloky.isNotEmpty) titulek('Bloky · ${bloky.length}'),
          for (final b in bloky.take(_nejvic))
            ListTile(
              title: Text(b.nazev, style: const TextStyle(fontWeight: FontWeight.w700)),
              trailing: StitekTypu(sklad.typ(b.typ)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              onTap: () => onOtevrit(() => otevriBlok(context, b.id)),
            ),
          if (zdroje.isNotEmpty) titulek('Zdroje · ${zdroje.length}'),
          for (final z in zdroje.take(_nejvic))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RadekZdroje(
                zdroj: z,
                uBloku: z.bloky.map(sklad.blok).nonNulls.firstOrNull,
                onTap: () => onOtevrit(() => otevriZdroj(context, z)),
              ),
            ),
          if (bloky.length > _nejvic || zdroje.length > _nejvic)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Ukazuju prvních $_nejvic. Přidej další slovo a bude jich míň.', style: drobny),
            ),
        ],
      ),
    );
  }
}

/// Překryje stránku, když je nad ní přetahovaný soubor.
class _Pust extends StatelessWidget {
  const _Pust(this.blok);
  final Blok? blok;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      margin: const EdgeInsets.all(12),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xE6F0FDFA),
        border: Border.all(color: Barvy.zelena, width: 4),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.file_download_outlined, size: 56, color: Barvy.zelena),
          const SizedBox(height: 12),
          Text(
            blok == null ? 'Pusť soubor a přidá se jako nový zdroj' : 'Pusť soubor a přidá se k bloku ${blok!.nazev}',
            textAlign: TextAlign.center,
            style: nadpis.copyWith(fontSize: 24, color: Barvy.zelena),
          ),
        ],
      ),
    ),
  );
}

/// Adresa ze záložky, ke které v tomhle zařízení nic není.
class BlokNeniTu extends StatelessWidget {
  const BlokNeniTu({super.key, this.co = 'blok'});
  final String co;

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    return Karta(
      okraj: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Tenhle $co tu není', style: nadpis.copyWith(fontSize: 22, color: Barvy.text)),
          const SizedBox(height: 8),
          Text(
            !sklad.maServer
                ? 'Možná je jen na serveru. Připoj se k němu v nastavení, nebo ho najdi v nabídce vlevo.'
                : sklad.stav == StavSynchronizace.bezi
                ? 'Data se zrovna stahují ze serveru, chvilku počkej.'
                : 'Nejspíš se mezitím smazal. Zkus ho najít hledáním.',
            style: const TextStyle(fontSize: 15, height: 1.5),
          ),
        ],
      ),
    );
  }
}
