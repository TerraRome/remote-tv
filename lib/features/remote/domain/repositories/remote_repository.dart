import '../../../../core/enums/remote_command.dart';
import '../../../discovery/domain/entities/tv_device.dart';

abstract interface class RemoteRepository {
  /// Connect to an already-paired TV. Throws `DriverPairingRequiredException`
  /// when the TV rejects our certificate.
  Future<void> connect(TvDevice device);

  Future<void> sendCommand(TvDevice device, RemoteCommand command);
}
