/// One Site card on the dashboard's Sites strip. Pushed to the
/// browser in each `sites_update` envelope.
///
/// Static fields (`site`, `simSlots`, `attachedPhones`, `availableEsps`)
/// come from `RegisteredLaptop`. Dynamic fields (`connected`,
/// `clockOffsetMs`) come from the dashboard hub's live tracking of
/// WS connection state and the laptop's own clock-skew estimate.
class SiteSnapshot {
  final String site;
  final bool connected;
  final int? clockOffsetMs;
  final int simSlots;
  final List<String> attachedPhones;

  /// ESP32 device IDs the site's passive BLE scan reported at
  /// `connectAndRegister` time. Empty = none / scan didn't run.
  /// Replaces the previous single-string `esp32DeviceId` field.
  final List<String> availableEsps;

  const SiteSnapshot({
    required this.site,
    required this.connected,
    this.clockOffsetMs,
    required this.simSlots,
    required this.attachedPhones,
    this.availableEsps = const [],
  });

  Map<String, Object?> toJson() => {
        'site': site,
        'connected': connected,
        if (clockOffsetMs != null) 'clock_offset_ms': clockOffsetMs,
        'sim_slots': simSlots,
        'attached_phones': attachedPhones,
        if (availableEsps.isNotEmpty) 'available_esps': availableEsps,
      };

  @override
  bool operator ==(Object other) =>
      other is SiteSnapshot &&
      other.site == site &&
      other.connected == connected &&
      other.clockOffsetMs == clockOffsetMs &&
      other.simSlots == simSlots &&
      _listEquals(other.attachedPhones, attachedPhones) &&
      _listEquals(other.availableEsps, availableEsps);

  @override
  int get hashCode => Object.hash(
        site,
        connected,
        clockOffsetMs,
        simSlots,
        Object.hashAll(attachedPhones),
        Object.hashAll(availableEsps),
      );

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
