import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'print_service.dart';

/// Renders a structured receipt to an ESC/POS raster image so the printout
/// uses a clean, normal (proportional) font instead of the printer's built-in
/// "typewriter" bitmap font.
///
/// Standard 80mm thermal printer = 576 printable dots wide @ 203 DPI.
/// For 58mm printers use 384.

/// A single cell inside a row (used for tabular data like Item/Qty/Price).
class RCell {
  final String text;
  final double widthFrac; // fraction of the total width (0..1)
  final TextAlign align;
  final bool? bold; // null = inherit the row's bold setting
  const RCell(this.text, this.widthFrac, [this.align = TextAlign.left, this.bold]);
}

/// A line on the receipt. Either a single full-width text (cells == null)
/// or a row of cells.
class RLine {
  final String? text;
  final List<RCell>? cells;
  final double fontSize;
  final bool bold;
  final TextAlign align;
  final double topPad;
  final double botPad;
  final bool separator;   // draw a dashed line
  final bool doubleSep;   // draw a double solid line
  final bool solid;       // draw a single solid line

  const RLine.text(
    this.text, {
    this.fontSize = 24,
    this.bold = false,
    this.align = TextAlign.left,
    this.topPad = 0,
    this.botPad = 2,
  })  : cells = null,
        separator = false,
        doubleSep = false,
        solid = false;

  const RLine.row(
    this.cells, {
    this.fontSize = 24,
    this.bold = false,
    this.topPad = 0,
    this.botPad = 2,
  })  : text = null,
        align = TextAlign.left,
        separator = false,
        doubleSep = false,
        solid = false;

  const RLine.sep({this.botPad = 4})
      : text = null,
        cells = null,
        fontSize = 18,
        bold = false,
        align = TextAlign.left,
        topPad = 2,
        separator = true,
        doubleSep = false,
        solid = false;

  const RLine.dsep({this.botPad = 4})
      : text = null,
        cells = null,
        fontSize = 18,
        bold = false,
        align = TextAlign.left,
        topPad = 2,
        separator = false,
        doubleSep = true,
        solid = false;

  /// Single thin solid line (used on the bill).
  const RLine.line({this.botPad = 4})
      : text = null,
        cells = null,
        fontSize = 18,
        bold = false,
        align = TextAlign.left,
        topPad = 2,
        separator = false,
        doubleSep = false,
        solid = true;

  const RLine.gap({this.botPad = 24})
      : text = null,
        cells = null,
        fontSize = 1,
        bold = false,
        align = TextAlign.left,
        topPad = 0,
        separator = false,
        doubleSep = false,
        solid = false;
}

class ReceiptRenderer {
  /// Render lines to ESC/POS raster bytes (GS v 0).
  static Future<List<int>> renderToEscPos(
    List<RLine> lines, {
    int dotsWide = 576,
  }) async {
    final image = await _renderToImage(lines, dotsWide);
    final bytes = await _imageToEscPosRaster(image, dotsWide);
    image.dispose();
    return bytes;
  }

  static Future<ui.Image> _renderToImage(List<RLine> lines, int width) async {
    const double padX = 8;
    final double contentWidth = width - padX * 2;

    // First pass: measure total height
    final painters = <_LinePainters>[];
    double totalHeight = 8; // top margin

    for (final line in lines) {
      totalHeight += line.topPad;
      if (line.separator || line.doubleSep || line.solid) {
        totalHeight += 14 + line.botPad;
        painters.add(_LinePainters(line, const [], 14));
        continue;
      }
      if (line.cells != null) {
        double maxH = 0;
        final tps = <TextPainter>[];
        for (final c in line.cells!) {
          final tp = _makePainter(c.text, line.fontSize, c.bold ?? line.bold, c.align,
              (contentWidth * c.widthFrac).floorToDouble());
          tps.add(tp);
          if (tp.height > maxH) maxH = tp.height;
        }
        totalHeight += maxH + line.botPad;
        painters.add(_LinePainters(line, tps, maxH));
      } else {
        final tp = _makePainter(line.text ?? '', line.fontSize, line.bold,
            line.align, contentWidth);
        totalHeight += tp.height + line.botPad;
        painters.add(_LinePainters(line, [tp], tp.height));
      }
    }
    totalHeight += 8; // bottom margin

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    // White background
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), totalHeight),
      Paint()..color = Colors.white,
    );

    double y = 8;
    for (final lp in painters) {
      y += lp.line.topPad;
      if (lp.line.separator || lp.line.doubleSep || lp.line.solid) {
        final paint = Paint()
          ..color = Colors.black
          ..strokeWidth = lp.line.doubleSep ? 2.5 : 1.5;
        if (lp.line.doubleSep) {
          canvas.drawLine(Offset(padX, y + 5), Offset(width - padX, y + 5), paint);
          canvas.drawLine(Offset(padX, y + 9), Offset(width - padX, y + 9), paint);
        } else if (lp.line.solid) {
          canvas.drawLine(Offset(padX, y + 7), Offset(width - padX, y + 7), paint);
        } else {
          // dashed line
          double x = padX;
          while (x < width - padX) {
            canvas.drawLine(Offset(x, y + 7), Offset(x + 6, y + 7), paint);
            x += 11;
          }
        }
        y += 14 + lp.line.botPad;
        continue;
      }
      if (lp.line.cells != null) {
        double x = padX;
        for (int i = 0; i < lp.line.cells!.length; i++) {
          final c = lp.line.cells![i];
          final tp = lp.painters[i];
          tp.paint(canvas, Offset(x, y));
          x += contentWidth * c.widthFrac;
        }
      } else {
        lp.painters.first.paint(canvas, Offset(padX, y));
      }
      y += lp.height + lp.line.botPad;
    }

    final picture = recorder.endRecording();
    return picture.toImage(width, totalHeight.ceil());
  }

  static TextPainter _makePainter(
      String text, double fontSize, bool bold, TextAlign align, double maxWidth) {
    // Pull the user-selected font from PrintService. This is cached,
    // so the per-cell cost is just a getter. Fallback to the legacy
    // hard-coded Cascadia Mono if the service hasn't been initialised
    // yet (e.g. from a test or from a place that calls into the
    // renderer directly without going through PrintService).
    final spec = PrintService().printFontSpec;
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: Colors.black,
          fontSize: fontSize,
          fontFamily: spec.family,
          fontFamilyFallback: spec.fallbacks,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          height: 1.05,
          letterSpacing: 0,
        ),
      ),
      textAlign: align,
      textDirection: TextDirection.ltr,
      maxLines: 4,
    );
    final w = maxWidth > 0 ? maxWidth : 1.0;
    // For center/right alignment the painter must fill the full width,
    // otherwise it shrinks to the text width and ends up left-aligned.
    if (align == TextAlign.center || align == TextAlign.right) {
      tp.layout(minWidth: w, maxWidth: w);
    } else {
      tp.layout(maxWidth: w);
    }
    return tp;
  }

  /// Convert a rendered image to ESC/POS GS v 0 raster bit image.
  static Future<List<int>> _imageToEscPosRaster(ui.Image image, int width) async {
    final byteData =
        await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (byteData == null) return [];
    final pixels = byteData.buffer.asUint8List();
    final int w = image.width;
    final int h = image.height;
    final int bytesPerRow = (w + 7) ~/ 8;

    final out = <int>[];
    // GS v 0 raster header
    out.addAll([0x1D, 0x76, 0x30, 0x00]);
    out.add(bytesPerRow & 0xFF);
    out.add((bytesPerRow >> 8) & 0xFF);
    out.add(h & 0xFF);
    out.add((h >> 8) & 0xFF);

    for (int y = 0; y < h; y++) {
      for (int xb = 0; xb < bytesPerRow; xb++) {
        int b = 0;
        for (int bit = 0; bit < 8; bit++) {
          final int x = xb * 8 + bit;
          if (x < w) {
            final int idx = (y * w + x) * 4;
            final int r = pixels[idx];
            final int g = pixels[idx + 1];
            final int bl = pixels[idx + 2];
            final int a = pixels[idx + 3];
            // luminance; treat transparent as white
            final double lum = a == 0 ? 255 : (0.299 * r + 0.587 * g + 0.114 * bl);
            if (lum < 128) {
              b |= (0x80 >> bit); // black pixel
            }
          }
        }
        out.add(b);
      }
    }
    return out;
  }
}

class _LinePainters {
  final RLine line;
  final List<TextPainter> painters;
  final double height;
  _LinePainters(this.line, this.painters, this.height);
}
