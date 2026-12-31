import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

import '../../../constants/android_tv_constants.dart';
import '../../../discovery/device_identity.dart';
import '../../../logger/app_logger.dart';

/// Reads a TV's MAC from its certificate on the pairing port, without pairing:
/// no client certificate is offered, so the TV shows nothing.
@lazySingleton
class TvMacProbe {
  TvMacProbe()
    : _port = AndroidTvConstants.pairingPort,
      _timeout = const Duration(seconds: 3);

  @visibleForTesting
  TvMacProbe.forTest({
    required int port,
    Duration timeout = const Duration(seconds: 3),
  }) : _port = port,
       _timeout = timeout;

  final int _port;
  final Duration _timeout;

  Future<String?> read(String host) async {
    RawSocket? socket;
    String? pem;

    Future<void> handshake() async {
      socket = await RawSocket.connect(host, _port, timeout: _timeout);
      await RawSecureSocket.secure(
        socket!,
        host: host,
        context: SecurityContext(withTrustedRoots: false),
        onBadCertificate: (certificate) {
          pem = certificate.pem;
          return false; // the certificate is all we came for
        },
      );
    }

    try {
      await handshake().timeout(_timeout);
    } catch (error) {
      // Aborting the handshake above always lands here.
      if (pem == null) AppLogger.d('[probe] $host: $error');
    } finally {
      await socket?.close();
    }
    return pem == null ? null : macFromCertificatePem(pem!);
  }
}
