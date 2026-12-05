import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/models.dart';
import '../data/scan.dart';

class LabelSpec {
  LabelSpec(this.product, this.code, this.copies);
  final Product product;
  final String code;
  final int copies;
}

/// Barcode labels: EAN-13 when the code is a valid EAN-13, otherwise Code 128 (works for shop-made codes like KB000123).
class LabelService {
  final _money = NumberFormat('#,##0', 'en_US');

  pw.Widget _label(LabelSpec s, double w, double h, bool showPrice) {
    final ean = validEan13(s.code);
    return pw.Container(
      width: w,
      height: h,
      padding: const pw.EdgeInsets.all(3),
      decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: 0.2, color: PdfColors.grey400))),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
        pw.Text(s.product.name, maxLines: 2, textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 2),
        pw.Expanded(
          child: pw.BarcodeWidget(
            barcode: ean ? pw.Barcode.ean13() : pw.Barcode.code128(),
            data: s.code,
            drawText: true,
            textStyle: const pw.TextStyle(fontSize: 6.5),
          ),
        ),
        if (showPrice) pw.Padding(padding: const pw.EdgeInsets.only(top: 2), child: pw.Text('TZS ${_money.format(s.product.price)}', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold))),
      ]),
    );
  }

  /// [layout] 'sheet' = A4 sheet of labels (3 x 8); 'roll' = one label per page of [wMm] x [hMm] (label printer / roll).
  Future<Uint8List> build(List<LabelSpec> specs, {required String layout, double wMm = 50, double hMm = 30, bool showPrice = true}) async {
    final doc = pw.Document();
    final all = <LabelSpec>[for (final s in specs) for (var i = 0; i < s.copies; i++) s];
    if (layout == 'roll') {
      final w = wMm * PdfPageFormat.mm, h = hMm * PdfPageFormat.mm;
      for (final s in all) {
        doc.addPage(pw.Page(pageFormat: PdfPageFormat(w, h, marginAll: 2), build: (_) => _label(s, w - 4, h - 4, showPrice)));
      }
    } else {
      const cols = 3;
      final w = (PdfPageFormat.a4.width - 40) / cols, h = 90.0;
      doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(20),
        build: (_) => [pw.Wrap(spacing: 0, runSpacing: 0, children: [for (final s in all) _label(s, w, h, showPrice)])],
      ));
    }
    if (all.isEmpty) doc.addPage(pw.Page(build: (_) => pw.Center(child: pw.Text('No labels selected'))));
    return doc.save();
  }
}
