import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:qr/qr.dart';

/// QR generado en la app con un icono en el centro (por defecto el dragón).
///
/// Mismo algoritmo que el generador "qr AUTOMATICO" (index.html):
/// - corrección de errores máxima (H) para soportar el logo;
/// - se recortan los márgenes transparentes del icono;
/// - el icono ocupa [iconFraction] del lado total (QR + margen de 4 módulos);
/// - se ocultan solo los módulos que tocan la SILUETA del icono (con una
///   separación de 0.35 módulos), no un cuadrado completo.
class BrandedQr extends StatefulWidget {
  final String data;
  final double size;
  final String iconAsset;
  final double iconFraction;
  final Color foreground;
  final Color background;

  const BrandedQr({
    super.key,
    required this.data,
    required this.size,
    this.iconAsset = 'assets/images/dragon.png',
    this.iconFraction = 0.30,
    this.foreground = Colors.black,
    this.background = Colors.white,
  });

  @override
  State<BrandedQr> createState() => _BrandedQrState();
}

/// Margen blanco alrededor del QR, en módulos.
const int _quiet = 4;

/// Separación entre el logo y los módulos, en módulos.
const double _pad = 0.35;

/// Icono decodificado y recortado (se cachea por asset).
class _TrimmedIcon {
  final ui.Image image;
  final Rect src; // zona no transparente dentro de la imagen
  final Uint8List rgba; // píxeles RGBA de la imagen completa
  final int width;

  const _TrimmedIcon(this.image, this.src, this.rgba, this.width);
}

final Map<String, Future<_TrimmedIcon>> _iconCache = {};

Future<_TrimmedIcon> _loadIcon(String asset) =>
    _iconCache.putIfAbsent(asset, () async {
      final bytes = await rootBundle.load(asset);
      final codec =
          await ui.instantiateImageCodec(bytes.buffer.asUint8List());
      final image = (await codec.getNextFrame()).image;
      final data =
          (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!
              .buffer
              .asUint8List();
      final w = image.width, h = image.height;
      var minX = w, minY = h, maxX = -1, maxY = -1;
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          if (data[(y * w + x) * 4 + 3] > 10) {
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
          }
        }
      }
      final src = maxX < 0
          ? Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble())
          : Rect.fromLTRB(minX.toDouble(), minY.toDouble(),
              maxX + 1.0, maxY + 1.0);
      return _TrimmedIcon(image, src, data, w);
    });

/// Matriz del QR + módulos ocultos por el icono, en coordenadas de módulo.
class _QrLayout {
  final QrImage qr;
  final int n;
  final Uint8List hidden;
  final Rect iconBox; // en módulos, contando el margen

  const _QrLayout(this.qr, this.n, this.hidden, this.iconBox);

  factory _QrLayout.build(String data, _TrimmedIcon icon, double fraction) {
    final qr = QrImage(QrCode.fromData(
        data: data, errorCorrectLevel: QrErrorCorrectLevel.H));
    final n = qr.moduleCount;
    final total = (n + _quiet * 2).toDouble();

    final size = total * fraction;
    final sw = icon.src.width, sh = icon.src.height;
    final k = (size / sw) < (size / sh) ? size / sw : size / sh;
    final bw = sw * k, bh = sh * k;
    final box = Rect.fromLTWH((total - bw) / 2, (total - bh) / 2, bw, bh);

    final hidden = Uint8List(n * n);
    final x0 = icon.src.left.toInt(), y0 = icon.src.top.toInt();
    for (var y = 0; y < sh; y++) {
      for (var x = 0; x < sw; x++) {
        final a = icon.rgba[((y0 + y) * icon.width + (x0 + x)) * 4 + 3];
        if (a < 40) continue;
        final px = box.left + (x + 0.5) * k - _quiet;
        final py = box.top + (y + 0.5) * k - _quiet;
        final c1 = (px - _pad).floor().clamp(0, n - 1);
        final c2 = (px + _pad).floor().clamp(0, n - 1);
        final r1 = (py - _pad).floor().clamp(0, n - 1);
        final r2 = (py + _pad).floor().clamp(0, n - 1);
        for (var r = r1; r <= r2; r++) {
          for (var c = c1; c <= c2; c++) {
            hidden[r * n + c] = 1;
          }
        }
      }
    }
    return _QrLayout(qr, n, hidden, box);
  }
}

class _BrandedQrState extends State<BrandedQr> {
  _TrimmedIcon? _icon;
  _QrLayout? _layout;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant BrandedQr old) {
    super.didUpdateWidget(old);
    if (old.data != widget.data ||
        old.iconAsset != widget.iconAsset ||
        old.iconFraction != widget.iconFraction) {
      _load();
    }
  }

  Future<void> _load() async {
    final icon = await _loadIcon(widget.iconAsset);
    if (!mounted) return;
    setState(() {
      _icon = icon;
      _layout = _QrLayout.build(widget.data, icon, widget.iconFraction);
    });
  }

  @override
  Widget build(BuildContext context) {
    final icon = _icon, layout = _layout;
    return SizedBox.square(
      dimension: widget.size,
      child: icon == null || layout == null
          ? ColoredBox(color: widget.background)
          : CustomPaint(
              painter: _BrandedQrPainter(
                layout: layout,
                icon: icon,
                foreground: widget.foreground,
                background: widget.background,
              ),
            ),
    );
  }
}

class _BrandedQrPainter extends CustomPainter {
  final _QrLayout layout;
  final _TrimmedIcon icon;
  final Color foreground;
  final Color background;

  const _BrandedQrPainter({
    required this.layout,
    required this.icon,
    required this.foreground,
    required this.background,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final n = layout.n;
    final cell = size.width / (n + _quiet * 2);
    final off = _quiet * cell;

    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    final p = Paint()
      ..color = foreground
      ..isAntiAlias = false;
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (!layout.qr.isDark(r, c) || layout.hidden[r * n + c] == 1) {
          continue;
        }
        // +0.5 evita líneas finas entre módulos por el antialiasing.
        canvas.drawRect(
            Rect.fromLTWH(off + c * cell, off + r * cell, cell + 0.5,
                cell + 0.5),
            p);
      }
    }

    final b = layout.iconBox;
    canvas.drawImageRect(
      icon.image,
      icon.src,
      Rect.fromLTWH(b.left * cell, b.top * cell, b.width * cell,
          b.height * cell),
      Paint()..filterQuality = FilterQuality.high,
    );
  }

  @override
  bool shouldRepaint(covariant _BrandedQrPainter old) =>
      old.layout != layout ||
      old.icon != icon ||
      old.foreground != foreground ||
      old.background != background;
}
