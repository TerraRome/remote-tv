import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:remote/core/constants/android_tv_constants.dart';
import 'package:remote/core/constants/storage_keys.dart';
import 'package:remote/core/discovery/device_identity.dart';
import 'package:remote/core/drivers/android_tv/android_tv_connection_manager.dart';
import 'package:remote/core/drivers/android_tv/pairing/certificate_manager.dart';
import 'package:remote/core/drivers/android_tv/pairing/client_certificate_generator.dart';
import 'package:remote/core/drivers/android_tv/protocol/android_tv_message_codec.dart';
import 'package:remote/core/drivers/android_tv/protocol/generated/polo.pb.dart';
import 'package:remote/core/drivers/android_tv/protocol/generated/remotemessage.pb.dart';
import 'package:remote/core/drivers/android_tv/transport/secure_tls_transport.dart';
import 'package:remote/core/drivers/driver_exception.dart';
import 'package:remote/core/drivers/models/driver_device.dart';
import 'package:remote/core/drivers/models/driver_pairing_session.dart';
import 'package:remote/core/enums/connection_state.dart';
import 'package:remote/core/storage/storage_service.dart';

const id = 'android-tv-20-72-a9-51-33-26';

/// A real TLS server on localhost that acts as the TV's remote port.
class FakeTv {
  FakeTv(this.server);
  final SecureServerSocket server;
  final sockets = <SecureSocket>[];
  final keys = <RemoteMessage>[];
  var hungUp = 0;
  int get port => server.port;

  /// [trusted] null: the TV refuses every client certificate.
  /// [greet] false: the TV accepts but stays silent.
  static Future<FakeTv> start(
    GeneratedCertificate tv,
    String? trusted, {
    bool greet = true,
  }) async {
    final ctx = SecurityContext(withTrustedRoots: false)
      ..useCertificateChainBytes(utf8.encode(tv.certificatePem))
      ..usePrivateKeyBytes(utf8.encode(tv.privateKeyPem));
    if (trusted != null) ctx.setTrustedCertificatesBytes(utf8.encode(trusted));
    final s = await SecureServerSocket.bind(
      '127.0.0.1',
      0,
      ctx,
      requestClientCertificate: true,
      requireClientCertificate: true,
    );
    final f = FakeTv(s);
    s.listen((c) {
      f.sockets.add(c);
      final codec = AndroidTvMessageCodec();
      c.listen(
        (d) {
          for (final p in codec.addChunk(Uint8List.fromList(d))) {
            final m = RemoteMessage.fromBuffer(p);
            if (m.hasRemoteKeyInject()) f.keys.add(m);
          }
        },
        onError: (_) {},
        onDone: () => f.hungUp++,
      );
      if (!greet) return;
      void send(RemoteMessage m) =>
          c.add(AndroidTvMessageCodec().encodeFrame(m.writeToBuffer()));
      send(RemoteMessage(remoteConfigure: RemoteConfigure(code1: 0x26f)));
      send(RemoteMessage(remoteStart: RemoteStart(started: true)));
    }, onError: (Object _) {});
    return f;
  }

  Future<void> stop() async {
    await server.close();
    for (final s in sockets) {
      s.destroy();
    }
  }
}

Future<void> settle() =>
    Future<void>.delayed(const Duration(milliseconds: 100));

/// Answers the pairing handshake up to the code screen.
Future<SecureServerSocket> fakePairingPort(GeneratedCertificate tv) async {
  final ctx = SecurityContext(withTrustedRoots: false)
    ..useCertificateChainBytes(utf8.encode(tv.certificatePem))
    ..usePrivateKeyBytes(utf8.encode(tv.privateKeyPem));
  final server = await SecureServerSocket.bind(
    '127.0.0.1',
    AndroidTvConstants.pairingPort,
    ctx,
  );
  server.listen((c) {
    final codec = AndroidTvMessageCodec();
    c.listen((d) {
      for (final p in codec.addChunk(Uint8List.fromList(d))) {
        final request = OuterMessage.fromBuffer(p);
        final reply = OuterMessage(
          protocolVersion: 2,
          status: OuterMessage_Status.STATUS_OK,
        );
        if (request.hasPairingRequest()) reply.ensurePairingRequestAck();
        if (request.hasOptions()) reply.ensureOptions();
        if (request.hasConfiguration()) reply.ensureConfigurationAck();
        c.add(AndroidTvMessageCodec().encodeFrame(reply.writeToBuffer()));
      }
    }, onError: (_) {});
  });
  return server;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late GeneratedCertificate tvCert;
  late GeneratedCertificate clientCert;
  final tvs = <FakeTv>[];

  Future<FakeTv> fakeTv({bool trusting = true, bool greet = true}) async {
    final tv = await FakeTv.start(
      tvCert,
      trusting ? clientCert.certificatePem : null,
      greet: greet,
    );
    tvs.add(tv);
    return tv;
  }

  setUpAll(() {
    tvCert = ClientCertificateGenerator.generate('tv');
    clientCert = ClientCertificateGenerator.generate('remote-tv');
  });
  tearDown(() async {
    for (final tv in tvs) {
      await tv.stop();
    }
    tvs.clear();
  });

  group('SecureTlsTransport', () {
    SecureTlsTransport newTransport() {
      final transport = SecureTlsTransport(
        clientCertificatePem: clientCert.certificatePem,
        privateKeyPem: clientCert.privateKeyPem,
      );
      addTearDown(transport.dispose);
      return transport;
    }

    Uint8List key(int code) => AndroidTvMessageCodec().encodeFrame(
      RemoteMessage(
        remoteKeyInject: RemoteKeyInject(
          keyCode: RemoteKeyCode.valueOf(code),
          direction: RemoteDirection.SHORT,
        ),
      ).writeToBuffer(),
    );

    test('overlapping sends all arrive, in order', () async {
      final tv = await fakeTv();
      final transport = newTransport();
      await transport.connect('127.0.0.1', tv.port);

      await Future.wait([for (var c = 7; c <= 11; c++) transport.send(key(c))]);
      await settle();

      expect(
        [for (final m in tv.keys) m.remoteKeyInject.keyCode.value],
        [7, 8, 9, 10, 11],
      );
    });

    test('a close before anyone listens is not lost', () async {
      final tv = await fakeTv(greet: false);
      final transport = newTransport();
      await transport.connect('127.0.0.1', tv.port);
      await settle();
      tv.sockets.single.destroy();
      await settle();

      await expectLater(transport.incomingMessages, emitsDone);
      await expectLater(
        transport.send(key(7)),
        throwsA(isA<DriverConnectionException>()),
      );
    });

    test('only a certificate alert means pair again', () {
      DriverException map(String osError) => SecureTlsTransport.tlsError(
        HandshakeException('Handshake error in client', OSError(osError)),
        'connect',
      );
      for (final alert in [
        'TLSV13_ALERT_CERTIFICATE_REQUIRED',
        'SSLV3_ALERT_BAD_CERTIFICATE',
        'SSLV3_ALERT_CERTIFICATE_UNKNOWN',
        'TLSV1_ALERT_UNKNOWN_CA',
        'TLSV1_ALERT_ACCESS_DENIED',
      ]) {
        expect(
          map(alert),
          isA<DriverPairingRequiredException>(),
          reason: alert,
        );
      }
      for (final other in [
        'Connection terminated during handshake',
        'CERTIFICATE_VERIFY_FAILED',
        'TLSV1_ALERT_INTERNAL_ERROR',
      ]) {
        expect(map(other), isA<DriverConnectionException>(), reason: other);
      }
    });
  });

  group('AndroidTvConnectionManager', () {
    late Directory dir;
    late CertificateManager certs;
    late StorageService storage;
    late AndroidTvConnectionManager manager;
    final states = <TvConnectionState>[];

    DriverDevice device(int port) => DriverDevice(
      id: id,
      name: 'TV',
      ipAddress: '127.0.0.1',
      port: port,
      deviceType: 'android_tv',
    );

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('tvhive');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => dir.path,
          );
      FlutterSecureStorage.setMockInitialValues({
        StorageKeys.androidTvPrivateKey(id): clientCert.privateKeyPem,
      });
      storage = StorageService();
      await storage.init();
      await storage.put(
        StorageKeys.androidTvCertificate(id),
        clientCert.certificatePem,
      );
      certs = CertificateManager(
        storage: storage,
        secureStorage: const FlutterSecureStorage(),
      );
      await certs.savePairedDevice(
        deviceId: id,
        host: '127.0.0.1',
        serverCertificatePem: tvCert.certificatePem,
      );
      manager = AndroidTvConnectionManager(certificates: certs);
      states.clear();
      manager.connectionState.listen(states.add);
    });
    tearDown(() async {
      await manager.dispose();
      await Hive.close();
      await dir.delete(recursive: true);
    });

    Future<void> loseKey() => const FlutterSecureStorage().delete(
      key: StorageKeys.androidTvPrivateKey(id),
    );

    final isPairingRequired = throwsA(isA<DriverPairingRequiredException>());
    final isConnectionError = throwsA(isA<DriverConnectionException>());

    test('a saved pairing connects without a code', () async {
      final tv = await fakeTv();
      await manager.connect(device(tv.port));
      expect(manager.isConnected, isTrue);
      await manager.sendKeyEvent(3);
      await settle();
      expect(tv.keys, hasLength(1));
    });

    test('a TV that refuses our certificate requires pairing', () async {
      final tv = await fakeTv(trusting: false);
      await expectLater(manager.connect(device(tv.port)), isPairingRequired);
      await settle();
      expect(states.last, TvConnectionState.failed);
    });

    test('an unreachable TV is a connection error', () async {
      final closed = await ServerSocket.bind('127.0.0.1', 0);
      final port = closed.port;
      await closed.close();
      await expectLater(manager.connect(device(port)), isConnectionError);
    });

    test('simultaneous connects share one socket', () async {
      final tv = await fakeTv();
      await Future.wait([
        manager.connect(device(tv.port)),
        manager.connect(device(tv.port)),
      ]);
      await settle();
      expect(tv.sockets, hasLength(1));
    });

    test('a new target supersedes the attempt in flight', () async {
      final silent = await fakeTv(greet: false);
      final tv = await fakeTv();
      final old = expectLater(
        manager.connect(device(silent.port)),
        isConnectionError,
      );
      await settle();

      await manager.connect(device(tv.port));

      await old;
      await settle();
      expect(silent.hungUp, 1);
      expect(manager.isConnected, isTrue);
      expect(manager.connectedDevice?.port, tv.port);
    });

    test('a supersede before the socket opens leaves no orphan', () async {
      final first = await fakeTv();
      final second = await fakeTv();
      final old = expectLater(
        manager.connect(device(first.port)),
        isConnectionError,
      );
      await manager.connect(device(second.port));
      await old;
      expect(manager.connectedDevice?.port, second.port);
    });

    test('disconnect cancels the attempt in flight', () async {
      final silent = await fakeTv(greet: false);
      final attempt = expectLater(
        manager.connect(device(silent.port)),
        isConnectionError,
      );
      await settle();

      await manager.disconnect();

      await attempt;
      await settle();
      expect(manager.isConnected, isFalse);
      expect(states.last, TvConnectionState.disconnected);
    });

    test('a dropped connection is reported and can be reopened', () async {
      final tv = await fakeTv();
      await manager.connect(device(tv.port));
      await settle();

      tv.sockets.single.destroy();
      await settle();

      expect(manager.isConnected, isFalse);
      expect(states.last, TvConnectionState.disconnected);
      await expectLater(manager.sendKeyEvent(3), isConnectionError);

      await manager.connect(device(tv.port));
      expect(tv.sockets, hasLength(2));
    });

    test('dropIfStale drops only a silent connection', () async {
      final tv = await fakeTv();
      await manager.connect(device(tv.port));
      await settle();

      await manager.dropIfStale();
      expect(manager.isConnected, isTrue);

      await manager.dropIfStale(maxSilence: const Duration(milliseconds: 50));
      await settle();
      expect(manager.isConnected, isFalse);
      expect(states.last, TvConnectionState.disconnected);
    });

    test('disconnect keeps the pairing session open', () async {
      final server = await fakePairingPort(tvCert);
      addTearDown(server.close);
      final session = await manager.pair(device(0));

      await manager.disconnect();

      // Reaching the format check proves the session is still there.
      await expectLater(
        manager.submitPin(session, 'zz'),
        throwsA(
          isA<DriverPairingException>().having(
            (e) => e.message,
            'message',
            contains('hexadecimal'),
          ),
        ),
      );
    });

    /// Saves a TV with [savedMac], then pairs with one showing [shownMac].
    Future<void> pairAgain(String savedMac, String shownMac) async {
      final old = ClientCertificateGenerator.generate('atvremote/a/$savedMac');
      final shown = ClientCertificateGenerator.generate(
        'atvremote/b/$shownMac',
      );
      await certs.savePairedDevice(
        deviceId: id,
        host: '10.0.0.1',
        serverCertificatePem: old.certificatePem,
      );
      final server = await fakePairingPort(shown);
      addTearDown(server.close);
      await manager.pair(device(0));
    }

    for (final lostKey in [false, true]) {
      test('pairing refuses another TV at the saved address'
          '${lostKey ? ', even with the key lost' : ''}', () async {
        if (lostKey) await loseKey();
        final identity = certs.loadCertificate(id);
        final keys = await const FlutterSecureStorage().readAll();

        await expectLater(
          pairAgain('AA:BB:CC:00:00:01', 'AA:BB:CC:00:00:02'),
          throwsA(
            isA<DriverPairingException>().having(
              (e) => e.message,
              'message',
              contains('Ganti TV'),
            ),
          ),
        );

        expect(certs.loadCertificate(id), identity);
        expect(await const FlutterSecureStorage().readAll(), keys);
        expect(certs.loadHost(id), '10.0.0.1');
        expect(
          macFromCertificatePem(certs.loadServerCertificate(id)!),
          'aa:bb:cc:00:00:01',
        );
        // The session is gone.
        await expectLater(
          manager.submitPin(
            DriverPairingSession(
              deviceId: id,
              sessionId: 's',
              pin: null,
              isPaired: false,
              createdAt: DateTime.now(),
              expiresAt: DateTime.now(),
            ),
            'zz',
          ),
          throwsA(
            isA<DriverPairingException>().having(
              (e) => e.message,
              'message',
              contains('No pairing session'),
            ),
          ),
        );
      });
    }

    test('pairing the same TV again goes on to the code', () async {
      await pairAgain('AA:BB:CC:00:00:01', 'AA:BB:CC:00:00:01');
    });

    test('a failed pairing with another TV leaves the saved one', () async {
      final tv = await fakeTv();
      final server = await fakePairingPort(tvCert);
      addTearDown(server.close);
      final session = await manager.pair(
        device(0).copyWith(id: 'android-tv-aa-bb-cc-dd-ee-ff'),
      );
      await expectLater(
        manager.submitPin(session, 'zz'),
        throwsA(isA<DriverPairingException>()),
      );

      expect(certs.isPaired('android-tv-aa-bb-cc-dd-ee-ff'), isFalse);
      expect(certs.loadCertificate(id), clientCert.certificatePem);
      await manager.connect(device(tv.port));
      expect(manager.isConnected, isTrue);
    });

    test('a lost private key requires pairing, without a socket', () async {
      final tv = await fakeTv();
      await loseKey();
      await expectLater(manager.connect(device(tv.port)), isPairingRequired);
      await settle();
      expect(tv.sockets, isEmpty);
    });

    test('pairing after a lost key creates a fresh identity', () async {
      await loseKey();
      final server = await fakePairingPort(tvCert);
      addTearDown(server.close);

      await manager.pair(device(0));

      expect(certs.loadCertificate(id), isNot(clientCert.certificatePem));
      expect(await certs.hasCertificate(id), isTrue);
    });

    test('an intact identity is never regenerated', () async {
      expect(
        await certs.ensureCertificate(id, commonName: 'remote-tv'),
        clientCert.certificatePem,
      );
    });
  });
}
