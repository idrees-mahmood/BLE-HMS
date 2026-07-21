/// Fault-injection configuration for the in-process [MessageBus]. Each
/// primitive is independent and composes — set several at once to
/// exercise combined network conditions.
class FaultConfig {
  /// Uniform per-message drop probability, in [0.0, 1.0]. Applied to
  /// every routed message regardless of type.
  final double dropRate;

  /// Inclusive (min, max) milliseconds of artificial latency. When set,
  /// each routed message is delayed by a uniformly-distributed value
  /// in this range. Variable latency is also the mechanism by which
  /// messages naturally reorder in the in-process bus.
  final (int, int)? latencyRange;

  /// Reserved — not currently honoured by [MessageBus]; reordering
  /// emerges from variable latency in practice.
  final bool reorderMessages;

  /// Optional per-message-type drop rates. When present and the
  /// message's type is in the map, this overrides [dropRate] for
  /// that message. Values outside [0.0, 1.0] are clamped.
  ///
  /// Useful for testing the anti-entropy layer in isolation: set
  /// `{'data_update': 1.0}` to disable the incremental path entirely
  /// and prove that digests are sufficient to drive convergence.
  final Map<String, double> dropRateByType;

  /// If non-null, the bus uses this as the seed for its internal
  /// pseudorandom generator. Pinning a seed makes drop / latency
  /// outcomes reproducible across test runs, which is essential for
  /// triaging resilience failures. Leave null for true randomness.
  final int? rngSeed;

  const FaultConfig({
    this.dropRate = 0.0,
    this.latencyRange,
    this.reorderMessages = false,
    this.dropRateByType = const {},
    this.rngSeed,
  });

  /// Returns the effective drop probability for [messageType] under
  /// this configuration.
  double effectiveDropRate(String messageType) {
    final perType = dropRateByType[messageType];
    if (perType != null) return perType.clamp(0.0, 1.0);
    return dropRate.clamp(0.0, 1.0);
  }

  static const none = FaultConfig();
}
