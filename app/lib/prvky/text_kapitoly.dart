import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../epub/kapitola.dart';
import '../epub/styly.dart';

/// Barvy čtečky.
class MotivCteni {
  const MotivCteni({
    required this.papir,
    required this.inkoust,
    required this.plocha,
    required this.linka,
    required this.akcent,
    required this.zvyrazneni,
  });
  final Color papir, inkoust, plocha, linka, akcent, zvyrazneni;
}

const motivyCteni = <String, MotivCteni>{
  'Den': MotivCteni(
    papir: Color(0xFFFFFFFF),
    inkoust: Color(0xFF1E1033),
    plocha: Color(0xFFF5F3FF),
    linka: Color(0xFFDDD6FE),
    akcent: Color(0xFF6D28D9),
    zvyrazneni: Color(0xFFEDE9FE),
  ),
  'Sépie': MotivCteni(
    papir: Color(0xFFF6EBD9),
    inkoust: Color(0xFF3A2616),
    plocha: Color(0xFFEBDCC3),
    linka: Color(0xFFCDB792),
    akcent: Color(0xFF9D174D),
    zvyrazneni: Color(0xFFF3D3D6),
  ),
  'Noc': MotivCteni(
    papir: Color(0xFF1A1026),
    inkoust: Color(0xFFEAE3F5),
    plocha: Color(0xFF2A1C3D),
    linka: Color(0xFF54427A),
    akcent: Color(0xFFC4B5FD),
    zvyrazneni: Color(0xFF43307A),
  ),
};

typedef Zvyrazneni = ({String id, Rozsah rozsah});

/// Text kapitoly, který se dá posouvat a označovat.
///
/// Staví se jen odstavce kolem obrazovky. Posouvání má proto střed v odstavci, na který se
/// naposled skočilo: ostatní se připojují nahoru a dolů a není potřeba znát jejich výšku.
class TextKapitoly extends StatefulWidget {
  const TextKapitoly({
    super.key,
    required this.kapitola,
    required this.zacatek,
    required this.motiv,
    required this.pismo,
    required this.zvyrazneni,
    required this.obrazek,
    required this.onPosun,
    required this.onVyber,
    required this.onZvyrazneni,
    required this.onOdkaz,
    this.nahore,
    this.dole,
  });

  final Kapitola kapitola;

  /// Kde se má text otevřít.
  final int zacatek;
  final MotivCteni motiv;
  final double pismo;
  final List<Zvyrazneni> zvyrazneni;
  final Uint8List? Function(String cesta) obrazek;

  /// Která část textu je vidět a jestli je to konec kapitoly.
  final void Function(Rozsah videt, bool konec) onPosun;
  final ValueChanged<Rozsah?> onVyber;
  final ValueChanged<String> onZvyrazneni;
  final ValueChanged<String> onOdkaz;
  final Widget? nahore, dole;

  @override
  State<TextKapitoly> createState() => TextKapitolyState();
}

class TextKapitolyState extends State<TextKapitoly> {
  static const _okraj = 12.0;
  static const _klicStredu = ValueKey('stred');

  final _posuv = ScrollController();
  final _okno = GlobalKey();
  final _konec = GlobalKey();
  final _oblast = GlobalKey<SelectionAreaState>();
  final _klice = <int, GlobalKey>{};
  final _vybery = <int, Rozsah>{};
  late var _stred = _kapitola.odstavcePodle(widget.zacatek);
  late var _videt = (od: widget.zacatek, konec: widget.zacatek);
  double? _sirka;
  var _hlasi = false;

  Kapitola get _kapitola => widget.kapitola;

  @override
  void initState() {
    super.initState();
    _posuv.addListener(_posunuto);
    WidgetsBinding.instance.addPostFrameCallback((_) => _srovnej(widget.zacatek));
  }

  @override
  void didUpdateWidget(TextKapitoly oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pismo == widget.pismo) return;
    final misto = _videt.od;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) skoc(misto);
    });
  }

  @override
  void dispose() {
    _posuv.dispose();
    super.dispose();
  }

  /// Otevře text tak, aby pozice byla nahoře.
  void skoc(int pozice) {
    setState(() => _stred = _kapitola.odstavcePodle(pozice));
    if (_posuv.hasClients) _posuv.jumpTo(0);
    WidgetsBinding.instance.addPostFrameCallback((_) => _srovnej(pozice));
  }

  /// Popojede jen tolik, aby byl úsek vidět.
  void ukaz(Rozsah r) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_posuv.hasClients) return;
      final okno = _okno.currentContext?.findRenderObject() as RenderBox?;
      final y = _svisle(r.od);
      if (okno == null || y == null) return skoc(r.od);
      if (y < 0 || y > okno.size.height - 60) skoc(r.od);
    });
  }

  void zrusVyber() {
    _oblast.currentState?.selectableRegion.clearSelection();
    _vybery.clear();
  }

  void _srovnej(int pozice) {
    if (!mounted || !_posuv.hasClients) return;
    final p = _posuv.position;
    if (pozice <= 0) {
      _posuv.jumpTo(p.minScrollExtent);
    } else {
      final y = _svisle(pozice);
      if (y != null) _posuv.jumpTo((p.pixels + y - _okraj).clamp(p.minScrollExtent, max(p.maxScrollExtent, 0)));
    }
    _posunuto();
  }

  RenderBox? _radek(int i) {
    final r = _klice[i]?.currentContext?.findRenderObject();
    return r is RenderBox && r.attached && r.hasSize ? r : null;
  }

  /// Vzdálenost řádku od horního okraje okna, nebo null, když odstavec není postavený.
  double? _svisle(int pozice) {
    final i = _kapitola.odstavecNa(pozice), o = _kapitola.odstavce[i];
    final r = _radek(i), okno = _okno.currentContext?.findRenderObject();
    if (r == null || okno == null) return null;
    final v = r is RenderParagraph
        ? r.getOffsetForCaret(TextPosition(offset: (pozice - o.zacatek).clamp(0, o.delka)), Rect.zero).dy
        : 0.0;
    return r.localToGlobal(Offset(0, v), ancestor: okno).dy;
  }

  void _posunuto() {
    if (_hlasi) return;
    _hlasi = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _hlasi = false;
        if (mounted) _zmer();
      })
      ..scheduleFrame();
  }

  /// Zjistí, která část textu je na obrazovce.
  void _zmer() {
    final okno = _okno.currentContext?.findRenderObject();
    if (okno is! RenderBox || !_posuv.hasClients) return;
    int? od, konec;
    for (final i in _klice.keys.toList()..sort()) {
      final r = _radek(i);
      if (r == null) continue;
      final y = r.localToGlobal(Offset.zero, ancestor: okno).dy;
      if (y + r.size.height <= _okraj + 2 || y >= okno.size.height) continue;
      int misto(double kde) =>
          r is RenderParagraph ? r.getPositionForOffset(Offset(0, (kde - y).clamp(0, r.size.height))).offset : 0;
      final zacatek = _kapitola.odstavce[i].zacatek;
      od ??= zacatek + misto(_okraj + 2);
      konec = zacatek + max(1, misto(okno.size.height - 2));
    }
    if (od == null || konec == null) return;
    _videt = (od: od, konec: max(konec, od + 1));
    final zaTextem = _konec.currentContext?.findRenderObject();
    final naKonci =
        zaTextem is RenderBox &&
        zaTextem.hasSize &&
        zaTextem.localToGlobal(Offset.zero, ancestor: okno).dy < okno.size.height;
    widget.onPosun(_videt, naKonci);
  }

  void _zmenaVyberu(int odstavec, Rozsah? r) {
    if (r == null ? _vybery.remove(odstavec) == null : _vybery[odstavec] == r) return;
    if (r != null) _vybery[odstavec] = r;
    if (_vybery.isEmpty) return widget.onVyber(null);
    widget.onVyber((
      od: _vybery.values.map((v) => v.od).reduce(min),
      konec: _vybery.values.map((v) => v.konec).reduce(max),
    ));
  }

  Widget _odstavec(int i) {
    final o = _kapitola.odstavce[i];
    return _Odstavec(
      key: ValueKey(i),
      odstavec: o,
      klic: _klice.putIfAbsent(i, GlobalKey.new),
      motiv: widget.motiv,
      pismo: widget.pismo,
      zvyrazneni: [
        for (final z in widget.zvyrazneni)
          if (z.rozsah.od < o.konec && z.rozsah.konec > o.zacatek) z,
      ],
      obrazek: widget.obrazek,
      onVyber: (r) => _zmenaVyberu(i, r),
      onZvyrazneni: widget.onZvyrazneni,
      onOdkaz: widget.onOdkaz,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, o) {
      if (_sirka != null && _sirka != o.maxWidth) {
        // Otočení telefonu: řádky se zalomí jinak, místo čtení zůstává.
        final misto = _videt.od;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) skoc(misto);
        });
      }
      _sirka = o.maxWidth;
      final okraj = max(20.0, (o.maxWidth - 640) / 2);
      final pocet = _kapitola.odstavce.length;
      return SelectionArea(
        key: _oblast,
        child: CustomScrollView(
          key: _okno,
          controller: _posuv,
          center: _klicStredu,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: okraj),
              sliver: SliverList.builder(
                itemCount: _stred + 1,
                itemBuilder: (context, i) => i == _stred
                    ? Padding(
                        padding: const EdgeInsets.only(top: 14, bottom: 8),
                        child: SelectionContainer.disabled(child: widget.nahore ?? const SizedBox.shrink()),
                      )
                    : _odstavec(_stred - 1 - i),
              ),
            ),
            SliverPadding(
              key: _klicStredu,
              padding: EdgeInsets.symmetric(horizontal: okraj),
              sliver: SliverList.builder(
                itemCount: pocet - _stred + 1,
                itemBuilder: (context, i) => i == pocet - _stred
                    ? Padding(
                        key: _konec,
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: SelectionContainer.disabled(child: widget.dole ?? const SizedBox.shrink()),
                      )
                    : _odstavec(_stred + i),
              ),
            ),
          ],
        ),
      );
    },
  );
}

extension on Kapitola {
  int odstavcePodle(int pozice) => odstavce.isEmpty ? 0 : odstavecNa(pozice);
}

class _Odstavec extends StatefulWidget {
  const _Odstavec({
    super.key,
    required this.odstavec,
    required this.klic,
    required this.motiv,
    required this.pismo,
    required this.zvyrazneni,
    required this.obrazek,
    required this.onVyber,
    required this.onZvyrazneni,
    required this.onOdkaz,
  });
  final Odstavec odstavec;
  final GlobalKey klic;
  final MotivCteni motiv;
  final double pismo;
  final List<Zvyrazneni> zvyrazneni;
  final Uint8List? Function(String cesta) obrazek;
  final ValueChanged<Rozsah?> onVyber;
  final ValueChanged<String> onZvyrazneni;
  final ValueChanged<String> onOdkaz;

  @override
  State<_Odstavec> createState() => _OdstavecState();
}

class _OdstavecState extends State<_Odstavec> {
  final _vyber = SelectionListenerNotifier();
  final _klepnuti = <TapGestureRecognizer>[];
  late final Uint8List? _data = switch (widget.odstavec.obrazek) {
    final o? => widget.obrazek(o),
    null => null,
  };

  @override
  void initState() {
    super.initState();
    _vyber.addListener(_zmenaVyberu);
  }

  @override
  void dispose() {
    _vyber
      ..removeListener(_zmenaVyberu)
      ..dispose();
    _zahodKlepnuti();
    super.dispose();
  }

  void _zahodKlepnuti() {
    for (final k in _klepnuti) {
      k.dispose();
    }
    _klepnuti.clear();
  }

  void _zmenaVyberu() {
    // Hlásí se i uprostřed sazby, kdy se obrazovka nesmí měnit.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted || !_vyber.registered) return;
        final r = _vyber.selection.range;
        final o = widget.odstavec;
        if (r == null || r.startOffset == r.endOffset) return widget.onVyber(null);
        widget.onVyber((
          od: o.zacatek + min(r.startOffset, r.endOffset).clamp(0, o.delka),
          konec: o.zacatek + max(r.startOffset, r.endOffset).clamp(0, o.delka),
        ));
      })
      ..scheduleFrame();
  }

  TapGestureRecognizer _naKlepnuti(VoidCallback co) {
    final k = TapGestureRecognizer()..onTap = co;
    _klepnuti.add(k);
    return k;
  }

  /// Rozdělí text podle vzhledu a zvýraznění.
  List<InlineSpan> _kusy() {
    _zahodKlepnuti();
    final o = widget.odstavec, m = widget.motiv;
    final hranice = <int>{0, o.text.length};
    for (final u in o.useky) {
      hranice.addAll([u.od, u.konec]);
    }
    for (final z in widget.zvyrazneni) {
      hranice.addAll([
        (z.rozsah.od - o.zacatek).clamp(0, o.text.length),
        (z.rozsah.konec - o.zacatek).clamp(0, o.text.length),
      ]);
    }
    final body = hranice.toList()..sort();
    final kusy = <InlineSpan>[];
    var u = 0;
    for (var i = 0; i + 1 < body.length; i++) {
      final od = body[i], konec = body[i + 1];
      while (u < o.useky.length - 1 && o.useky[u].konec <= od) {
        u++;
      }
      final usek = od >= o.useky[u].od && od < o.useky[u].konec ? o.useky[u] : null;
      final z = widget.zvyrazneni
          .where((z) => z.rozsah.od - o.zacatek <= od && z.rozsah.konec - o.zacatek >= konec)
          .lastOrNull;
      final odkaz = usek?.odkaz;
      kusy.add(
        TextSpan(
          text: o.text.substring(od, konec),
          style: TextStyle(
            fontWeight: usek?.tucne ?? false ? FontWeight.w700 : null,
            fontStyle: usek?.kurziva ?? false ? FontStyle.italic : null,
            fontSize: (usek?.index ?? 0) == 0 ? null : _velikost * 0.7,
            fontFeatures: switch (usek?.index ?? 0) {
              1 => const [FontFeature.superscripts()],
              -1 => const [FontFeature.subscripts()],
              _ => null,
            },
            color: odkaz == null ? null : m.akcent,
            backgroundColor: z == null ? null : m.zvyrazneni,
            decoration: z == null ? null : TextDecoration.underline,
            decorationColor: m.akcent,
            decorationThickness: 2,
          ),
          recognizer: z != null
              ? _naKlepnuti(() => widget.onZvyrazneni(z.id))
              : odkaz != null
              ? _naKlepnuti(() => widget.onOdkaz(odkaz))
              : null,
        ),
      );
    }
    return kusy;
  }

  double get _velikost {
    final o = widget.odstavec;
    if (o.druh != DruhOdstavce.nadpis) return widget.pismo;
    return widget.pismo * const [1.5, 1.3, 1.15, 1.05, 1.0, 1.0][o.uroven - 1];
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.odstavec, m = widget.motiv;
    switch (o.druh) {
      case DruhOdstavce.cara:
        return Padding(
          key: widget.klic,
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Center(child: Container(width: 72, height: 2, color: m.linka)),
        );
      case DruhOdstavce.obrazek:
        return Padding(key: widget.klic, padding: const EdgeInsets.symmetric(vertical: 12), child: _obrazek(o, m));
      case _:
        break;
    }
    final jeNadpis = o.druh == DruhOdstavce.nadpis;
    final styl = TextStyle(
      fontFamily: jeNadpis ? 'Nunito' : 'Literata',
      fontFamilyFallback: const ['Literata', 'Inter', 'Nunito'],
      fontWeight: jeNadpis ? FontWeight.w800 : FontWeight.w400,
      fontSize: _velikost,
      height: jeNadpis ? 1.3 : 1.65,
      color: jeNadpis ? m.akcent : m.inkoust,
    );
    final text = MouseRegion(
      cursor: SystemMouseCursors.text,
      child: Builder(
        builder: (context) => RichText(
          key: widget.klic,
          text: TextSpan(style: styl, children: _kusy()),
          textAlign: switch (o.zarovnani) {
            Zarovnani.stred => TextAlign.center,
            Zarovnani.vpravo => TextAlign.right,
            _ => TextAlign.left,
          },
          textScaler: MediaQuery.textScalerOf(context),
          locale: const Locale('cs'),
          selectionRegistrar: SelectionContainer.maybeOf(context),
          selectionColor: m.akcent.withValues(alpha: 0.35),
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.only(
        left: o.odsazeni * 18,
        top: jeNadpis ? widget.pismo * 0.8 : 0,
        bottom: widget.pismo * 0.65,
      ),
      child: Semantics(
        header: jeNadpis,
        child: SelectionListener(
          selectionNotifier: _vyber,
          child: o.odrazka == null
              ? SizedBox(width: double.infinity, child: text)
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectionContainer.disabled(child: Text('${o.odrazka}  ', style: styl)),
                    Expanded(child: text),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _obrazek(Odstavec o, MotivCteni m) {
    final nahrada = o.text.isEmpty
        ? const SizedBox.shrink()
        : Text(
            o.text,
            textAlign: TextAlign.center,
            style: TextStyle(color: m.inkoust, fontStyle: FontStyle.italic, fontSize: widget.pismo * 0.9),
          );
    final data = _data;
    if (data == null) return nahrada;
    return Image.memory(
      data,
      fit: BoxFit.scaleDown,
      // Obrázek se dekóduje nejvýš v téhle šířce, takže velký nezabere celou paměť.
      cacheWidth: 1280,
      gaplessPlayback: true,
      semanticLabel: o.text.isEmpty ? 'Obrázek' : o.text,
      errorBuilder: (_, _, _) => nahrada,
    );
  }
}
