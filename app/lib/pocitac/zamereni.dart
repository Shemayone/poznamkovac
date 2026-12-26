import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../prvky/vzhled.dart';

/// Kolem prvku zaměřeného klávesnicí nakreslí rámeček. Při ovládání myší nebo prstem se neukazuje.
/// Taky pouští klávesu Escape z textových polí, která si ji jinak nechávají pro sebe.
class Zamereni extends StatefulWidget {
  const Zamereni({super.key, required this.child});
  final Widget child;

  @override
  State<Zamereni> createState() => _ZamereniState();
}

class _ZamereniState extends State<Zamereni> {
  static final _posun = {
    LogicalKeyboardKey.tab,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
  };

  final _kde = ValueNotifier<Rect?>(null);
  var _klavesnice = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_klavesa);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_ukazatel);
    WidgetsBinding.instance.addPostFrameCallback(_poSnimku);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_klavesa);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_ukazatel);
    _kde.dispose();
    super.dispose();
  }

  bool _klavesa(KeyEvent e) {
    if (e is KeyDownEvent && _posun.contains(e.logicalKey)) _klavesnice = true;
    if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) _escape();
    return false;
  }

  void _escape() {
    final c = FocusManager.instance.primaryFocus?.context;
    final pole = c?.findAncestorStateOfType<EditableTextState>();
    // Rozepsané písmeno s háčkem ruší Escape sám.
    if (c == null || pole == null || pole.textEditingValue.composing.isValid) return;
    final trasa = ModalRoute.of(c);
    // Až po zpracování klávesy: když okno mezitím zavřel někdo jiný, podruhé už se nezavírá.
    Timer.run(() {
      if (trasa != null && trasa.isCurrent && trasa.barrierDismissible) trasa.navigator?.maybePop();
    });
  }

  void _ukazatel(PointerEvent e) {
    if (e is! PointerDownEvent) return;
    _klavesnice = false;
    _kde.value = null;
  }

  /// Prvek se může pohnout rolováním nebo změnou okna, poloha se proto hlídá po každém snímku.
  void _poSnimku(Duration _) {
    if (!mounted) return;
    _kde.value = _klavesnice ? _zamereny() : null;
    WidgetsBinding.instance.addPostFrameCallback(_poSnimku);
  }

  Rect? _zamereny() {
    final f = FocusManager.instance.primaryFocus;
    final c = f?.context;
    if (f == null || f is FocusScopeNode || c == null || !c.mounted) return null;
    // Textové pole má vlastní zvýrazněný okraj.
    if (c.widget is EditableText || c.findAncestorWidgetOfExactType<EditableText>() != null) return null;
    final box = c.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return f.rect;
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.child,
      IgnorePointer(child: CustomPaint(painter: _Ramecek(_kde))),
    ],
  );
}

class _Ramecek extends CustomPainter {
  _Ramecek(this.kde) : super(repaint: kde);
  final ValueNotifier<Rect?> kde;

  @override
  void paint(Canvas canvas, Size size) {
    final r = kde.value;
    if (r == null) return;
    final tvar = RRect.fromRectAndRadius(r.inflate(2), const Radius.circular(12));
    // Bílá pod tmavou, aby byl rámeček vidět na bílé kartě i na fialovém pozadí.
    for (final (sirka, barva) in [(6.0, Colors.white), (3.0, Barvy.tmava)]) {
      canvas.drawRRect(
        tvar,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = sirka
          ..color = barva,
      );
    }
  }

  @override
  bool shouldRepaint(_Ramecek old) => old.kde != kde;
}
