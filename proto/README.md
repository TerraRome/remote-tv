# Protobuf schemas — Android TV Remote v2

Both schemas are copied **verbatim** from the reference implementation. They are
the only source of truth for wire format; do not edit them by hand.

| Field | Value |
| --- | --- |
| Source repo | https://github.com/tronikos/androidtvremote2 |
| Commit | `e664a8e1f14ee458b14c646bfb3ea46f10367051` (branch `main`, tag `v0.3.2`) |
| Files | `src/androidtvremote2/polo.proto`, `src/androidtvremote2/remotemessage.proto` |
| Ports | `6467` pairing (`polo.proto`), `6466` remote (`remotemessage.proto`) |
| Transport | TLS with mutual auth, framed as `varint(length) + serialized message` |

`polo.proto` is `syntax = "proto2"`, package `polo.wire.protobuf`, root message
`OuterMessage`. `remotemessage.proto` is `syntax = "proto3"`, package `remote`,
root message `RemoteMessage`.

## Toolchain used for generation

| Tool | Version |
| --- | --- |
| `protoc` (Homebrew `protobuf`) | libprotoc 36.2 |
| `protoc_plugin` (Dart) | 22.3.0 |
| Dart SDK | 3.8.1 (Flutter 3.32.8 via fvm) |
| `protobuf` Dart runtime | ^4.1.0 |

`protoc_plugin` 22.x is the newest line that resolves under Dart 3.8.1. Newer
plugins require `protobuf` ^6.x, which needs a newer Dart SDK than the pinned
Flutter version. If you bump Flutter, re-activate a matching plugin and
regenerate; the wire bytes do not change.

## Regenerate the Dart bindings

```sh
export PATH="/Users/macbook/fvm/versions/3.32.8/bin:$PATH"   # plugin snapshot is SDK-bound
dart pub global activate protoc_plugin 22.3.0
protoc --proto_path=proto \
       --dart_out=lib/core/drivers/android_tv/protocol/generated \
       proto/polo.proto proto/remotemessage.proto
```

The `PATH` prefix matters: `~/.pub-cache/bin/protoc-gen-dart` shells out to
whatever `dart` it finds first, and a mismatched SDK fails with
`Can't load Kernel binary: Invalid kernel binary format version`.

Generated files are committed so the app builds without `protoc` installed.

## Golden vectors

`test/fixtures/protocol_vectors.json` is produced by `tool/gen_vectors.py` from
the reference Python package (same tag), so the Dart tests compare against real
library output instead of hand-written bytes:

```sh
python3 -m venv /tmp/atvenv
/tmp/atvenv/bin/pip install androidtvremote2==0.3.2
/tmp/atvenv/bin/python tool/gen_vectors.py
```
