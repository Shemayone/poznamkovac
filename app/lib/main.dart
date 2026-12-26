import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'data/platforma.dart';
import 'data/sklad.dart';
import 'obrazovky/trasy.dart';
import 'obrazovky/uvod.dart';
import 'pocitac/zamereni.dart';
import 'prvky/vzhled.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    for (final p in ['Inter', 'Nunito', 'Literata']) {
      yield LicenseEntryWithLineBreaks([p], await rootBundle.loadString('assets/fonty/$p-OFL.txt'));
    }
    // Přibalené uvnitř flutter_zxing, který jejich licence sám neuvádí.
    for (final p in ['zxing-cpp', 'libzint']) {
      yield LicenseEntryWithLineBreaks([p], await rootBundle.loadString('assets/licence/$p.txt'));
    }
  });
  runApp(Aplikace(sklad: await Sklad.otevri(await otevriPlatformu())));
}

/// Zpřístupní [Sklad] obrazovkám a překreslí je při každé změně.
class SkladScope extends InheritedNotifier<Sklad> {
  const SkladScope({super.key, required Sklad sklad, required super.child}) : super(notifier: sklad);

  static Sklad of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SkladScope>()!.notifier!;

  /// Bez překreslování, pro použití v obsluze klepnutí.
  static Sklad cti(BuildContext context) => context.getInheritedWidgetOfExactType<SkladScope>()!.notifier!;
}

class Aplikace extends StatefulWidget {
  const Aplikace({super.key, required this.sklad});
  final Sklad sklad;

  @override
  State<Aplikace> createState() => _AplikaceState();
}

class _AplikaceState extends State<Aplikace> {
  late final AppLifecycleListener _navrat;

  @override
  void initState() {
    super.initState();
    _navrat = AppLifecycleListener(onResume: widget.sklad.synchronizuj);
    widget.sklad.synchronizuj();
  }

  @override
  void dispose() {
    _navrat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SkladScope(
    sklad: widget.sklad,
    child: MaterialApp(
      title: 'Poznámkovač',
      debugShowCheckedModeBanner: false,
      theme: motiv(),
      locale: const Locale('cs'),
      supportedLocales: const [Locale('cs')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (_, child) => Zamereni(child: child!),
      onGenerateInitialRoutes: Adresy.prvni,
      onGenerateRoute: (s) => Trasa<void>(Adresy.obrazovka(s.name) ?? const UvodObrazovka()),
    ),
  );
}
