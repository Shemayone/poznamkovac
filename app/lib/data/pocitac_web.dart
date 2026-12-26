import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import 'pocitac.dart';

/// Nad oknem je právě přetahovaný soubor.
ValueListenable<bool> get tazeni => _pretahovani.tazeni;

/// Soubory puštěné do okna.
Stream<List<VybranySoubor>> get pretazene => _pretahovani.pustene.stream;

final _pretahovani = _Pretahovani();

class _Pretahovani {
  _Pretahovani() {
    void sleduj(String udalost, void Function(web.DragEvent) akce) => web.window.addEventListener(
      udalost,
      ((web.DragEvent e) {
        // Přetahování textu uvnitř stránky se nechává na prohlížeči.
        if (e.dataTransfer?.types.toDart.any((t) => t.toDart == 'Files') ?? false) akce(e);
      }).toJS,
      true.toJS,
    );
    // Bez preventDefault by prohlížeč puštěný soubor otevřel místo appky.
    sleduj('dragenter', (e) {
      e.preventDefault();
      _nad();
    });
    sleduj('dragover', (e) {
      e.preventDefault();
      _nad();
    });
    sleduj('drop', (e) {
      e.preventDefault();
      _konec?.cancel();
      tazeni.value = false;
      final f = e.dataTransfer!.files;
      final soubory = [for (var i = 0; i < f.length; i++) _soubor(f.item(i)!)];
      if (soubory.isNotEmpty) pustene.add(soubory);
    });
  }

  final tazeni = ValueNotifier(false);
  final pustene = StreamController<List<VybranySoubor>>.broadcast();
  Timer? _konec;

  /// `dragleave` chodí i při přechodu mezi prvky, konec se proto pozná podle toho, že přestal chodit `dragover`.
  void _nad() {
    tazeni.value = true;
    _konec?.cancel();
    _konec = Timer(const Duration(milliseconds: 600), () => tazeni.value = false);
  }

  static VybranySoubor _soubor(web.File f) => (
    nazev: f.name,
    velikost: f.size,
    cti: () async => (await f.arrayBuffer().toDart).toDart.asUint8List(),
  );
}

/// Prohlížeč má vlastní prohlížeč PDF. Když ne, místo náhledu by soubor stahoval.
bool get umiPdf => web.window.navigator.pdfViewerEnabled;

/// PDF ve vestavěném prohlížeči. Typ je pevně daný, takže se z obsahu nikdy nestane stránka se skripty.
Widget nahledPdf(Uint8List data) => _Pdf(data);

class _Pdf extends StatefulWidget {
  const _Pdf(this.data);
  final Uint8List data;

  @override
  State<_Pdf> createState() => _PdfState();
}

class _PdfState extends State<_Pdf> {
  late final _url = web.URL.createObjectURL(
    web.Blob([widget.data.toJS].toJS, web.BlobPropertyBag(type: 'application/pdf')),
  );
  web.HTMLIFrameElement? _ram;

  @override
  void initState() {
    super.initState();
    tazeni.addListener(_tazeni);
  }

  /// Rám by si jinak přetahovaný soubor vzal pro sebe.
  void _tazeni() => _ram?.style.pointerEvents = tazeni.value ? 'none' : 'auto';

  @override
  void dispose() {
    tazeni.removeListener(_tazeni);
    web.URL.revokeObjectURL(_url);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    tagName: 'iframe',
    onElementCreated: (prvek) {
      _ram = prvek as web.HTMLIFrameElement
        ..title = 'Náhled PDF'
        ..src = '$_url#toolbar=0&navpanes=0&view=FitH'
        ..style.border = '0'
        ..style.width = '100%'
        ..style.height = '100%';
    },
  );
}
