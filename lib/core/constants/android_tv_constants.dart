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

  /// Client name shown on the TV during pairing, and the CN/SAN of the client
  /// certificate (`androidtvremote2` passes `client_name` to both).
  static const String clientName = 'remote-tv';

  /// `pairing.py::PAIRING_TIMEOUT` — every handshake step is answered by the TV
  /// itself, so this never waits on a human.
  static const Duration pairingStageTimeout = Duration(seconds: 10);

  /// How long the user may sit on the code screen before the pairing session is
  /// considered dead and the flow has to restart.
  static const Duration pairingUserTimeout = Duration(minutes: 1);

  /// `remote.py` waits 16 s of silence before dropping an idle connection; the
  /// TV pings every 5 s. Keep a little slack above the ping interval.
  static const Duration remoteKeepaliveTimeout = Duration(seconds: 20);

  /// How long each stage of the 6466 handshake may take.
  static const Duration remoteStageTimeout = Duration(seconds: 10);

  /// Client identity the reference library sends in `remote_configure`.
  static const String remoteClientPackage = 'atvremote';
  static const String remoteClientVersion = '1.0.0';
}
