/// Barcode helpers: EAN-13 check digit and weighing-scale ("variable measure") labels.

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
