import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/tax.dart';
import '../services/label_service.dart';
import '../services/share_helper.dart';
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';

/// Print barcode labels (A4 sheet or label roll). Products without any barcode get a shop-made Code 128 code.
class LabelsScreen extends StatefulWidget {
  const LabelsScreen({super.key, this.initialProductId});
  final int? initialProductId;
  @override
  State<LabelsScreen> createState() => _LabelsScreenState();
}

class _LabelsScreenState extends State<LabelsScreen> {
  final _q = TextEditingController();
  final copies = <int, int>{};
  String layout = 'sheet';
  bool showPrice = true, busy = false;
  final w = TextEditingController(text: '50');
  final h = TextEditingController(text: '30');

  @override
  void initState() {
    super.initState();
    if (widget.initialProductId != null) copies[widget.initialProductId!] = 1;
  }

  Future<List<LabelSpec>> _specs(AppState s) async {
    final out = <LabelSpec>[];
    for (final p in s.products) {
      final n = copies[p.id] ?? 0;
      if (n <= 0) continue;
      out.add(LabelSpec(p, await s.repo.ensureInternalBarcode(p.id!), n));
    }
    return out;
  }

  Future<void> _go(AppState s, {required bool print}) async {
    setState(() => busy = true);
    try {
      final specs = await _specs(s);
      if (specs.isEmpty) {
        if (mounted) toast(context, 'Choose at least one product (use + to set copies)');
      } else {
        final svc = LabelService();
        final wMm = double.tryParse(w.text) ?? 50, hMm = double.tryParse(h.text) ?? 30;
        // never hangs: a failure becomes a one-page PDF that says what went wrong
        Future<Uint8List> bytes() async {
          try {
            return await svc.build(specs, layout: layout, wMm: wMm, hMm: hMm, showPrice: showPrice).timeout(const Duration(seconds: 30));
          } catch (e) {
            final d = pw.Document();
            d.addPage(pw.Page(build: (_) => pw.Center(child: pw.Text('Could not build the labels: $e'))));
            return d.save();
          }
        }

        if (print) {
          // the label PDF does not depend on the dialog's paper, so ask for ONE fixed layout (no endless re-layout on macOS)
          final fmt = layout == 'roll' ? PdfPageFormat(wMm * PdfPageFormat.mm, hMm * PdfPageFormat.mm) : PdfPageFormat.a4;
          await Printing.layoutPdf(name: 'Labels', format: fmt, dynamicLayout: false, onLayout: (_) => bytes());
        } else {
          final f = await tempFile('labels.pdf');
          await f.writeAsBytes(await bytes(), flush: true);
          if (mounted) await shareFile(context, f.path);
        }
        await s.refresh(); // new shop-made codes were stored
      }
    } catch (e) {
      if (mounted) toast(context, 'Could not make labels: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final q = _q.text.toLowerCase();
    final list = s.products.where((p) => q.isEmpty || p.name.toLowerCase().contains(q) || p.sku.toLowerCase().contains(q) || p.barcode.contains(q)).toList();
    final total = copies.values.fold<int>(0, (a, b) => a + b);
    return Scaffold(
      appBar: AppBar(title: Text('Print labels', style: t(18, w: FontWeight.w800))),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            Chip2('A4 sheet (3 x 8)', selected: layout == 'sheet', onTap: () => setState(() => layout = 'sheet')),
            Chip2('Label roll', selected: layout == 'roll', onTap: () => setState(() => layout = 'roll')),
            Chip2(showPrice ? 'Price: shown' : 'Price: hidden', selected: showPrice, onTap: () => setState(() => showPrice = !showPrice)),
          ]),
          if (layout == 'roll') ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: TextField(controller: w, keyboardType: TextInputType.number, style: t(13, w: FontWeight.w500), decoration: dec('Label width (mm)'))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: h, keyboardType: TextInputType.number, style: t(13, w: FontWeight.w500), decoration: dec('Label height (mm)'))),
            ]),
          ],
          const SizedBox(height: 10),
          TextField(controller: _q, onChanged: (_) => setState(() {}), style: t(12, w: FontWeight.w500), decoration: dec(null, hint: 'Search products', prefix: const Icon(Ic.search, size: 18, color: Color(0xFF778780)))),
          const SizedBox(height: 8),
          Text('Products without a barcode automatically get a short shop code (e.g. KB000123) printed as Code 128.', style: t(10, w: FontWeight.w500, c: K.dim, h: 1.4)),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              itemCount: list.length,
              itemBuilder: (_, i) {
                final p = list[i];
                final n = copies[p.id] ?? 0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Glass(
                    radius: 18,
                    padding: const EdgeInsets.all(10),
                    child: Row(children: [
                      Avatar(p, size: 38),
                      const SizedBox(width: 10),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t(12)), Text('${money(p.price)}  -  ${p.barcode.isEmpty ? 'no barcode' : p.barcode}', style: t(10, w: FontWeight.w500, c: K.muted))])),
                      IconBtn(Ic.minus, size: 32, onTap: () => setState(() => copies[p.id!] = n > 0 ? n - 1 : 0)),
                      SizedBox(width: 34, child: Center(child: Text('$n', style: mono(12, w: FontWeight.w700)))),
                      IconBtn(Ic.plus, size: 32, onTap: () => setState(() => copies[p.id!] = n + 1)),
                    ]),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(children: [
              Expanded(child: LimeButton('Print ($total)', icon: Ic.printer, busy: busy, onTap: () => _go(s, print: true))),
              const SizedBox(width: 10),
              Expanded(child: LimeButton('Share PDF', icon: Ic.pdf, outline: true, onTap: busy ? null : () => _go(s, print: false))),
            ]),
          ),
        ]),
      ),
    );
  }
}
