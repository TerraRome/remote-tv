import 'package:injectable/injectable.dart';
import 'package:remote/core/enums/remote_command.dart';
import '../driver_exception.dart';
import '../models/driver_capability.dart';
import '../models/driver_connection.dart';
import '../models/driver_device.dart';
import '../models/driver_info.dart';
import '../models/driver_pairing_session.dart';
import '../tv_driver.dart';
import 'android_keycodes.dart';
import 'android_tv_connection_manager.dart';

@Singleton()
@Named('android_tv')
class AndroidTvDriver implements TvDriver {
  final AndroidTvConnectionManager _connectionManager;

  AndroidTvDriver(this._connectionManager);

  @override
  String get id => 'android_tv';

  @override
  String get name => 'Android TV Driver';

  @override
  String get manufacturer => 'Google';

  @override
  DriverInfo get info => const DriverInfo(
    id: 'android_tv',
    name: 'Android TV Driver',
    manufacturer: 'Google',
    version: '2.0.0',
    description: 'Android TV / Google TV remote via Android TV Remote v2',
  );

  @override
  Set<DriverCapability> get capabilities => {
    DriverCapability.discovery,
    DriverCapability.pairing,
    DriverCapability.power,
    DriverCapability.volume,
    DriverCapability.mute,
    DriverCapability.home,
    DriverCapability.back,
    DriverCapability.menu,
    DriverCapability.dPad,
  };

  @override
  Future<bool> supports(DriverDevice device) async =>
      device.deviceType == 'android_tv' ||
      device.deviceType == 'android_tv_emulator' ||
      device.deviceType == 'android_tv_remote';

  @override
  Stream<DriverDevice> discover() async* {
    throw const DriverNotImplementedException(
      'discover not implemented for android_tv',
    );
  }

  @override
  Future<DriverConnection> connect(DriverDevice device) async {
    return _connectionManager.connect(device);
  }

  @override
  Future<DriverPairingSession> pair(DriverDevice device) async {
    return _connectionManager.pair(device);
  }

  @override
  Future<bool> submitPin(DriverPairingSession session, String pin) async {
    return _connectionManager.submitPin(session, pin);
  }

  @override
  Future<void> disconnect() async {
    await _connectionManager.disconnect();
  }

  @override
  Future<void> sendCommand(RemoteCommand command) async {
    final keyCode = remoteCommandToAndroidKeyCode(command);
    await _connectionManager.sendKeyEvent(keyCode);
  }
}
