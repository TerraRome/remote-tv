# Spec: pair once, then always connect

Approved by Terra. Replaces the old boot screen and the "tap = pair" TV list.

## Behaviour

1. **TV list.** Tapping a saved TV connects with its saved pairing, no code. This holds for every
   saved TV. An unknown TV goes to pairing. Typing an IP follows the same rule. Saved TVs are always
   listed (also when the scan does not find them) and carry the label "Tersimpan".
2. **App open.** With a saved TV the remote opens at once on the last used TV, shows
   "Menyambungkan..." and connects in the background. Without one, the TV list opens.
3. **Code screen.** Opens only for an unknown TV, or when the user presses "Pairing ulang" after the TV
   rejected the saved pairing. It never opens by itself. A rejection shows "Pairing ulang" and
   "Coba lagi". Pairing again refuses when another TV answers at the saved address.
4. **Unreachable.** After the first failed attempt, and at the latest after 6 s, the remote shows
   "TV tidak terjangkau" with "Coba lagi" and "Ganti TV". Retrying continues in the background.
5. **Several TVs.** All paired TVs are remembered; the most recently connected one opens.
6. **Leaving the remote.** No back arrow. The menu at the top right holds "Ganti TV" and, separately,
   "Lupakan TV"; it works in every connection status. "Ganti TV" pushes the list on top of the remote,
   so Android back returns to the remote; back on the remote leaves the app. The current TV stays
   connected (or keeps retrying) behind the list and never closes it; it is replaced only when another
   TV is chosen.
7. **Existing pairings** are migrated and never deleted silently.

Out of scope: comparing the TV certificate on reconnect, iOS, Touchpad/Apps, store release, redesign.

## Design

### One owner of the connection
`AutoConnectEngine` is the only thing that opens a remote connection. `RemoteBloc` mirrors its state and
sends keys. `AndroidTvConnectionManager.connect` makes exactly one attempt; the engine does the retrying.

### A dead connection is reported as dead
A session that fails, is closed by the TV, or goes idle leaves the `ready` stage and tells the manager,
which emits `disconnected`. The engine reacts by reconnecting. On resume the engine asks the manager to
drop a session that has heard nothing for 10 s (the TV pings every 5 s), because a frozen process does
not notice that its socket died.

### What counts as a rejection
The TV rejecting our certificate reaches Dart in one of two ways: a TLS certificate alert, or the
connection closing after our side of the handshake and before the first message. Both raise
`DriverPairingRequiredException`. The second one can also happen while a TV restarts, so the engine
tries once more after 1 s and only then reports a rejection. Timeouts, refused connections and closes
after the first message are never rejections.

### Stable TV id
The id is `android-tv-<mac>`. The MAC comes from the mDNS TXT record, or else from the common name of the
TV certificate (`atvremote/.../<mac>`), which any client can read from the pairing port without the TV
showing anything. Placeholder MACs (`00:00:00:00:00:00`, `02:00:00:00:00:00`) are ignored.

`KnownTvResolver.resolve(device)` answers "is this a saved TV?":
1. same id -> saved;
2. otherwise read the MAC from the TV. A saved TV with that id, or whose stored certificate has that MAC,
   is the same TV. If none matches and the device id is not MAC based, the device gets the MAC id;
3. MAC not readable, device id not MAC based, and a saved TV has the same address -> saved;
4. otherwise unknown.

### Migration (each start, before the UI, idempotent, never throws)
* `saved_tvs` (JSON list) is created from `last_connected_tv` plus every other id with a `paired` flag.
  The old key is left in place.
* A saved id that is not MAC based is renamed using the MAC in its stored TV certificate: copy, update the
  list, then remove the old copy. If the target exists or the private key cannot be read, it is left alone.

### Lost private key
Connecting without a readable key raises `DriverPairingRequiredException`. Pairing then creates a new
identity. "Lupakan TV" removes everything stored for that TV, including the client identity, which is
per TV and not shared.

## Tickets

1. **Driver**: serialised sends, dead sessions reported, rejection detection, single connect attempt,
   no parallel sockets, lost key recovery, no pairing code in logs.
2. **Saved TVs and identity**: list store, stable ids, resolver, migration, faster mDNS resolve.
3. **Flow and UI**: engine loop, remote banner, TV list, routing, lifecycle, wiring, docs.
   Blocked by 1 and 2.
