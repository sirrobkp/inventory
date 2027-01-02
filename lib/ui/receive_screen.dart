import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../services/beep.dart';
import '../data/app_state.dart';
import '../data/models.dart';
import '../data/platform_info.dart';
import '../data/scan.dart';
import '../data/tax.dart';
import 'icons.dart';
import 'quantity_entry.dart';
import 'responsive.dart';
import 'scanner_listener.dart';
import 'scanner_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Goods received by scanning: known barcode or carton adds stock, unknown barcode opens a quick "new product" form.
/// Optional batch number + expiry apply to the items scanned after you set them.
class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({super.key});
  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  final lines = <RecvLine>[];
  final supplier = TextEditingController(), tin = TextEditingController(), invoice = TextEditingController(), efd = TextEditingController();
  final batch = TextEditingController();
  final scan = TextEditingController();
  final focus = FocusNode();
  DateTime? expiry;
  bool paid = true, busy = false;
  final _unknown = <String>[]; // codes met while the camera was open

  String _key(RecvLine l) => '${l.product.id}|${l.batchNo}|${l.expiry == null ? '' : DateFormat('yyyyMMdd').format(l.expiry!)}';

  /// Expiry and batch read from the pack's own code win over the "next scans" boxes above.
  void _addLine(Product p, double qty, PackInfo pack) {
    final probe = RecvLine(p, qty, p.cost, batchNo: pack.isEmpty ? batch.text.trim() : pack.batch, expiry: pack.isEmpty ? expiry : pack.expiry);
    final i = lines.indexWhere((l) => _key(l) == _key(probe));
    setState(() {
      if (i >= 0) {
        lines[i].qty += qty;
      } else {
        lines.add(probe);
      }
    });
  }

  /// Returns a short message for the camera overlay.
  Future<String> _handle(String code, {required bool allowCreate}) async {
    final s = context.read<AppState>();
    final r = await s.scanCode(code);
    if (r.error == null) {
      final pack = readPack(code);
      _addLine(r.product!, r.qty, pack);
      if (!allowCreate) Beep.play(); // camera scan
      return '${r.product!.name}  +${fmtQty(r.qty)}${r.note.isEmpty ? '' : ' (${r.note})'}${pack.expiry == null ? '' : '  exp ${DateFormat('d MMM yyyy').format(pack.expiry!)}'}';
    }
    if (r.error!.startsWith('Unknown')) {
      if (!allowCreate) {
        if (!_unknown.any((u) => productCode(u) == productCode(code))) _unknown.add(code);
        return 'New code ${productCode(code)} - will ask you to create it after scanning';
      }
      final p = await showSheet<Product>(context, QuickProductSheet(code: code));
      if (p != null) {
        _addLine(p, 1, readPack(code));
        return 'Created ${p.name}';
      }
      return 'Skipped ${productCode(code)}';
    }
    return r.error!;
  }

  /// Products picked from the list (crates of soda, loose goods...).
  Future<void> _pickWithoutBarcode() async {
    await Navigator.push(
      context,
      pageRoute(PickItemScreen(
        title: 'Receive without barcode',
        note: () {
          final totals = <int, double>{};
          for (final l in lines) {
            totals[l.product.id!] = (totals[l.product.id!] ?? 0) + l.qty;
          }
          return {for (final e in totals.entries) e.key: '+${fmtQty(e.value)}'};
        },
        onPick: (p) async {
          final r = await showSheet<(double, bool)>(context, QtySheet(product: p, pack: savedPack(context.read<AppState>(), p), current: null));
          if (r != null && r.$1 > 0 && mounted) _addLine(p, r.$1, const PackInfo());
        },
      )),
    );
  }

  Future<void> _submitTyped(String v) async {
    final code = v.trim();
    if (code.isEmpty) return;
    scan.clear();
    final m = await _handle(code, allowCreate: true);
    if (mounted) toast(context, m);
    focus.requestFocus();
  }

  Future<void> _camera() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ScannerScreen(continuous: true, title: 'Scan items to receive', onCode: (c) => _handle(c, allowCreate: false))));
    // create the products that were unknown while the camera was open
    while (_unknown.isNotEmpty && mounted) {
      final code = _unknown.removeAt(0);
      final p = await showSheet<Product>(context, QuickProductSheet(code: code));
      if (p != null) _addLine(p, 1, readPack(code));
    }
  }

  Future<void> _post(AppState s) async {
    if (lines.isEmpty) return toast(context, 'Scan at least one item');
    setState(() => busy = true);
    try {
      await s.repo.receiveMany(lines, supplier: supplier.text.trim(), supplierTin: tin.text.trim(), invoiceNo: invoice.text.trim(), efdReceipt: efd.text.trim(), date: DateTime.now(), paid: paid);
      await s.refresh();
      if (mounted) {
        toast(context, 'Stock received: ${lines.length} line${lines.length == 1 ? '' : 's'}');
        setState(() { lines.clear(); busy = false; });
      }
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        toast(context, 'Could not post: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final net = lines.fold<double>(0, (a, l) => a + l.qty * l.unitCost);
    return ScannerListener(
      onScan: (c) async {
        final m = await _handle(c, allowCreate: true);
        if (mounted) toast(context, m);
      },
      child: Scaffold(
        appBar: AppBar(title: Text('Receive stock', style: t(18, w: FontWeight.w800))),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 30), children: [
          Row(children: [
            Expanded(
              child: TextField(controller: scan, focusNode: focus, autofocus: isDesktop, onEditingComplete: () {}, onSubmitted: _submitTyped, style: t(13, w: FontWeight.w500), decoration: dec(null, hint: 'Scan a barcode (or type it and press Enter)', prefix: const Icon(Ic.scan, size: 18, color: K.lime))),
            ),
            if (hasCamera) ...[const SizedBox(width: 8), IconBtn(Ic.scan, filled: true, size: 50, onTap: _camera)],
          ]),
          const SizedBox(height: 10),
          LimeButton('Items without barcode', icon: Ic.box, outline: true, onTap: _pickWithoutBarcode),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: TextField(controller: batch, style: t(13, w: FontWeight.w500), decoration: dec('Batch no. (next scans)'))),
            const SizedBox(width: 10),
            Expanded(
              child: GestureDetector(
                onTap: () async {
                  final d = await pickDate(context, expiry, first: DateTime.now().subtract(const Duration(days: 365)));
                  if (d != null) setState(() => expiry = d);
                },
                onLongPress: () => setState(() => expiry = null),
                child: Glass(radius: 16, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16), child: Text(expiry == null ? 'Expiry: none' : 'Expiry: ${DateFormat('d MMM yyyy').format(expiry!)}', style: t(12))),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          Text('Batch and expiry apply to items you scan after setting them (long-press the expiry to clear). Carton barcodes add their full pack quantity.', style: t(10, w: FontWeight.w500, c: K.dim, h: 1.4)),
          const SizedBox(height: 14),
          SectionTitle('Items (${lines.length})'),
          if (lines.isEmpty) const Glass(child: Empty('Nothing scanned yet.')),
          for (var i = 0; i < lines.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Glass(
                radius: 18,
                padding: const EdgeInsets.all(12),
                onTap: () async {
                  await showSheet(context, _LineEditor(line: lines[i], onDelete: () => setState(() => lines.removeAt(i))));
                  if (mounted) setState(() {});
                },
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(lines[i].product.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t(12)),
                    const SizedBox(height: 3),
                    Text('${money(lines[i].unitCost)} each (excl. VAT)${lines[i].batchNo.isEmpty ? '' : '  -  batch ${lines[i].batchNo}'}${lines[i].expiry == null ? '' : '  -  exp ${DateFormat('d MMM yy').format(lines[i].expiry!)}'}', maxLines: 2, style: t(10, w: FontWeight.w500, c: K.muted, h: 1.3)),
                  ])),
                  Text('x${fmtQty(lines[i].qty)}', style: t(14, w: FontWeight.w800, c: K.lime)),
                ]),
              ),
            ),
          const SizedBox(height: 10),
          Text('SUPPLIER & INVOICE', style: t(10, w: FontWeight.w800, c: K.muted, ls: 1.6)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: TextField(controller: supplier, style: t(13, w: FontWeight.w500), decoration: dec('Supplier'))),
            const SizedBox(width: 10),
            Expanded(child: TextField(controller: tin, style: t(13, w: FontWeight.w500), decoration: dec('Supplier TIN'))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(controller: invoice, style: t(13, w: FontWeight.w500), decoration: dec('Invoice no.'))),
            const SizedBox(width: 10),
            Expanded(child: TextField(controller: efd, style: t(13, w: FontWeight.w500), decoration: dec('EFD verification code'))),
          ]),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('Already paid to supplier', style: t(13)), subtitle: Text(paid ? 'Cash goes out now' : 'Recorded as trade payable (Credit purchases)', style: t(10, w: FontWeight.w500, c: K.muted)), value: paid, onChanged: (v) => setState(() => paid = v)),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('Total cost (excl. VAT)', style: t(12, w: FontWeight.w500, c: K.muted)), Text(money(net), style: t(15, w: FontWeight.w800))]),
          const SizedBox(height: 14),
          LimeButton('Post goods received', icon: Ic.check, busy: busy, onTap: lines.isEmpty ? null : () => _post(s)),
        ]),
      ),
    );
  }
}

class _LineEditor extends StatefulWidget {
  const _LineEditor({required this.line, required this.onDelete});
  final RecvLine line;
  final VoidCallback onDelete;
  @override
  State<_LineEditor> createState() => _LineEditorState();
}

class _LineEditorState extends State<_LineEditor> {
  late final qty = TextEditingController(text: fmtQty(widget.line.qty));
  late final cost = TextEditingController(text: widget.line.unitCost.toStringAsFixed(2));
  late final batch = TextEditingController(text: widget.line.batchNo);
  late DateTime? expiry = widget.line.expiry;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.line.product.name, style: t(17, w: FontWeight.w800)),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: TextField(controller: qty, keyboardType: const TextInputType.numberWithOptions(decimal: true), style: t(13, w: FontWeight.w500), decoration: dec('Quantity'))),
          const SizedBox(width: 10),
          Expanded(child: TextField(controller: cost, keyboardType: const TextInputType.numberWithOptions(decimal: true), style: t(13, w: FontWeight.w500), decoration: dec('Unit cost (excl. VAT)'))),
        ]),
        const SizedBox(height: 12),
        TextField(controller: batch, style: t(13, w: FontWeight.w500), decoration: dec('Batch no.')),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: () async {
            final d = await pickDate(context, expiry, first: DateTime.now().subtract(const Duration(days: 365)));
            if (d != null) setState(() => expiry = d);
          },
          onLongPress: () => setState(() => expiry = null),
          child: Glass(radius: 16, padding: const EdgeInsets.all(14), child: Text(expiry == null ? 'Expiry: none (tap to set)' : 'Expiry: ${DateFormat('d MMM yyyy').format(expiry!)}', style: t(12))),
        ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: LimeButton('Remove', icon: Ic.trash, outline: true, onTap: () { widget.onDelete(); Navigator.pop(context); })),
          const SizedBox(width: 10),
          Expanded(
            child: LimeButton('Save', icon: Ic.check, onTap: () {
              final q = double.tryParse(qty.text), c = double.tryParse(cost.text.replaceAll(',', ''));
              if (q == null || q <= 0 || c == null || c < 0) return toast(context, 'Enter a valid quantity and cost');
              widget.line.qty = q;
              widget.line.unitCost = c;
              widget.line.batchNo = batch.text.trim();
              widget.line.expiry = expiry;
              Navigator.pop(context);
            }),
          ),
        ]),
      ]);
}

/// New product from a scanned barcode that is not in the system yet.
class QuickProductSheet extends StatefulWidget {
  const QuickProductSheet({super.key, required this.code});
  final String code;
  @override
  State<QuickProductSheet> createState() => _QuickProductSheetState();
}

class _QuickProductSheetState extends State<QuickProductSheet> {
  final name = TextEditingController(), price = TextEditingController(), cost = TextEditingController(), category = TextEditingController(text: 'General'), unit = TextEditingController(text: 'pc');
  String tax = 'A';
  bool busy = false;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('New product', style: t(18, w: FontWeight.w800)),
        Text('Barcode ${productCode(widget.code)} is not in your catalogue yet.', style: t(11, w: FontWeight.w500, c: K.muted)),
        const SizedBox(height: 14),
        TextField(controller: name, autofocus: true, style: t(13, w: FontWeight.w500), decoration: dec('Product name')),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), style: t(13, w: FontWeight.w500), decoration: dec('Selling price (incl. VAT)'))),
          const SizedBox(width: 10),
          Expanded(child: TextField(controller: cost, keyboardType: const TextInputType.numberWithOptions(decimal: true), style: t(13, w: FontWeight.w500), decoration: dec('Cost (excl. VAT)'))),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: TextField(controller: category, style: t(13, w: FontWeight.w500), decoration: dec('Category'))),
          const SizedBox(width: 10),
          Expanded(child: TextField(controller: unit, style: t(13, w: FontWeight.w500), decoration: dec('Unit'))),
        ]),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(initialValue: tax, isExpanded: true, dropdownColor: K.sheet, decoration: dec('VAT class'), style: t(13, w: FontWeight.w500), items: [for (final e in taxNames.entries) DropdownMenuItem(value: e.key, child: Text(e.value))], onChanged: (v) => setState(() => tax = v ?? 'A')),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: LimeButton('Skip', icon: Ic.minus, outline: true, onTap: () => Navigator.pop(context))),
          const SizedBox(width: 10),
          Expanded(
            child: LimeButton('Create', icon: Ic.check, busy: busy, onTap: () async {
              final pr = double.tryParse(price.text.replaceAll(',', ''));
              if (name.text.trim().isEmpty || pr == null || pr <= 0) return toast(context, 'Enter a name and a selling price');
              setState(() => busy = true);
              final s = context.read<AppState>();
              try {
                await s.saveProduct(Product(name: name.text.trim(), sku: 'SKU-${DateTime.now().millisecondsSinceEpoch % 100000000}', barcode: productCode(widget.code), category: category.text.trim().isEmpty ? 'General' : category.text.trim(), unit: unit.text.trim().isEmpty ? 'pc' : unit.text.trim(), price: pr, cost: double.tryParse(cost.text.replaceAll(',', '')) ?? 0, taxCode: tax));
                final p = await s.repo.findByCode(widget.code);
                if (context.mounted) Navigator.pop(context, p);
              } catch (e) {
                if (context.mounted) {
                  setState(() => busy = false);
                  toast(context, 'Could not create: $e');
                }
              }
            }),
          ),
        ]),
      ]);
}
