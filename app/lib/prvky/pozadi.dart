import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../data/sklad.dart';
import '../main.dart';
import 'vzhled.dart';

/// Fialové pozadí s fotkami, které se pomalu prolínají a posouvají.
/// Dokud si uživatel žádné nevybere, jsou na něm nakreslené kočky.
class Pozadi extends StatefulWidget {
  const Pozadi({super.key, required this.child, this.zavoj = 0.58});
  final Widget child;

  /// Jak silně se fotka překryje fialovou, aby na ní byl čitelný text.
  final double zavoj;

  @override
  State<Pozadi> createState() => _PozadiState();
}

class _PozadiState extends State<Pozadi> with SingleTickerProviderStateMixin {
  static const _naFotku = 8;
  late final _cas = AnimationController(vsync: this);

  /// Společné pro všechny obrazovky, aby se fotky při přechodu neblikaly načítáním.
  static final _nactene = <String, Uint8List>{};
  var _otisky = const <String>[];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final sklad = SkladScope.of(context);
    final otisky = sklad.fotkyPozadi;
    if (otisky.join() != _otisky.join()) {
      _otisky = otisky;
      _nacti(sklad, otisky);
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _cas.stop();
    } else {
      _spust();
    }
  }

  void _spust() {
    final doba = Duration(seconds: _naFotku * max(3, _nactene.length));
    if (_cas.isAnimating && _cas.duration == doba) return;
    // Začíná se podle hodin, takže pozadí na další obrazovce plynule naváže.
    _cas
      ..duration = doba
      ..value = DateTime.now().millisecondsSinceEpoch % doba.inMilliseconds / doba.inMilliseconds
      ..repeat();
  }

  Future<void> _nacti(Sklad sklad, List<String> otisky) async {
    for (final o in otisky) {
      if (_nactene.containsKey(o)) continue;
      try {
        final data = await sklad.ctiSoubor(o);
        if (!mounted) return;
        setState(() => _nactene[o] = data);
      } on Exception {
        // Fotka ještě není stažená, zkusí se při příštím otevření.
        continue;
      }
    }
    if (!mounted) return;
    setState(() => _nactene.removeWhere((o, _) => !_otisky.contains(o)));
    if (!MediaQuery.disableAnimationsOf(context)) _spust();
  }

  @override
  void dispose() {
    _cas.dispose();
    super.dispose();
  }

  double _viditelnost(int i, int pocet, double t) {
    if (pocet == 1) return 1;
    // Vzdálenost od středu úseku téhle fotky, v násobcích délky úseku.
    var d = (t * pocet - i - 0.5).abs();
    d = min(d, pocet - d);
    return ((0.65 - d) / 0.3).clamp(0, 1);
  }

  @override
  Widget build(BuildContext context) {
    final fotky = [for (final o in _otisky) ?_nactene[o]];
    final sirka = (MediaQuery.widthOf(context) * MediaQuery.devicePixelRatioOf(context)).round().clamp(400, 1600);
    return ColoredBox(
      color: Barvy.tmava,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            child: ClipRect(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _cas,
                  builder: (context, _) {
                    final t = _cas.value;
                    if (fotky.isEmpty) return CustomPaint(painter: _Kocky(t));
                    final vlna = sin(t * 2 * pi);
                    return Transform.translate(
                      offset: Offset(vlna * 8, cos(t * 2 * pi) * 6),
                      child: Transform.scale(
                        scale: 1.1 + vlna * 0.04,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            for (final (i, f) in fotky.indexed)
                              Opacity(
                                opacity: _viditelnost(i, fotky.length, t),
                                child: Image.memory(f, fit: BoxFit.cover, cacheWidth: sirka, gaplessPlayback: true),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          if (fotky.isNotEmpty) ColoredBox(color: const Color(0xFF2E1065).withValues(alpha: widget.zavoj)),
          widget.child,
        ],
      ),
    );
  }
}

/// Kočky zezadu, s ocasem nahoru, který se pomalu pohupuje.
class _Kocky extends CustomPainter {
  _Kocky(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final v = size.height;
    _kocka(canvas, Offset(size.width * 0.70, v * 1.02), min(v * 0.55, 420), const Color(0xFF5B21B6), 0);
    _kocka(canvas, Offset(size.width * 0.22, v * 1.04), min(v * 0.36, 280), const Color(0xFF7C3AED), 0.4);
  }

  void _kocka(Canvas canvas, Offset pata, double h, Color barva, double posun) {
    final kyv = sin((t + posun) * 2 * pi) * h * 0.05;
    final p = Paint()..color = barva;
    canvas
      ..save()
      ..translate(pata.dx, pata.dy)
      ..drawOval(Rect.fromCenter(center: Offset(0, -h * 0.26), width: h * 0.5, height: h * 0.56), p)
      ..drawOval(Rect.fromCenter(center: Offset(0, -h * 0.6), width: h * 0.32, height: h * 0.28), p);
    for (final s in [-1.0, 1.0]) {
      canvas.drawPath(
        Path()
          ..moveTo(s * h * 0.155, -h * 0.63)
          ..lineTo(s * h * 0.13, -h * 0.82)
          ..lineTo(s * h * 0.03, -h * 0.72)
          ..close(),
        p,
      );
    }
    canvas
      ..drawPath(
        Path()
          ..moveTo(h * 0.16, -h * 0.08)
          ..cubicTo(h * 0.52, -h * 0.02, h * 0.30 + kyv, -h * 0.44, h * 0.44 + kyv, -h * 0.62),
        Paint()
          ..color = barva
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = h * 0.07,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Kocky old) => old.t != t;
}

/// Kočičí hlavička z loga.
class KociciHlava extends StatelessWidget {
  const KociciHlava({super.key, this.velikost = 24, this.barva = Colors.white, this.vypln});
  final double velikost;
  final Color barva;
  final Color? vypln;

  @override
  Widget build(BuildContext context) =>
      ExcludeSemantics(child: CustomPaint(size: Size.square(velikost), painter: _Hlava(barva, vypln)));
}

class _Hlava extends CustomPainter {
  _Hlava(this.barva, this.vypln);
  final Color barva;
  final Color? vypln;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = barva
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final obrys = Path()
      ..moveTo(4, 3.5)
      ..lineTo(9.5, 7)
      ..lineTo(14.5, 7)
      ..lineTo(20, 3.5)
      ..lineTo(20, 13)
      ..arcToPoint(const Offset(4, 13), radius: const Radius.elliptical(8, 7.5))
      ..close();
    canvas.scale(size.width / 24);
    if (vypln case final v?) canvas.drawPath(obrys, Paint()..color = v);
    canvas
      ..drawPath(obrys, p)
      ..drawPath(
        Path()
          ..moveTo(11, 16)
          ..lineTo(12, 16.6)
          ..lineTo(13, 16),
        p,
      );
    for (final x in [9.0, 15.0]) {
      canvas.drawCircle(Offset(x, 12.5), 1.2, Paint()..color = barva);
    }
  }

  @override
  bool shouldRepaint(_Hlava old) => old.barva != barva || old.vypln != vypln;
}
