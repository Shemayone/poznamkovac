import 'package:material_ui/material_ui.dart';

import '../data/sklad.dart';
import '../data/zaznam.dart';
import '../main.dart';
import '../pocitac/ram.dart';
import '../pocitac/rozlozeni.dart';
import '../pocitac/seznamy.dart';
import '../prvky/pozadi.dart';
import '../prvky/prvky.dart';
import '../prvky/vzhled.dart';
import 'blok.dart';
import 'hledani.dart';
import 'nastaveni.dart';
import 'pridat.dart';
import 'trasy.dart';

export 'trasy.dart' show otevri;

class UvodObrazovka extends StatelessWidget {
  const UvodObrazovka({super.key});

  @override
  Widget build(BuildContext context) => NazevStranky(
    null,
    child: jePocitac(context) ? const RamPocitace(child: UvodPocitac()) : const _UvodTelefon(),
  );
}

class _UvodTelefon extends StatelessWidget {
  const _UvodTelefon();

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final bloky = sklad.posledni.take(12).toList();
    return Scaffold(
      floatingActionButton: _Pridat(onTap: () => otevri(context, const PridatObrazovka())),
      body: Pozadi(
        child: SafeArea(
          bottom: false,
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Obsah(
                  sirka: 1100,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: const Color(0xFFEC4899),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const KociciHlava(),
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Poznámkovač',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'Nunito',
                                  fontWeight: FontWeight.w900,
                                  fontSize: 26,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            _Synchronizace(sklad),
                          ],
                        ),
                        const SizedBox(height: 18),
                        const _Hledat(),
                      ],
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Obsah(
                  sirka: 1100,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('Naposled otevřené', style: nadpis.copyWith(color: Colors.white, fontSize: 19)),
                        ),
                        if (bloky.isNotEmpty)
                          TextButton(
                            onPressed: () => otevri(context, const VsechnyBloky()),
                            style: TextButton.styleFrom(foregroundColor: const Color(0xFF99F6E4)),
                            child: const Text('Všechny bloky'),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (bloky.isEmpty)
                const SliverToBoxAdapter(child: ZatimPrazdno())
              else
                SliverLayoutBuilder(
                  builder: (context, o) {
                    final kraj = 16 + ((o.crossAxisExtent - 1100) / 2).clamp(0, double.infinity).toDouble();
                    return SliverPadding(
                      padding: EdgeInsets.fromLTRB(kraj, 0, kraj, 110),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 240,
                          mainAxisExtent: 66 + MediaQuery.textScalerOf(context).scale(62),
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                        ),
                        itemCount: bloky.length,
                        itemBuilder: (context, i) => DlazdiceBloku(bloky[i]),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pridat extends StatelessWidget {
  const _Pridat({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => FloatingActionButton.extended(
    onPressed: onTap,
    backgroundColor: Barvy.ruzova,
    foregroundColor: Colors.white,
    icon: const Icon(Icons.add),
    label: const Text('Přidat', style: TextStyle(fontWeight: FontWeight.w700)),
  );
}

class _Hledat extends StatelessWidget {
  const _Hledat();

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: const StadiumBorder(side: BorderSide(color: Barvy.tyrkys, width: 2)),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => otevri(context, const HledaniObrazovka()),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        child: Row(
          children: [
            Icon(Icons.search, color: Barvy.zelena),
            SizedBox(width: 12),
            Expanded(
              child: Text('Hledat autora, dílo, směr…', style: TextStyle(fontSize: 16, color: Barvy.tlumeny)),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Synchronizace extends StatelessWidget {
  const _Synchronizace(this.sklad);
  final Sklad sklad;

  @override
  Widget build(BuildContext context) {
    final (ikona, popis) = switch (sklad.stav) {
      StavSynchronizace.bezServeru => (Icons.settings_outlined, 'Nastavení'),
      StavSynchronizace.bezi => (Icons.cloud_sync_outlined, 'Synchronizuje se'),
      StavSynchronizace.chyba => (Icons.cloud_off_outlined, sklad.chyba ?? 'Chyba synchronizace'),
      StavSynchronizace.hotovo => (Icons.cloud_done_outlined, 'Synchronizováno'),
    };
    final chyba = sklad.stav == StavSynchronizace.chyba;
    return IconButton(
      onPressed: () => otevri(context, const NastaveniObrazovka()),
      tooltip: popis,
      icon: Icon(ikona),
      style: IconButton.styleFrom(
        backgroundColor: chyba ? const Color(0xFFFCE7F3) : const Color(0xFFCCFBF1),
        foregroundColor: chyba ? Barvy.chyba : const Color(0xFF115E59),
        minimumSize: const Size.square(48),
      ),
    );
  }
}

class DlazdiceBloku extends StatelessWidget {
  const DlazdiceBloku(this.blok, {super.key});
  final Blok blok;

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    return Material(
      color: Colors.white.withValues(alpha: 0.95),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => otevri(context, BlokObrazovka(blok.id)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StitekTypu(sklad.typ(blok.typ)),
              const SizedBox(height: 6),
              Expanded(
                child: Text(
                  blok.nazev,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: nadpis.copyWith(color: Barvy.text, fontSize: 18, height: 1.15),
                ),
              ),
              Text(
                '${pocetZdroju(sklad.zdrojeBloku(blok.id).length)} · ${kdy(sklad.casOtevreni(blok))}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: drobny,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ZatimPrazdno extends StatelessWidget {
  const ZatimPrazdno({super.key});

  @override
  Widget build(BuildContext context) => Obsah(
    child: Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Zatím tu nic není', style: nadpis.copyWith(fontSize: 20, color: Barvy.text)),
          const SizedBox(height: 8),
          const Text(
            'Začni třeba autorem nebo dílem. K bloku pak přidáš pracovní listy, fotky, odkazy a poznámky.',
            style: TextStyle(fontSize: 15, height: 1.5),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => otevri(context, const PridatObrazovka(zalozka: Zalozka.blok)),
            child: const Text('Přidat první blok'),
          ),
        ],
      ),
    ),
  );
}

/// Všechny bloky seskupené podle typu.
class VsechnyBloky extends StatelessWidget {
  const VsechnyBloky({super.key});

  @override
  Widget build(BuildContext context) {
    final sklad = SkladScope.of(context);
    final bloky = sklad.bloky;
    final typy = <Typ?>[...sklad.typy, null];
    return Scaffold(
      appBar: AppBar(title: const Text('Všechny bloky')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          for (final t in typy)
            if ([for (final b in bloky) if (sklad.typ(b.typ)?.id == t?.id) b] case final skupina
                when skupina.isNotEmpty) ...[
              Obsah(
                child: ListTile(title: Align(alignment: Alignment.centerLeft, child: StitekTypu(t))),
              ),
              for (final b in skupina)
                Obsah(
                  child: ListTile(
                    title: Text(b.nazev, style: const TextStyle(fontWeight: FontWeight.w600)),
                    trailing: Text(pocetZdroju(sklad.zdrojeBloku(b.id).length), style: drobny),
                    onTap: () => otevri(context, BlokObrazovka(b.id)),
                  ),
                ),
            ],
        ],
      ),
    );
  }
}
