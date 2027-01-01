import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/db.dart';
import '../data/models.dart';
import '../data/platform_info.dart';
import '../data/scan.dart';
import '../data/stock_count.dart';
import '../data/tax.dart';
import '../services/beep.dart';
import 'icons.dart';
import 'responsive.dart';
import 'scanner_listener.dart';
import 'scanner_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Digits a person would type for a quantity. Longer input is a barcode that landed in a quantity box.
double? _qty(String s) {
  final v = s.trim().replaceAll(',', '.');
  if (v.isEmpty) return 0;
  if (v.length > 7) return null;
  final n = double.tryParse(v);
  return n == null || n < 0 ? null : n;
}

const _number = TextInputType.numberWithOptions(decimal: true);
String _signed(double v) => '${v > 0 ? '+' : ''}${fmtQty(v)}';
String _signedMoney(double v) => '${v > 0 ? '+' : v < 0 ? '-' : ''}${money(v.abs())}';

// ------------------------------------------------------------------ list of counts
class StockCountsScreen extends StatefulWidget {
  const StockCountsScreen({super.key});
  @override
  State<StockCountsScreen> createState() => _StockCountsScreenState();
}

class _StockCountsScreenState extends State<StockCountsScreen> {
  List<StockCount>? counts;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await stockCounts(await Db.instance);
    if (mounted) setState(() => counts = c);
  }

  Future<void> _open(StockCount c) async {
    await Navigator.push(context, pageRoute(c.done ? CountReviewScreen(count: c) : CountScreen(count: c)));
    await _load();
  }

  Future<void> _start() async {
    final id = await showSheet<int>(context, const _NewCountSheet());
    if (id == null) return;
    await _load();
    final c = counts?.where((e) => e.id == id);
    if (mounted && c != null && c.isNotEmpty) await _open(c.first);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Stock count', style: t(18, w: FontWeight.w800))),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 30), children: [
          LimeButton('Start a new count', icon: Ic.plus, onTap: _start),
          const SizedBox(height: 14),
          if (counts != null && counts!.isEmpty) Text('Count one shelf or category at a time. Stock only changes after you review the differences and approve.', style: t(12, w: FontWeight.w500, c: K.muted, h: 1.5)),
          for (final c in counts ?? const <StockCount>[])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Glass(
                radius: 20,
                padding: const EdgeInsets.all(14),
                onTap: () => _open(c),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.scope, style: t(13)),
                      const SizedBox(height: 3),
                      Text('${DateFormat('d MMM yyyy HH:mm').format(c.startedAt)}  -  ${c.items} counted${c.countedBy.isEmpty ? '' : '  -  ${c.countedBy}'}', style: t(10, w: FontWeight.w500, c: K.muted)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Badge2(c.done ? _signedMoney(c.valueDiff) : 'Open', color: !c.done ? K.amber : c.valueDiff < 0 ? K.danger : K.lime),
                ]),
              ),
            ),
        ]),
      );
}

class _NewCountSheet extends StatefulWidget {
  const _NewCountSheet();
  @override
  State<_NewCountSheet> createState() => _NewCountSheetState();
}

class _NewCountSheetState extends State<_NewCountSheet> {
  String scope = allProducts;
  final by = TextEditingController();
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final categories = {for (final p in s.products) p.category}.toList()..sort();
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('New stock count', style: t(18, w: FontWeight.w800)),
      const SizedBox(height: 14),
      Text('WHAT ARE YOU COUNTING?', style: t(10, w: FontWeight.w800, c: K.muted, ls: 1.6)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final c in [allProducts, ...categories]) Chip2(c, selected: scope == c, onTap: () => setState(() => scope = c))]),
      const SizedBox(height: 14),
      TextField(controller: by, style: t(13, w: FontWeight.w500), decoration: dec('Counted by (name)')),
      const SizedBox(height: 16),
      LimeButton('Start counting', icon: Ic.check, busy: busy, onTap: () async {
        setState(() => busy = true);
        final id = await startCount(await Db.instance, scope, by.text.trim());
        if (context.mounted) Navigator.pop(context, id);
      }),
    ]);
  }
}

// ------------------------------------------------------------------ counting
class CountScreen extends StatefulWidget {
  const CountScreen({super.key, required this.count});
  final StockCount count;
  @override
  State<CountScreen> createState() => _CountScreenState();
}

class _CountScreenState extends State<CountScreen> {
  List<CountLine> lines = [];
  bool typeQty = false; // false: every scan adds 1 (or the carton size)
  final scan = TextEditingController();
  final focus = FocusNode();
  (int, double?)? _undo; // product and its total before the last change
  String _last = '';

  int get id => widget.count.id;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    scan.dispose();
    focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final l = await countLines(await Db.instance, id);
    if (mounted) setState(() => lines = l);
  }

  Future<double?> _totalOf(int productId) async {
    final l = await countLines(await Db.instance, id);
    for (final e in l) {
      if (e.productId == productId) return e.counted;
    }
    return null;
  }

  /// Records a quantity and returns the message to show.
  Future<String> _add(Product p, double qty, {bool replace = false}) async {
    try {
      final before = await _totalOf(p.id!);
      final total = await addCount(await Db.instance, id, p.id!, qty, replace: replace);
      _undo = (p.id!, before);
      await _load();
      final m = '${p.name}: ${fmtQty(total)} ${p.unit}';
      if (mounted) setState(() => _last = m);
      return m;
    } on StateError catch (e) {
      return e.message;
    }
  }

  Future<void> _undoLast() async {
    final u = _undo;
    if (u == null) return;
    final db = await Db.instance;
    if (u.$2 == null) {
      await removeCountLine(db, id, u.$1);
    } else {
      await addCount(db, id, u.$1, u.$2!, replace: true);
    }
    _undo = null;
    _last = 'Undone';
    await _load();
  }

  /// Asks how many of [p] there are. [pack] is above 1 when a carton barcode was scanned.
  Future<void> _ask(Product p, {double pack = 1}) async {
    final before = await _totalOf(p.id!);
    if (!mounted) return;
    final r = await showSheet<(double, bool)>(context, _QtySheet(product: p, pack: pack, current: before));
    if (r != null) await _add(p, r.$1, replace: r.$2);
  }

  /// One code from a handheld scanner, the search box, or the camera in "type quantity" mode.
  Future<void> _code(String code) async {
    final s = context.read<AppState>();
    final r = await s.scanCode(code);
    if (!mounted) return;
    if (r.error == null) {
      Beep.play();
      if (typeQty) {
        await _ask(r.product!, pack: r.qty);
      } else {
        await _add(r.product!, r.qty);
      }
    } else if (r.error!.startsWith('Unknown')) {
      await _link(productCode(code));
    } else {
      toast(context, r.error!);
    }
  }

  /// An unknown code is usually a carton: link it to its product once, and later scans know it.
  Future<void> _link(String code) async {
    final p = await showSheet<Product>(context, _LinkCodeSheet(code));
    if (p == null || !mounted) return;
    await _code(code);
  }

  Future<void> _camera() async {
    if (typeQty) {
      // one code at a time, then the quantity box, then the camera again
      while (mounted) {
        final code = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => ScannerScreen(title: 'Scan, then type the quantity', onCode: (_) async => null)));
        if (code == null || !mounted) break;
        await _code(code);
      }
      return;
    }
    final unknown = <String>[];
    final s = context.read<AppState>();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ScannerScreen(
          continuous: true,
          title: 'Each scan counts',
          onCode: (code) async {
            final r = await s.scanCode(code);
            if (r.error == null) {
              Beep.play();
              return _add(r.product!, r.qty);
            }
            if (r.error!.startsWith('Unknown')) {
              if (!unknown.contains(productCode(code))) unknown.add(productCode(code));
              return 'Unknown code - will ask after scanning';
            }
            return r.error;
          },
        ),
      ),
    );
    for (final code in unknown) {
      if (!mounted) return;
      await _link(code);
    }
  }

  Future<void> _submit(String v) async {
    final code = v.trim();
    if (code.isEmpty) return;
    final r = await context.read<AppState>().scanCode(code);
    if (!mounted) return;
    // something typed that is not a code is a name search: keep it so the matches stay on screen
    if (r.error != null && RegExp(r'[A-Za-z ]').hasMatch(code) && _matches(code).isNotEmpty) return;
    // words that match no product are a name search that found nothing, not a barcode to link
    if (r.error != null && (code.contains(' ') || !RegExp(r'\d').hasMatch(code))) return toast(context, 'No product found');
    scan.clear();
    setState(() {});
    await _code(code);
    if (mounted && isDesktop) focus.requestFocus();
  }

  List<Product> _matches(String q) {
    final k = q.trim().toLowerCase();
    if (k.length < 2) return const [];
    return context.read<AppState>().products.where((p) => p.name.toLowerCase().contains(k) || p.sku.toLowerCase().contains(k)).take(8).toList();
  }

  @override
  Widget build(BuildContext context) {
    final matches = _matches(scan.text);
    return ScannerListener(
      onScan: _code,
      child: Scaffold(
        appBar: AppBar(title: Text('Counting: ${widget.count.scope}', style: t(16, w: FontWeight.w800))),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 30), children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            Chip2('Each scan adds 1', selected: !typeQty, onTap: () => setState(() => typeQty = false)),
            Chip2('Scan, then type quantity', selected: typeQty, onTap: () => setState(() => typeQty = true)),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextField(controller: scan, focusNode: focus, autofocus: isDesktop, onChanged: (_) => setState(() {}), onEditingComplete: () {}, onSubmitted: _submit, style: t(13, w: FontWeight.w500), decoration: dec(null, hint: 'Scan, or search by name', prefix: const Icon(Ic.search, size: 18, color: K.lime))),
            ),
            if (hasCamera) ...[const SizedBox(width: 8), IconBtn(Ic.scan, filled: true, size: 50, onTap: _camera)],
          ]),
          for (final p in matches)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Glass(radius: 16, padding: const EdgeInsets.all(12), onTap: () async {
                scan.clear();
                FocusScope.of(context).unfocus();
                setState(() {});
                await _ask(p);
              }, child: Text(p.name, style: t(12))),
            ),
          const SizedBox(height: 14),
          if (_last.isNotEmpty)
            Row(children: [
              Expanded(child: Text(_last, style: t(13, w: FontWeight.w800, c: K.lime))),
              if (_undo != null) GestureDetector(onTap: _undoLast, child: Padding(padding: const EdgeInsets.all(8), child: Text('Undo', style: t(12, c: K.amber)))),
            ]),
          const SizedBox(height: 8),
          LimeButton('Finish and review', icon: Ic.clipboardCheck, onTap: lines.isEmpty ? null : () async {
            final nav = Navigator.of(context);
            final approved = await Navigator.push<bool>(context, pageRoute(CountReviewScreen(count: widget.count)));
            if (approved == true) {
              nav.pop();
            } else {
              await _load();
            }
          }),
          const SizedBox(height: 14),
          Text('COUNTED (${lines.length})  -  tap to correct', style: t(10, w: FontWeight.w800, c: K.muted, ls: 1.6)),
          const SizedBox(height: 8),
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Glass(
                radius: 16,
                padding: const EdgeInsets.all(12),
                onTap: () {
                  final p = context.read<AppState>().products.where((e) => e.id == l.productId);
                  if (p.isNotEmpty) _ask(p.first);
                },
                child: Row(children: [Expanded(child: Text(l.name, style: t(12))), Text('${fmtQty(l.counted)} ${l.unit}', style: t(14, w: FontWeight.w800))]),
              ),
            ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () async {
              final nav = Navigator.of(context);
              final sure = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(title: const Text('Discard this count?'), content: const Text('What you counted is deleted. Stock is not changed.'), actions: [
                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')),
                  TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Discard')),
                ]),
              );
              if (sure != true) return;
              await discardCount(await Db.instance, id);
              nav.pop();
            },
            child: Padding(padding: const EdgeInsets.all(8), child: Center(child: Text('Discard this count', style: t(11, c: K.danger)))),
          ),
        ]),
      ),
    );
  }
}

/// Quantity entry: boxes x pieces per box, plus loose pieces. Returns (quantity, replace the total).
class _QtySheet extends StatefulWidget {
  const _QtySheet({required this.product, required this.pack, required this.current});
  final Product product;
  final double pack;
  final double? current;
  @override
  State<_QtySheet> createState() => _QtySheetState();
}

class _QtySheetState extends State<_QtySheet> {
  final boxes = TextEditingController(), loose = TextEditingController();
  late final per = TextEditingController(text: widget.pack > 1 ? fmtQty(widget.pack) : '');
  late bool showBoxes = widget.pack > 1;

  double? get total {
    final b = showBoxes ? _qty(boxes.text) : 0.0, n = showBoxes ? _qty(per.text) : 0.0, l = _qty(loose.text);
    if (b == null || n == null || l == null) return null;
    if ((showBoxes ? boxes.text.trim() : '').isEmpty && loose.text.trim().isEmpty) return null;
    if (b > 0 && n <= 0) return null;
    return b * n + l;
  }

  void _done(bool replace) {
    final q = total;
    if (q == null) return toast(context, 'Enter a quantity');
    Navigator.pop(context, (q, replace));
  }

  Widget _field(TextEditingController c, String label, {bool focus = false}) =>
      TextField(controller: c, autofocus: focus, keyboardType: _number, onChanged: (_) => setState(() {}), style: t(16, w: FontWeight.w800), decoration: dec(label));

  @override
  Widget build(BuildContext context) {
    final cur = widget.current, q = total;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(widget.product.name, style: t(18, w: FontWeight.w800)),
      if (cur != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Already counted: ${fmtQty(cur)} ${widget.product.unit}', style: t(12, w: FontWeight.w600, c: K.amber))),
      const SizedBox(height: 14),
      if (showBoxes) ...[
        Row(children: [Expanded(child: _field(boxes, 'Boxes', focus: true)), const SizedBox(width: 10), Expanded(child: _field(per, 'Pieces per box'))]),
        const SizedBox(height: 10),
        _field(loose, 'Loose pieces'),
      ] else ...[
        _field(loose, 'Quantity (${widget.product.unit})', focus: true),
        GestureDetector(onTap: () => setState(() => showBoxes = true), child: Padding(padding: const EdgeInsets.all(8), child: Text('Count in boxes', style: t(12, c: K.lime)))),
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

/// Link an unknown barcode (usually a carton's) to a product, once. Returns the product.
class _LinkCodeSheet extends StatefulWidget {
  const _LinkCodeSheet(this.code);
  final String code;
  @override
  State<_LinkCodeSheet> createState() => _LinkCodeSheetState();
}

class _LinkCodeSheetState extends State<_LinkCodeSheet> {
  final q = TextEditingController(), per = TextEditingController(text: '1');
  Product? chosen;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final k = q.text.trim().toLowerCase();
    final matches = k.length < 2 ? const <Product>[] : s.products.where((p) => p.name.toLowerCase().contains(k)).take(6).toList();
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('New barcode', style: t(18, w: FontWeight.w800)),
      const SizedBox(height: 4),
      Text('${widget.code}\nIf this is a carton, pick the product inside and enter the pieces per carton. It is saved for next time.', style: t(11, w: FontWeight.w500, c: K.muted, h: 1.5)),
      const SizedBox(height: 12),
      if (chosen == null) ...[
        TextField(controller: q, onChanged: (_) => setState(() {}), style: t(13, w: FontWeight.w500), decoration: dec('Search product by name')),
        for (final p in matches)
          Padding(padding: const EdgeInsets.only(top: 6), child: Glass(radius: 16, padding: const EdgeInsets.all(12), onTap: () => setState(() => chosen = p), child: Text(p.name, style: t(12)))),
      ] else ...[
        Text(chosen!.name, style: t(14, w: FontWeight.w800)),
        const SizedBox(height: 10),
        TextField(controller: per, autofocus: true, keyboardType: _number, style: t(16, w: FontWeight.w800), decoration: dec('Pieces in one scan of this code')),
        const SizedBox(height: 12),
        LimeButton('Save barcode', icon: Ic.check, onTap: () async {
          final n = _qty(per.text);
          if (n == null || n <= 0) return toast(context, 'Enter the number of pieces');
          try {
            await s.repo.addBarcode(chosen!.id!, widget.code, packQty: n, label: n > 1 ? 'Carton' : '');
            if (context.mounted) Navigator.pop(context, chosen);
          } on StateError catch (e) {
            if (context.mounted) toast(context, e.message);
          }
        }),
      ],
    ]);
  }
}

// ------------------------------------------------------------------ review and history
class CountReviewScreen extends StatefulWidget {
  const CountReviewScreen({super.key, required this.count});
  final StockCount count;
  @override
  State<CountReviewScreen> createState() => _CountReviewScreenState();
}

class _CountReviewScreenState extends State<CountReviewScreen> {
  List<CountLine>? lines;
  List<Product> missed = [];
  bool busy = false, showMissed = false;

  int get id => widget.count.id;
  bool get done => widget.count.done;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await Db.instance;
    final l = await countLines(db, id);
    final m = done ? <Product>[] : await uncounted(db, id, widget.count.scope);
    if (mounted) {
      setState(() {
        lines = l;
        missed = m;
      });
    }
  }

  Future<void> _recount(Product p, double? current) async {
    final r = await showSheet<(double, bool)>(context, _QtySheet(product: p, pack: 1, current: current));
    if (r == null) return;
    try {
      await addCount(await Db.instance, id, p.id!, r.$1, replace: r.$2);
    } on StateError catch (e) {
      if (mounted) toast(context, e.message);
    }
    await _load();
  }

  Future<void> _approve() async {
    setState(() => busy = true);
    final s = context.read<AppState>();
    final nav = Navigator.of(context);
    try {
      final n = await applyCount(await Db.instance, id);
      await s.refresh();
      if (mounted) toast(context, 'Count approved: $n product${n == 1 ? '' : 's'} updated');
      nav.pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        toast(context, 'Could not approve: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = lines ?? const <CountLine>[];
    final diffs = all.where((l) => l.diff != 0 || (!done && l.soldDuring)).toList()..sort((a, b) => b.diffValue.abs().compareTo(a.diffValue.abs()));
    final short = all.fold<double>(0, (a, l) => l.diffValue < 0 ? a + l.diffValue : a);
    final over = all.fold<double>(0, (a, l) => l.diffValue > 0 ? a + l.diffValue : a);
    return Scaffold(
      appBar: AppBar(title: Text(done ? 'Count result' : 'Review count', style: t(18, w: FontWeight.w800))),
      body: lines == null
          ? const SizedBox.shrink()
          : ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 30), children: [
              Text('${widget.count.scope}  -  ${all.length} counted  -  ${all.where((l) => l.diff == 0).length} match', style: t(12, w: FontWeight.w500, c: K.muted)),
              const SizedBox(height: 6),
              Text('Short: ${_signedMoney(short)}     Extra: ${_signedMoney(over)}  (at cost)', style: t(13, w: FontWeight.w800)),
              const SizedBox(height: 14),
              if (diffs.isEmpty) Text('Everything counted matches the stock in the app.', style: t(12, w: FontWeight.w600, c: K.lime)),
              for (final l in diffs)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Glass(
                    radius: 18,
                    padding: const EdgeInsets.all(14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [Expanded(child: Text(l.name, style: t(13))), Badge2('${_signed(l.diff)} ${l.unit}', color: l.diff < 0 ? K.danger : K.lime)]),
                      const SizedBox(height: 4),
                      Text('App ${fmtQty(l.expected)}  -  counted ${fmtQty(l.counted)}  -  ${_signedMoney(l.diffValue)}', style: t(11, w: FontWeight.w500, c: K.muted)),
                      if (!done && l.soldDuring) Text('Sold or received while counting - check again', style: t(11, w: FontWeight.w600, c: K.amber)),
                      if (done)
                        Text(l.reason, style: t(11, w: FontWeight.w500, c: K.muted))
                      else ...[
                        if (l.diff != 0)
                          DropdownButton<String>(
                            value: countReasons.contains(l.reason) ? l.reason : countReasons.first,
                            isExpanded: true,
                            dropdownColor: K.sheet,
                            style: t(12, w: FontWeight.w500),
                            items: [for (final r in countReasons) DropdownMenuItem(value: r, child: Text(r))],
                            onChanged: (v) async {
                              await setCountReason(await Db.instance, id, l.productId, v ?? countReasons.first);
                              await _load();
                            },
                          ),
                        GestureDetector(
                          onTap: () {
                            final p = context.read<AppState>().products.where((e) => e.id == l.productId);
                            if (p.isNotEmpty) _recount(p.first, l.counted);
                          },
                          child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text('Count again', style: t(12, c: K.lime))),
                        ),
                      ],
                    ]),
                  ),
                ),
              if (!done && missed.isNotEmpty) ...[
                GestureDetector(
                  onTap: () => setState(() => showMissed = !showMissed),
                  child: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text('${missed.length} not counted (stock stays as it is)  -  ${showMissed ? 'hide' : 'show'}', style: t(12, w: FontWeight.w700, c: K.amber))),
                ),
                if (showMissed)
                  for (final p in missed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Glass(radius: 14, padding: const EdgeInsets.all(12), onTap: () => _recount(p, null), child: Text(p.name, style: t(12))),
                    ),
              ],
              if (!done) ...[
                const SizedBox(height: 12),
                LimeButton('Approve and update stock', icon: Ic.check, busy: busy, onTap: all.isEmpty ? null : _approve),
              ],
            ]),
    );
  }
}
