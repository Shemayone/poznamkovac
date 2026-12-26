import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/isbn.dart';
import '../prvky/fotak.dart';
import '../prvky/prvky.dart';
import '../prvky/vzhled.dart';

/// Přečte ISBN z obálky a vrátí ho předchozí obrazovce. Vrátí null, když ji uživatel zavře.
class SkenObrazovka extends StatefulWidget {
  const SkenObrazovka({super.key});

  /// Testy sem dávají foťák, který nic nefotí.
  @visibleForTesting
  static Fotak Function() novyFotak = ZxingFotak.new;

  @override
  State<SkenObrazovka> createState() => _SkenObrazovkaState();
}

class _SkenObrazovkaState extends State<SkenObrazovka> {
  late final Fotak _fotak;
  late final StreamSubscription<List<String>> _odber;
  Timer? _casovac;
  String? _odmitnuti;
  var _hotovo = false;

  @override
  void initState() {
    super.initState();
    _fotak = SkenObrazovka.novyFotak();
    _odber = _fotak.kody.listen(_precteno);
  }

  @override
  void dispose() {
    _casovac?.cancel();
    _odber.cancel();
    _fotak.dispose();
    super.dispose();
  }

  void _precteno(List<String> kody) {
    // Obrazovka se může zrovna zavírat, druhé zavření by zahodilo i formulář pod ní.
    if (_hotovo || kody.isEmpty || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    final overene = kody.map(overKod).toList();
    final isbn = overene.map((k) => k.isbn).nonNulls.firstOrNull;
    if (isbn != null) {
      _hotovo = true;
      HapticFeedback.mediumImpact();
      Navigator.pop(context, isbn);
      return;
    }
    _casovac?.cancel();
    _casovac = Timer(const Duration(seconds: 5), () => setState(() => _odmitnuti = null));
    setState(() => _odmitnuti = overene.first.duvod);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF2E1065),
    body: SafeArea(
      child: Obsah(
        child: ListenableBuilder(
          listenable: _fotak,
          builder: (context, _) {
            final chyba = _fotak.chyba;
            final svetlo = _fotak.svetlo;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Row(
                    children: [
                      KulateTlacitko(
                        ikona: Icons.close,
                        popisek: 'Zavřít sken',
                        onTap: () => Navigator.maybePop(context),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Semantics(
                            header: true,
                            child: Text('Čárový kód', style: nadpis.copyWith(color: Colors.white, fontSize: 26)),
                          ),
                        ),
                      ),
                      if (svetlo != null) ...[
                        const SizedBox(width: 12),
                        KulateTlacitko(
                          ikona: svetlo ? Icons.flash_on : Icons.flash_off,
                          popisek: svetlo ? 'Zhasnout světlo' : 'Rozsvítit světlo',
                          onTap: _fotak.prepniSvetlo,
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Zůstává i při chybě: po povolení v nastavení telefonu se foťák zapne sám.
                      ExcludeSemantics(child: _fotak.obraz()),
                      if (chyba != null)
                        _Nejde(chyba, znovu: _fotak.zkusZnovu)
                      else if (!_fotak.bezi)
                        const Center(child: CircularProgressIndicator(color: Barvy.tyrkys)),
                    ],
                  ),
                ),
                if (chyba == null) _Napoveda(_odmitnuti),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _Napoveda extends StatelessWidget {
  const _Napoveda(this.odmitnuti);
  final String? odmitnuti;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: MediaQuery.heightOf(context) * 0.4),
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Semantics(
            liveRegion: true,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: odmitnuti == null ? Colors.transparent : const Color(0xFFFCE7F3),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                odmitnuti ?? 'Namiř na čárový kód na zadní straně obálky.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: odmitnuti == null ? Colors.white : Barvy.chyba,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Foťák slouží jen ke čtení kódu. Snímky se nikam neukládají ani neposílají.',
            textAlign: TextAlign.center,
            style: drobny.copyWith(color: Barvy.okraj),
          ),
        ],
      ),
    ),
  );
}

class _Nejde extends StatelessWidget {
  const _Nejde(this.chyba, {required this.znovu});
  final ChybaFotaku chyba;
  final VoidCallback znovu;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                switch (chyba) {
                  ChybaFotaku.povoleni =>
                    kIsWeb
                        ? 'Prohlížeč nemá foťák povolený. Povol ho v nastavení téhle stránky.'
                        : 'Appka nemá foťák povolený. Povol ho v nastavení telefonu u Poznámkovače.',
                  ChybaFotaku.zadny => 'Na tomhle zařízení se nenašel žádný foťák.',
                  ChybaFotaku.obsazeny => 'Foťák teď používá jiná aplikace. Zavři ji a zkus to znovu.',
                  ChybaFotaku.nepodporuje => 'Tady se foťák použít nedá.',
                  ChybaFotaku.jina => 'Foťák se nepodařilo zapnout.',
                },
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16, height: 1.4),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'ISBN můžeš i napsat. Bývá na zadní straně obálky u čárového kódu nebo na stránce s tiráží.',
              style: drobny,
            ),
            const SizedBox(height: 16),
            if (chyba != ChybaFotaku.nepodporuje) ...[
              FilledButton(onPressed: znovu, child: const Text('Zkusit znovu')),
              const SizedBox(height: 10),
            ],
            OutlinedButton(onPressed: () => Navigator.maybePop(context), child: const Text('Napsat ručně')),
          ],
        ),
      ),
    ),
  );
}

/// Tlačítko vedle hledání knihy. Vrátí přečtené ISBN.
class TlacitkoSkenu extends StatelessWidget {
  const TlacitkoSkenu({super.key, required this.precteno});

  /// Null, když se zrovna skenovat nedá.
  final ValueChanged<String>? precteno;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: precteno == null
        ? null
        : () async {
            final isbn = await Navigator.push<String>(
              context,
              MaterialPageRoute(fullscreenDialog: true, builder: (_) => const SkenObrazovka()),
            );
            if (isbn != null && context.mounted) precteno!(isbn);
          },
    tooltip: 'Naskenovat čárový kód',
    icon: const CustomPaint(size: Size.square(26), painter: _IkonaKodu()),
    style: IconButton.styleFrom(
      backgroundColor: const Color(0xFFCCFBF1),
      disabledBackgroundColor: const Color(0xFFCCFBF1),
      fixedSize: const Size.square(54),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
  );
}

/// Čárový kód v rámečku podle mockupu, v sadě ikon chybí.
class _IkonaKodu extends CustomPainter {
  const _IkonaKodu();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFF115E59)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.scale(size.width / 24);
    for (final (sx, sy) in [(1.0, 1.0), (-1.0, 1.0), (1.0, -1.0), (-1.0, -1.0)]) {
      canvas
        ..save()
        ..translate(12, 12)
        ..scale(sx, sy)
        ..drawPath(
          Path()
            ..moveTo(-9, -5)
            ..lineTo(-9, -7)
            ..arcToPoint(const Offset(-7, -9), radius: const Radius.circular(2))
            ..lineTo(-5, -9),
          p,
        )
        ..restore();
    }
    for (final x in [7.5, 10.5, 13.5, 16.5]) {
      canvas.drawLine(Offset(x, 8), Offset(x, 16), p);
    }
  }

  @override
  bool shouldRepaint(_IkonaKodu old) => false;
}
