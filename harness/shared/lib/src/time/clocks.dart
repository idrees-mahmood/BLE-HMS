/// NTP-synced wall-clock in milliseconds since the Unix epoch.
///
/// Uses Dart's [DateTime.now] which on macOS / Linux derives from
/// `gettimeofday`, in turn slewed by the NTP daemon. Cross-site
/// comparisons are valid only to NTP accuracy — typically within
/// ~50ms over public NTP, sub-ms over a local stratum-1.
int wallTimeMs() => DateTime.now().millisecondsSinceEpoch;

/// Device-local monotonic clock in microseconds. Immune to NTP slews
/// and wall-clock changes — use for measuring durations, not for
/// cross-device timestamps.
int monotonicUs() {
  // Stopwatch is monotonic on all supported Dart runtimes.
  // We use a single shared stopwatch started at process boot.
  return _bootStopwatch.elapsedMicroseconds;
}

final Stopwatch _bootStopwatch = Stopwatch()..start();
