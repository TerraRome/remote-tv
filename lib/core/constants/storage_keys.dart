final class StorageKeys {
  StorageKeys._();

  // ── App ──
  static const String hiveBoxName = 'remote_box';

  // ── Discovery ──
  static const String lastDiscoveryTimestamp = 'last_discovery_timestamp';

  // ── Android TV Certificates ──
  static String androidTvCertificate(String deviceId) =>
      'android_tv.device.$deviceId.certificate';
  static String androidTvPrivateKey(String deviceId) =>
      'android_tv.device.$deviceId.private_key';

  /// The TV's own certificate (PEM), captured during pairing. Needed to
  /// authenticate the TV on the remote port.
  static String androidTvServerCertificate(String deviceId) =>
      'android_tv.device.$deviceId.server_certificate';

  /// Whether pairing with this device completed successfully.
  static String androidTvPaired(String deviceId) =>
      'android_tv.device.$deviceId.paired';

  /// Last known address of the paired TV, so T6 can reconnect without discovery.
  static String androidTvHost(String deviceId) =>
      'android_tv.device.$deviceId.host';

  /// The device id of an [androidTvPaired] key, or null for any other key.
  static String? pairedDeviceId(String key) =>
      RegExp(r'^android_tv\.device\.(.+)\.paired$').firstMatch(key)?.group(1);

  // ── Saved TVs ──
  /// JSON list, most recently connected first.
  static const String savedTvs = 'saved_tvs';

  // ── Last connected device ──
  static const String lastConnectedTv = 'last_connected_tv';

  // ── Settings ──
  static const String themeMode = 'theme_mode';
  static const String darkModeOverride = 'dark_mode_override';
}
