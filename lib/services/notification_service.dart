import 'dart:io' show Platform;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../data/models.dart';
import '../data/repo.dart';

/// On-device notifications for low stock and expiry (Android, iOS, macOS). No server needed.
///
/// Low stock only changes while the app is in use, so it is announced at once. Expiry dates are known in advance,
/// so reminders are also scheduled for 9:00, 30 days before, 7 days before and on the day: those arrive with the app closed.
class Notifier {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool get supported => Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  static Future<bool>? _ready;
  static Future<void> _queue = Future.value();
  static String _scheduled = '';

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails('stock', 'Stock alerts', channelDescription: 'Low stock and expiry', importance: Importance.high, priority: Priority.high),
    iOS: DarwinNotificationDetails(),
    macOS: DarwinNotificationDetails(),
  );

  static Future<bool> _init() async {
    await _plugin.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
      macOS: DarwinInitializationSettings(),
    ));
    await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    return true;
  }

  /// Call after stock changes. Never throws: a notification problem must not stop a sale.
  static Future<void> update(Repo repo, List<Product> products) {
    if (!supported) return Future.value();
    return _queue = _queue.then((_) async {
      try {
        await (_ready ??= _init());
        await _lowStock(repo, products);
        await _expiry(repo);
      } catch (_) {}
    });
  }

  static String _names(Iterable<String> n) => n.length <= 3 ? n.join(', ') : '${n.take(3).join(', ')} and ${n.length - 3} more';

  static Set<String> _ids(String? v) => (v ?? '').split(',').where((e) => e.isNotEmpty).toSet();

  /// One notification when a product newly reaches its reorder level.
  static Future<void> _lowStock(Repo repo, List<Product> products) async {
    final told = _ids(await repo.getSetting('notif_low'));
    final low = products.where((p) => p.low).toList();
    final fresh = low.where((p) => !told.contains('${p.id}')).map((p) => p.name).toList();
    if (fresh.isNotEmpty) await _plugin.show(1, 'Low stock', _names(fresh), _details);
    await repo.setSetting('notif_low', low.map((p) => '${p.id}').join(','));
  }

  static Future<void> _expiry(Repo repo) async {
    // Already close to expiry: say so once per batch.
    final soon = await repo.expiringBatches(30);
    final told = _ids(await repo.getSetting('notif_exp'));
    final fresh = soon.where((b) => !told.contains('${b.id}')).map((b) => b.product).toList();
    if (fresh.isNotEmpty) await _plugin.show(2, 'Expiring soon or expired', _names(fresh), _details);
    await repo.setSetting('notif_exp', soon.map((b) => '${b.id}').join(','));

    // Future reminders, rebuilt only when the batches change.
    final all = await repo.expiringBatches(3650);
    final signature = all.map((b) => '${b.id}:${b.expiry}:${b.product}').join('|');
    if (signature == _scheduled) return;
    for (final old in await _plugin.pendingNotificationRequests()) {
      await _plugin.cancel(old.id);
    }
    final now = DateTime.now();
    final due = <(DateTime, String)>[];
    for (final b in all) {
      final e = b.expiry;
      if (e == null) continue;
      for (final days in const [30, 7, 0]) {
        final at = DateTime(e.year, e.month, e.day - days, 9);
        if (at.isAfter(now)) due.add((at, days == 0 ? '${b.product} expires today' : '${b.product} expires in $days days'));
      }
    }
    due.sort((a, b) => a.$1.compareTo(b.$1));
    var id = 100;
    for (final d in due.take(50)) {
      // iOS keeps at most 64 pending notifications
      final u = d.$1.toUtc();
      await _plugin.zonedSchedule(id++, 'Expiry reminder', d.$2, tz.TZDateTime.utc(u.year, u.month, u.day, u.hour, u.minute), _details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle, uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime);
    }
    _scheduled = signature;
  }
}
