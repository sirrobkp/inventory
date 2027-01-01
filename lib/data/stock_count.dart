import 'package:sqflite/sqflite.dart';

import 'models.dart';

/// Stock counting. A count is a session (the whole shop or one category). Each counted product keeps what the app
/// believed was in stock at the moment it was counted, so sales made afterwards do not spoil the result: approving
/// applies the DIFFERENCE, it does not overwrite the stock.

const countReasons = ['Count correction', 'Damaged', 'Expired', 'Missing / theft', 'Receiving mistake', 'Internal use'];
const allProducts = 'All products';

double _g(Object? v) => (v as num?)?.toDouble() ?? 0;
double _r3(double v) => (v * 1000).round() / 1000;

class StockCount {
  StockCount({required this.id, required this.scope, required this.countedBy, required this.startedAt, required this.finishedAt, required this.done, required this.items, required this.valueDiff});
  final int id, items;
  final String scope, countedBy;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final bool done;
  final double valueDiff;
}

class CountLine {
  CountLine({required this.productId, required this.name, required this.unit, required this.counted, required this.expected, required this.cost, required this.reason, required this.soldDuring});
  final int productId;
  final String name, unit, reason;
  final double counted, expected, cost;

  /// The product was sold or received while it was being counted, so the figure is worth checking again.
  final bool soldDuring;
  double get diff => _r3(counted - expected);
  double get diffValue => diff * cost;
}

Future<int> startCount(Database db, String scope, String countedBy) => db.insert('stock_counts', {'scope': scope, 'counted_by': countedBy, 'started_at': DateTime.now().toIso8601String(), 'status': 'open'});

Future<List<StockCount>> stockCounts(Database db) async {
  final rows = await db.rawQuery(
      'SELECT c.*, (SELECT COUNT(*) FROM stock_count_lines l WHERE l.count_id=c.id) n FROM stock_counts c ORDER BY (c.status=\'open\') DESC, c.id DESC LIMIT 50');
  return [
    for (final r in rows)
      StockCount(
        id: r['id'] as int,
        scope: (r['scope'] as String?) ?? allProducts,
        countedBy: (r['counted_by'] as String?) ?? '',
        startedAt: DateTime.parse(r['started_at'] as String),
        finishedAt: DateTime.tryParse((r['finished_at'] as String?) ?? ''),
        done: r['status'] == 'done',
        items: (r['n'] as num).toInt(),
        valueDiff: _g(r['value_diff']),
      )
  ];
}

Future<void> _requireOpen(DatabaseExecutor d, int countId) async {
  final c = await d.query('stock_counts', columns: ['status'], where: 'id=?', whereArgs: [countId]);
  if (c.isEmpty || c.first['status'] != 'open') throw StateError('This count is already closed');
}

/// Adds [qty] to a product's counted total, or sets the total when [replace] is true. Returns the new total.
Future<double> addCount(Database db, int countId, int productId, double qty, {bool replace = false}) => db.transaction((t) async {
      await _requireOpen(t, countId);
      final p = await t.query('products', columns: ['stock'], where: 'id=?', whereArgs: [productId]);
      if (p.isEmpty) throw StateError('That product no longer exists');
      final now = DateTime.now().toIso8601String();
      final old = await t.query('stock_count_lines', where: 'count_id=? AND product_id=?', whereArgs: [countId, productId]);
      final total = _r3(replace || old.isEmpty ? qty : _g(old.first['counted']) + qty);
      if (total < 0) throw StateError('A count cannot be below zero');
      final values = <String, Object?>{'counted': total, 'expected': _g(p.first['stock']), 'counted_at': now};
      if (old.isEmpty) {
        await t.insert('stock_count_lines', {...values, 'count_id': countId, 'product_id': productId, 'first_at': now, 'reason': countReasons.first});
      } else {
        await t.update('stock_count_lines', values, where: 'count_id=? AND product_id=?', whereArgs: [countId, productId]);
      }
      return total;
    });

/// Takes a product out of the count ("not counted").
Future<void> removeCountLine(Database db, int countId, int productId) => db.transaction((t) async {
      await _requireOpen(t, countId);
      await t.delete('stock_count_lines', where: 'count_id=? AND product_id=?', whereArgs: [countId, productId]);
    });

Future<void> setCountReason(Database db, int countId, int productId, String reason) async {
  await db.update('stock_count_lines', {'reason': reason}, where: 'count_id=? AND product_id=?', whereArgs: [countId, productId]);
}

/// Counted products, the most recently counted first.
Future<List<CountLine>> countLines(Database db, int countId) async {
  final rows = await db.rawQuery(
      'SELECT l.*, p.name, p.unit, p.cost AS cost_now, '
      '(SELECT COUNT(*) FROM stock_movements m WHERE m.product_id=l.product_id AND m.created_at>=l.first_at AND m.created_at<=l.counted_at) moved '
      'FROM stock_count_lines l JOIN products p ON p.id=l.product_id WHERE l.count_id=? ORDER BY l.counted_at DESC, l.rowid DESC',
      [countId]);
  return [
    for (final r in rows)
      CountLine(
        productId: r['product_id'] as int,
        name: r['name'] as String,
        unit: (r['unit'] as String?) ?? 'pc',
        counted: _g(r['counted']),
        expected: _g(r['expected']),
        cost: _g(r['cost'] ?? r['cost_now']),
        reason: (r['reason'] as String?) ?? countReasons.first,
        soldDuring: _g(r['moved']) > 0,
      )
  ];
}

/// Products of this count's scope that nobody has counted yet. They are never changed by approving.
Future<List<Product>> uncounted(Database db, int countId, String scope) async {
  final all = scope == allProducts;
  final rows = await db.rawQuery(
      'SELECT * FROM products WHERE active=1 ${all ? '' : 'AND category=? '}AND id NOT IN (SELECT product_id FROM stock_count_lines WHERE count_id=?) ORDER BY name COLLATE NOCASE',
      [if (!all) scope, countId]);
  return rows.map(Product.fromMap).toList();
}

/// Applies every difference to stock and closes the count. Returns the number of products changed.
Future<int> applyCount(Database db, int countId) => db.transaction((t) async {
      await _requireOpen(t, countId);
      final now = DateTime.now().toIso8601String();
      final lines = await t.query('stock_count_lines', where: 'count_id=?', whereArgs: [countId]);
      var changed = 0;
      var value = 0.0;
      for (final l in lines) {
        final pid = l['product_id'] as int;
        final p = await t.query('products', columns: ['stock', 'cost'], where: 'id=?', whereArgs: [pid]);
        if (p.isEmpty) continue;
        final cost = _g(p.first['cost']);
        // keep the cost used, so that the history still shows the same value later
        await t.update('stock_count_lines', {'cost': cost}, where: 'count_id=? AND product_id=?', whereArgs: [countId, pid]);
        final diff = _r3(_g(l['counted']) - _g(l['expected']));
        if (diff == 0) continue;
        changed++;
        value += diff * cost;
        final newStock = _r3(_g(p.first['stock']) + diff);
        await t.rawUpdate('UPDATE products SET stock=?, updated_at=? WHERE id=?', [newStock, now, pid]);
        await t.insert('stock_movements', {'product_id': pid, 'delta': diff, 'reason': 'Stock count: ${l['reason']}', 'ref': 'COUNT-$countId', 'created_at': now, 'kind': 'adjust', 'value': (diff * cost * 100).round() / 100});
        if (diff < 0) await _trimBatches(t, pid, newStock);
      }
      await t.update('stock_counts', {'status': 'done', 'finished_at': now, 'value_diff': (value * 100).round() / 100}, where: 'id=?', whereArgs: [countId]);
      return changed;
    });

/// Batches must not hold more than the stock that is left; the soonest-expiring ones are reduced first.
Future<void> _trimBatches(DatabaseExecutor t, int productId, double stock) async {
  final rows = await t.query('batches', where: 'product_id=? AND qty_remaining>0', whereArgs: [productId], orderBy: "(expiry=''), expiry, id");
  var excess = rows.fold<double>(0, (a, b) => a + _g(b['qty_remaining'])) - (stock < 0 ? 0 : stock);
  for (final b in rows) {
    if (excess <= 1e-9) break;
    final have = _g(b['qty_remaining']);
    final take = have < excess ? have : excess;
    await t.rawUpdate('UPDATE batches SET qty_remaining=? WHERE id=?', [_r3(have - take), b['id']]);
    excess -= take;
  }
}

/// Throws an unfinished count away without touching stock.
Future<void> discardCount(Database db, int countId) => db.transaction((t) async {
      await _requireOpen(t, countId);
      await t.delete('stock_count_lines', where: 'count_id=?', whereArgs: [countId]);
      await t.delete('stock_counts', where: 'id=?', whereArgs: [countId]);
    });
