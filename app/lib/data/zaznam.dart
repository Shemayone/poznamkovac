import '../epub/kotva.dart';

/// Jeden záznam tak, jak se ukládá v zařízení a posílá na server.
class Zaznam {
  const Zaznam({
    required this.druh,
    required this.id,
    required this.data,
    required this.upraveno,
    this.smazano = false,
  });

  factory Zaznam.zJson(Map<String, Object?> json) => Zaznam(
    druh: json['druh']! as String,
    id: json['id']! as String,
    data: (json['data']! as Map).cast<String, Object?>(),
    upraveno: json['upraveno']! as int,
    smazano: json['smazano'] as bool? ?? false,
  );

  final String druh;
  final String id;
  final Map<String, Object?> data;

  /// Milisekundy od roku 1970.
  final int upraveno;
  final bool smazano;

  String get klic => '$druh:$id';

  Map<String, Object?> doJson() => {
    'druh': druh,
    'id': id,
    'data': data,
    'upraveno': upraveno,
    'smazano': smazano,
  };
}

String _text(Object? v) => v is String ? v : '';
List<Map<String, Object?>> _mapy(Object? v) => [
  if (v is List)
    for (final x in v)
      if (x is Map) x.cast<String, Object?>(),
];

typedef Pole = ({String id, String nazev});

/// Typ bloku, například autor nebo dílo. Uživatel si je může přidávat a měnit.
extension type Typ(Zaznam zaznam) implements Object {
  String get id => zaznam.id;
  String get nazev => _text(zaznam.data['nazev']);
  String get barva => _text(zaznam.data['barva']);
  int get poradi => zaznam.data['poradi'] is int ? zaznam.data['poradi']! as int : 1000;
  bool get jeKniha => id == typKniha;
  List<Pole> get pole => [
    for (final p in _mapy(zaznam.data['pole'])) (id: _text(p['id']), nazev: _text(p['nazev'])),
  ];
}

extension type Blok(Zaznam zaznam) implements Object {
  String get id => zaznam.id;
  String get typ => _text(zaznam.data['typ']);
  String get nazev => _text(zaznam.data['nazev']);
  String get popis => _text(zaznam.data['popis']);
  bool get jeKniha => typ == typKniha;
  Map<String, String> get hodnoty => {
    if (zaznam.data['hodnoty'] case final Map<Object?, Object?> h)
      for (final MapEntry(:key, :value) in h.entries)
        if (key is String && value is String) key: value,
  };
}

enum DruhZdroje { soubor, fotky, odkaz, poznamka }

typedef Soubor = ({String otisk, String nazev, int velikost});

/// Odkud je stažená e-kniha a jakou má licenci.
typedef Puvod = ({String nazev, String stranka, String licence});

extension JeEpub on Soubor {
  bool get jeEpub => nazev.toLowerCase().endsWith('.epub');
}

extension type Zdroj(Zaznam zaznam) implements Object {
  String get id => zaznam.id;
  DruhZdroje get druh => DruhZdroje.values.asNameMap()[_text(zaznam.data['druh'])] ?? DruhZdroje.poznamka;
  String get nazev => _text(zaznam.data['nazev']);
  String get url => _text(zaznam.data['url']);
  String get text => _text(zaznam.data['text']);

  /// Strana v knize, jen u poznámek ke knihám.
  String get strana => _text(zaznam.data['strana']);

  /// Místo v e-knize, ke kterému poznámka patří.
  Misto? get misto => Misto.zJson(zaznam.data['misto']);
  int get upraveno => zaznam.upraveno;
  List<String> get bloky => [
    if (zaznam.data['bloky'] case final List<Object?> b) ...b.whereType<String>(),
  ];
  List<Soubor> get soubory => [
    for (final s in _mapy(zaznam.data['soubory']))
      (otisk: _text(s['otisk']), nazev: _text(s['nazev']), velikost: s['velikost'] is int ? s['velikost']! as int : 0),
  ];
  bool get jeEpub => druh == DruhZdroje.soubor && soubory.any((s) => s.nazev.toLowerCase().endsWith('.epub'));

  /// Jen u e-knih, které stáhl server.
  Puvod? get puvod => switch (zaznam.data['puvod']) {
    final Map<Object?, Object?> p => (
      nazev: _text(p['nazev']),
      stranka: _text(p['stranka']),
      licence: _text(p['licence']),
    ),
    _ => null,
  };
}

const typKniha = 'kniha';

/// Pole knihy mají pevná id, aby do nich šlo zapsat údaje z katalogu.
const poleAutor = 'autor', poleNakladatel = 'nakladatel', poleRok = 'rok', poleIsbn = 'isbn';

Zaznam _vychozi(int poradi, String id, String nazev, String barva, List<Pole> pole) => Zaznam(
  druh: 'typ',
  id: id,
  data: {
    'nazev': nazev,
    'barva': barva,
    'poradi': poradi,
    'pole': [
      for (final p in pole) {'id': p.id, 'nazev': p.nazev},
    ],
  },
  // Nejnižší možný čas: jakákoli úprava uživatele výchozí typ přebije.
  upraveno: 1,
);

/// Typy, se kterými appka začíná. Mají pevná id, takže se na dvou zařízeních nezdvojí.
final vychoziTypy = [
  _vychozi(0, 'autor', 'Autor', 'ruzova', [(id: 'narozeni', nazev: 'Narození'), (id: 'umrti', nazev: 'Úmrtí')]),
  _vychozi(1, 'dilo', 'Dílo', 'fialova', [(id: 'rok', nazev: 'Rok vydání'), (id: 'druh', nazev: 'Literární druh')]),
  _vychozi(2, 'smer', 'Směr', 'tyrkysova', [(id: 'obdobi', nazev: 'Období')]),
  _vychozi(3, 'zanr', 'Žánr', 'ruzova', [(id: 'druh', nazev: 'Literární druh')]),
  _vychozi(4, 'slohovy-utvar', 'Slohový útvar', 'fuchsie', [(id: 'postup', nazev: 'Slohový postup')]),
  _vychozi(5, 'postava', 'Postava', 'fialova', [(id: 'role', nazev: 'Role')]),
  _vychozi(6, typKniha, 'Kniha', 'tyrkysova', [
    (id: poleAutor, nazev: 'Autor'),
    (id: poleNakladatel, nazev: 'Nakladatel'),
    (id: poleRok, nazev: 'Rok vydání'),
    (id: poleIsbn, nazev: 'ISBN'),
  ]),
];
