import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../data/tax.dart';
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';

/// Digits a person would type for a quantity. Longer input is a barcode that landed in a quantity box.
double? typedQty(String s) {
  final v = s.trim().replaceAll(',', '.');
  if (v.isEmpty) return 0;
  if (v.length > 7) return null;
  final n = double.tryParse(v);
  return n == null || n < 0 ? null : n;
}

const numberKeys = TextInputType.numberWithOptions(decimal: true);

/// Pieces per crate / box last used for this product, or 1.
double savedPack(AppState s, Product p) => double.tryParse(s.cfg['pack_${p.id}'] ?? '') ?? 1;

/// Quantity entry: crates x pieces per crate, plus loose pieces. Returns (quantity, replace the total).
class QtySheet extends StatefulWidget {
  const QtySheet({super.key, required this.product, required this.pack, required this.current});
  final Product product;
  final double pack;
  final double? current;
  @override
  State<QtySheet> createState() => _QtySheetState();
}

class _QtySheetState extends State<QtySheet> {
  final boxes = TextEditingController(), loose = TextEditingController();
  late final per = TextEditingController(text: widget.pack > 1 ? '${widget.pack % 1 == 0 ? widget.pack.toInt() : widget.pack}' : '');
  late bool showBoxes = widget.pack > 1;

  double? get total {
    final b = showBoxes ? typedQty(boxes.text) : 0.0, n = showBoxes ? typedQty(per.text) : 0.0, l = typedQty(loose.text);
    if (b == null || n == null || l == null) return null;
    if ((showBoxes ? boxes.text.trim() : '').isEmpty && loose.text.trim().isEmpty) return null;
    if (b > 0 && n <= 0) return null;
    return b * n + l;
  }

  Future<void> _done(bool replace) async {
    final q = total;
    if (q == null) return toast(context, 'Enter a quantity');
    final s = context.read<AppState>();
    final nav = Navigator.of(context);
    // remember the crate size, so that next time only the number of crates is typed
    final n = typedQty(per.text) ?? 0;
    if (showBoxes && n > 1 && (typedQty(boxes.text) ?? 0) > 0 && n != savedPack(s, widget.product)) {
      await s.saveCfg({'pack_${widget.product.id}': per.text.trim().replaceAll(',', '.')});
    }
    nav.pop((q, replace));
  }

  Widget _field(TextEditingController c, String label, {bool focus = false}) =>
      TextField(controller: c, autofocus: focus, keyboardType: numberKeys, onChanged: (_) => setState(() {}), style: t(16, w: FontWeight.w800), decoration: dec(label));

  @override
  Widget build(BuildContext context) {
    final cur = widget.current, q = total;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(widget.product.name, style: t(18, w: FontWeight.w800)),
      if (cur != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Already counted: ${fmtQty(cur)} ${widget.product.unit}', style: t(12, w: FontWeight.w600, c: K.amber))),
      const SizedBox(height: 14),
      if (showBoxes) ...[
        Row(children: [Expanded(child: _field(boxes, 'Crates / boxes', focus: true)), const SizedBox(width: 10), Expanded(child: _field(per, 'Pieces in each'))]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [for (final n in const ['12', '20', '24', '25']) Chip2(n, selected: per.text == n, onTap: () => setState(() => per.text = n))]),
        const SizedBox(height: 10),
        _field(loose, 'Loose pieces'),
      ] else ...[
        _field(loose, 'Quantity (${widget.product.unit})', focus: true),
        GestureDetector(onTap: () => setState(() => showBoxes = true), child: Padding(padding: const EdgeInsets.all(8), child: Text('Count in crates or boxes', style: t(12, c: K.lime)))),
      ],
      const SizedBox(height: 10),
      if (q != null) Text('= ${fmtQty(q)} ${widget.product.unit}', style: t(14, w: FontWeight.w800, c: K.lime)),
      const SizedBox(height: 12),
      if (cur == null)
        LimeButton('Save', icon: Ic.check, onTap: () => _done(true))
      else ...[
        LimeButton('Add to the ${fmtQty(cur)}', icon: Ic.plus, onTap: () => _done(false)),
        const SizedBox(height: 8),
        LimeButton('Replace the ${fmtQty(cur)}', icon: Ic.refresh, outline: true, onTap: () => _done(true)),
      ],
    ]);
  }
}

/// A list of products to tap, for goods that cannot be scanned. Starts with those that have no barcode.
class PickItemScreen extends StatefulWidget {
  const PickItemScreen({super.key, required this.title, required this.onPick, required this.note, this.scope});
  final String title;

  /// Only this category, or every product when null.
  final String? scope;
  final Future<void> Function(Product p) onPick;

  /// What has been entered so far, by product id.
  final Map<int, String> Function() note;
  @override
  State<PickItemScreen> createState() => _PickItemScreenState();
}

class _PickItemScreenState extends State<PickItemScreen> {
  final q = TextEditingController();
  bool all = false;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final k = q.text.trim().toLowerCase();
    final list = [
      for (final p in s.products)
        if ((widget.scope == null || p.category == widget.scope) && (k.isEmpty ? all || p.barcode.isEmpty : p.name.toLowerCase().contains(k))) p
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final done = widget.note();
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, style: t(16, w: FontWeight.w800))),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemCount: list.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(controller: q, onChanged: (_) => setState(() {}), style: t(13, w: FontWeight.w500), decoration: dec(null, hint: 'Search all products by name', prefix: const Icon(Ic.search, size: 18, color: K.lime))),
              const SizedBox(height: 10),
              Wrap(spacing: 8, children: [
                Chip2('No barcode', selected: !all, onTap: () => setState(() => all = false)),
                Chip2('All products', selected: all, onTap: () => setState(() => all = true)),
              ]),
              const SizedBox(height: 10),
              if (list.isEmpty) Text('Nothing here. Try All products or search by name.', style: t(12, w: FontWeight.w500, c: K.muted)),
            ]);
          }
          final p = list[i - 1];
          final n = done[p.id];
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Glass(
              radius: 16,
              padding: const EdgeInsets.all(14),
              onTap: () async {
                FocusScope.of(context).unfocus();
                await widget.onPick(p);
                if (mounted) setState(() {});
              },
              child: Row(children: [
                Expanded(child: Text(p.name, style: t(13))),
                if (n != null) Text(n, style: t(14, w: FontWeight.w800, c: K.lime)) else const Icon(Ic.plus, size: 18, color: K.muted),
              ]),
            ),
          );
        },
      ),
    );
  }
}
