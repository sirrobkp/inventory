import 'models.dart';
import 'tax.dart';

/// A promotion on a product (productId) or a whole category (category; '*' = everything).
class Promo {
  Promo({this.id, required this.name, this.productId, this.category, this.kind = 'percent', required this.value, this.minQty = 1, this.start, this.end, this.active = true});
  final int? id, productId;
  final String name, kind; // kind: percent | amount (off per unit) | fixed (new unit price)
  final String? category, start, end; // yyyy-MM-dd, inclusive; null = open ended
  final double value, minQty;
  final bool active;

  factory Promo.fromMap(Map<String, Object?> m) => Promo(
        id: m['id'] as int?,
        name: (m['name'] as String?) ?? '',
        productId: m['product_id'] as int?,
        category: (m['category'] as String?)?.isEmpty == true ? null : m['category'] as String?,
        kind: (m['kind'] as String?) ?? 'percent',
        value: ((m['value'] as num?) ?? 0).toDouble(),
        minQty: ((m['min_qty'] as num?) ?? 1).toDouble(),
        start: (m['start_date'] as String?)?.isEmpty == true ? null : m['start_date'] as String?,
        end: (m['end_date'] as String?)?.isEmpty == true ? null : m['end_date'] as String?,
        active: (m['active'] as int? ?? 1) == 1,
      );

  Map<String, Object?> toMap() => {if (id != null) 'id': id, 'name': name, 'product_id': productId, 'category': category ?? '', 'kind': kind, 'value': value, 'min_qty': minQty, 'start_date': start ?? '', 'end_date': end ?? '', 'active': active ? 1 : 0};

  bool runsOn(String day) => active && (start == null || start!.compareTo(day) <= 0) && (end == null || end!.compareTo(day) >= 0);

  double? unitPrice(double base) {
    final x = switch (kind) {
      'percent' => base * (1 - value / 100),
      'amount' => base - value,
      'fixed' => value,
      _ => null,
    };
    return x == null ? null : r2(x < 0 ? 0 : x);
  }

  String get label => kind == 'percent' ? '${value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1)}% off' : (kind == 'amount' ? 'TZS ${value.toStringAsFixed(0)} off' : 'TZS ${value.toStringAsFixed(0)} each');
}

class PriceChoice {
  const PriceChoice(this.price, this.promo);
  final double price;
  final String promo; // name of the promotion applied, or ''
}

/// The lowest price among [base] and every promotion that applies to [p] at quantity [qty] on [day] (yyyy-MM-dd).
PriceChoice bestPrice({required double base, required Product p, required double qty, required List<Promo> promos, required String day}) {
  var best = base;
  var name = '';
  for (final pr in promos) {
    if (!pr.runsOn(day) || qty + 1e-9 < pr.minQty) continue;
    final hits = pr.productId != null ? pr.productId == p.id : (pr.category == '*' || (pr.category != null && pr.category == p.category));
    if (!hits) continue;
    final x = pr.unitPrice(base);
    if (x != null && x < best) {
      best = x;
      name = pr.name;
    }
  }
  return PriceChoice(best, name);
}
