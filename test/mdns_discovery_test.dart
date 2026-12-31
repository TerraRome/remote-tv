import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:multicast_dns/multicast_dns.dart';
import 'package:remote/core/discovery/providers/mdns/mdns_discovery_provider.dart';

const service = '_androidtvremote2._tcp.local';

/// Every lookup emits its records at once and stays open, like the real client
/// which only closes a lookup when its timeout runs out.
final class FakeMdns implements MDnsClient {
  FakeMdns(this.txt);

  final List<String> txt;
  bool stopped = false;
  final _open = <StreamController<ResourceRecord>>[];

  @override
  Stream<T> lookup<T extends ResourceRecord>(
    ResourceRecordQuery query, {
    Duration timeout = const Duration(seconds: 5),
  }) {
    final name = query.fullyQualifiedName;
    const until = 1 << 50;
    final records = <ResourceRecord>[
      if (T == PtrResourceRecord)
        PtrResourceRecord(name, until, domainName: 'TV.$service'),
      if (T == SrvResourceRecord)
        SrvResourceRecord(
          name,
          until,
          target: 'tv.local',
          port: 6466,
          priority: 0,
          weight: 0,
        ),
      if (T == TxtResourceRecord)
        for (final text in txt) TxtResourceRecord(name, until, text: text),
      if (T == IPAddressResourceRecord)
        IPAddressResourceRecord(
          name,
          until,
          address: InternetAddress('10.0.0.9'),
        ),
    ];
    final controller = StreamController<T>();
    records.cast<T>().forEach(controller.add);
    _open.add(controller);
    return controller.stream;
  }

  @override
  void stop() => stopped = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('emits as soon as the records arrive, without waiting out', () async {
    final client = FakeMdns(['model=X\n', 'bt=20:72:A9:51:33:26\n']);
    final provider = MdnsDiscoveryProvider(createClient: () => client);

    // The PTR lookup is still open: the device must not wait for it.
    final device = await provider.discover().first.timeout(
      const Duration(seconds: 1),
    );

    expect(device.id, 'android-tv-20-72-a9-51-33-26');
    expect(device.ipAddress, '10.0.0.9');
    expect(device.metadata['model'], 'X');
    expect(client.stopped, isTrue, reason: 'cancelling stops the client');
  });
}
