import 'dart:async';

import 'package:injectable/injectable.dart';

import '../../enums/connection_state.dart';
import '../../logger/app_logger.dart';
import '../driver_exception.dart';
import '../models/driver_connection.dart';
import '../models/driver_device.dart';
import '../models/driver_pairing_session.dart';
import 'protocol/android_tv_protocol_handler.dart';
import 'transport/android_tv_transport.dart';

/// Manages the Android TV remote (v2) session on port 6466.
@singleton
class AndroidTvConnectionManager {
  AndroidTvConnectionManager({
    required AndroidTvProtocolHandler protocol,
    required AndroidTvTransport transport,
  }) : _protocol = protocol,
       _transport = transport;

  final AndroidTvProtocolHandler _protocol;
  final AndroidTvTransport _transport;

  DriverDevice? _connectedDevice;
  DateTime? _connectedAt;
  bool _disposed = false;

  final _connectionStateController =
      StreamController<TvConnectionState>.broadcast();

  Stream<TvConnectionState> get connectionState =>
      _connectionStateController.stream;

  bool get isConnected => _transport.isConnected && _connectedDevice != null;

  DriverDevice? get connectedDevice => _connectedDevice;

  /// Connect to a device.
  Future<DriverConnection> connect(
    DriverDevice device, {
    int maxRetries = 3,
    Duration retryDelay = const Duration(seconds: 2),
  }) async {
    AppLogger.d(
      '[AndroidTvConnMgr] connect() ${device.ipAddress}:${device.port}',
    );
    if (_disposed) throw StateError('Connection manager disposed');

    final port = device.port == 0 ? 6466 : device.port;

    if (isConnected) {
      if (_connectedDevice?.ipAddress == device.ipAddress &&
          _connectedDevice?.port == port) {
        AppLogger.d('[AndroidTvConnMgr] already connected to same device');
        return _connectionFor(device);
      }
      AppLogger.d('[AndroidTvConnMgr] different device, disconnecting first');
      await disconnect();
    }

    _connectionStateController.add(TvConnectionState.connecting);

    for (int attempt = 0; attempt <= maxRetries; attempt++) {
      AppLogger.d('[AndroidTvConnMgr] connect attempt $attempt/$maxRetries');
      try {
        await _protocol.connect(device.ipAddress, port);
        _connectedDevice = device;
        _connectedAt = DateTime.now();
        _connectionStateController.add(TvConnectionState.connected);
        AppLogger.i(
          '[AndroidTvConnMgr] connected to ${device.ipAddress}:$port',
        );
        return _connectionFor(device);
      } on DriverException catch (e, s) {
        AppLogger.w(
          '[AndroidTvConnMgr] DriverException attempt $attempt',
          e,
          s,
        );
        if (attempt >= maxRetries) {
          _connectionStateController.add(TvConnectionState.failed);
          rethrow;
        }
        await Future<void>.delayed(retryDelay);
      } catch (e, s) {
        AppLogger.e('[AndroidTvConnMgr] error attempt $attempt', e, s);
        if (attempt >= maxRetries) {
          _connectionStateController.add(TvConnectionState.failed);
          throw DriverConnectionException(
            'Failed to connect to ${device.ipAddress}:$port after ${maxRetries + 1} attempts: $e',
            cause: e is Exception ? e : null,
          );
        }
        await Future<void>.delayed(retryDelay);
      }
    }
    throw DriverConnectionException('Unreachable');
  }

  DriverConnection _connectionFor(DriverDevice device) {
    final at = _connectedAt ?? DateTime.now();
    return DriverConnection(
      deviceId: device.id,
      driverId: 'android_tv',
      state: 'connected',
      sessionToken: 'session_${device.id}_${at.millisecondsSinceEpoch}',
      connectedAt: at,
      lastActivityAt: at,
    );
  }

  /// Perform pairing on port 6467.
  Future<DriverPairingSession> pair(DriverDevice device) async {
    AppLogger.d('[AndroidTvConnMgr] pair() device=${device.id}');
    if (_disposed) throw StateError('Connection manager disposed');

    _connectionStateController.add(TvConnectionState.pairing);
    final ack = await _protocol.initiatePairing();
    AppLogger.d('[AndroidTvConnMgr] pairing ack received: $ack');

    return DriverPairingSession(
      deviceId: device.id,
      sessionId: 'pair_${device.id}_${DateTime.now().millisecondsSinceEpoch}',
      pin: 0,
      isPaired: false,
      createdAt: DateTime.now(),
      expiresAt: DateTime.now().add(const Duration(seconds: 30)),
    );
  }

  /// Submit the code shown on the TV to complete pairing.
  Future<bool> submitPin(DriverPairingSession session, String pin) async {
    AppLogger.d('[AndroidTvConnMgr] submitPin() pin=$pin');
    if (_disposed) throw StateError('Connection manager disposed');
    try {
      await _protocol.sendPin(pin);
      return _protocol.isPaired;
    } catch (e, s) {
      AppLogger.e('[AndroidTvConnMgr] submitPin error', e, s);
      throw DriverPairingException(
        'Pairing failed: $e',
        cause: e is Exception ? e : null,
      );
    }
  }

  /// Disconnect from the device.
  Future<void> disconnect() async {
    AppLogger.d('[AndroidTvConnMgr] disconnect()');
    _connectionStateController.add(TvConnectionState.disconnecting);
    try {
      await _protocol.disconnect();
    } catch (e, s) {
      AppLogger.e('[AndroidTvConnMgr] disconnect error', e, s);
    }
    _connectedDevice = null;
    _connectedAt = null;
    _connectionStateController.add(TvConnectionState.disconnected);
  }

  /// Send a key event.
  Future<void> sendKeyEvent(int keyCode, {int action = 0}) async {
    AppLogger.d('[AndroidTvConnMgr] sendKeyEvent keyCode=$keyCode');
    if (!isConnected) {
      throw DriverConnectionException('Not connected to device');
    }
    try {
      await _protocol.sendKeyEvent(keyCode, 0);
      if (action == 0) {
        await _protocol.sendKeyEvent(keyCode, 1);
      }
    } catch (e, s) {
      AppLogger.e('[AndroidTvConnMgr] key event error', e, s);
      throw DriverCommandException(
        'Key event failed: $e',
        cause: e is Exception ? e : null,
      );
    }
  }

  /// Clean up.
  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    await _connectionStateController.close();
  }
}
