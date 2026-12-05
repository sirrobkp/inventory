import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/import_logic.dart';
import '../data/models.dart';
import '../data/tax.dart';
import 'icons.dart';
import 'responsive.dart';
import 'theme.dart';
import 'widgets.dart';

class PriceListsScreen extends StatelessWidget {
  const PriceListsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: Text('Price lists', style: t(18, w: FontWeight.w800)), actions: [IconBtn(Ic.plus, size: 40, onTap: () => showSheet(context, const _NewList())), const SizedBox(width: 14)]),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 30), children: [
        Text('Besides normal (retail) prices you can keep other price lists, e.g. Wholesale. Pick the list at the till on the Sell screen. Products with no price in a list use the retail price.', style: t(10, w: FontWeight.w500, c: K.dim, h: 1.4)),
        const SizedBox(height: 12),
        if (s.priceLists.isEmpty) const Empty('No price lists yet.\nTap + to create one (for example "Wholesale").'),
        for (final l in s.priceLists)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Glass(
              radius: 20,
              padding: const EdgeInsets.all(14),
              onTap: () => Navigator.push(context, pageRoute(PriceListEditor(list: l))),
              child: Row(children: [
                const Icon(Ic.table, color: K.lime, size: 18),
                const SizedBox(width: 12),
                Expanded(child: Text(l.name, style: t(14))),
                IconButton(
                  icon: const Icon(Ic.trash, size: 16, color: K.dim),
                  onPressed: () async {
                    await s.repo.deletePriceList(l.id);
                    if (s.priceListId == l.id) await s.setPriceList(0);
                    await s.refresh();
                  },
                ),
                const Icon(Ic.chevron, color: K.dim),
              ]),
            ),
          ),
      ]),
    );
  }
}

class _NewList extends StatefulWidget {
  const _NewList();
  @override
  State<_NewList> createState() => _NewListState();
}

class _NewListState extends State<_NewList> {
  final name = TextEditingController();
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('New price list', style: t(18, w: FontWeight.w800)),
        const SizedBox(height: 14),
        TextField(controller: name, autofocus: true, style: t(13, w: FontWeight.w500), decoration: dec('Name (e.g. Wholesale)')),
        const SizedBox(height: 16),
        LimeButton('Create', icon: Ic.check, onTap: () async {
          if (name.text.trim().isEmpty) return toast(context, 'Enter a name');
          final s = context.read<AppState>();
          await s.repo.createPriceList(name.text);
          await s.refresh();
          if (context.mounted) Navigator.pop(context);
        }),
      ]);
}

/// Edit the price of every product in one list. Blank = use the retail price.
class PriceListEditor extends StatefulWidget {
  const PriceListEditor({super.key, required this.list});
  final PriceList list;
  @override
  State<PriceListEditor> createState() => _PriceListEditorState();
}

class _PriceListEditorState extends State<PriceListEditor> {
  Map<int, double> current = {};
  final edits = <int, String>{};
  final _q = TextEditingController();
  bool loaded = false, busy = false;

  @override
  void initState() {
    super.initState();
    context.read<AppState>().repo.priceMap(widget.list.id).then((m) {
      if (mounted) setState(() { current = m; loaded = true; });
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final q = _q.text.toLowerCase();
    final list = s.products.where((p) => q.isEmpty || p.name.toLowerCase().contains(q) || p.barcode.contains(q) || p.sku.toLowerCase().contains(q)).toList();
    return Scaffold(
      appBar: AppBar(title: Text(widget.list.name, style: t(18, w: FontWeight.w800))),
      body: !loaded
          ? const Center(child: CircularProgressIndicator(color: K.lime))
          : Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
              child: Column(children: [
                TextField(controller: _q, onChanged: (_) => setState(() {}), style: t(12, w: FontWeight.w500), decoration: dec(null, hint: 'Search products', prefix: const Icon(Ic.search, size: 18, color: Color(0xFF778780)))),
                const SizedBox(height: 10),
                Expanded(
                  child: ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final p = list[i];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Glass(
                          radius: 16,
                          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                          child: Row(children: [
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t(12)), Text('Retail ${money(p.price)}', style: t(10, w: FontWeight.w500, c: K.muted))])),
                            SizedBox(
                              width: 120,
                              child: TextFormField(
                                key: ValueKey('${widget.list.id}-${p.id}'),
                                initialValue: current[p.id] == null ? '' : current[p.id]!.toStringAsFixed(0),
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                textAlign: TextAlign.right,
                                style: t(13, w: FontWeight.w600),
                                decoration: dec(null, hint: 'retail'),
                                onChanged: (v) => edits[p.id!] = v,
                              ),
                            ),
                          ]),
                        ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: LimeButton(edits.isEmpty ? 'Nothing changed' : 'Save ${edits.length} change${edits.length == 1 ? '' : 's'}', icon: Ic.check, busy: busy, onTap: edits.isEmpty ? null : () async {
                    setState(() => busy = true);
                    for (final e in edits.entries) {
                      await s.repo.setListPrice(widget.list.id, e.key, parseMoney(e.value));
                    }
                    final m = await s.repo.priceMap(widget.list.id);
                    if (s.priceListId == widget.list.id) await s.setPriceList(widget.list.id);
                    if (mounted) {
                      setState(() { current = m; edits.clear(); busy = false; });
                      toast(context, 'Prices saved');
                    }
                  }),
                ),
              ]),
            ),
    );
  }
}
