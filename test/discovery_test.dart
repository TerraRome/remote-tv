import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/discovery/providers/manual/manual_address.dart';
import 'package:remote/core/discovery/providers/manual/manual_discovery_provider.dart';
import 'package:remote/core/discovery/providers/mdns/mdns_record_parser.dart';

void main() {
  group('normalizeIpv4', () {
    test('accepts plain dotted quads', () {
      expect(normalizeIpv4('192.168.1.2'), '192.168.1.2');
      expect(normalizeIpv4('10.0.0.255'), '10.0.0.255');
      expect(normalizeIpv4('255.255.255.255'), '255.255.255.255');
    });

    test('trims surrounding whitespace', () {
      expect(normalizeIpv4('  192.168.1.2\n'), '192.168.1.2');
    });

    test('rejects wrong shape', () {
      for (final input in [
        '',
        '192.168.1',
        '192.168.1.2.3',
        '192.168..2',
        '192.168.1.',
        'a.b.c.d',
        '192.168.1.2:6466',
        'http://192.168.1.2',
        '::1',
        'fe80::1',
      ]) {
        expect(normalizeIpv4(input), isNull, reason: input);
      }
    });

    test('rejects out-of-range octets', () {
      expect(normalizeIpv4('256.0.0.1'), isNull);
      expect(normalizeIpv4('192.168.1.999'), isNull);
    });

    test('rejects ambiguous leading zeros', () {
      expect(normalizeIpv4('010.0.0.1'), isNull);
      expect(normalizeIpv4('192.168.01.2'), isNull);
      expect(normalizeIpv4('0.0.0.0'), isNull);
    });

    test('accepts 0 inside an octet but not as a whole leading-zero octet', () {
      expect(normalizeIpv4('192.168.0.1'), '192.168.0.1');
      expect(normalizeIpv4('0.168.1.2'), isNull); // 0.0.0.0/8
    });
  });

  group('ManualDiscoveryProvider.deviceForIp', () {
    final provider = ManualDiscoveryProvider();

    test(
      'builds a device on the remote port with the pairing port recorded',
      () {
        final device = provider.deviceForIp('192.168.1.2')!;
        expect(device.id, 'android-tv-192-168-1-2');
        expect(device.ipAddress, '192.168.1.2');
        expect(device.port, 6466);
        expect(device.deviceType, 'android_tv');
        expect(device.metadata['pairing_port'], '6467');
        expect(device.metadata['manual'], 'true');
      },
    );

    test('returns null for an invalid address', () {
      expect(provider.deviceForIp('192.168.1'), isNull);
      expect(provider.deviceForIp('not an ip'), isNull);
    });

    test('discover() yields nothing: manual entry is pull-based', () async {
      expect(await provider.discover().toList(), isEmpty);
    });
  });

  group('parseTxtRecord', () {
    test('parses the TXT payload of a real B860H STB', () {
      // Captured with: dns-sd -L "TV Ruang Tamu" _androidtvremote2._tcp local.
      // multicast_dns concatenates TXT strings with newlines and a trailing one.
      expect(parseTxtRecord('bt=C4:74:1E:BE:B4:77\n'), {
        'bt': 'C4:74:1E:BE:B4:77',
      });
    });

    test('parses multiple strings in one record', () {
      expect(parseTxtRecord('bt=C4:74:1E:BE:B4:77\nmodel=B860H V5.0\n'), {
        'bt': 'C4:74:1E:BE:B4:77',
        'model': 'B860H V5.0',
      });
    });

    test('lowercases keys and keeps value casing', () {
      expect(parseTxtRecord('BT=AA:BB:CC:DD:EE:FF'), {
        'bt': 'AA:BB:CC:DD:EE:FF',
      });
    });

    test('bare keys map to empty values', () {
      expect(parseTxtRecord('flags\n'), {'flags': ''});
    });

    test('ignores blank lines and empty input', () {
      expect(parseTxtRecord(''), isEmpty);
      expect(parseTxtRecord('\n\n \n'), isEmpty);
      expect(parseTxtRecord('bt=X\n\n\n'), {'bt': 'X'});
    });

    test('keeps "=" characters inside the value', () {
      expect(parseTxtRecord('path=a=b=c'), {'path': 'a=b=c'});
    });
  });

  group('mdnsInstanceName', () {
    const service = '_androidtvremote2._tcp';

    test('strips the service suffix from a PTR target', () {
      expect(
        mdnsInstanceName(
          'TV Ruang Tamu._androidtvremote2._tcp.local.',
          service,
        ),
        'TV Ruang Tamu',
      );
    });

    test('works without the trailing root dot', () {
      expect(
        mdnsInstanceName('TV Ruang Tamu._androidtvremote2._tcp.local', service),
        'TV Ruang Tamu',
      );
    });

    test('is case-insensitive about the suffix', () {
      expect(
        mdnsInstanceName('TV._AndroidTVRemote2._TCP.local.', service),
        'TV',
      );
    });

    test('keeps dots that belong to the instance name', () {
      expect(
        mdnsInstanceName(
          'Living.Room.TV._androidtvremote2._tcp.local.',
          service,
        ),
        'Living.Room.TV',
      );
    });

    test('returns the input unchanged when the suffix is absent', () {
      expect(mdnsInstanceName('TV Ruang Tamu', service), 'TV Ruang Tamu');
    });
  });
}
