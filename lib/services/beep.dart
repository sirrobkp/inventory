import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

/// The short "scanned" tone of a till barcode reader, with a vibration tap.
class Beep {
  static AudioPlayer? _player;

  /// Never throws: a sound problem must not stop a sale.
  static Future<void> play() async {
    HapticFeedback.mediumImpact();
    try {
      final p = _player ??= AudioPlayer();
      await p.stop();
      await p.play(AssetSource('beep.wav'));
    } catch (_) {}
  }
}
