/// Barcode helpers: EAN-13 check digit and weighing-scale ("variable measure") labels.

bool _validGtin(String s) {
  var sum = 0;
  for (var i = 0; i < s.length - 1; i++) {
    final d = s.codeUnitAt(i) - 48;
    sum += (s.length - 2 - i).isEven ? d * 3 : d;
  }
  return (10 - sum % 10) % 10 == s.codeUnitAt(s.length - 1) - 48;
}

/// The camera sometimes "reads" a code that is not there: part of a long barcode, or printing and stripes that happen to
/// look like one. A code that is already saved in the shop is accepted at once. An unfamiliar one must be read the same
/// way more than once, because a real barcode repeats and a misread rarely does. [format] is the camera library's name for the barcode type.
class ScanConfirm {
  /// Readings further apart than this do not add up.
  static const window = Duration(milliseconds: 900);
  final _hits = <String, (int, DateTime)>{};

  /// Barcode types with no check of their own, which misread the most.
  static const _weak = {'itf', 'codabar', 'code39', 'code93'};

  static bool plausible(String raw, String format) {
    final s = raw.trim();
    // too short to be a product code: usually a fragment
    if (_weak.contains(format) && s.length < 6) return false;
    // carton codes (ITF-14) carry a check digit
    if (format == 'itf' && s.length == 14 && !_validGtin(s)) return false;
    if ((format == 'ean13' || format == 'ean8' || format == 'upcA') && RegExp(r'^\d+$').hasMatch(s) && !_validGtin(s)) return false;
    return true;
  }

  static int readingsNeeded(String format) {
    return _weak.contains(format) ? 3 : 2;
  }

  /// Call for every reading. True once the code can be trusted: at once when [known], else after repeated readings.
  bool accept(String raw, String format, DateTime now, {bool known = false}) {
    if (known) return true; // a misread will not happen to match a code saved in the shop
    if (!plausible(raw, format)) return false;
    _hits.removeWhere((_, v) => now.difference(v.$2) > window);
    final n = (_hits[raw]?.$1 ?? 0) + 1;
    _hits[raw] = (n, now);
    return n >= readingsNeeded(format);
  }
}

/// The product number inside a scanned code. Medicine packs often carry a GS1 code (DataMatrix or GS1-128) holding
/// product number + expiry + batch + serial; only the product number (GTIN) identifies the product.
/// Anything else is returned unchanged.
String productCode(String raw) {
  final s = raw.trim().replaceFirst(RegExp(r'^\](C1|d2|Q3|e0)'), '').replaceFirst(RegExp('^\u001d'), '');
  final m = RegExp(r'^(?:01|\(01\))(\d{14})').firstMatch(s) ?? RegExp(r'^https?://\S+/01/(\d{14})(?:[/?#]|$)').firstMatch(s);
  final gtin = m?.group(1);
  if (gtin == null || !_validGtin(gtin)) return raw.trim();
  if (gtin.startsWith('000000')) return gtin.substring(6); // EAN-8
  return gtin.startsWith('0') ? gtin.substring(1) : gtin; // EAN-13 as printed under the bars
}

/// The ways one product number can be written (UPC-A / EAN-13 / GTIN-14 differ only by leading zeros).
List<String> codeVariants(String raw) {
  final c = productCode(raw);
  final out = <String>{raw.trim(), c};
  if (RegExp(r'^\d{12,14}$').hasMatch(c)) {
    final full = c.padLeft(14, '0');
    for (var n = 14; n >= 12; n--) {
      if (full.substring(0, 14 - n).replaceAll('0', '').isEmpty) out.add(full.substring(14 - n));
    }
  }
  return out.toList();
}

/// Expiry date and batch number carried in a medicine's GS1 code. Either may be missing.
class PackInfo {
  const PackInfo({this.expiry, this.batch = ''});
  final DateTime? expiry;
  final String batch;
  bool get isEmpty => expiry == null && batch.isEmpty;
}

/// GS1 dates are YYMMDD; day 00 means the last day of that month.
DateTime? _gs1Date(String v) {
  if (!RegExp(r'^\d{6}$').hasMatch(v)) return null;
  final y = 2000 + int.parse(v.substring(0, 2)), m = int.parse(v.substring(2, 4)), d = int.parse(v.substring(4, 6));
  if (m < 1 || m > 12) return null;
  final last = DateTime(y, m + 1, 0).day;
  if (d > last) return null;
  return DateTime(y, m, d == 0 ? last : d);
}

PackInfo readPack(String raw) {
  var s = raw.trim().replaceFirst(RegExp(r'^\](C1|d2|Q3|e0)'), '').replaceFirst(RegExp('^\\u001d'), '');
  DateTime? expiry;
  var batch = '';
  if (s.startsWith('(')) {
    for (final m in RegExp(r'\((\d{2})\)([^(\u001d]*)').allMatches(s)) {
      if (m[1] == '17') expiry = _gs1Date(m[2]!);
      if (m[1] == '10') batch = m[2]!.trim();
    }
    return PackInfo(expiry: expiry, batch: batch);
  }
  if (!RegExp(r'^01\d{14}').hasMatch(s) || !_validGtin(s.substring(2, 16))) return const PackInfo();
  var i = 16;
  while (i + 2 <= s.length) {
    if (s[i] == '\u001d') {
      i++;
      continue;
    }
    final ai = s.substring(i, i + 2);
    i += 2;
    if (const ['11', '13', '15', '16', '17'].contains(ai)) {
      if (i + 6 > s.length) break;
      if (ai == '17') expiry = _gs1Date(s.substring(i, i + 6));
      i += 6;
    } else if (const ['10', '21', '30', '37'].contains(ai)) {
      // variable length: ends at the separator or the end of the code
      var end = s.indexOf('\u001d', i);
      if (end < 0) end = s.length;
      if (ai == '10' && end - i <= 20) batch = s.substring(i, end);
      i = end;
    } else {
      break; // a field we do not know: stop rather than guess
    }
  }
  return PackInfo(expiry: expiry, batch: batch);
}

bool validEan13(String s) {
  if (!RegExp(r'^\d{13}$').hasMatch(s)) return false;
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    final d = s.codeUnitAt(i) - 48;
    sum += i.isEven ? d : d * 3;
  }
  return (10 - sum % 10) % 10 == s.codeUnitAt(12) - 48;
}

String ean13Complete(String twelve) {
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    final d = twelve.codeUnitAt(i) - 48;
    sum += i.isEven ? d : d * 3;
  }
  return '$twelve${(10 - sum % 10) % 10}';
}

/// How the shop's label scale encodes a product: [prefix][PLU][value][check digit] (EAN-13).
/// prefix.length + pluLen + valueLen must be 12. mode 'weight': value/divisor = kg. mode 'price': value/divisor = TZS.
class ScaleConfig {
  const ScaleConfig({this.enabled = false, this.prefix = '2', this.pluLen = 6, this.valueLen = 5, this.mode = 'weight', this.divisor = 1000, this.strictCheck = true});
  final bool enabled, strictCheck;
  final String prefix, mode;
  final int pluLen, valueLen;
  final double divisor;

  bool get valid => prefix.isNotEmpty && pluLen > 0 && valueLen > 0 && prefix.length + pluLen + valueLen == 12;

  factory ScaleConfig.fromSettings(Map<String, String> c) => ScaleConfig(
        enabled: c['scale_on'] == '1',
        prefix: (c['scale_prefix'] ?? '2').trim(),
        pluLen: int.tryParse(c['scale_plu_len'] ?? '') ?? 6,
        valueLen: int.tryParse(c['scale_value_len'] ?? '') ?? 5,
        mode: c['scale_mode'] == 'price' ? 'price' : 'weight',
        divisor: double.tryParse(c['scale_divisor'] ?? '') ?? ((c['scale_mode'] == 'price') ? 1 : 1000),
        strictCheck: c['scale_strict'] != '0',
      );
}

class ScaleRead {
  const ScaleRead(this.plu, this.value);
  final String plu;
  final double value; // kg (weight mode) or TZS (price mode)
}

ScaleRead? parseScaleLabel(String code, ScaleConfig c) {
  if (!c.enabled || !c.valid) return null;
  if (!RegExp(r'^\d{13}$').hasMatch(code) || !code.startsWith(c.prefix)) return null;
  if (c.strictCheck && !validEan13(code)) return null;
  final p0 = c.prefix.length;
  final plu = code.substring(p0, p0 + c.pluLen);
  final v = int.parse(code.substring(p0 + c.pluLen, p0 + c.pluLen + c.valueLen));
  return ScaleRead(plu, v / c.divisor);
}
