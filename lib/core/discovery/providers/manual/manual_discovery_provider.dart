import '../../../constants/android_tv_constants.dart';
import '../../../drivers/models/driver_device.dart';
import '../../discovery_provider.dart';
import '../../models/discovery_protocol.dart';
import 'manual_address.dart';

/// Discovery path for TVs that do not answer mDNS (isolated VLAN, IGMP snooping
/// off, mesh APs, ...). The user types the IPv4 address.
///
/// Unlike mDNS there is nothing to scan for, so [discover] stays empty: the
/// device is built on demand by [deviceForIp] when the user submits an address.
class ManualDiscoveryProvider implements DiscoveryProvider {
  @override
  String get id => 'manual';

  @override
  String get name => 'Manual Discovery';

  @override
  Set<DiscoveryProtocol> get protocols => {DiscoveryProtocol.manual};

  @override
  Future<bool> isSupported() async => true;

  /// Builds the device for a user-typed address, or null if [ip] is not a
  /// valid IPv4 address. Pure: does not touch the network.
  DriverDevice? deviceForIp(String ip) {
    final normalized = normalizeIpv4(ip);
    if (normalized == null) return null;
    return DriverDevice(
      id: 'android-tv-${normalized.replaceAll('.', '-')}',
      name: normalized,
      ipAddress: normalized,
      port: AndroidTvConstants.remotePort,
      deviceType: 'android_tv',
      metadata: <String, String>{
        'manual': 'true',
        'pairing_port': '${AndroidTvConstants.pairingPort}',
      },
    );
  }

  @override
  Stream<DriverDevice> discover() => const Stream<DriverDevice>.empty();

  @override
  Future<void> dispose() async {}
}
