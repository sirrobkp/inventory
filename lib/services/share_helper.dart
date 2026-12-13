import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Shares a file. iOS (and iPad especially) REQUIRES a non-zero source rectangle inside the screen,
/// otherwise share_plus throws "sharePositionOrigin: argument must be set, {{x, y}, {w, h}} must be non-zero...".
Future<void> shareFile(BuildContext context, String path, {String? text}) async {
  // Windows/Linux have no system share sheet for files - let the user choose where to save it.
  // (macOS uses the native share sheet below, like iOS; the Save-As panel can hang inside the sandbox.)
  if (Platform.isWindows || Platform.isLinux) {
    final name = path.split(Platform.pathSeparator).last;
    final dest = await FilePicker.platform.saveFile(dialogTitle: 'Save file', fileName: name);
    if (dest != null) await File(path).copy(dest);
    return;
  }
  final screen = MediaQuery.of(context).size;
  Rect origin = Rect.fromLTWH(screen.width / 2 - 1, screen.height / 2 - 1, 2, 2);
  final box = context.findRenderObject();
  if (box is RenderBox && box.hasSize && box.size.width > 0 && box.size.height > 0) {
    final r = box.localToGlobal(Offset.zero) & box.size;
    final inside = r.left >= 0 && r.top >= 0 && r.right <= screen.width + 1 && r.bottom <= screen.height + 1;
    if (inside) origin = r;
  }
  await Share.shareXFiles([XFile(path)], text: text, sharePositionOrigin: origin);
}

/// A file in the app's temporary folder. The folder is created first: on macOS it does not exist until something
/// creates it (iOS does it for you), and writing to a missing folder throws PathNotFoundException.
Future<File> tempFile(String name) async {
  final dir = await getTemporaryDirectory();
  await dir.create(recursive: true);
  return File('${dir.path}/${name.replaceAll(RegExp(r'[^A-Za-z0-9_.\-]'), '_')}');
}
