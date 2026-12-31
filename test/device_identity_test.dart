import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/discovery/device_identity.dart';

void main() {
  test('normalizeMac accepts real MACs only', () {
    expect(normalizeMac(' 20-72-A9-51-33-26 '), '20:72:a9:51:33:26');
    for (final bad in [
      null,
      '',
      'nope',
      '20:72:a9:51:33',
      '20:72:a9:51:33:26:00',
      '00:00:00:00:00:00',
      '02:00:00:00:00:00',
    ]) {
      expect(normalizeMac(bad), isNull, reason: '$bad');
    }
  });

  test('a placeholder bt falls through to the name', () {
    String id(String bt) => androidTvDeviceId(
      ipAddress: '1.2.3.4',
      instanceName: 'TV',
      bluetoothMac: bt,
    );
    expect(id('02:00:00:00:00:00'), 'android-tv-name-tv');
    expect(id('20:72:A9:51:33:26'), 'android-tv-20-72-a9-51-33-26');
  });

  test('isMacBasedId', () {
    expect(isMacBasedId('android-tv-20-72-a9-51-33-26'), isTrue);
    expect(isMacBasedId('android-tv-name-tv'), isFalse);
    expect(isMacBasedId('android-tv-192-168-1-2'), isFalse);
  });

  test('MAC from a TV certificate', () {
    expect(
      macFromCommonName('atvremote/dangal/dangal/MiTV-AXSO0/20:72:A9:51:33:26'),
      '20:72:a9:51:33:26',
    );
    expect(macFromCommonName('remote-tv'), isNull);
    final pem = File('test/fixtures/server_cert.pem').readAsStringSync();
    expect(macFromCertificatePem(pem), 'c4:74:1e:be:b4:77');
    expect(macFromCertificatePem('garbage'), isNull);
  });
}
