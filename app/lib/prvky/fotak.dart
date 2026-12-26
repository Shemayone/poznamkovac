import 'dart:math';

import 'package:flutter_zxing/scanner.dart' as zxing;
import 'package:material_ui/material_ui.dart';

enum ChybaFotaku { povoleni, zadny, obsazeny, nepodporuje, jina }

/// Foťák, který čte čárové kódy. Obrazovka zná jen tohle rozhraní, takže se dá testovat bez něj.
abstract interface class Fotak implements Listenable {
  bool get bezi;
  ChybaFotaku? get chyba;

  /// Jestli svítí světlo, null když ho foťák nemá.
  bool? get svetlo;

  /// Kódy nalezené v jednom snímku. Stejný kód přijde znovu, až když chvíli není vidět.
  Stream<List<String>> get kody;

  /// Živý obraz. Foťák se zapne, když se obraz objeví, a vypne, když zmizí nebo jde appka na pozadí.
  Widget obraz();

  Future<void> prepniSvetlo();
  Future<void> zkusZnovu();
  void dispose();
}

/// Čte kódy knihovnou zxing-cpp přibalenou v appce. Snímky zůstávají v paměti a nikam neodcházejí.
class ZxingFotak extends ChangeNotifier implements Fotak {
  ZxingFotak() {
    _fotak.addListener(notifyListeners);
  }

  final _fotak = zxing.ScannerController(
    // Kromě ISBN i ostatní běžné kódy, aby šlo říct, že uživatel míří na špatný.
    formats: {
      zxing.BarcodeFormat.ean13,
      zxing.BarcodeFormat.ean8,
      zxing.BarcodeFormat.upcA,
      zxing.BarcodeFormat.upcE,
      zxing.BarcodeFormat.code128,
      zxing.BarcodeFormat.code39,
    },
    // Vedle ISBN bývá i nálepka knihovny nebo obchodu.
    maxBarcodes: 4,
    // Čte se celý viditelný obraz, rámeček jen radí, kam mířit. Kód, který přečnívá, se tak přečte taky.
    scanWindow: const zxing.ScanWindow.full(),
  );

  @override
  bool get bezi => _fotak.value.isScanning;

  @override
  ChybaFotaku? get chyba => switch (_fotak.value.error) {
    null => null,
    zxing.CameraPermissionException() => ChybaFotaku.povoleni,
    zxing.CameraNotFoundException() => ChybaFotaku.zadny,
    zxing.CameraInUseException() => ChybaFotaku.obsazeny,
    zxing.CameraUnsupportedException() => ChybaFotaku.nepodporuje,
    zxing.CameraFailureException() => ChybaFotaku.jina,
  };

  @override
  bool? get svetlo => switch (_fotak.value.torch) {
    zxing.TorchState.unavailable => null,
    zxing.TorchState.off => false,
    zxing.TorchState.on => true,
  };

  @override
  Stream<List<String>> get kody => _fotak.barcodes.map((z) => [for (final k in z.barcodes) k.text]);

  @override
  Widget obraz() => zxing.BarcodeScanner(
    controller: _fotak,
    theme: const zxing.ScannerTheme(blur: false, scrimBlur: false),
    overlayBuilder: (_, _) => const CustomPaint(painter: _Ramecek()),
    placeholderBuilder: (_) => const SizedBox.expand(),
    errorBuilder: (_, _) => const SizedBox.expand(),
  );

  @override
  Future<void> prepniSvetlo() => _fotak.toggleTorch();

  @override
  Future<void> zkusZnovu() => _fotak.start();

  @override
  void dispose() {
    _fotak
      ..removeListener(notifyListeners)
      ..dispose();
    super.dispose();
  }
}

/// Ztmaví okolí a rohy vyznačí, kam kód patří.
class _Ramecek extends CustomPainter {
  const _Ramecek();

  @override
  void paint(Canvas canvas, Size size) {
    final sirka = min(size.width * 0.86, size.height * 1.2);
    final okno = Rect.fromCenter(center: size.center(Offset.zero), width: sirka, height: sirka / 1.5);
    final ram = RRect.fromRectAndRadius(okno, const Radius.circular(24));
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRRect(ram),
      Paint()..color = const Color(0x8C2E1065),
    );
    final delka = okno.shortestSide * 0.3;
    for (final roh in [okno.topLeft, okno.topRight, okno.bottomLeft, okno.bottomRight]) {
      canvas
        ..save()
        ..clipRect(Rect.fromCenter(center: roh, width: delka * 2, height: delka * 2))
        ..drawRRect(
          ram,
          Paint()
            ..color = const Color(0xFF2DD4BF)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5,
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_Ramecek old) => false;
}
