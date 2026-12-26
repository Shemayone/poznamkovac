import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Zabalí soubory do ZIPu. [upravHlavicku] může zapsat do seznamu souborů nepravdu.
Uint8List zabal(
  Map<String, List<int>> soubory, {
  bool stisknout = true,
  void Function(String nazev, ByteData hlavicka)? upravHlavicku,
}) {
  final telo = BytesBuilder(), seznam = BytesBuilder();
  for (final MapEntry(key: nazev, value: data) in soubory.entries) {
    final jmeno = utf8.encode(nazev);
    final stisk = stisknout ? ZLibEncoder(raw: true, level: 9).convert(data) : data;
    final spolecne = ByteData(26)
      ..setUint16(0, 20, Endian.little)
      ..setUint16(2, 0x800, Endian.little)
      ..setUint16(4, stisknout ? 8 : 0, Endian.little)
      ..setUint32(10, _crc(data), Endian.little)
      ..setUint32(14, stisk.length, Endian.little)
      ..setUint32(18, data.length, Endian.little)
      ..setUint16(22, jmeno.length, Endian.little);
    final hlavicka = ByteData(46)
      ..setUint32(0, 0x02014b50, Endian.little)
      ..setUint16(4, 20, Endian.little)
      ..setUint32(42, telo.length, Endian.little);
    for (var i = 0; i < 26; i++) {
      hlavicka.setUint8(6 + i, spolecne.getUint8(i));
    }
    upravHlavicku?.call(nazev, hlavicka);
    seznam
      ..add(hlavicka.buffer.asUint8List())
      ..add(jmeno);
    telo
      ..add([0x50, 0x4b, 3, 4])
      ..add(spolecne.buffer.asUint8List())
      ..add(jmeno)
      ..add(stisk);
  }
  final konec = ByteData(22)
    ..setUint32(0, 0x06054b50, Endian.little)
    ..setUint16(8, soubory.length, Endian.little)
    ..setUint16(10, soubory.length, Endian.little)
    ..setUint32(12, seznam.length, Endian.little)
    ..setUint32(16, telo.length, Endian.little);
  return Uint8List.fromList([...telo.toBytes(), ...seznam.toBytes(), ...konec.buffer.asUint8List()]);
}

int _crc(List<int> data) {
  var c = 0xffffffff;
  for (final b in data) {
    c ^= b;
    for (var k = 0; k < 8; k++) {
      c = c & 1 == 1 ? 0xedb88320 ^ (c >> 1) : c >> 1;
    }
  }
  return c ^ 0xffffffff;
}

const obal =
    '<?xml version="1.0"?><container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">'
    '<rootfiles><rootfile full-path="OPS/kniha.opf" media-type="application/oebps-package+xml"/></rootfiles></container>';

String stranka(String telo, {String hlava = '<title/>'}) =>
    '<?xml version="1.0" encoding="utf-8"?>\n<html xmlns="http://www.w3.org/1999/xhtml">'
    '<head>$hlava</head>\n<body>$telo</body></html>';

/// Nejmenší platný obrázek PNG, 1 × 1 bod.
final obrazek = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// Zkušební kniha se dvěma zpěvy Máje, obsahem, vzhledem, obrázkem a poznámkou pod čarou.
Map<String, List<int>> souboryKnihy({String? prvniZpev}) => {
  'mimetype': utf8.encode('application/epub+zip'),
  'META-INF/container.xml': utf8.encode(obal),
  'OPS/kniha.opf': utf8.encode(
    '''
<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>Máj</dc:title><dc:creator>Karel Hynek Mácha</dc:creator>
  </metadata>
  <manifest>
    <item id="nav" href="obsah.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="css" href="vzhled.css" media-type="text/css"/>
    <item id="k1" href="text/prvn%C3%AD.xhtml" media-type="application/xhtml+xml"/>
    <item id="k2" href="text/druhy.xhtml" media-type="application/xhtml+xml"/>
    <item id="o" href="obr/maj.png" media-type="image/png"/>
    <item id="ven" href="../../tajne.xhtml" media-type="application/xhtml+xml"/>
    <item id="net" href="https://example.cz/a.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine><itemref idref="ven"/><itemref idref="k1"/><itemref idref="net"/><itemref idref="k2"/></spine>
</package>'''
        .trim(),
  ),
  'OPS/obsah.xhtml': utf8.encode(
    stranka(
      '<nav epub:type="toc" xmlns:epub="http://www.idpf.org/2007/ops"><ol>'
      '<li><a href="text/prvn%C3%AD.xhtml">1. zpěv</a><ol><li><a href="text/prvn%C3%AD.xhtml#jezero">Jezero</a></li></ol></li>'
      '<li><a href="text/druhy.xhtml">2. zpěv</a></li></ol></nav>',
    ),
  ),
  'OPS/vzhled.css': utf8.encode(
    '@font-face { src: url(https://example.cz/pismo.woff) }\n/* p { display: none } */\n'
    '.vers, .basen { font-style: italic } p.stred { text-align: center } .pryc { display: none }',
  ),
  'OPS/text/první.xhtml': utf8.encode(
    prvniZpev ??
        stranka('''
<h1>1</h1>
<script>document.write("skript")</script>
<p>Byl pozdní večer –   první <b>máj</b> –<br/>
  večerní máj – byl lásky čas.<a id="odkaz"/><a href="druhy.xhtml#pozn">*</a></p>
<p class="vers" id="jezero">Jezero hladké v křovích stinných&nbsp;zvu\u00adčelo temně tajný bol,</p>
<img src="../obr/maj.png" alt="Jezero v noci"/><img src="https://example.cz/sledovani.gif"/>
${[for (var i = 1; i <= 40; i++) '<p>Verš číslo $i, který je dost dlouhý na to, aby se na telefonu zalomil na víc řádků.</p>'].join('\n')}
'''),
  ),
  'OPS/text/druhy.xhtml': utf8.encode(
    stranka('<h1>2</h1><p>Klesla hvězda s nebes výše.</p><p id="pozn">* Poznámka pod čarou.</p>'),
  ),
  'OPS/obr/maj.png': obrazek,
};

Uint8List zkusebniKniha() => zabal(souboryKnihy());
