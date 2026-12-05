import 'dart:convert';
import 'dart:io';

import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/import_logic.dart';
import '../data/tax.dart';
import '../services/share_helper.dart';
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';

const _sampleCsv = '''Barcode,Name,Category,Unit,Selling Price (incl VAT),Cost Price,Opening Stock,Reorder Level,VAT,Other Barcodes,Carton Barcode,Units per Carton,PLU,price:Wholesale
6201234567893,Sugar 1kg White,Groceries,pc,2800,2100,120,24,E,,6201234567909,12,,2600
6209876543210,Cooking Oil 5L,Groceries,pc,28500,24000,40,10,A,6209876543227,,,,27000
,Tomatoes (loose),Fresh produce,kg,4000,2500,50,10,E,,,,000045,
''';

/// Spreadsheet import (CSV or .xlsx). Columns are recognised by their names; you see exactly what was matched before importing.
class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key});
  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  String? fileName, error;
  List<String> headers = [];
  ImportCols? cols;
  List<ImportRow> rows = [];
  bool update = true, setStock = false, busy = false;

  String _cell(Data? d) {
    final v = d?.value;
    if (v == null) return '';
    if (v is IntCellValue) return '${v.value}';
    if (v is DoubleCellValue) {
      final x = v.value;
      return x == x.roundToDouble() ? x.toInt().toString() : x.toString();
    }
    if (v is TextCellValue) return v.value.toString();
    return v.toString();
  }

  List<List<String>> _readXlsx(List<int> bytes) {
    final ex = Excel.decodeBytes(bytes);
    final sheet = ex.tables.values.first;
    return [for (final r in sheet.rows) [for (final c in r) _cell(c)]].where((r) => r.any((x) => x.trim().isNotEmpty)).toList();
  }

  Future<void> _pick() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any);
    final path = r?.files.single.path;
    if (path == null) return;
    try {
      final lower = path.toLowerCase();
      final List<List<String>> grid;
      if (lower.endsWith('.xlsx')) {
        grid = _readXlsx(await File(path).readAsBytes());
      } else if (lower.endsWith('.xls')) {
        throw 'Old .xls files are not supported: save the sheet as .xlsx or CSV first';
      } else {
        grid = parseCsv(utf8.decode(await File(path).readAsBytes(), allowMalformed: true));
      }
      if (grid.length < 2) throw 'The file has no data rows';
      final c = mapHeaders(grid.first);
      setState(() {
        fileName = path.split(Platform.pathSeparator).last;
        headers = grid.first;
        cols = c;
        rows = buildImportRows(grid, c);
        error = (!c.has('name') || !c.has('price')) ? 'Could not find a ${!c.has('name') ? 'product name' : 'selling price'} column. Rename the column header (e.g. "Name", "Selling Price") and pick the file again.' : null;
      });
    } catch (e) {
      setState(() { error = '$e'; rows = []; cols = null; fileName = null; });
    }
  }

  Future<void> _sample() async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/kibo_products_sample.csv');
    await f.writeAsString(_sampleCsv);
    if (mounted) await shareFile(context, f.path);
  }

  Future<void> _run(AppState s) async {
    setState(() => busy = true);
    try {
      final res = await s.repo.importProducts(rows, updateExisting: update, setStock: setStock);
      await s.refresh();
      if (!mounted) return;
      setState(() => busy = false);
      await showDialog(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Import finished', style: t(16, w: FontWeight.w800)),
          content: SingleChildScrollView(
            child: Text('${res.created} created\n${res.updated} updated\n${res.skipped} skipped (already exist)\n${res.errors.length} problem${res.errors.length == 1 ? '' : 's'}${res.errors.isEmpty ? '' : '\n\n${res.errors.take(15).join('\n')}${res.errors.length > 15 ? '\n...' : ''}'}', style: t(12, w: FontWeight.w500, c: K.muted, h: 1.6)),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text('OK', style: t(12, c: K.lime)))],
        ),
      );
      if (mounted && res.errors.isEmpty) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        toast(context, 'Import failed: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final valid = rows.where((r) => r.error == null).toList();
    final bad = rows.where((r) => r.error != null).toList();
    final c = cols;
    const labels = {'barcode': 'Barcode', 'sku': 'SKU', 'name': 'Name', 'category': 'Category', 'unit': 'Unit', 'price': 'Selling price', 'cost': 'Cost', 'stock': 'Stock', 'reorder': 'Reorder level', 'vat': 'VAT class', 'extraBarcodes': 'Other barcodes', 'cartonBarcode': 'Carton barcode', 'cartonQty': 'Units per carton', 'plu': 'Scale PLU'};
    return Scaffold(
      appBar: AppBar(title: Text('Import products', style: t(18, w: FontWeight.w800))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 30), children: [
        Text('Use an Excel (.xlsx) or CSV file with one product per row. Columns are recognised by their names; you review the match before anything is saved. Prices are VAT-inclusive; cost is excluding VAT.', style: t(11, w: FontWeight.w500, c: K.muted, h: 1.5)),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: LimeButton(fileName == null ? 'Choose file' : 'Choose another file', icon: Ic.upload, onTap: _pick)),
          const SizedBox(width: 10),
          Expanded(child: LimeButton('Sample CSV', icon: Ic.table, outline: true, onTap: _sample)),
        ]),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: t(11, w: FontWeight.w600, c: K.danger, h: 1.4))),
        if (c != null && fileName != null) ...[
          const SizedBox(height: 18),
          Text('$fileName', style: t(13)),
          const SizedBox(height: 4),
          Text('${rows.length} data rows  -  ${valid.length} ready  -  ${bad.length} with problems', style: t(11, w: FontWeight.w500, c: K.muted)),
          const SizedBox(height: 12),
          Text('COLUMNS RECOGNISED', style: t(10, w: FontWeight.w800, c: K.muted, ls: 1.6)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in c.idx.entries) Badge2('${labels[e.key] ?? e.key} < ${headers[e.value]}'),
            for (final e in c.priceLists.entries) Badge2('Price list ${e.key} < ${headers[e.value]}'),
          ]),
          const SizedBox(height: 8),
          Text('Not found (optional): ${labels.entries.where((e) => !c.has(e.key)).map((e) => e.value).join(', ')}', style: t(10, w: FontWeight.w500, c: K.dim, h: 1.4)),
          if (!c.has('barcode') && !c.has('sku')) Padding(padding: const EdgeInsets.only(top: 8), child: Text('No barcode or SKU column: existing products cannot be matched, so every row is created as a new product.', style: t(10, w: FontWeight.w600, c: K.amber, h: 1.4))),
          if (bad.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('PROBLEMS (these rows are skipped)', style: t(10, w: FontWeight.w800, c: K.danger, ls: 1.4)),
            const SizedBox(height: 6),
            for (final r in bad.take(6)) Text('Row ${r.rowNo}: ${r.error}', style: t(10, w: FontWeight.w500, c: K.muted)),
            if (bad.length > 6) Text('and ${bad.length - 6} more', style: t(10, w: FontWeight.w500, c: K.dim)),
          ],
          const SizedBox(height: 14),
          Text('PREVIEW', style: t(10, w: FontWeight.w800, c: K.muted, ls: 1.6)),
          const SizedBox(height: 8),
          for (final r in valid.take(5))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Glass(
                radius: 16,
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t(12)), Text('${r.barcode.isEmpty ? 'no barcode' : r.barcode}  -  ${r.category}  -  VAT ${r.tax}${r.cartonQty > 1 ? '  -  carton x${fmtQty(r.cartonQty)}' : ''}', style: t(10, w: FontWeight.w500, c: K.muted))])),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [Text(money(r.price), style: t(12, c: K.lime)), if (r.stock != null) Text('stock ${fmtQty(r.stock!)}', style: t(10, w: FontWeight.w500, c: K.muted))]),
                ]),
              ),
            ),
          const SizedBox(height: 8),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('Update products that already exist', style: t(13)), subtitle: Text('Matched by barcode, extra barcode or SKU. Off = existing products are skipped.', style: t(10, w: FontWeight.w500, c: K.muted)), value: update, onChanged: (v) => setState(() => update = v)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('Set stock from the file for existing products', style: t(13)), subtitle: Text('Records a stock adjustment to match the file (a stock count). New products always get their opening stock.', style: t(10, w: FontWeight.w500, c: K.muted)), value: setStock, onChanged: (v) => setState(() => setStock = v)),
          const SizedBox(height: 10),
          LimeButton('Import ${valid.length} product${valid.length == 1 ? '' : 's'}', icon: Ic.check, busy: busy, onTap: valid.isEmpty ? null : () => _run(s)),
        ],
      ]),
    );
  }
}
