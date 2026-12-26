/// Normalizes a user-typed IPv4 address.
///
/// Returns the dotted-quad form, or null when [input] is not a plain IPv4
/// address. Deliberately strict: no hostnames, no IPv6, no leading zeros
/// (`010.0.0.1` is octal for some resolvers and ambiguous for humans).
String? normalizeIpv4(String input) {
  final parts = input.trim().split('.');
  if (parts.length != 4) return null;
  final octets = <int>[];
  for (final part in parts) {
    if (part.isEmpty || part.length > 3) return null;
    if (part.length > 1 && part.startsWith('0')) return null;
    if (!part.codeUnits.every((c) => c >= 0x30 && c <= 0x39)) return null;
    final value = int.parse(part);
    if (value > 255) return null;
    octets.add(value);
  }
  if (octets[0] == 0) return null; // 0.0.0.0/8 is not a usable TV address
  return octets.join('.');
}

/// [kept], unless it is missing or only an address: then [fresh].
String preferRealName(String? kept, String fresh) =>
    kept != null && normalizeIpv4(kept) == null ? kept : fresh;
