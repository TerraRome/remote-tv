# Observed TV behaviour (B860H V5.0, `192.168.1.2`)

Captured on 2026-10-25 with `androidtvremote2` 0.3.2 talking to the real device.
Everything here is measured, not assumed.

## Pairing handshake (port 6467, TLS 1.3, mutual auth)

Client messages, in order, each with `protocol_version=2` and `status=STATUS_OK`:

| # | client sends | server answers | frame (hex) |
|---|---|---|---|
| 1 | `pairing_request{service_name:"atvremote", client_name:"remote-tv"}` | `pairing_request_ack` | `080210c8015a00` |
| 2 | `options{preferred_role=INPUT, input_encodings=[HEXADECIMAL,6]}` | `options` (advertises **output**_encodings) | `080210c801a201081204080310061801` |
| 3 | `configuration{client_role=INPUT, encoding=HEXADECIMAL,6}` | `configuration_ack` | `080210c801fa0100` |

After frame 3 the TV displays the 6-symbol hex code on screen and waits.

## Wrong secret

Sending a syntactically valid 32-byte secret that does not match:

* The TV answers **exactly one** frame: `0802109203` → `status = STATUS_BAD_SECRET (402)`.
* The socket is **not** closed by the peer (verified: no EOF after 15 s of reading).
* The socket is **not** reusable: a retry on the same connection gets no answer at
  all (timeout). So a rejected code is terminal for that connection — the client
  must reconnect, and the TV then shows a **new** code.

Implication for the app: treat `STATUS_BAD_SECRET` (and a locally-detected code
mismatch, which never reaches the wire) as "session dead, restart pairing".

## Code format

6 hexadecimal symbols, case-insensitive (`bytes.fromhex` in the reference, so
`a1b2c3` and `A1B2C3` are equivalent). The first two symbols are a check byte:
they must equal the first byte of the SHA-256 secret. The reference verifies that
locally and raises `InvalidAuth` **before** sending anything.

## Certificate

The TV presents a self-signed certificate (`CN=atvremote/B860HV5_Telkom/…/<mac>`,
RSA 2048, SHA-256, valid 2008-12-31 → 2038-01-19) and requires a client
certificate; without one the handshake fails with
`TLSV13_ALERT_CERTIFICATE_REQUIRED`.

## Client private key storage on Apple platforms

`flutter_secure_storage` 10.3.4 defaults to the *data protection* keychain on
macOS (`MacOsOptions.usesDataProtectionKeychain = true` →
`kSecUseDataProtectionKeychain`). That keychain requires the
`keychain-access-groups` entitlement, which can only be signed with a
development certificate plus a provisioning profile. Without it every write
fails with `errSecMissingEntitlement (-34018)`.

Two ways out, both documented by the plugin:

* **With an Apple developer team:** add `keychain-access-groups` to
  `macos/Runner/DebugProfile.entitlements` and `Release.entitlements`, and set a
  `DEVELOPMENT_TEAM` in the Runner target.
* **Without a team (what this repo does):** keep the entitlement out and pass
  `MacOsOptions(usesDataProtectionKeychain: false)`, which selects the legacy
  file-based keychain — it needs no entitlement, so ad-hoc signing works.
  See `lib/core/storage/storage_module.dart`.

Android is unaffected: no `AndroidOptions` is passed, so it keeps the plugin
defaults (RSA-OAEP + AES-GCM backed by the Keystore).

Verified on macOS by `tool/secure_storage_check.dart`: the private key survives
an app restart with an unchanged SHA-256 fingerprint.

## Known broken: iOS build

The iOS target does **not** compile, and it was already broken before the
keychain work:

```
Swift Compiler Error (Xcode): Cannot find type 'FlutterSceneDelegate' in scope
  ios/Runner/SceneDelegate.swift:3
```

`FlutterSceneDelegate` does not exist in the Flutter 3.32.8 iOS engine
(`Flutter.xcframework/Headers/` has `FlutterAppDelegate.h`, not
`FlutterSceneDelegate`). Confirmed pre-existing by stashing the iOS changes and
rebuilding — same error. Not addressed yet; the fixes would be either removing
`SceneDelegate.swift` together with the `UIApplicationSceneManifest` scene
delegate entry, or moving to a Flutter version that ships the type. iOS also
needs a signing team before it can run on a device.

## Reconnect and rejection

Measured against a TLS server on localhost (`test/connection_manager_test.dart`,
`test/remote_session_test.dart`), not against a TV:

* A saved client certificate connects without a code.
* A server that refuses the client certificate is reported as
  `DriverPairingRequiredException`; an unreachable address is a plain connection
  error.
* Only a certificate TLS alert, or a close before the first message, counts as a
  rejection.
* A dropped or silent connection is reported as `disconnected`.

Tested with fakes only (`test/auto_connect_test.dart`, `test/flow_test.dart`):
the retry loop, the second try after 1 s before reporting a rejection, the rescan
after a rejection, and what the screens show.

Still unproven on a real TV:

* how the B860H actually refuses a certificate it no longer trusts, and whether a
  restarting TV looks the same;
* that the TV keeps a pairing across reboots;
* reconnecting after Android has frozen the app, after a Wi-Fi change and after a
  DHCP address change.
