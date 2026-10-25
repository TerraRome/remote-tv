# Control test — B860H pairing dialog

Date: 2026-10-25
Device: `192.168.1.2` — `B860H V5.0`, mDNS instance **"TV Ruang Tamu"**, `Android-2.local`, MAC `C4:74:1E:BE:B4:77`
Purpose: decide whether the missing pairing dialog is our Dart code or a firmware limitation of this box.

No project code was changed for this test. The control script and its certificate
live outside the repo (`/tmp/atv-control/`).

## 0. Preparation

* Dart probe stopped with **SIGINT** (pids 50441, 50445). No Dart probe was run
  during the test.
* Box power-cycled: unplugged 30 s, powered on, home screen reached.
* Control venv: `/tmp/atv-control` (fresh), `androidtvremote2==0.3.2`.
* Control script derived from the reference `demo.py` at commit
  `e664a8e1f14ee458b14c646bfb3ea46f10367051` (tag v0.3.2). Note the file lives at
  **`src/demo.py`** in that tree — `demo.py` at the repo root returns 404.
  Call sequence copied from its `_pair()` / `_main()`:
  `async_generate_cert_if_missing` → `async_start_pairing` →
  `async_finish_pairing(code)` → `async_connect` → `send_key_command("HOME")`.
* Fresh client certificate generated in `/tmp/atv-control/` (not in the project).
* `client_name` = `remote-tv`, identical to the Dart probe.
* Library logging at **DEBUG**, so every inbound/outbound message is recorded.

## 1. Network snapshot

### mDNS instances of `_androidtvremote2._tcp`

| instance | host | port | TXT |
|---|---|---|---|
| TV Ruang Tamu | `Android-2.local.` | 6466 | `bt=C4:74:1E:BE:B4:77` |
| TV | `Android-3.local.` | 6466 | — |

Two Android TV devices are on this LAN. `192.168.1.2` is **TV Ruang Tamu**
(B860H); `192.168.1.5` is a different set — `MiTV-AXSO0`, cert CN
`atvremote/dangal/dangal/MiTV-AXSO0/…`. Earlier probing hit the wrong one twice
because of the similar names; all results below are `192.168.1.2`.

### Services advertised by the box (`_services._dns-sd._udp`)

`_androidtvremote2`, `_googlecast`, `_airplay`, `_raop`, `_companion-link`, `_rc`

### Ports on `192.168.1.2`

| port | service | state |
|---|---|---|
| 6466 | Android TV Remote (remote) | **open** |
| 6467 | Android TV Remote (pairing) | **open** |
| 5555 | ADB | **closed** (`Connection refused`) |
| 8008 | Google Cast (HTTP) | **open** |
| 8009 | Google Cast (TLS) | **open** |

## 2. Python control run

Full log: `/tmp/control_run.log`. Every message, in order:

```
generated new client certificate in /tmp/atv-control
device: 192.168.1.2 name='B860H V5.0' mac='C4:74:1E:BE:B4:77'
DEBUG  Connected to ('192.168.1.2', 6467)
DEBUG  Sending:  protocol_version: 2 status: STATUS_OK pairing_request { service_name: "atvremote" client_name: "remote-tv" }
DEBUG  Received: protocol_version: 2 status: STATUS_OK pairing_request_ack { }
DEBUG  Sending:  protocol_version: 2 status: STATUS_OK options { input_encodings { type: ENCODING_TYPE_HEXADECIMAL symbol_length: 6 } preferred_role: ROLE_TYPE_INPUT }
DEBUG  Received: protocol_version: 2 status: STATUS_OK options { output_encodings { type: ENCODING_TYPE_HEXADECIMAL symbol_length: 6 } preferred_role: ROLE_TYPE_INPUT }
DEBUG  Sending:  protocol_version: 2 status: STATUS_OK configuration { encoding { type: ENCODING_TYPE_HEXADECIMAL symbol_length: 6 } client_role: ROLE_TYPE_INPUT }
DEBUG  Received: protocol_version: 2 status: STATUS_OK configuration_ack { }
```

Then the script printed its wait prompt and polled `/tmp/code.txt` for 10 minutes.

| question | answer |
|---|---|
| Did the TV show a pairing dialog? | **No** |
| Did pairing succeed? | **No** — never got a code to send |
| Did the HOME button work? | **Not reached** — the script never left `async_start_pairing()` |

Every protocol step the box was asked to perform succeeded: TLS 1.3 mutual auth,
`pairing_request_ack`, server `options`, `configuration_ack`. The box accepted
the whole handshake and then displayed nothing.

## 3. Python vs Dart — message-by-message

Dart log: `/tmp/probe_final.log` (run against `192.168.1.2` at 18:29).
Dart outbound bytes re-serialized with the reference protobuf classes
(`/tmp/dump_dart_frames.py`) to compare at the byte level.

| # | direction | Python | Dart | difference |
|---|---|---|---|---|
| 1 | → | `pairing_request{service_name:"atvremote", client_name:"remote-tv"}` | same | **none** — 29 B, `080210c80152160a0961747672656d6f7465120972656d6f74652d7476` |
| 2 | ← | `pairing_request_ack{}` | same | none |
| 3 | → | `options{input_encodings{[HEX,6]}, preferred_role:INPUT}` | same | **none** — 16 B, `080210c801a201080a04080310061801` |
| 4 | ← | `options{output_encodings{[HEX,6]}, preferred_role:INPUT}` | same | none |
| 5 | → | `configuration{encoding{[HEX,6]}, client_role:INPUT}` | same | **none** — 16 B, `080210c801f201080a04080310061001` |
| 6 | ← | `configuration_ack{}` | same | none |

Also identical: `protocol_version=2`, `status=STATUS_OK` on every outbound
message, message order, `client_name`, and the fact that the box answers with
`output_encodings` (not `input_encodings`).

**No differences found.** Not in order, not in field content, not in a single
byte of the three outbound messages.

The only non-protocol difference is the client certificate (Dart's persistent
probe cert vs Python's freshly generated one) — and the box accepted both
identically, so the certificate is not the variable.

## 4. ADB

Port 5555 is **closed** on `192.168.1.2` (`nc: connectx … Connection refused`),
so the ADB path was not attempted.

ADB tidak tersedia; Developer Options/ADB over network perlu diaktifkan di box,
atau pakai jalur IR.

## 5. Conclusion

**Decision: B — firmware limitation of this box.**

The reference Python implementation, driven exactly as its own `demo.py` drives
it, with a brand-new certificate, produces a byte-identical handshake to our Dart
code and likewise never makes the B860H display a pairing dialog. Since the two
implementations are indistinguishable on the wire and only one of them is
"known good" against other devices, the failure cannot be attributed to our code.

What the box does: it completes the entire polo handshake (TLS 1.3 mutual auth →
`pairing_request_ack` → `options` → `configuration_ack`) and then stays silent,
never surfacing the code-entry UI, and never sending an error status either. The
socket remains usable (no EOF), so it is not a rejection — the pairing UI simply
never appears.

Therefore: **stop the Android TV Remote v2 path for this device.** It is not a
bug to fix on our side, and continuing T5b/T6 against `192.168.1.2` would mean
building against a device that cannot complete pairing.

### Options, in order of cost

1. **Target a device that supports it.** The other set on this LAN
   (`192.168.1.5`, `MiTV-AXSO0`) advertises `_androidtvremote2._tcp` with 6466 and
   6467 open. Running this same control script against it would show in minutes
   whether the v2 path is viable there — the Dart implementation is already
   complete up to the code prompt.
2. **ADB** — needs Developer Options + ADB over network enabled on the box; port
   5555 is currently closed. Would allow `input keyevent` but replaces the whole
   driver, not just pairing.
3. **IR / HDMI-CEC** — different hardware, out of scope for this driver.

### Not done, deliberately

* T5b and T6 are **not** continued. `test/fixtures/pairing_session_vectors.json`
  still carries a schema-derived placeholder for `secret_ack`, clearly marked as
  such; no `secret_ack` has ever been observed from this box.
* No attempt to bypass, root, or reconfigure the box.

---

# Second device — Mi TV (`192.168.1.5`)

Same procedure, applied to the other Android TV set on this LAN.

## Identity

| property | value |
|---|---|
| mDNS instance | **"TV"** |
| host | `Android.local.` |
| port | 6466 |
| TXT | `bt=20:72:A9:51:33:26` |
| IP | `192.168.1.5` |
| certificate CN | `atvremote/dangal/dangal/MiTV-AXSO0/20:72:A9:51:33:26` |
| certificate | self-signed, RSA 2048, SHA-256, valid 2021-07-14 → 2038-01-19, serial `017FCAE0988A` |

Note the mDNS hostname is `Android.local.` (not `Android-3.local.` as first
guessed from the earlier browse output) — the instance name is plain `TV`, which
is easy to confuse with `TV Ruang Tamu`.

## Ports on `192.168.1.5`

| port | service | state |
|---|---|---|
| 6466 | Android TV Remote (remote) | **open** |
| 6467 | Android TV Remote (pairing) | **open** |
| 5555 | ADB | **closed** (`Connection refused`) |
| 8009 | Google Cast (TLS) | **open** |

## Comparison with the B860H

| property | B860H (`192.168.1.2`) | Mi TV (`192.168.1.5`) |
|---|---|---|
| mDNS instance | TV Ruang Tamu | TV |
| mDNS host | `Android-2.local.` | `Android.local.` |
| cert CN | `atvremote/B860HV5_Telkom/B860HV5_Telkom/B860H V5.0/C4:74:1E:BE:B4:77` | `atvremote/dangal/dangal/MiTV-AXSO0/20:72:A9:51:33:26` |
| cert validity | 2008-12-31 → 2038-01-19 | 2021-07-14 → 2038-01-19 |
| 6466 / 6467 | open / open | open / open |
| 5555 ADB | closed | closed |
| 8009 Cast | open | open |
| pairing dialog | **never appears** (control test) | to be determined |

## Outcome for Mi TV

**Python control: success.** With a fresh certificate and `client_name`
`remote-tv`, the reference library completed the whole flow on the first attempt:

```
Sending:  pairing_request { service_name: "atvremote" client_name: "remote-tv" }
Received: pairing_request_ack { }
Sending:  options { input_encodings { [HEX,6] } preferred_role: ROLE_TYPE_INPUT }
Received: options { output_encodings { [HEX,6] } preferred_role: ROLE_TYPE_INPUT }
Sending:  configuration { encoding { [HEX,6] } client_role: ROLE_TYPE_INPUT }
Received: configuration_ack { }
-- dialog appeared on screen, code 81034F read by the operator --
Sending:  secret { secret: 813cf78de83a14956667ecf6c9d6aedda1a4b9381b1e9e8d92527e5832e68e29 }
Received: secret_ack { secret: 813cf78de83a14956667ecf6c9d6aedda1a4b9381b1e9e8d92527e5832e68e29 }
PAIRING SUKSES
Connected to ('192.168.1.5', 6466)
Received: remote_start { started: true }
Sending:  remote_key_inject { key_code: KEYCODE_HOME direction: SHORT }
is_on=True current_app=com.mitv.tvhome.atv
RESULT: pairing=OK connect=OK key=OK
```

| question | answer |
|---|---|
| Did the TV show a pairing dialog? | **Yes** |
| Did pairing succeed? | **Yes** |
| Did the HOME button work? | **Yes** — `current_app` became `com.mitv.tvhome.atv` |

The secret was recomputed independently from the certificate pair and matched the
value the library logged, byte for byte.

### Discovery: `secret_ack` echoes the secret

The real frame is **not** an empty `SecretAck`:

```
080210c801ca02220a20eff0c787da228ffa2848d36e287e2e27793afe43b11d6554e88e63c2dd5ec203
                ^^^^^^  ^^^^ ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
                field41  len  the 32-byte secret we sent, echoed back
```

The earlier placeholder (`…ca02020a00`, zero-length secret) was wrong about the
message shape. It has been replaced with this verbatim capture, and
`test/pairing_session_test.dart` now asserts that the ack carries a 32-byte
secret.

### Dart probe: success

Same flow through our own implementation, with a persistent certificate in
`tool/.probe_cert/` and a code read from `/tmp/code.txt`:

```
[pair] -> pairing_request (v2, STATUS_OK, 29B)
[pair] <- pairing_request_ack (v2, STATUS_OK)
[pair] -> options (v2, STATUS_OK, 16B)
[pair] <- options (v2, STATUS_OK)
[pair] -> configuration (v2, STATUS_OK, 16B)
[pair] <- configuration_ack (v2, STATUS_OK)
[pair] -> secret (v2, STATUS_OK, 42B)
[pair] <- secret_ack (v2, STATUS_OK)
[pair] secret accepted; pairing complete
stage: paired
cert TV tersimpan: tool/.probe_cert/server_cert.pem
```

### Verdict

The Dart implementation is correct. The B860H's failure is that box's firmware
limitation (conclusion B above); the Mi TV pairs, connects and accepts key
injection with the same code. **The Android TV Remote v2 path is viable — on the
Mi TV, not on the B860H.**
