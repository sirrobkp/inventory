/// Spreadsheet import helpers (CSV text -> rows, header mapping, value parsing).

List<List<String>> parseCsv(String text) {
  if (text.startsWith('\uFEFF')) text = text.substring(1);
  final first = text.split(RegExp(r'\r?\n')).first;
  var delim = ',', best = -1;
  for (final d in [',', ';', '\t']) {
    final n = d.allMatches(first).length;
    if (n > best) {
      best = n;
      delim = d;
    }
  }
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var inQ = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (inQ) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQ = false;
        }
      } else {
        cell.write(c);
      }
    } else if (c == '"' && cell.isEmpty) {
      inQ = true; // a quote only opens a quoted field at the start of a field (so 12" pipe stays literal)
    } else if (c == delim) {
      row.add(cell.toString());
      cell.clear();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(cell.toString());
      cell.clear();
      rows.add(row);
      row = <String>[];
    } else {
      cell.write(c);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    row.add(cell.toString());
    rows.add(row);
  }
  return rows.where((r) => r.any((c) => c.trim().isNotEmpty)).toList();
}

const _fieldPatterns = <(String, String)>[
  ('cartonBarcode', r'(carton|case|pack|packet|box|outer).*(bar ?code|ean|gtin)|(bar ?code|ean|gtin).*(carton|case|pack|box|outer)'),
  ('cartonQty', r'(carton|case|pack|box|outer).*(qty|quantity|size|units|pcs)|units? per|pcs per|pack size'),
  ('extraBarcodes', r'(other|alt|alternate|additional|extra|secondary).*(bar ?code|ean)|^barcodes$'),
  ('plu', r'\bplu\b'),
  ('barcode', r'bar ?code|\bean\b|\bupc\b|\bgtin\b'),
  ('sku', r'\bsku\b|item code|product code|^code$|stock code'),
  ('name', r'name|description|product|item'),
  ('category', r'categor|department|\bdept\b|\bcat\b|group|class'),
  ('unit', r'^unit$|\buom\b|unit of measure'),
  ('cost', r'cost|buying|purchase|supplier price'),
  ('price', r'price|retail|selling|sell|rrp'),
  ('stock', r'stock|qty|quantity|on hand|opening|balance'),
  ('reorder', r'reorder|re-order|minimum|\bmin\b'),
  ('vat', r'vat|tax'),
];

class ImportCols {
  ImportCols(this.idx, this.priceLists);
  final Map<String, int> idx; // field -> column
  final Map<String, int> priceLists; // price list name -> column (header "price:Wholesale")
  bool has(String f) => idx.containsKey(f);
}

ImportCols mapHeaders(List<String> headers) {
  final idx = <String, int>{};
  final lists = <String, int>{};
  for (var c = 0; c < headers.length; c++) {
    final h = headers[c].trim().toLowerCase();
    if (h.isEmpty) continue;
    if (h.startsWith('price:') && h.length > 6) {
      lists[headers[c].trim().substring(6).trim()] = c;
      continue;
    }
    for (final (field, pattern) in _fieldPatterns) {
      if (idx.containsKey(field)) continue;
      if (RegExp(pattern).hasMatch(h)) {
        idx[field] = c;
        break;
      }
    }
  }
  return ImportCols(idx, lists);
}

double? parseMoney(String raw) {
  var s = raw.replaceAll(RegExp(r'[^0-9.,\-]'), '');
  if (s.isEmpty || s == '-') return null;
  if (s.contains(',') && s.contains('.')) {
    s = s.replaceAll(',', '');
  } else if (s.contains(',')) {
    final tail = s.length - s.lastIndexOf(',') - 1;
    s = (tail == 1 || tail == 2) && ','.allMatches(s).length == 1 ? s.replaceAll(',', '.') : s.replaceAll(',', '');
  }
  return double.tryParse(s);
}

/// A | B | C | D | E from "A", "18%", "18", "exempt", "zero rated"... (blank = A).
String vatCode(String raw) {
  final s = raw.trim().toLowerCase();
  if (s.isEmpty) return 'A';
  if (RegExp(r'^[a-e]$').hasMatch(s)) return s.toUpperCase();
  if (s.contains('exempt')) return 'E';
  if (s.contains('zero')) return 'C';
  if (s.contains('relief')) return 'D';
  if (s.contains('special')) return 'B';
  final n = double.tryParse(s.replaceAll('%', '').trim());
  if (n == null) return 'A';
  return n == 0 ? 'C' : 'A';
}

List<String> splitCodes(String raw) => raw.split(RegExp(r'[;,|/\s]+')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

class ImportRow {
  ImportRow({required this.rowNo, this.barcode = '', this.sku = '', this.name = '', this.category = 'General', this.unit = 'pc', this.price = 0, this.cost = 0, this.stock, this.reorder, this.tax = 'A', this.extraBarcodes = const [], this.cartonBarcode = '', this.cartonQty = 0, this.plu = '', this.listPrices = const {}, this.error});
  final int rowNo;
  final String barcode, sku, name, category, unit, tax, cartonBarcode, plu;
  final double price, cost, cartonQty;
  final double? stock, reorder;
  final List<String> extraBarcodes;
  final Map<String, double> listPrices;
  String? error;
}

List<ImportRow> buildImportRows(List<List<String>> rows, ImportCols c) {
  String g(List<String> r, String f) => c.has(f) && c.idx[f]! < r.length ? r[c.idx[f]!].trim() : '';
  final out = <ImportRow>[];
  for (var i = 1; i < rows.length; i++) {
    final r = rows[i];
    final name = g(r, 'name');
    final barcode = g(r, 'barcode');
    final sku = g(r, 'sku');
    final price = parseMoney(g(r, 'price'));
    String? err;
    if (name.isEmpty) err = 'Missing product name';
    if (err == null && price == null) err = 'Missing or invalid selling price';
    if (err == null && price! < 0) err = 'Negative price';
    final lp = <String, double>{};
    c.priceLists.forEach((n, col) {
      final v = col < r.length ? parseMoney(r[col]) : null;
      if (v != null && v > 0) lp[n] = v;
    });
    out.add(ImportRow(
      rowNo: i + 1,
      barcode: barcode,
      sku: sku,
      name: name,
      category: g(r, 'category').isEmpty ? 'General' : g(r, 'category'),
      unit: g(r, 'unit').isEmpty ? 'pc' : g(r, 'unit'),
      price: price ?? 0,
      cost: parseMoney(g(r, 'cost')) ?? 0,
      stock: g(r, 'stock').isEmpty ? null : parseMoney(g(r, 'stock')),
      reorder: g(r, 'reorder').isEmpty ? null : parseMoney(g(r, 'reorder')),
      tax: vatCode(g(r, 'vat')),
      extraBarcodes: splitCodes(g(r, 'extraBarcodes')),
      cartonBarcode: g(r, 'cartonBarcode'),
      cartonQty: parseMoney(g(r, 'cartonQty')) ?? 0,
      plu: g(r, 'plu'),
      listPrices: lp,
      error: err,
    ));
  }
  return out;
}
