import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'pocitac.dart';

/// Přetahování souborů a náhled PDF umí jen webová verze, tady zůstávají vypnuté.
final ValueListenable<bool> tazeni = ValueNotifier(false);
const pretazene = Stream<List<VybranySoubor>>.empty();
const umiPdf = false;

Widget nahledPdf(Uint8List data) => const SizedBox.shrink();
