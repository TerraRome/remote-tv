/// Stable identity for a discovered Android TV.
///
/// The mDNS TXT record carries `bt=<bluetooth mac>`, which survives a DHCP lease
/// change; the IP does not. Pairing certificates are stored per device id, so an
/// id derived from the IP would orphan the pairing whenever the router hands out
/// a new address.
library;

import 'package:basic_utils/basic_utils.dart';

/// Prefix shared by every Android TV device id.
const String androidTvIdPrefix = 'android-tv-';

final RegExp _mac = RegExp(r'^[0-9a-f]{2}([:-][0-9a-f]{2}){5}$');

// Android reports these instead of the real address to unprivileged callers.
const _placeholderMacs = {'00:00:00:00:00:00', '02:00:00:00:00:00'};

/// Lowercase `aa:bb:cc:dd:ee:ff`, or null for malformed and placeholder values.
String? normalizeMac(String? value) {
  final mac = value?.trim().toLowerCase();
  if (mac == null || !_mac.hasMatch(mac)) return null;
  final normalized = mac.replaceAll('-', ':');
  return _placeholderMacs.contains(normalized) ? null : normalized;
}

/// Whether [id] was built from a hardware address rather than a name or IP.
bool isMacBasedId(String id) =>
    id.startsWith(androidTvIdPrefix) &&
    normalizeMac(id.substring(androidTvIdPrefix.length)) != null;

/// The MAC at the end of a TV certificate's `atvremote/.../<mac>` common name.
String? macFromCommonName(String cn) => normalizeMac(cn.split('/').last);

/// [macFromCommonName] of a PEM certificate; null when it cannot be parsed.
String? macFromCertificatePem(String pem) {
  try {
    final cn = X509Utils.x509CertificateFromPem(
      pem,
    ).tbsCertificate?.subject['2.5.4.3'];
    return cn == null ? null : macFromCommonName(cn);
  } catch (_) {
    return null;
  }
}

/// Builds a device id that does not change when the address does.
///
/// Preference order:
///  1. the Bluetooth MAC from the TXT record (`bt`), because it is a hardware
///     identity the TV advertises itself;
///  2. the mDNS instance name, which is human-chosen and therefore stable but
///     not unique in principle;
///  3. the IP address, as a last resort.
///
/// The result is lowercased and stripped of separators so `C4:74:1E:BE:B4:77`
/// and `c4-74-1e-be-b4-77` produce the same id.
String androidTvDeviceId({
  required String ipAddress,
  String? instanceName,
  String? bluetoothMac,
}) {
  final mac = normalizeMac(bluetoothMac);
  if (mac != null) {
    return '$androidTvIdPrefix${_slug(mac)}';
  }
  final name = instanceName?.trim();
  if (name != null && name.isNotEmpty) {
    return '${androidTvIdPrefix}name-${_slug(name)}';
  }
  return '$androidTvIdPrefix${_slug(ipAddress)}';
}

/// Lowercase, non-alphanumeric runs collapsed to a single dash.
String _slug(String value) {
  final lowered = value.toLowerCase();
  final buffer = StringBuffer();
  var pendingDash = false;
  for (final rune in lowered.runes) {
    final char = String.fromCharCode(rune);
    final isAlphaNumeric =
        (rune >= 0x61 && rune <= 0x7a) || (rune >= 0x30 && rune <= 0x39);
    if (isAlphaNumeric) {
      if (pendingDash && buffer.isNotEmpty) buffer.write('-');
      pendingDash = false;
      buffer.write(char);
    } else {
      pendingDash = true;
    }
  }
  return buffer.isEmpty ? lowered : buffer.toString();
}
