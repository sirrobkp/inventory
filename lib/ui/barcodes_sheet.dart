import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/scan.dart';
import '../data/app_state.dart';
import '../data/models.dart';
import '../data/platform_info.dart';
import '../data/tax.dart';
import 'icons.dart';
import 'scanner_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// All barcodes of a product: its main barcode, extra barcodes, carton/pack barcodes (units per pack) and a scale PLU.
class BarcodesSheet extends StatefulWidget {
  const BarcodesSheet({super.key, required this.product});
  final Product product;
  @override
  State<BarcodesSheet> createState() => _BarcodesSheetState();
}

class _BarcodesSheetState extends State<BarcodesSheet> {
  List<Map<String, Object?>> rows = [];
  final code = TextEditingController();
  final pack = TextEditingController(text: '1');
  String kind = 'ean';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await context.read<AppState>().repo.barcodesFor(widget.product.id!);
    if (mounted) setState(() => rows = r);
  }

  Future<void> _add() async {
    final s = context.read<AppState>();
    try {
      await s.repo.addBarcode(widget.product.id!, code.text, packQty: kind == 'plu' ? 1 : (double.tryParse(pack.text) ?? 1), kind: kind, label: kind == 'plu' ? 'Scale PLU' : ((double.tryParse(pack.text) ?? 1) > 1 ? 'Carton' : ''));
      code.clear();
      pack.text = '1';
      await _load();
    } on StateError catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Barcodes & packs', style: t(18, w: FontWeight.w800)),
      Text(p.name, style: t(11, w: FontWeight.w500, c: K.muted)),
      const SizedBox(height: 14),
      if (p.barcode.isNotEmpty) _row('Main barcode', p.barcode, '1 ${p.unit}', null),
      for (final r in rows)
        _row(
          r['kind'] == 'plu' ? 'Scale PLU' : (r['kind'] == 'internal' ? 'Shop label code' : (((r['pack_qty'] as num?) ?? 1) > 1 ? 'Carton / pack' : 'Extra barcode')),
          r['barcode'] as String,
          r['kind'] == 'plu' ? 'weighed' : '${fmtQty(((r['pack_qty'] as num?) ?? 1).toDouble())} ${p.unit}',
          () async {
            await context.read<AppState>().repo.deleteBarcode(r['barcode'] as String);
            await _load();
          },
        ),
      if (p.barcode.isEmpty && rows.isEmpty) Text('No barcodes yet.', style: t(11, w: FontWeight.w500, c: K.dim)),
      const SizedBox(height: 14),
      Text('ADD', style: t(10, w: FontWeight.w800, c: K.muted, ls: 1.6)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [Chip2('Barcode / carton', selected: kind == 'ean', onTap: () => setState(() => kind = 'ean')), Chip2('Scale PLU', selected: kind == 'plu', onTap: () => setState(() => kind = 'plu'))]),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          flex: 3,
          child: TextField(
            controller: code,
            style: t(13, w: FontWeight.w500),
            decoration: dec(kind == 'plu' ? 'PLU (digits the scale prints)' : 'Barcode', suffix: hasCamera && kind == 'ean' ? IconButton(icon: const Icon(Ic.scan, size: 18, color: K.lime), onPressed: () async {
              final c = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => ScannerScreen(onCode: (c) async => null)));
              if (c != null) setState(() => code.text = productCode(c));
            }) : null),
          ),
        ),
        if (kind == 'ean') ...[const SizedBox(width: 10), Expanded(flex: 2, child: TextField(controller: pack, keyboardType: const TextInputType.numberWithOptions(decimal: true), style: t(13, w: FontWeight.w500), decoration: dec('Units in pack')))],
      ]),
      const SizedBox(height: 6),
      Text(kind == 'plu' ? 'Used by weighing-scale labels (set up in Stock > Tools > Scale labels).' : 'For a carton barcode enter how many units it contains (e.g. 24): scanning it adds/sells that many units.', style: t(10, w: FontWeight.w500, c: K.dim, h: 1.4)),
      const SizedBox(height: 12),
      LimeButton('Add', icon: Ic.plus, onTap: _add),
      const SizedBox(height: 10),
      LimeButton(p.barcode.isEmpty && rows.isEmpty ? 'Create a shop barcode (for printing labels)' : 'Done', icon: Ic.check, outline: true, onTap: () async {
        if (p.barcode.isEmpty && rows.isEmpty) {
          await context.read<AppState>().repo.ensureInternalBarcode(p.id!);
          await _load();
        } else {
          Navigator.pop(context);
        }
      }),
    ]);
  }

  Widget _row(String label, String value, String qty, VoidCallback? onDelete) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Glass(
          radius: 16,
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label.toUpperCase(), style: t(9, w: FontWeight.w800, c: K.muted, ls: 1.2)), const SizedBox(height: 3), Text(value, style: mono(12))])),
            Text(qty, style: t(11, c: K.lime)),
            if (onDelete != null) IconButton(icon: const Icon(Ic.trash, size: 16, color: K.dim), onPressed: onDelete) else const SizedBox(width: 12),
          ]),
        ),
      );
}
