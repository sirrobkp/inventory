import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../data/platform_info.dart';
import '../services/printer_service.dart';
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';

Future<String> _send(AppState s, Sale sale) => s.printReceipt(sale).timeout(
      const Duration(seconds: 30),
      onTimeout: () => 'The printer did not respond. Check that it is on and close to this device.',
    );

/// Prints the small TRA-style receipt. Phones print straight to the saved Bluetooth printer; if there is none, or it
/// cannot be reached, the printer picker opens. Desktop uses the system print dialog.
class PrintButton extends StatefulWidget {
  const PrintButton(this.sale, {super.key, this.label = 'Print'});
  final Sale sale;
  final String label;
  @override
  State<PrintButton> createState() => _PrintButtonState();
}

class _PrintButtonState extends State<PrintButton> {
  bool busy = false, sent = false;

  Future<void> _print() async {
    final s = context.read<AppState>();
    if (!isDesktop && (s.cfg['printer_mac'] ?? '').isEmpty) {
      await showSheet(context, PrinterSheet(widget.sale));
      return;
    }
    setState(() => busy = true);
    final result = await _send(s, widget.sale);
    if (!mounted) return;
    setState(() {
      busy = false;
      sent = result == PrinterService.sent;
    });
    if (!isDesktop && !sent) await showSheet(context, PrinterSheet(widget.sale, error: result));
  }

  @override
  Widget build(BuildContext context) => LimeButton(sent ? 'Sent - print again' : widget.label, icon: Ic.printer, busy: busy, onTap: _print);
}

/// Pick the receipt printer and paper width, then print.
class PrinterSheet extends StatefulWidget {
  const PrinterSheet(this.sale, {super.key, this.error});
  final Sale sale;
  final String? error;
  @override
  State<PrinterSheet> createState() => _PrinterSheetState();
}

class _PrinterSheetState extends State<PrinterSheet> {
  /// Name and address of each printer found.
  List<(String, String)> found = [];
  bool searching = false, printing = false;
  String? message;

  @override
  void initState() {
    super.initState();
    message = widget.error;
    _search();
  }

  Future<void> _search() async {
    setState(() => searching = true);
    var list = <(String, String)>[];
    String? problem;
    try {
      final r = await context.read<AppState>().printer.paired().timeout(const Duration(seconds: 20));
      list = [for (final p in r) (p.name, p.macAdress)];
    } catch (e) {
      problem = 'Could not search for printers: $e';
    }
    if (!mounted) return;
    setState(() {
      found = list;
      searching = false;
      if (problem != null) message = problem;
    });
  }

  Future<void> _choose(String name, String mac) async {
    final s = context.read<AppState>();
    final nav = Navigator.of(context);
    setState(() {
      printing = true;
      message = 'Connecting to $name...';
    });
    await s.printer.disconnect();
    await s.saveCfg({'printer_mac': mac, 'printer_name': name});
    final result = await _send(s, widget.sale);
    if (!mounted) return;
    if (result == PrinterService.sent) return nav.pop();
    setState(() {
      printing = false;
      message = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final selected = s.cfg['printer_mac'] ?? '';
    final wide = s.cfg['paper'] == '80';
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Receipt printer', style: t(18, w: FontWeight.w800)),
      const SizedBox(height: 6),
      Text('Turn on the thermal printer and Bluetooth. On Android, pair the printer in Bluetooth settings first.', style: t(11, w: FontWeight.w500, c: K.muted)),
      const SizedBox(height: 14),
      Text('PAPER WIDTH', style: t(10, w: FontWeight.w800, c: K.muted, ls: 1.6)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        Chip2('58 mm', selected: !wide, onTap: () => s.saveCfg({'paper': '58'})),
        Chip2('80 mm', selected: wide, onTap: () => s.saveCfg({'paper': '80'})),
      ]),
      const SizedBox(height: 14),
      if (message != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(message!, style: t(11, w: FontWeight.w600, c: K.amber))),
      if (searching) Text('Searching for printers...', style: t(12, w: FontWeight.w500, c: K.muted)),
      if (!searching && found.isEmpty) Text('No printers found.', style: t(12, w: FontWeight.w500, c: K.muted)),
      for (final (name, mac) in found)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: LimeButton(
            mac == selected ? '$name (selected) - print' : name.isEmpty ? mac : name,
            icon: Ic.printer,
            outline: mac != selected,
            onTap: printing ? null : () => _choose(name, mac),
          ),
        ),
      const SizedBox(height: 4),
      LimeButton('Search again', icon: Ic.refresh, outline: true, busy: searching, onTap: printing ? null : _search),
      const SizedBox(height: 10),
      GestureDetector(
        onTap: () => s.printer.printPdf(widget.sale, s.cfg),
        child: Padding(padding: const EdgeInsets.all(6), child: Text('Use the system print dialog instead (large paper / Wi-Fi printers)', style: t(11, c: K.lime))),
      ),
    ]);
  }
}
