import 'package:injectable/injectable.dart';
import '../../../../core/drivers/driver_registry.dart';
import '../../../../core/drivers/tv_driver.dart';
import '../../../../core/drivers/models/driver_device.dart' as drv;
import '../../../../core/enums/remote_command.dart';
import '../../../../core/logger/app_logger.dart';
import '../../../discovery/domain/entities/tv_device.dart';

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

  drv.DriverDevice _toDriverDevice(TvDevice device) {
    return drv.DriverDevice(
      id: device.id,
      name: device.name,
      ipAddress: device.ipAddress,
      port: device.port,
      deviceType: device.deviceType,
    );
  }

  /// Connect (reconnect) to an already-paired TV. Never pairs.
  Future<void> connect(TvDevice device) async {
    await _getDriver().connect(_toDriverDevice(device));
  }

  Future<void> sendCommand(TvDevice device, RemoteCommand command) async {
    final driver = _getDriver();
    try {
      await driver.sendCommand(command);
    } catch (e, s) {
      AppLogger.w('[RemoteDatasource] send failed, reconnecting', e, s);
      await driver.connect(_toDriverDevice(device));
      await driver.sendCommand(command);
    }
  }
}
