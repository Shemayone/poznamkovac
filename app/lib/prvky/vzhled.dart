import 'package:material_ui/material_ui.dart';

import '../data/zaznam.dart';

abstract final class Barvy {
  static const text = Color(0xFF1E1033);
  static const tlumeny = Color(0xFF5B4B70);
  static const tmava = Color(0xFF4C1D95);
  static const fialova = Color(0xFF6D28D9);
  static const svetla = Color(0xFFF5F3FF);
  static const okraj = Color(0xFFDDD6FE);
  static const ruzova = Color(0xFFDB2777);
  static const tyrkys = Color(0xFF2DD4BF);
  static const zelena = Color(0xFF0F766E);
  static const svetleZelena = Color(0xFFF0FDFA);
  static const chyba = Color(0xFF9D174D);
}

typedef BarvaTypu = ({String nazev, Color plocha, Color text, Color okraj});

const barvyTypu = <String, BarvaTypu>{
  'fialova': (nazev: 'Fialová', plocha: Color(0xFFEDE9FE), text: Color(0xFF5B21B6), okraj: Color(0xFFDDD6FE)),
  'ruzova': (nazev: 'Růžová', plocha: Color(0xFFFCE7F3), text: Color(0xFF9D174D), okraj: Color(0xFFFBCFE8)),
  'tyrkysova': (nazev: 'Tyrkysová', plocha: Color(0xFFCCFBF1), text: Color(0xFF115E59), okraj: Color(0xFF99F6E4)),
  'fuchsie': (nazev: 'Fuchsiová', plocha: Color(0xFFFAE8FF), text: Color(0xFF86198F), okraj: Color(0xFFF5D0FE)),
  'modra': (nazev: 'Modrá', plocha: Color(0xFFDBEAFE), text: Color(0xFF1E40AF), okraj: Color(0xFFBFDBFE)),
  'oranzova': (nazev: 'Oranžová', plocha: Color(0xFFFFEDD5), text: Color(0xFF9A3412), okraj: Color(0xFFFED7AA)),
};

BarvaTypu barvaTypu(Typ? typ) => barvyTypu[typ?.barva] ?? barvyTypu['fialova']!;

const nadpis = TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w800, color: Barvy.fialova, fontSize: 17);
const drobny = TextStyle(fontSize: 13, color: Barvy.tlumeny, height: 1.4);

ThemeData motiv() {
  final barvy = ColorScheme.fromSeed(
    seedColor: Barvy.fialova,
    primary: Barvy.fialova,
    onPrimary: Colors.white,
    secondary: Barvy.ruzova,
    onSecondary: Colors.white,
    surface: Colors.white,
    onSurface: Barvy.text,
    error: Barvy.chyba,
  );
  OutlineInputBorder okraj(Color c) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: c, width: 2));
  final tvar = RoundedRectangleBorder(borderRadius: BorderRadius.circular(18));
  const pismo = TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700, fontSize: 15);
  return ThemeData(
    colorScheme: barvy,
    fontFamily: 'Inter',
    // Na počítači by se tlačítka jinak zmenšila pod 44 px.
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    scaffoldBackgroundColor: Colors.white,
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: Colors.white,
      hintStyle: const TextStyle(color: Color(0xFF6B5C80)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: okraj(Barvy.okraj),
      enabledBorder: okraj(Barvy.okraj),
      focusedBorder: okraj(Barvy.fialova),
      errorBorder: okraj(Barvy.chyba),
      focusedErrorBorder: okraj(Barvy.chyba),
      errorMaxLines: 3,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Barvy.ruzova,
        foregroundColor: Colors.white,
        minimumSize: const Size(64, 52),
        shape: tvar,
        textStyle: pismo,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Barvy.zelena,
        minimumSize: const Size(64, 52),
        side: const BorderSide(color: Color(0xFF99F6E4), width: 2),
        shape: tvar,
        textStyle: pismo,
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(textStyle: pismo, minimumSize: const Size(48, 48))),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      constraints: BoxConstraints(maxWidth: 640),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: Barvy.text),
  );
}

void hlaska(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text), width: MediaQuery.widthOf(context) >= 900 ? 480 : null));

/// Zeptá se před mazáním. Vrátí true, jen když to uživatel potvrdí.
Future<bool> potvrdSmazani(BuildContext context, String nadpis, String text) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(nadpis),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Nechat')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Barvy.chyba),
            child: const Text('Smazat'),
          ),
        ],
      ),
    ) ??
    false;

String sklonuj(int n, String jeden, String dva, String pet) => '$n ${n == 1 ? jeden : n >= 2 && n <= 4 ? dva : pet}';
String pocetZdroju(int n) => sklonuj(n, 'zdroj', 'zdroje', 'zdrojů');
String pocetFotek(int n) => sklonuj(n, 'fotka', 'fotky', 'fotek');

String velikost(int b) => b < 1000000
    ? '${(b / 1000).ceil()} kB'
    : '${(b / 1000000).toStringAsFixed(1).replaceFirst('.', ',')} MB';

String kdy(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms), ted = DateTime.now();
  final dny = DateTime(ted.year, ted.month, ted.day).difference(DateTime(d.year, d.month, d.day)).inHours / 24;
  final cas = '${d.hour}:${d.minute.toString().padLeft(2, '0')}';
  if (dny <= 0) return 'dnes $cas';
  if (dny < 1.5) return 'včera';
  return '${d.day}. ${d.month}.${d.year == ted.year ? '' : ' ${d.year}'}';
}
