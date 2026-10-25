#!/usr/bin/env python3
"""Generate golden wire vectors for the Android TV Remote v2 codec.

Every vector is produced by the reference implementation
(`androidtvremote2`, tag v0.3.2) and its compiled `.proto` files, so the Dart
tests compare against real library output rather than hand-written bytes.

Usage:
    python3 -m venv /tmp/atvenv
    /tmp/atvenv/bin/pip install androidtvremote2==0.3.2
    /tmp/atvenv/bin/python tool/gen_vectors.py

Output: test/fixtures/protocol_vectors.json
"""

from __future__ import annotations

import json
import pathlib
import sys

from google.protobuf.internal.encoder import _EncodeVarint

from androidtvremote2 import polo_pb2, remotemessage_pb2

OUT = pathlib.Path(__file__).resolve().parents[1] / "test" / "fixtures" / "protocol_vectors.json"

PROTOCOL_VERSION = 2
STATUS_OK = polo_pb2.OuterMessage.STATUS_OK


def frame(payload: bytes) -> bytes:
    """Same framing as androidtvremote2/base.py::_send_message."""
    header = b""
    parts: list[bytes] = []
    _EncodeVarint(parts.append, len(payload))
    header = b"".join(parts)
    return header + payload


def outer(**kwargs) -> polo_pb2.OuterMessage:
    msg = polo_pb2.OuterMessage(protocol_version=PROTOCOL_VERSION, status=STATUS_OK)
    for name, value in kwargs.items():
        getattr(msg, name).CopyFrom(value)
    return msg


# --- pairing messages (polo.proto) -----------------------------------------

pairing_request = polo_pb2.PairingRequest(
    service_name="atvremote", client_name="remote-tv"
)

options = polo_pb2.Options(preferred_role=polo_pb2.Options.ROLE_TYPE_INPUT)
options.input_encodings.add(
    type=polo_pb2.Options.Encoding.ENCODING_TYPE_HEXADECIMAL, symbol_length=6
)

configuration = polo_pb2.Configuration(
    client_role=polo_pb2.Options.ROLE_TYPE_INPUT,
    encoding=polo_pb2.Options.Encoding(
        type=polo_pb2.Options.Encoding.ENCODING_TYPE_HEXADECIMAL, symbol_length=6
    ),
)

secret = polo_pb2.Secret(secret=bytes(range(32)))

pairing_vectors = [
    ("outer_pairing_request", outer(pairing_request=pairing_request)),
    ("outer_options", outer(options=options)),
    ("outer_configuration", outer(configuration=configuration)),
    ("outer_secret", outer(secret=secret)),
    ("outer_secret_ack", outer(secret_ack=polo_pb2.SecretAck(secret=b""))),
    ("outer_configuration_ack", outer(configuration_ack=polo_pb2.ConfigurationAck())),
]

# --- remote control messages (remotemessage.proto) -------------------------

key_inject = remotemessage_pb2.RemoteMessage()
key_inject.remote_key_inject.key_code = remotemessage_pb2.KEYCODE_POWER
key_inject.remote_key_inject.direction = remotemessage_pb2.SHORT

configure_reply = remotemessage_pb2.RemoteMessage()
configure_reply.remote_configure.code1 = 622
configure_reply.remote_configure.device_info.unknown1 = 1
configure_reply.remote_configure.device_info.unknown2 = "1"
configure_reply.remote_configure.device_info.package_name = "atvremote"
configure_reply.remote_configure.device_info.app_version = "1.0.0"

set_active = remotemessage_pb2.RemoteMessage()
set_active.remote_set_active.active = 622

ping_request = remotemessage_pb2.RemoteMessage()
ping_request.remote_ping_request.val1 = 42

ping_response = remotemessage_pb2.RemoteMessage()
ping_response.remote_ping_response.val1 = 42

remote_vectors = [
    ("remote_key_inject_power", key_inject),
    ("remote_configure_reply", configure_reply),
    ("remote_set_active", set_active),
    ("remote_ping_request", ping_request),
    ("remote_ping_response", ping_response),
]

# --- framing edge cases ----------------------------------------------------

def synthetic(length: int) -> bytes:
    return bytes(i & 0xFF for i in range(length))


edge_payload_127 = synthetic(127)
edge_payload_128 = synthetic(128)

edge_vectors = [
    ("varint_127", edge_payload_127),
    ("varint_128", edge_payload_128),
]

# --- chunked streams -------------------------------------------------------

# One complete message split after 1 byte, then the rest (truncated frame).
truncated_full = frame(key_inject.SerializeToString())
truncated_chunks = [truncated_full[:1], truncated_full[1:5], truncated_full[5:]]

# Two messages delivered in a single read.
two_full = (
    frame(pairing_request.SerializeToString())
    + frame(options.SerializeToString())
)
two_chunks = [two_full]

# Empty message: length prefix 0, no body.
empty_chunks = [b"\x00"]
empty_frames = [b""]


def hexs(data: bytes) -> str:
    return data.hex()


def message_entry(name: str, msg) -> dict:
    payload = msg.SerializeToString()
    return {
        "name": name,
        "proto": msg.DESCRIPTOR.full_name,
        "message_hex": hexs(payload),
        "frame_hex": hexs(frame(payload)),
    }


def main() -> int:
    if not OUT.parent.exists():
        print(f"missing directory {OUT.parent}", file=sys.stderr)
        return 1

    data = {
        "_source": "androidtvremote2 v0.3.2 (polo.proto, remotemessage.proto) + base.py framing",
        "generator": "tool/gen_vectors.py",
        "pairing_messages": [message_entry(n, m) for n, m in pairing_vectors],
        "remote_messages": [message_entry(n, m) for n, m in remote_vectors],
        "framing": [
            {"name": n, "message_hex": hexs(p), "frame_hex": hexs(frame(p))}
            for n, p in edge_vectors
        ],
        "streams": [
            {
                "name": "truncated_message",
                "chunks_hex": [hexs(c) for c in truncated_chunks],
                "expected_frames_hex": [hexs(key_inject.SerializeToString())],
            },
            {
                "name": "two_messages_one_chunk",
                "chunks_hex": [hexs(c) for c in two_chunks],
                "expected_frames_hex": [
                    hexs(pairing_request.SerializeToString()),
                    hexs(options.SerializeToString()),
                ],
            },
            {
                "name": "empty_message",
                "chunks_hex": [hexs(c) for c in empty_chunks],
                "expected_frames_hex": [hexs(f) for f in empty_frames],
            },
        ],
    }

    OUT.write_text(json.dumps(data, indent=2) + "\n")
    print(f"wrote {OUT} ({len(data['pairing_messages'])} pairing, "
          f"{len(data['remote_messages'])} remote, "
          f"{len(data['framing'])} framing, {len(data['streams'])} stream cases)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
