/// Parsers for the mDNS records Android TV / Google TV advertise.
///
/// Pure functions, no I/O, so they can be tested against records captured from
/// a real device with `dns-sd` / `avahi-browse`.
library;

/// Service type Android TV / Google TV devices advertise (no trailing dot).
const String androidTvMdnsServiceType = '_androidtvremote2._tcp';

/// Splits one TXT record payload into key/value pairs.
///
/// `multicast_dns` concatenates the length-prefixed strings of a single TXT
/// record with newlines, so a payload looks like `bt=C4:74:1E:BE:B4:77\n`.
/// Keys are lowercased; a bare key (no `=`) maps to an empty value.
Map<String, String> parseTxtRecord(String raw) {
  final result = <String, String>{};
  for (final line in raw.split('\n')) {
    final entry = line.trim();
    if (entry.isEmpty) continue;
    final eq = entry.indexOf('=');
    if (eq < 0) {
      result[entry.toLowerCase()] = '';
      continue;
    }
    if (eq == 0) continue; // "=value" carries no key
    result[entry.substring(0, eq).trim().toLowerCase()] = entry
        .substring(eq + 1)
        .trim();
  }
  return result;
}

/// Turns a PTR target (`"TV Ruang Tamu._androidtvremote2._tcp.local."`) into the
/// user-visible instance name (`"TV Ruang Tamu"`).
///
/// The trailing dot is optional and the comparison is case-insensitive, because
/// both forms appear in the wild. Instance names may themselves contain dots,
/// so the suffix is removed from the end rather than splitting on the first dot.
String mdnsInstanceName(String domainName, String serviceType) {
  var name = domainName.trim();
  while (name.endsWith('.')) {
    name = name.substring(0, name.length - 1);
  }
  var suffix = serviceType.trim().toLowerCase();
  while (suffix.endsWith('.')) {
    suffix = suffix.substring(0, suffix.length - 1);
  }
  // PTR targets are FQDNs: `<instance>.<service>.<domain>.` — the domain is
  // `local` for mDNS. Accept both with and without it.
  for (final candidate in ['$suffix.local', suffix]) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.$candidate')) {
      return name.substring(0, name.length - candidate.length - 1);
    }
  }
  return name;
}
