import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/promo.dart';
import '../data/repo.dart';
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';

class PromotionsScreen extends StatefulWidget {
  const PromotionsScreen({super.key});
  @override
  State<PromotionsScreen> createState() => _PromotionsScreenState();
}

class _PromotionsScreenState extends State<PromotionsScreen> {
  int rev = 0;

  String _status(Promo p, String today) {
    if (!p.active) return 'Off';
    if (p.start != null && p.start!.compareTo(today) > 0) return 'Scheduled';
    if (p.end != null && p.end!.compareTo(today) < 0) return 'Ended';
    return 'Running';
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final today = dayFmt.format(DateTime.now());
    return Scaffold(
      appBar: AppBar(title: Text('Promotions', style: t(18, w: FontWeight.w800)), actions: [IconBtn(Ic.plus, size: 40, onTap: () async { await showSheet(context, const PromoForm()); setState(() => rev++); }), const SizedBox(width: 14)]),
      body: FutureBuilder<List<Promo>>(
        key: ValueKey(rev),
        future: s.repo.promotions(),
        builder: (_, snap) {
          final list = snap.data ?? [];
          if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: K.lime));
          if (list.isEmpty) return const Empty('No promotions yet.\nTap + to discount a product or a whole category.');
          return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 30), children: [
            Text('The cheapest valid price wins when several promotions apply. Promotions are applied automatically at the till and printed on the receipt.', style: t(10, w: FontWeight.w500, c: K.dim, h: 1.4)),
            const SizedBox(height: 12),
            for (final p in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Glass(
                  radius: 20,
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.name, style: t(13)),
                        const SizedBox(height: 4),
                        Text('${p.label}  -  ${p.productId != null ? (s.products.where((x) => x.id == p.productId).map((x) => x.name).firstOrNull ?? 'product') : (p.category == '*' ? 'everything' : 'category ${p.category}')}${p.minQty > 1 ? '  -  min ${p.minQty.toStringAsFixed(0)}' : ''}', maxLines: 2, style: t(10, w: FontWeight.w500, c: K.muted, h: 1.3)),
                        Text('${p.start ?? 'now'}  to  ${p.end ?? 'no end'}', style: t(10, w: FontWeight.w500, c: K.dim)),
                      ]),
                    ),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Badge2(_status(p, today), color: _status(p, today) == 'Running' ? K.lime : (_status(p, today) == 'Scheduled' ? K.amber : K.muted)),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Switch(value: p.active, onChanged: (v) async {
                          await s.repo.savePromo(Promo(id: p.id, name: p.name, productId: p.productId, category: p.category, kind: p.kind, value: p.value, minQty: p.minQty, start: p.start, end: p.end, active: v));
                          await s.refresh();
                          setState(() => rev++);
                        }),
                        IconButton(icon: const Icon(Ic.trash, size: 16, color: K.dim), onPressed: () async {
                          await s.repo.deletePromo(p.id!);
                          await s.refresh();
                          setState(() => rev++);
                        }),
                      ]),
                    ]),
                  ]),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

class PromoForm extends StatefulWidget {
  const PromoForm({super.key});
  @override
  State<PromoForm> createState() => _PromoFormState();
}

class _PromoFormState extends State<PromoForm> {
  final name = TextEditingController();
  final value = TextEditingController();
  final minQty = TextEditingController(text: '1');
  String scope = 'product', kind = 'percent';
  int? productId;
  String? category;
  DateTime? start, end;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final f = DateFormat('d MMM yyyy');
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('New promotion', style: t(18, w: FontWeight.w800)),
      const SizedBox(height: 14),
      TextField(controller: name, style: t(13, w: FontWeight.w500), decoration: dec('Name (shown on the receipt)')),
      const SizedBox(height: 12),
      Wrap(spacing: 8, children: [Chip2('One product', selected: scope == 'product', onTap: () => setState(() => scope = 'product')), Chip2('A category', selected: scope == 'category', onTap: () => setState(() => scope = 'category')), Chip2('Everything', selected: scope == 'all', onTap: () => setState(() => scope = 'all'))]),
      const SizedBox(height: 10),
      if (scope == 'product')
        DropdownButtonFormField<int>(initialValue: productId, isExpanded: true, dropdownColor: K.sheet, decoration: dec('Product'), style: t(13, w: FontWeight.w500), items: [for (final p in s.products) DropdownMenuItem(value: p.id, child: Text(p.name, overflow: TextOverflow.ellipsis))], onChanged: (v) => setState(() => productId = v)),
      if (scope == 'category')
        DropdownButtonFormField<String>(initialValue: category, isExpanded: true, dropdownColor: K.sheet, decoration: dec('Category'), style: t(13, w: FontWeight.w500), items: [for (final c in s.categories) DropdownMenuItem(value: c, child: Text(c))], onChanged: (v) => setState(() => category = v)),
      const SizedBox(height: 12),
      Wrap(spacing: 8, children: [Chip2('Percent off', selected: kind == 'percent', onTap: () => setState(() => kind = 'percent')), Chip2('TZS off each', selected: kind == 'amount', onTap: () => setState(() => kind = 'amount')), Chip2('Special price', selected: kind == 'fixed', onTap: () => setState(() => kind = 'fixed'))]),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: TextField(controller: value, keyboardType: const TextInputType.numberWithOptions(decimal: true), style: t(13, w: FontWeight.w500), decoration: dec(kind == 'percent' ? 'Percent (e.g. 10)' : 'Amount (TZS)'))),
        const SizedBox(width: 10),
        Expanded(child: TextField(controller: minQty, keyboardType: const TextInputType.numberWithOptions(decimal: true), style: t(13, w: FontWeight.w500), decoration: dec('Minimum quantity'))),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: GestureDetector(onTap: () async { final d = await pickDate(context, start); if (d != null) setState(() => start = d); }, child: Glass(radius: 16, padding: const EdgeInsets.all(14), child: Text(start == null ? 'Starts: now' : 'Starts: ${f.format(start!)}', style: t(12))))),
        const SizedBox(width: 10),
        Expanded(child: GestureDetector(onTap: () async { final d = await pickDate(context, end); if (d != null) setState(() => end = d); }, child: Glass(radius: 16, padding: const EdgeInsets.all(14), child: Text(end == null ? 'Ends: no end' : 'Ends: ${f.format(end!)}', style: t(12))))),
      ]),
      const SizedBox(height: 16),
      LimeButton('Save promotion', icon: Ic.check, onTap: () async {
        final v = double.tryParse(value.text);
        if (name.text.trim().isEmpty || v == null || v <= 0) return toast(context, 'Enter a name and a value');
        if (scope == 'product' && productId == null) return toast(context, 'Choose the product');
        if (scope == 'category' && category == null) return toast(context, 'Choose the category');
        if (kind == 'percent' && v > 100) return toast(context, 'Percent cannot be more than 100');
        await s.repo.savePromo(Promo(name: name.text.trim(), productId: scope == 'product' ? productId : null, category: scope == 'product' ? null : (scope == 'all' ? '*' : category), kind: kind, value: v, minQty: double.tryParse(minQty.text) ?? 1, start: start == null ? null : dayFmt.format(start!), end: end == null ? null : dayFmt.format(end!)));
        await s.refresh();
        if (context.mounted) Navigator.pop(context);
      }),
    ]);
  }
}
