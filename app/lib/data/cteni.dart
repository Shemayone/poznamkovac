import '../epub/kotva.dart';
import 'sklad.dart';
import 'zaznam.dart';

typedef VzhledCteni = ({String motiv, double pismo});
typedef ZalozkaVKnize = ({String id, Misto misto});
typedef Eknihy = ({Zdroj zdroj, Soubor soubor});

/// Čtení e-knih: kde čtenář skončil, záložky a poznámky k místům v textu.
extension Cteni on Sklad {
  static const _misto = 'cteni_', _zalozka = 'zalozka_', _vzhled = 'ctecka';
  static const VzhledCteni vychoziVzhled = (motiv: 'Den', pismo: 18);
  static const nejmensiPismo = 14.0, nejvetsiPismo = 28.0;

  /// Soubory EPUB u bloku, naposled čtený první.
  List<Eknihy> eknihyBloku(String blok) {
    final vsechny = [
      for (final z in zdrojeBloku(blok))
        for (final s in z.soubory)
          if (s.jeEpub) (zdroj: z, soubor: s),
    ];
    int cas(Eknihy e) => nastaveniOd('$_misto${e.soubor.otisk}').firstOrNull?.upraveno ?? 0;
    return vsechny..sort((a, b) => cas(b) - cas(a));
  }

  /// Kniha, ke které patří místo v textu, pokud v appce ještě je.
  Eknihy? eknihaMista(Misto m) => [
    for (final z in zdroje)
      for (final s in z.soubory)
        if (s.otisk == m.otisk && s.jeEpub) (zdroj: z, soubor: s),
  ].firstOrNull;

  Misto? mistoCteni(String otisk) => Misto.zJson(nastaveni('$_misto$otisk'));
  Future<void> ulozMistoCteni(Misto m) => ulozNastaveni('$_misto${m.otisk}', m.doJson());

  List<ZalozkaVKnize> zalozky(String otisk) => [
    for (final z in nastaveniOd(_zalozka))
      if (Misto.zJson(z.data) case final m? when m.otisk == otisk) (id: z.id, misto: m),
  ]..sort((a, b) => a.misto.podil.compareTo(b.misto.podil));
  Future<void> pridejZalozku(Misto m) => ulozNastaveni('$_zalozka${Sklad.noveId()}', m.doJson());
  Future<void> smazZalozku(String id) => smazNastaveni(id);

  /// Poznámky k místům v knize v pořadí, v jakém jdou v textu.
  List<Zdroj> poznamkyVKnize(String otisk) => [
    for (final z in zdroje)
      if (z.misto?.otisk == otisk) z,
  ]..sort(podleMista);

  static int podleMista(Zdroj a, Zdroj b) => (a.misto?.podil ?? 0).compareTo(b.misto?.podil ?? 0);

  /// Uloží poznámku k místu v textu ke stejným blokům, u kterých je kniha.
  Future<String> ulozPoznamkuKMistu({
    String? id,
    required Misto misto,
    required String text,
    required List<String> bloky,
  }) {
    final stara = id == null ? null : zdroj(id);
    final vlastniNazev = stara != null && stara.nazev != nazevPoznamky(stara.text, misto.citat);
    return ulozZdroj(
      id: id,
      druh: DruhZdroje.poznamka,
      nazev: vlastniNazev ? stara.nazev : nazevPoznamky(text.trim(), misto.citat),
      bloky: stara?.bloky ?? bloky,
      text: text.trim(),
      strana: stara?.strana ?? '',
      misto: misto,
    );
  }

  Future<VzhledCteni> vzhledCteni() async {
    final v = await mistni(_vzhled);
    if (v is! Map) return vychoziVzhled;
    return (
      motiv: switch (v['motiv']) {
        final String m => m,
        _ => vychoziVzhled.motiv,
      },
      pismo: switch (v['pismo']) {
        final num p => p.clamp(nejmensiPismo, nejvetsiPismo).toDouble(),
        _ => vychoziVzhled.pismo,
      },
    );
  }

  Future<void> ulozVzhledCteni(VzhledCteni v) => ulozMistni(_vzhled, {'motiv': v.motiv, 'pismo': v.pismo});
}

/// Začátek poznámky, a když je prázdná, začátek označeného textu.
String nazevPoznamky(String text, String citat) {
  final radek = (text.isEmpty ? citat : text).trim().split('\n').first;
  if (radek.length <= 60) return radek;
  // Nerozdělit znak složený ze dvou kódů.
  final konec = radek.codeUnitAt(59) >>> 10 == 0x36 ? 59 : 60;
  return '${radek.substring(0, konec)}…';
}
