/// Co se s přečteným čárovým kódem dá dělat: buď je to ISBN, nebo je znát důvod, proč ne.
typedef OverenyKod = ({String? isbn, String? duvod});

final _oddelovace = RegExp('[\\s\u2010-\u2013-]');

/// Kontrolní číslice EAN-13: součet číslic s váhami 1 a 3 je dělitelný deseti.
bool platnyEan13(String kod) {
  if (!RegExp(r'^\d{13}$').hasMatch(kod)) return false;
  var soucet = 0;
  for (var i = 0; i < 13; i++) {
    soucet += (kod.codeUnitAt(i) - 48) * (i.isEven ? 1 : 3);
  }
  return soucet % 10 == 0;
}

/// Ověří kód z obálky knihy. Důvod je věta, která se dá rovnou ukázat.
OverenyKod overKod(String text) {
  final kod = text.replaceAll(_oddelovace, '');
  if (!RegExp(r'^97[789]\d{10}$').hasMatch(kod)) {
    return (isbn: null, duvod: 'Tohle není ISBN. Hledej kód, který začíná 978 nebo 979.');
  }
  if (!platnyEan13(kod)) return (isbn: null, duvod: 'Kód se nepřečetl celý. Zkus to znovu.');
  if (kod.startsWith('977')) return (isbn: null, duvod: 'To je kód časopisu, ne knihy.');
  // 979-0 patří notám (ISMN), knihy začínají až od 979-1.
  if (kod.startsWith('9790')) return (isbn: null, duvod: 'To je kód not, ne knihy.');
  return (isbn: kod, duvod: null);
}

/// ISBN napsané rukou, i starší desetimístné. Vrátí ho bez pomlček, nebo null, když to ISBN není.
String? isbnZTextu(String text) {
  final kod = text.replaceAll(_oddelovace, '').toUpperCase();
  if (!RegExp(r'^\d{9}[\dX]$').hasMatch(kod)) return overKod(kod).isbn;
  var soucet = 0;
  for (var i = 0; i < 10; i++) {
    soucet += (kod[i] == 'X' ? 10 : int.parse(kod[i])) * (10 - i);
  }
  return soucet % 11 == 0 ? kod : null;
}
