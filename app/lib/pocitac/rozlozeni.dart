import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

const _odSirky = 900.0;

bool _pocitac(Size s) {
  final mobil = defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
  // Velký telefon naležato je taky široký, ale rozložení pro PC by se na něj nevešlo.
  return s.width >= _odSirky && (!mobil || s.height >= 600);
}

/// Jestli se má ukázat rozložení pro PC. Při změně velikosti okna se obrazovka překreslí.
bool jePocitac(BuildContext context) => _pocitac(MediaQuery.sizeOf(context));

/// Totéž mimo sestavování obrazovky.
bool jePocitacTed(BuildContext context) {
  final m = context.getInheritedWidgetOfExactType<MediaQuery>();
  return m != null && _pocitac(m.data.size);
}

/// Kolikrát je písmo větší než běžně, pro šířky odvozené od textu.
double zvetseni(BuildContext context) => MediaQuery.textScalerOf(context).scale(14) / 14;
