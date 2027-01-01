import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/scan.dart';
import 'expiry_screen.dart';
import 'icons.dart';
import 'import_screen.dart';
import 'labels_screen.dart';
import 'pricelists_screen.dart';
import 'promotions_screen.dart';
import 'receive_screen.dart';
import 'responsive.dart';
import 'stock_count_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Supermarket tools: import, receive by scanning, labels, promotions, price lists, expiry, weighing-scale labels.
class StockToolsScreen extends StatelessWidget {
  const StockToolsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final items = <(IconData, String, String, Widget?, String?)>[
      (Ic.clipboardCheck, 'Stock count', 'Count by scanning, review the differences, then update stock', const StockCountsScreen(), null),
      (Ic.upload, 'Import products', 'Load your catalogue from an Excel or CSV file', const ImportScreen(), null),
      (Ic.packagePlus, 'Receive stock by scanning', 'Scan each item or carton: known items add stock, unknown ones are created', const ReceiveScreen(), null),
      (Ic.printer, 'Print barcode labels', 'A4 sheets or label rolls; shop codes for items without a barcode', const LabelsScreen(), null),
      (Ic.zap, 'Promotions', 'Percent off, amount off or special price for a product or category', const PromotionsScreen(), '${s.promos.length} running'),
      (Ic.table, 'Price lists', 'Wholesale or other prices, chosen at the till', const PriceListsScreen(), s.priceLists.isEmpty ? null : '${s.priceLists.length}'),
      (Ic.calendarCheck, 'Expiry & batches', 'Stock that is expired or about to expire', const ExpiryScreen(), s.expiringCount == 0 ? null : '${s.expiringCount} due'),
      (Ic.scan, 'Scale labels', 'Weighing-scale barcodes for fruit, vegetables and meat', null, s.scale.enabled ? 'On' : 'Off'),
    ];
    final wide = isWide(context);
    Widget card((IconData, String, String, Widget?, String?) i) => Glass(
          radius: 22,
          padding: const EdgeInsets.all(16),
          onTap: () => i.$4 == null ? showSheet(context, const ScaleSettingsSheet()) : Navigator.push(context, pageRoute(i.$4!)),
          child: Row(children: [
            Container(width: 44, height: 44, decoration: BoxDecoration(color: const Color(0x1AC9FF55), borderRadius: BorderRadius.circular(14)), child: Icon(i.$1, size: 19, color: K.lime)),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(i.$2, style: t(14)), const SizedBox(height: 3), Text(i.$3, style: t(10, w: FontWeight.w500, c: K.muted, h: 1.3))])),
            if (i.$5 != null) Badge2(i.$5!, color: i.$5!.contains('due') ? K.amber : K.lime),
            const SizedBox(width: 6),
            const Icon(Ic.chevron, color: K.dim),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: Text('Stock tools', style: t(18, w: FontWeight.w800))),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: wide
            ? GridView.count(crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 3.4, children: [for (final i in items) card(i)])
            : ListView(children: [for (final i in items) Padding(padding: const EdgeInsets.only(bottom: 12), child: card(i))]),
      ),
    );
  }
}

/// Configure how the shop's label scale encodes products, with a live test.
class ScaleSettingsSheet extends StatefulWidget {
  const ScaleSettingsSheet({super.key});
  @override
  State<ScaleSettingsSheet> createState() => _ScaleSettingsSheetState();
}

class _ScaleSettingsSheetState extends State<ScaleSettingsSheet> {
  late final c = context.read<AppState>().cfg;
  late bool on = c['scale_on'] == '1';
  late String mode = c['scale_mode'] == 'price' ? 'price' : 'weight';
  late bool strict = c['scale_strict'] != '0';
  late final prefix = TextEditingController(text: c['scale_prefix'] ?? '2');
  late final plu = TextEditingController(text: c['scale_plu_len'] ?? '6');
  late final value = TextEditingController(text: c['scale_value_len'] ?? '5');
  late final divisor = TextEditingController(text: c['scale_divisor'] ?? (mode == 'price' ? '1' : '1000'));
  final test = TextEditingController();

  ScaleConfig get cfg => ScaleConfig(enabled: true, prefix: prefix.text.trim(), pluLen: int.tryParse(plu.text) ?? 0, valueLen: int.tryParse(value.text) ?? 0, mode: mode, divisor: double.tryParse(divisor.text) ?? 1, strictCheck: strict);

  @override
  Widget build(BuildContext context) {
    final k = cfg;
    final read = test.text.trim().isEmpty ? null : parseScaleLabel(test.text.trim(), k);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Weighing-scale labels', style: t(18, w: FontWeight.w800)),
      const SizedBox(height: 6),
      Text('Label scales print an EAN-13 like [prefix][PLU][weight or price][check digit]. Tell the app the layout your scale uses, then give each weighed product its PLU (Stock > product > Barcodes & packs > Scale PLU).', style: t(11, w: FontWeight.w500, c: K.muted, h: 1.5)),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('Read scale labels', style: t(13)), value: on, onChanged: (v) => setState(() => on = v)),
      Wrap(spacing: 8, children: [Chip2('Label holds WEIGHT', selected: mode == 'weight', onTap: () => setState(() { mode = 'weight'; divisor.text = '1000'; })), Chip2('Label holds PRICE', selected: mode == 'price', onTap: () => setState(() { mode = 'price'; divisor.text = '1'; }))]),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: TextField(controller: prefix, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, style: t(13, w: FontWeight.w500), decoration: dec('Prefix digits'))),
        const SizedBox(width: 8),
        Expanded(child: TextField(controller: plu, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, style: t(13, w: FontWeight.w500), decoration: dec('PLU length'))),
        const SizedBox(width: 8),
        Expanded(child: TextField(controller: value, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, style: t(13, w: FontWeight.w500), decoration: dec('Value length'))),
      ]),
      const SizedBox(height: 10),
      TextField(controller: divisor, onChanged: (_) => setState(() {}), keyboardType: const TextInputType.numberWithOptions(decimal: true), style: t(13, w: FontWeight.w500), decoration: dec(mode == 'weight' ? 'Divide value by (1000 = grams to kg)' : 'Divide value by (1 = whole TZS)')),
      if (!k.valid) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Prefix + PLU + value lengths must add up to 12 (the 13th digit is the check digit).', style: t(10, w: FontWeight.w600, c: K.amber))),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('Reject labels with a wrong check digit', style: t(12)), value: strict, onChanged: (v) => setState(() => strict = v)),
      const SizedBox(height: 4),
      TextField(controller: test, onChanged: (_) => setState(() {}), style: t(13, w: FontWeight.w500), decoration: dec('Test: type or scan a label barcode')),
      if (test.text.trim().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(read == null ? 'Not recognised with these settings' : 'PLU ${read.plu}  -  ${mode == 'weight' ? '${read.value} kg' : 'TZS ${read.value.toStringAsFixed(0)}'}', style: t(11, w: FontWeight.w700, c: read == null ? K.danger : K.lime))),
      const SizedBox(height: 14),
      LimeButton('Save', icon: Ic.check, onTap: () async {
        await context.read<AppState>().saveCfg({'scale_on': on ? '1' : '0', 'scale_mode': mode, 'scale_prefix': prefix.text.trim(), 'scale_plu_len': plu.text.trim(), 'scale_value_len': value.text.trim(), 'scale_divisor': divisor.text.trim(), 'scale_strict': strict ? '1' : '0'});
        if (context.mounted) Navigator.pop(context);
      }),
    ]);
  }
}
