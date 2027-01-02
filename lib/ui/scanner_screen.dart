import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../data/db.dart';
import '../data/scan.dart';
import 'icons.dart';
import 'theme.dart';

/// Camera barcode scanner. [onCode] returns a message to show (e.g. "Added: Rice") or null.
/// With [continuous] the camera stays open so a cashier can scan many items in a row.
/// (USB / Bluetooth "keyboard wedge" scanners also work: focus any search field and scan.)
class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key, required this.onCode, this.continuous = false, this.title = 'Scan barcode'});
  final Future<String?> Function(String code) onCode;
  final bool continuous;
  final String title;
  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  // All barcode types the library reads are enabled. The higher resolution is for the tiny square codes on medicines.
  final _ctl = MobileScannerController(detectionSpeed: DetectionSpeed.normal, detectionTimeoutMs: 100, facing: CameraFacing.back, cameraResolution: const Size(1920, 1080));
  final _seen = <String, DateTime>{}; // when each code was last in front of the camera
  final _confirm = ScanConfirm(); // throws away misreads
  var _known = <String>{}; // barcodes saved in the shop: these need no second reading
  String _msg = 'Point the camera at a barcode';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadKnown();
  }

  Future<void> _loadKnown() async {
    final db = await Db.instance;
    final rows = await db.rawQuery("SELECT barcode FROM products WHERE active=1 AND barcode<>'' UNION SELECT barcode FROM product_barcodes");
    _known = {for (final r in rows) '${r['barcode']}'};
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _detect(BarcodeCapture cap) async {
    // A code counts once. It can be scanned again only after it has been out of view for 1.5 seconds.
    final now = DateTime.now();
    String? code;
    var full = ''; // the whole code, which may also hold expiry and batch
    for (final barcode in cap.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;
      final value = productCode(raw); // a pack with both a square code and bars counts as one item
      final before = _seen[value];
      final isNew = before == null || now.difference(before).inMilliseconds > 1500;
      if (isNew && !_confirm.accept(raw, barcode.format.name, now, known: codeVariants(raw).any(_known.contains))) continue; // not sure of it yet
      if (isNew && (_busy || code != null)) continue; // leave it for the next frame
      _seen[value] = now;
      if (isNew) {
        code = value;
        full = raw;
      }
    }
    if (code == null) return;
    _busy = true;
    final m = await widget.onCode(full);
    if (!mounted) return;
    if (widget.continuous) {
      setState(() => _msg = m ?? code!);
      _seen[code] = DateTime.now();
      _busy = false;
    } else {
      Navigator.pop(context, full); // stays busy so a second code cannot close the page underneath
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: Stack(children: [
          MobileScanner(controller: _ctl, onDetect: _detect),
          Center(child: Container(width: 260, height: 160, decoration: BoxDecoration(border: Border.all(color: K.lime, width: 2.5), borderRadius: BorderRadius.circular(22)))),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Ic.close, color: Colors.white)),
                Expanded(child: Text(widget.title, style: t(16, w: FontWeight.w800))),
                IconButton(onPressed: _ctl.toggleTorch, icon: const Icon(Ic.flashlight, color: Colors.white)),
              ]),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 48,
            child: Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: K.sheet, borderRadius: BorderRadius.circular(20)), child: Text(_msg, textAlign: TextAlign.center, style: t(13))),
          ),
        ]),
      );
}
