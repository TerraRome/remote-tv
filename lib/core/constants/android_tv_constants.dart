final class AndroidTvConstants {
  AndroidTvConstants._();

  /// Remote-control port (protobuf `remote.RemoteMessage`).
  static const int remotePort = 6466;

  /// Pairing port (protobuf `polo.OuterMessage`). Separate connection.
  static const int pairingPort = 6467;

  /// Default timeout for TV connections.
  static const int connectionTimeoutSeconds = 5;

  /// Default timeout for discovery.
  static const int discoveryTimeoutSeconds = 10;

  /// mDNS service type advertised by Android TV / Google TV devices.
  /// Instance TXT currently observed on a real device: `bt=<bluetooth mac>`.
  static const String mdnsServiceType = '_androidtvremote2._tcp';
}
