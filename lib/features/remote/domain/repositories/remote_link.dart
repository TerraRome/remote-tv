import '../entities/saved_tv.dart';

/// The connection to one TV at a time.
abstract interface class RemoteLink {
  /// One attempt at [tv]'s address. Throws `DriverPairingRequiredException`
  /// when the TV rejects our certificate.
  Future<void> connect(SavedTv tv);
  Future<void> disconnect();

  /// Drop a connection that has gone silent.
  Future<void> dropIfStale();
  bool get isConnected;

  /// Fires whenever a connection goes away, ours included.
  Stream<void> get drops;
}
