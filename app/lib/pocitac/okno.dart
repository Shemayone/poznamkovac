import 'package:material_ui/material_ui.dart';

import '../prvky/pozadi.dart';
import 'rozlozeni.dart';

/// Obal formulářů. Na telefonu nedělá nic, na PC z obrazovky udělá okno uprostřed.
/// Strom prvků je v obou případech stejný, takže změna šířky nesmaže rozepsaný text.
class Okno extends StatefulWidget {
  const Okno({super.key, required this.child});
  final Widget child;

  static OknoState? kolem(BuildContext context) => context.findAncestorStateOfType<OknoState>();

  @override
  State<Okno> createState() => OknoState();
}

class OknoState extends State<Okno> {
  final _formulare = <bool Function()>{};
  var _ptaSe = false;

  /// Formulář řekne, jestli je v něm něco rozepsaného.
  void prihlas(bool Function() rozepsano) => _formulare.add(rozepsano);
  void odhlas(bool Function() rozepsano) => _formulare.remove(rozepsano);

  Future<void> _zavri() async {
    if (_ptaSe) return;
    if (_formulare.any((f) => f())) {
      _ptaSe = true;
      final ano = await _zeptejSe();
      _ptaSe = false;
      if (!ano) return;
    }
    if (mounted) Navigator.pop(context);
  }

  Future<bool> _zeptejSe() async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Zahodit rozepsané?'),
          content: const Text('Co je tu vyplněné, ještě není uložené.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Zahodit')),
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Pokračovat'),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final pc = jePocitac(context);
    return PopScope(
      canPop: !pc,
      onPopInvokedWithResult: (zavreno, _) {
        if (!zavreno) _zavri();
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Obrazovka otevřená na úzkém okně zakrývá stránku pod sebou, po roztažení by tu byla černá.
          if (pc && (ModalRoute.of(context)?.opaque ?? false)) const Pozadi(child: SizedBox.expand()),
          Padding(
            key: const ValueKey('okno'),
            padding: EdgeInsets.symmetric(vertical: pc ? 32 : 0),
            child: Align(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: pc ? 720 : double.infinity),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(pc ? 28 : 0),
                  clipBehavior: pc ? Clip.antiAlias : Clip.none,
                  child: widget.child,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Formulář, který oknu řekne, že je v něm něco rozepsaného.
mixin Rozepsane<T extends StatefulWidget> on State<T> {
  OknoState? _okno;

  bool rozepsano();

  @override
  void initState() {
    super.initState();
    _okno = Okno.kolem(context)?..prihlas(rozepsano);
  }

  @override
  void dispose() {
    _okno?.odhlas(rozepsano);
    super.dispose();
  }
}
