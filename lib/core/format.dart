import 'package:intl/intl.dart';

import '../l10n/ar.dart';

final _num = NumberFormat('#,##0', 'en');

String fmtNum(num? n) => _num.format(n ?? 0);
String fmtStars(num? n) => '${fmtNum(n)} ${Ar.star}';

int asInt(dynamic v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('$v') ?? 0);

String isoDate(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

DateTime? parseDate(dynamic s) => s == null ? null : DateTime.tryParse(s.toString());

/// "الأحد 5/12" style label for a yyyy-MM-dd string.
String dayLabel(String? iso, {String? today}) {
  if (iso == null) return '';
  if (iso == today) return Ar.today;
  final d = DateTime.parse(iso);
  if (today != null && isoDate(DateTime.parse(today).subtract(const Duration(days: 1))) == iso) return Ar.yesterday;
  return '${Ar.weekdays[d.weekday % 7]} ${d.day}/${d.month}';
}

String timeLabel(dynamic ts) {
  final d = DateTime.tryParse('$ts')?.toLocal();
  if (d == null) return '';
  return '${d.day}/${d.month} ${DateFormat('HH:mm').format(d)}';
}

String redemptionStatus(String s) => switch (s) {
      'pending' => Ar.rdPending,
      'approved' => Ar.rdApproved,
      'delivered' => Ar.rdDelivered,
      'rejected' => Ar.rdRejected,
      'cancelled' => Ar.rdCancelled,
      'refunded' => Ar.rdRefunded,
      _ => s,
    };

/// A riyal amount for an input field: "25" rather than "25.0", up to two decimals otherwise.
String fmtQar(Object? v) {
  final n = v is num ? v : num.tryParse('$v') ?? 0;
  return n == n.roundToDouble() ? n.round().toString() : n.toStringAsFixed(2);
}
