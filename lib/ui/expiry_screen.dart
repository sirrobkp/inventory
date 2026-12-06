import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../data/tax.dart';
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';

/// Batches that are expired or expire soon. Expired stock blocks selling that product until it is written off.
class ExpiryScreen extends StatefulWidget {
  const ExpiryScreen({super.key});
  @override
  State<ExpiryScreen> createState() => _ExpiryScreenState();
}

class _ExpiryScreenState extends State<ExpiryScreen> {
  int days = 30, rev = 0;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(title: Text('Expiry & batches', style: t(18, w: FontWeight.w800))),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, children: [for (final d in const [0, 30, 60, 90]) Chip2(d == 0 ? 'Expired / today' : 'Next $d days', selected: days == d, onTap: () => setState(() => days = d))]),
          const SizedBox(height: 8),
          Text('Add a batch number and expiry date when you receive stock. Sales use the soonest-expiring batch first.', style: t(10, w: FontWeight.w500, c: K.dim, h: 1.4)),
          const SizedBox(height: 12),
          Expanded(
            child: FutureBuilder<List<StockBatch>>(
              key: ValueKey('$days-$rev'),
              future: s.repo.expiringBatches(days),
              builder: (_, snap) {
                if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: K.lime));
                final list = snap.data!;
                if (list.isEmpty) return const Empty('Nothing expiring in this window.');
                final now = DateTime.now();
                return ListView(children: [
                  for (final b in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Glass(
                        radius: 20,
                        padding: const EdgeInsets.all(14),
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(b.product, maxLines: 1, overflow: TextOverflow.ellipsis, style: t(13)),
                              const SizedBox(height: 4),
                              Text('${b.batchNo.isEmpty ? 'No batch no.' : 'Batch ${b.batchNo}'}  -  ${fmtQty(b.remaining)} left  -  expires ${DateFormat('d MMM yyyy').format(b.expiry!)}', style: t(10, w: FontWeight.w500, c: K.muted, h: 1.3)),
                            ]),
                          ),
                          const SizedBox(width: 8),
                          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Builder(builder: (_) {
                              final left = b.daysLeft(now) ?? 0;
                              return Badge2(left < 0 ? 'Expired' : (left == 0 ? 'Today' : '$left d'), color: left < 0 ? K.danger : (left <= 7 ? K.amber : K.lime));
                            }),
                            if ((b.daysLeft(now) ?? 0) < 0)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: GestureDetector(
                                  onTap: () async {
                                    final ok = await showDialog<bool>(
                                      context: context,
                                      builder: (c) => AlertDialog(
                                        title: Text('Write off ${fmtQty(b.remaining)} x ${b.product}?', style: t(15, w: FontWeight.w800)),
                                        content: Text('Removes the expired stock and records the loss in your accounts.', style: t(12, w: FontWeight.w500, c: K.muted, h: 1.5)),
                                        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Cancel', style: t(12, c: K.muted))), TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Write off', style: t(12, c: K.danger)))],
                                      ),
                                    );
                                    if (ok == true) {
                                      await s.repo.writeOffBatch(b.id);
                                      await s.refresh();
                                      if (mounted) setState(() => rev++);
                                    }
                                  },
                                  child: Text('Write off', style: t(11, c: K.danger)),
                                ),
                              ),
                          ]),
                        ]),
                      ),
                    ),
                ]);
              },
            ),
          ),
        ]),
      ),
    );
  }
}
