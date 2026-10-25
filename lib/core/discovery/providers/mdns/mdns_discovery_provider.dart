import 'dart:async';

import 'package:multicast_dns/multicast_dns.dart';

import '../../../constants/android_tv_constants.dart';
import '../../../drivers/models/driver_device.dart';
import '../../../logger/app_logger.dart';
import '../../discovery_provider.dart';
import '../../models/discovery_protocol.dart';
import '../../device_identity.dart';
import 'mdns_record_parser.dart';
import 'multicast_lock.dart';

/// Discovers Android TV / Google TV devices via mDNS.
///
/// Only `_androidtvremote2._tcp` is queried: that is the service the Android TV
/// Remote v2 app on the device advertises (verified on a B860H STB, which
/// resolves to `<host>.local.:6466` with TXT `bt=<bluetooth mac>`).
class MdnsDiscoveryProvider implements DiscoveryProvider {
  MDnsClient? _client;

  static const Duration _ptrTimeout = Duration(seconds: 5);
  static const Duration _resolveTimeout = Duration(seconds: 2);

  @override
  String get id => 'mdns';

  @override
  String get name => 'mDNS Discovery';

  @override
  Set<DiscoveryProtocol> get protocols => {DiscoveryProtocol.mdns};

  @override
  Future<bool> isSupported() async => true;

  @override
  Stream<DriverDevice> discover() async* {
    await MulticastLock.acquire();
    try {
      _client = MDnsClient();
      await _client!.start();
    } catch (e, s) {
      AppLogger.w('[mDNS] client start failed, discovery skipped', e, s);
      _client = null;
      await MulticastLock.release();
      return;
    }

    final controller = StreamController<DriverDevice>();
    unawaited(_doDiscovery(controller));

    yield* controller.stream;

    _client?.stop();
    _client = null;
    await MulticastLock.release();
  }

  Future<void> _doDiscovery(StreamController<DriverDevice> controller) async {
    try {
      final client = _client;
      if (client == null) return;

      final ptrs = <PtrResourceRecord>[];
      await for (final ptr
          in client
              .lookup<PtrResourceRecord>(
                ResourceRecordQuery.serverPointer(androidTvMdnsServiceType),
              )
              .timeout(_ptrTimeout, onTimeout: (sink) => sink.close())) {
        ptrs.add(ptr);
      }
      AppLogger.d('[mDNS] $androidTvMdnsServiceType → ${ptrs.length} PTR');

      final seen = <String>{};
      for (final ptr in ptrs) {
        final device = await _resolveDevice(client, ptr, seen);
        if (device != null) {
          AppLogger.d(
            '[mDNS] resolved ${device.name} @ ${device.ipAddress}:${device.port}',
          );
          controller.add(device);
        }
      }
    } on TimeoutException catch (e) {
      AppLogger.w('[mDNS] PTR query timed out', e);
    } catch (e, s) {
      AppLogger.e('[mDNS] discovery failed', e, s);
      controller.addError(e, s);
    } finally {
      await controller.close();
    }
  }

  Future<DriverDevice?> _resolveDevice(
    MDnsClient client,
    PtrResourceRecord ptr,
    Set<String> seen,
  ) async {
    final serviceName = ptr.domainName;
    if (serviceName.isEmpty) return null;

    try {
      String? target;
      int? port;
      await for (final srv
          in client
              .lookup<SrvResourceRecord>(
                ResourceRecordQuery.service(serviceName),
              )
              .timeout(_resolveTimeout, onTimeout: (sink) => sink.close())) {
        target = srv.target;
        port = srv.port;
      }
      if (target == null) {
        AppLogger.d('[mDNS] no SRV record for $serviceName');
        return null;
      }

      final txtData = <String, String>{};
      await for (final txt
          in client
              .lookup<TxtResourceRecord>(ResourceRecordQuery.text(serviceName))
              .timeout(_resolveTimeout, onTimeout: (sink) => sink.close())) {
        txtData.addAll(parseTxtRecord(txt.text));
      }

      var ipAddress = await _resolveAddress(
        client,
        ResourceRecordQuery.addressIPv4(target),
      );
      ipAddress ??= await _resolveAddress(
        client,
        ResourceRecordQuery.addressIPv6(target),
      );
      if (ipAddress == null) {
        AppLogger.d('[mDNS] no address for $target');
        return null;
      }

      // Dedup by IP: one TV can answer on several PTRs/ports.
      if (!seen.add(ipAddress)) return null;

      final name = mdnsInstanceName(serviceName, androidTvMdnsServiceType);
      return DriverDevice(
        // Stable across DHCP changes: derived from the advertised MAC, not the IP.
        id: androidTvDeviceId(
          ipAddress: ipAddress,
          instanceName: name,
          bluetoothMac: txtData['bt'],
        ),
        name: name,
        ipAddress: ipAddress,
        // The advertised port is 6466 (remote). Pairing uses 6467.
        port: port ?? AndroidTvConstants.remotePort,
        deviceType: 'android_tv',
        // Only what the device actually advertised: the real TXT record of a
        // B860H STB carries just `bt=<bluetooth mac>`, so model/manufacturer
        // stay null rather than being guessed.
        modelName: txtData['model'],
        manufacturer: txtData['manufacturer'],
        metadata: <String, String>{
          'service_name': serviceName,
          'pairing_port': '${AndroidTvConstants.pairingPort}',
          ...txtData,
        },
      );
    } on TimeoutException catch (e) {
      AppLogger.w('[mDNS] resolve timed out for $serviceName', e);
      return null;
    } catch (e, s) {
      AppLogger.e('[mDNS] resolve failed for $serviceName', e, s);
      return null;
    }
  }

  Future<String?> _resolveAddress(
    MDnsClient client,
    ResourceRecordQuery query,
  ) async {
    String? address;
    await for (final ip
        in client
            .lookup<IPAddressResourceRecord>(query)
            .timeout(_resolveTimeout, onTimeout: (sink) => sink.close())) {
      address = ip.address.address;
    }
    return address;
  }

  @override
  Future<void> dispose() async {
    _client?.stop();
    _client = null;
  }
}
