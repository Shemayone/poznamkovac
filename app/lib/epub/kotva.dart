/// Místo v knize podle EPUB CFI: pořadí kapitoly, cesta stromem dokumentu a znak v textu.
/// Nezávisí na velikosti písma ani obrazovce a rozumějí mu i jiné čtečky.
typedef Bod = ({List<int> cesta, int? znak});

class Kotva {
  const Kotva({required this.kniha, required this.od, this.konec});

  /// Kroky v souboru s obsahem knihy, třeba `[6, 4]` pro druhou kapitolu.
  final List<int> kniha;
  final Bod od;

  /// Konec úseku. Když chybí, jde o jediné místo.
  final Bod? konec;

  /// Vrátí null, když text není CFI, kterému čtečka rozumí.
  static Kotva? zCfi(String cfi) {
    final obal = RegExp(r'^epubcfi\((.*)\)$', dotAll: true).firstMatch(cfi.trim());
    if (obal == null) return null;
    // Poznámky v hranatých závorkách jen pomáhají hledat, cesta je úplná i bez nich.
    final cista = obal.group(1)!.replaceAll(RegExp(r'\[(?:\^.|[^\]^])*\]', dotAll: true), '');
    final casti = cista.split(',');
    final hranice = casti.first.indexOf('!');
    if ((casti.length != 1 && casti.length != 3) || hranice < 0) return null;
    final kniha = _bod(casti.first.substring(0, hranice));
    final spolecna = casti.first.substring(hranice + 1);
    final od = _bod(casti.length == 1 ? spolecna : spolecna + casti[1]);
    final konec = casti.length == 1 ? null : _bod(spolecna + casti[2]);
    if (kniha == null || kniha.znak != null || od == null || (casti.length == 3 && konec == null)) return null;
    return Kotva(kniha: kniha.cesta, od: od, konec: konec);
  }

  static Bod? _bod(String text) {
    final m = RegExp(r'^((?:/\d{1,9})+)(?::(\d{1,9}))?$').firstMatch(text);
    if (m == null) return null;
    return (
      cesta: [for (final k in m.group(1)!.split('/').skip(1)) int.parse(k)],
      znak: switch (m.group(2)) {
        final z? => int.parse(z),
        null => null,
      },
    );
  }

  static String _text(Iterable<int> cesta, int? znak) =>
      '${cesta.map((k) => '/$k').join()}${znak == null ? '' : ':$znak'}';

  String get cfi {
    final zacatek = 'epubcfi(${_text(kniha, null)}!';
    final k = konec;
    if (k == null) return '$zacatek${_text(od.cesta, od.znak)})';
    // Každá půlka úseku musí mít aspoň jeden vlastní krok.
    var spolecne = 0;
    while (spolecne < od.cesta.length - 1 && spolecne < k.cesta.length - 1 && od.cesta[spolecne] == k.cesta[spolecne]) {
      spolecne++;
    }
    return '$zacatek${_text(od.cesta.take(spolecne), null)}'
        ',${_text(od.cesta.skip(spolecne), od.znak)}'
        ',${_text(k.cesta.skip(spolecne), k.znak)})';
  }
}

/// Pořadí dvou cest v dokumentu.
int porovnejCesty(List<int> a, List<int> b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    if (a[i] != b[i]) return a[i] - b[i];
  }
  return a.length - b.length;
}

/// Úsek textu, ke kterému patří poznámka nebo záložka. Vedle CFI si pamatuje i svůj text
/// a kousek okolí, takže se najde i po drobné opravě knihy.
class Misto {
  const Misto({
    required this.otisk,
    required this.cfi,
    this.citat = '',
    this.pred = '',
    this.po = '',
    this.kapitola = '',
    this.podil = 0,
  });

  static Misto? zJson(Object? json) {
    if (json is! Map) return null;
    String t(String klic) => switch (json[klic]) {
      final String s => s,
      _ => '',
    };
    if (t('otisk').isEmpty || t('cfi').isEmpty) return null;
    return Misto(
      otisk: t('otisk'),
      cfi: t('cfi'),
      citat: t('citat'),
      pred: t('pred'),
      po: t('po'),
      kapitola: t('kapitola'),
      podil: switch (json['podil']) {
        final num p when p.isFinite => p.clamp(0, 1).toDouble(),
        _ => 0,
      },
    );
  }

  /// Otisk souboru EPUB.
  final String otisk;
  final String cfi, citat, pred, po, kapitola;

  /// Jak daleko v knize místo je, od 0 do 1.
  final double podil;

  Map<String, Object?> doJson() => {
    'otisk': otisk,
    'cfi': cfi,
    if (citat.isNotEmpty) 'citat': citat,
    if (pred.isNotEmpty) 'pred': pred,
    if (po.isNotEmpty) 'po': po,
    'kapitola': kapitola,
    'podil': podil,
  };
}
