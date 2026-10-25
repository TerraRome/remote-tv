/// Stable identity for a discovered Android TV.
///
/// The mDNS TXT record carries `bt=<bluetooth mac>`, which survives a DHCP lease
/// change; the IP does not. Pairing certificates are stored per device id, so an
/// id derived from the IP would orphan the pairing whenever the router hands out
/// a new address.
library;

/// Prefix shared by every Android TV device id.
const String androidTvIdPrefix = 'android-tv-';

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
  final mac = bluetoothMac?.trim();
  if (mac != null && mac.isNotEmpty) {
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
