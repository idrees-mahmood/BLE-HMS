import 'package:intl/intl.dart';

class DateFormatter {
  DateFormatter._();

  static final DateFormat _displayDate = DateFormat('dd MMM yyyy');
  static final DateFormat _displayDateTime = DateFormat('dd MMM yyyy HH:mm');
  static final DateFormat _shortTime = DateFormat('HH:mm');
  static final DateFormat _preciseDateTime = DateFormat('dd MMM HH:mm:ss.SSS');

  static String toDisplayDate(DateTime dt) => _displayDate.format(dt);

  static String toDisplayDateTime(DateTime dt) => _displayDateTime.format(dt);

  static String toShortTime(DateTime dt) => _shortTime.format(dt);

  /// Millisecond-precision timestamp, for reading convergence timing off a
  /// record by hand (e.g. created-vs-synced-here on the detail screen).
  static String toPreciseDateTime(DateTime dt) => _preciseDateTime.format(dt);

  /// Signed gap between two instants as a compact string — "+3.2 s",
  /// "+1m 04s", "-0.4 s". Used to show how long after a record was created it
  /// arrived on this device (≈ convergence latency when device clocks are
  /// roughly in sync).
  static String latency(DateTime from, DateTime to) {
    final d = to.difference(from);
    final sign = d.isNegative ? '-' : '+';
    final ms = d.abs().inMilliseconds;
    if (ms < 60000) return '$sign${(ms / 1000).toStringAsFixed(1)} s';
    final totalSec = ms ~/ 1000;
    return '$sign${totalSec ~/ 60}m ${(totalSec % 60).toString().padLeft(2, '0')}s';
  }

  static String timeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  static int ageFromDob(DateTime dob) {
    final now = DateTime.now();
    var age = now.year - dob.year;
    if (now.month < dob.month || (now.month == dob.month && now.day < dob.day)) {
      age--;
    }
    return age;
  }
}