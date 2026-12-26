import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../pocitac/nahled.dart';
import '../pocitac/okno.dart';
import '../pocitac/rozlozeni.dart';
import '../prvky/vzhled.dart';
import 'blok.dart';
import 'nastaveni.dart';
import 'pridat.dart';
import 'typ.dart';
import 'typy.dart';
import 'uvod.dart';
import 'zdroj.dart';

/// Adresy obrazovek ve webové verzi. Kde adresa není, zůstává v prohlížeči ta předchozí.
abstract final class Adresy {
  static const uvod = '/';
  static String blok(String id) => '/blok/${Uri.encodeComponent(id)}';
  static String typ(String id) => '/typ/${Uri.encodeComponent(id)}';

  static String? obrazovky(Widget o) => switch (o) {
    UvodObrazovka() => uvod,
    BlokObrazovka(:final id) => blok(id),
    TypObrazovka(:final id) => typ(id),
    _ => null,
  };

  /// Obrazovka pro adresu z prohlížeče, u neznámé adresy null.
  static Widget? obrazovka(String? adresa) {
    final List<String> casti;
    try {
      casti = Uri.parse(adresa ?? '').pathSegments.where((c) => c.isNotEmpty).toList();
    } on FormatException {
      return null;
    }
    return switch (casti) {
      ['blok', final id] => BlokObrazovka(id),
      ['typ', final id] => TypObrazovka(id),
      _ => null,
    };
  }

  /// Úvod je vždy vespod, aby se z bloku otevřeného ze záložky dalo jít zpátky.
  static List<Route<void>> prvni(String adresa) => [
    Trasa<void>(const UvodObrazovka()),
    if (obrazovka(adresa) case final o?) Trasa<void>(o),
  ];
}

Future<T?> otevri<T>(BuildContext context, Widget obrazovka) => Navigator.push<T>(context, trasa(context, obrazovka));

Route<T> trasa<T>(BuildContext context, Widget obrazovka) => switch (obrazovka) {
  PridatObrazovka() ||
  UpravaBloku() ||
  UpravaZdroje() ||
  ZdrojObrazovka() ||
  NastaveniObrazovka() ||
  TypyObrazovka() ||
  UpravaTypu() => TrasaOkna<T>(obrazovka, pres: jePocitac(context)),
  ProhlizecFotek() || ProhlizecPdf() => Trasa<T>(obrazovka, escape: true),
  _ => Trasa<T>(obrazovka),
};

/// Celá obrazovka. V rozložení pro PC se stránky mění hned, bez přejezdu.
class Trasa<T> extends MaterialPageRoute<T> {
  /// S [escape] jde obrazovka zavřít klávesou Escape.
  Trasa(Widget obrazovka, {bool escape = false})
    : super(
        barrierDismissible: escape,
        builder: (_) => obrazovka,
        settings: RouteSettings(name: Adresy.obrazovky(obrazovka)),
      );

  Duration _doba(Duration telefon) =>
      navigator != null && jePocitacTed(navigator!.context) ? Duration.zero : telefon;

  @override
  Duration get transitionDuration => _doba(super.transitionDuration);

  @override
  Duration get reverseTransitionDuration => _doba(super.reverseTransitionDuration);
}

/// Formuláře a podrobnosti: na telefonu celá obrazovka, na PC okno nad stránkou.
class TrasaOkna<T> extends PageRoute<T> with MaterialRouteTransitionMixin<T> {
  /// [pres] nechá pod oknem vidět stránku, ze které se otevřelo.
  TrasaOkna(this.obrazovka, {required this.pres}) : super(fullscreenDialog: pres);

  final Widget obrazovka;
  final bool pres;

  @override
  Widget buildContent(BuildContext context) => Okno(child: obrazovka);

  @override
  bool get maintainState => true;

  @override
  bool get opaque => !pres;

  @override
  Color? get barrierColor => pres ? const Color(0x992E1065) : null;

  @override
  String? get barrierLabel => pres ? 'Zavřít' : null;

  /// Klávesa Escape a klepnutí vedle okna. Na rozepsané upozorní [Okno].
  @override
  bool get barrierDismissible => navigator != null && jePocitacTed(navigator!.context);

  @override
  Duration get transitionDuration => pres ? const Duration(milliseconds: 120) : super.transitionDuration;

  @override
  Duration get reverseTransitionDuration => pres ? transitionDuration : super.reverseTransitionDuration;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => pres
      ? FadeTransition(opacity: animation, child: child)
      : super.buildTransitions(context, animation, secondaryAnimation, child);
}

/// Název v záhlaví karty prohlížeče a v záložkách.
class NazevStranky extends StatelessWidget {
  const NazevStranky(this.nazev, {super.key, required this.child});
  final String? nazev;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (kIsWeb && (ModalRoute.isCurrentOf(context) ?? true)) {
      SystemChrome.setApplicationSwitcherDescription(
        ApplicationSwitcherDescription(
          label: nazev == null ? 'Poznámkovač' : '$nazev – Poznámkovač',
          primaryColor: Barvy.tmava.toARGB32(),
        ),
      );
    }
    return child;
  }
}
