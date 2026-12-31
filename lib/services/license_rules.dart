/// Pure subscription rules (cached state + time -> lock decision). No Flutter or network imports.
enum LicenseState { disabled, ok, trial, grace, expired, suspended, needsCheck }

class LicenseInfo {
  const LicenseInfo(this.state, {this.paidUntil});
  final LicenseState state;
  final DateTime? paidUntil;
  bool get locked => state == LicenseState.expired || state == LicenseState.suspended || state == LicenseState.needsCheck;

  /// Whole days until expiry (rounded up); negative once expired.
  int? daysLeft(DateTime now) => paidUntil == null ? null : (paidUntil!.difference(now).inHours / 24).ceil();
}

DateTime? _date(Map<String, String> c, String k) => DateTime.tryParse(c[k] ?? '');
int _int(Map<String, String> c, String k, int d) => int.tryParse(c[k] ?? '') ?? d;

/// The latest time we have proof of. Setting the phone clock back does not move it backwards.
/// [running] is the time measured by a stopwatch since [mark] was taken.
DateTime trustedTime(DateTime device, DateTime? mark, Duration running) {
  if (mark == null) return device;
  final counted = mark.add(running);
  return device.isAfter(counted) ? device : counted;
}

/// Works offline: everything comes from the cache written by the last successful server check.
LicenseInfo evaluateLicense(Map<String, String> c, DateTime device) {
  final status = c['lic_status'] ?? '';
  final checked = _date(c, 'lic_checked_at'), paid = _date(c, 'lic_paid_until'), clock = _date(c, 'lic_clock');
  final now = trustedTime(device, clock, Duration.zero);
  if (clock != null && device.isBefore(clock.subtract(const Duration(days: 1)))) return LicenseInfo(LicenseState.needsCheck, paidUntil: paid); // phone clock moved back
  if (status.isEmpty || checked == null || paid == null) {
    final end = (_date(c, 'lic_first_run') ?? now).add(Duration(days: _int(c, 'lic_trial', 14)));
    return now.isBefore(end) ? LicenseInfo(LicenseState.trial, paidUntil: end) : LicenseInfo(LicenseState.expired, paidUntil: end);
  }
  if (status == 'suspended') return LicenseInfo(LicenseState.suspended, paidUntil: paid);
  if (!now.isAfter(paid)) {
    if (now.difference(checked).inDays > _int(c, 'lic_offline', 14)) return LicenseInfo(LicenseState.needsCheck, paidUntil: paid);
    return LicenseInfo(status == 'trial' ? LicenseState.trial : LicenseState.ok, paidUntil: paid);
  }
  if (!now.isAfter(paid.add(Duration(days: _int(c, 'lic_grace', 0))))) return LicenseInfo(LicenseState.grace, paidUntil: paid);
  return LicenseInfo(LicenseState.expired, paidUntil: paid);
}

/// The next moment the decision can change on its own (no server needed), or null.
DateTime? nextLicenseChange(Map<String, String> c, DateTime now) {
  final paid = _date(c, 'lic_paid_until'), checked = _date(c, 'lic_checked_at'), first = _date(c, 'lic_first_run');
  final times = <DateTime>[
    if (paid != null) paid,
    if (paid != null) paid.add(Duration(days: _int(c, 'lic_grace', 0))),
    if (checked != null) checked.add(Duration(days: _int(c, 'lic_offline', 14) + 1)),
    if (paid == null && first != null) first.add(Duration(days: _int(c, 'lic_trial', 14))),
  ].where((t) => t.isAfter(now)).toList()..sort();
  return times.isEmpty ? null : times.first;
}
