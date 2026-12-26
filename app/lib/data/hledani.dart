const _z = 'áäčďéěëíĺľňóöôőřŕšťúůüűýž';
const _na = 'aacdeeeillnoooorrstuuuuyz';
final _mapa = {for (var i = 0; i < _z.length; i++) _z.codeUnitAt(i): _na.codeUnitAt(i)};

/// Malá písmena bez háčků a čárek. Délka zůstává stejná, takže pozice sedí s původním textem.
String bezDiakritiky(String text) =>
    String.fromCharCodes([for (final c in text.toLowerCase().codeUnits) _mapa[c] ?? c]);

/// Vrátí, jak dobře texty odpovídají hledání (nižší je lepší), nebo null, když neodpovídají.
/// Každé hledané slovo se musí v některém z textů najít.
int? shoda(String hledano, String nazev, Iterable<String> dalsi) {
  final slova = bezDiakritiky(hledano).split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  if (slova.isEmpty) return null;
  final n = bezDiakritiky(nazev);
  final vse = [n, for (final d in dalsi) bezDiakritiky(d)];
  if (!slova.every((s) => vse.any((t) => t.contains(s)))) return null;
  final cele = slova.join(' ');
  if (n == cele) return 0;
  if (n.startsWith(cele)) return 1;
  if (slova.every(n.contains)) return 2;
  return 3;
}
