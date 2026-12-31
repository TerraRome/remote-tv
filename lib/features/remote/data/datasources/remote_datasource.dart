import 'package:injectable/injectable.dart';
import '../../../../core/drivers/driver_registry.dart';
import '../../../../core/drivers/tv_driver.dart';
import '../../../../core/enums/remote_command.dart';

@injectable
final class RemoteDatasource {
  final DriverRegistry _driverRegistry;

  RemoteDatasource(this._driverRegistry);

  TvDriver _getDriver() {
    final driver = _driverRegistry.resolveById('android_tv');
    if (driver == null) {
      throw Exception('No driver available for remote control');
    }
    return driver;
  }

  Future<void> sendCommand(RemoteCommand command) =>
      _getDriver().sendCommand(command);
}
