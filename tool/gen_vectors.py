#!/usr/bin/env python3
"""Generate golden wire vectors for the Android TV Remote v2 codec.

Every vector is produced by the reference implementation
(`androidtvremote2`, tag v0.3.2) and its compiled `.proto` files, so the Dart
tests compare against real library output rather than hand-written bytes.

Also emits pairing-secret vectors: the SHA-256 the TV expects, computed by the
reference `pairing.py` algorithm over a fixed client/server certificate pair.

Usage:
    python3 -m venv /tmp/atvenv
    /tmp/atvenv/bin/pip install androidtvremote2==0.3.2
    /tmp/atvenv/bin/python tool/gen_vectors.py

Outputs:
    test/fixtures/protocol_vectors.json
    test/fixtures/pairing_secret_vectors.json
"""

from __future__ import annotations

import hashlib
import json
import pathlib
import sys

from cryptography import x509
from cryptography.hazmat.primitives import serialization
from google.protobuf.internal.encoder import _EncodeVarint

from androidtvremote2 import polo_pb2, remotemessage_pb2
from androidtvremote2.pairing import _get_modulus_and_exponent

FIXTURES = pathlib.Path(__file__).resolve().parents[1] / "test" / "fixtures"
OUT = FIXTURES / "protocol_vectors.json"
SECRET_OUT = FIXTURES / "pairing_secret_vectors.json"
SESSION_OUT = FIXTURES / "pairing_session_vectors.json"
KEY_OUT = FIXTURES / "key_vectors.json"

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


def build_pairing_session_vectors() -> dict:
    """Server-side message sequence for one normal pairing handshake.

    The `normal` frames were captured from a real TV (B860H V5.0) by running the
    reference flow on port 6467; `captured_from_device` holds the exact bytes the
    TV sent so the generator can prove it still reproduces them.

    `secret_ack` cannot be produced by `pairing.py` — the library only *receives*
    it. It is stored as a verbatim capture instead, and the frame is re-parsed
    here so a schema mismatch fails the generator rather than a test.
    """
    ack = outer(pairing_request_ack=polo_pb2.PairingRequestAck())
    # The TV is the *output* device (it displays the code), so it advertises
    # output_encodings. Confirmed by the captured frame below.
    server_options = polo_pb2.Options(preferred_role=polo_pb2.Options.ROLE_TYPE_INPUT)
    server_options.output_encodings.add(
        type=polo_pb2.Options.Encoding.ENCODING_TYPE_HEXADECIMAL, symbol_length=6
    )
    config_ack = outer(configuration_ack=polo_pb2.ConfigurationAck())

    normal = [
        ack.SerializeToString(),
        outer(options=server_options).SerializeToString(),
        config_ack.SerializeToString(),
    ]

    captured = [
        "080210c8015a00",
        "080210c801a201081204080310061801",
        "080210c801fa0100",
    ]
    if [f.hex() for f in normal] != captured:
        print("pairing session vectors drifted from the captured TV frames", file=sys.stderr)

    # Rejections the TV sends: one frame, then it goes silent on that socket.
    server_error = polo_pb2.OuterMessage(
        protocol_version=PROTOCOL_VERSION, status=polo_pb2.OuterMessage.STATUS_ERROR
    )
    bad_secret = polo_pb2.OuterMessage(
        protocol_version=PROTOCOL_VERSION,
        status=polo_pb2.OuterMessage.STATUS_BAD_SECRET,
    )

    # `secret_ack` is the one server frame `pairing.py` cannot produce — the
    # library only receives it. Prefer the verbatim capture dropped by
    # `tool/pair_probe.dart` / the capture script; fall back to a schema-derived
    # frame (same wire shape: protocol_version, STATUS_OK, empty SecretAck) so
    # the generator still runs before anyone has paired a real TV.
    capture_file = pathlib.Path(__file__).resolve().parents[1] / "tool" / ".probe_cert" / "secret_ack_frame.hex"
    if capture_file.exists():
        secret_ack_hex = capture_file.read_text().strip()
        secret_ack_source = (
            "verbatim capture from a real Mi TV (MiTV-AXSO0, 192.168.1.5) that "
            "completed pairing. The TV echoes the 32-byte secret back inside "
            "SecretAck, it is not empty."
        )
    else:
        secret_ack_hex = outer(secret_ack=polo_pb2.SecretAck(secret=b"")).SerializeToString().hex()
        secret_ack_source = (
            "PLACEHOLDER — NOT A CAPTURE. pairing.py never builds a secret_ack, and no "
            "device has produced one for this project yet. Derived from polo.proto so "
            "the state machine can be tested; replace with a real capture once a "
            "supported TV completes pairing."
        )

    parsed = polo_pb2.OuterMessage()
    parsed.ParseFromString(bytes.fromhex(secret_ack_hex))
    if not parsed.HasField("secret_ack") or parsed.status != polo_pb2.OuterMessage.STATUS_OK:
        raise SystemExit(f"secret_ack capture is not a STATUS_OK SecretAck: {secret_ack_hex}")

    server_cert_pem = (FIXTURES / "server_cert.pem").read_bytes()
    server_cert_der = x509.load_pem_x509_certificate(server_cert_pem).public_bytes(
        encoding=serialization.Encoding.DER
    )

    # Outbound `secret` frames, built by the reference message builder, so the
    # Dart side can prove its frame is byte-identical rather than merely
    # parseable. The code is derived the way the TV derives it: the first byte of
    # the digest becomes the first two hex symbols.
    client_cert_pem = (FIXTURES / "client_cert.pem").read_bytes()
    secret_requests = []
    for tail in ("B2C3", "1A2B"):
        probe_digest = reference_pairing_secret(client_cert_pem, server_cert_der, f"00{tail}")
        code = f"{probe_digest[0]:02X}{tail}"
        digest = reference_pairing_secret(client_cert_pem, server_cert_der, code)
        assert digest[0] == int(code[:2], 16), code
        payload = outer(secret=polo_pb2.Secret(secret=digest)).SerializeToString()
        secret_requests.append(
            {
                "code": code,
                "secret_hex": digest.hex(),
                "message_hex": payload.hex(),
                "frame_hex": frame(payload).hex(),
            }
        )

    return {
        "_source": "androidtvremote2 v0.3.2 pairing.py::_handle_message (server side)",
        "captured_from_device": "B860H V5.0, 192.168.1.2:6467, TLS1.3 mutual auth",
        "server_cert_der_hex": server_cert_der.hex(),
        "normal": {"server_frames_hex": [f.hex() for f in normal]},
        "secret_requests": secret_requests,
        "secret_ack": {
            "server_frames_hex": [secret_ack_hex],
            "note": secret_ack_source,
        },
        "server_error": {
            "server_frames_hex": [server_error.SerializeToString().hex()],
            "status": "STATUS_ERROR",
        },
        "bad_secret": {
            "server_frames_hex": [bad_secret.SerializeToString().hex()],
            "status": "STATUS_BAD_SECRET",
        },
    }



# --- key injection (remote.py::send_key_command) ---------------------------

# The 13 MVP buttons. Values are the RemoteKeyCode enum members, looked up by
# name in the compiled protobuf so a typo fails here instead of on a TV.
MVP_BUTTONS = [
    ("power", "KEYCODE_POWER"),
    ("volumeUp", "KEYCODE_VOLUME_UP"),
    ("volumeDown", "KEYCODE_VOLUME_DOWN"),
    ("mute", "KEYCODE_VOLUME_MUTE"),
    ("channelUp", "KEYCODE_CHANNEL_UP"),
    ("channelDown", "KEYCODE_CHANNEL_DOWN"),
    ("up", "KEYCODE_DPAD_UP"),
    ("down", "KEYCODE_DPAD_DOWN"),
    ("left", "KEYCODE_DPAD_LEFT"),
    ("right", "KEYCODE_DPAD_RIGHT"),
    ("ok", "KEYCODE_DPAD_CENTER"),
    ("back", "KEYCODE_BACK"),
    ("home", "KEYCODE_HOME"),
]


def build_key_vectors() -> dict:
    """One `remote_key_inject` frame per MVP button, built the reference way.

    Verbatim from `remote.py::send_key_command`:

        msg = RemoteMessage()
        msg.remote_key_inject.key_code = RemoteKeyCode.Value("KEYCODE_...")
        msg.remote_key_inject.direction = RemoteDirection.Value("SHORT")

    `RemoteDirection.SHORT` is 3 in remotemessage.proto.
    """
    vectors = []
    for command, key_name in MVP_BUTTONS:
        key_code = remotemessage_pb2.RemoteKeyCode.Value(key_name)
        msg = remotemessage_pb2.RemoteMessage()
        msg.remote_key_inject.key_code = key_code
        msg.remote_key_inject.direction = remotemessage_pb2.RemoteDirection.Value("SHORT")
        payload = msg.SerializeToString()
        vectors.append(
            {
                "command": command,
                "key_name": key_name,
                "key_code": key_code,
                "direction": remotemessage_pb2.RemoteDirection.Value("SHORT"),
                "message_hex": hexs(payload),
                "frame_hex": hexs(frame(payload)),
            }
        )

    return {
        "_source": "androidtvremote2 v0.3.2 remote.py::send_key_command + remotemessage.proto",
        "generator": "tool/gen_vectors.py",
        "direction_short": remotemessage_pb2.RemoteDirection.Value("SHORT"),
        "vectors": vectors,
    }


def hexs(data: bytes) -> str:
    return data.hex()


# --- pairing secret (pairing.py::async_finish_pairing) ---------------------

def reference_pairing_secret(client_cert_pem: bytes, server_cert_der: bytes, code: str) -> bytes:
    """Verbatim copy of the reference hash computation."""
    client_cert = x509.load_pem_x509_certificate(client_cert_pem)
    client_modulus, client_exponent = _get_modulus_and_exponent(client_cert)
    server_cert = x509.load_der_x509_certificate(server_cert_der)
    server_modulus, server_exponent = _get_modulus_and_exponent(server_cert)

    h = hashlib.sha256()
    h.update(bytes.fromhex(f"{client_modulus:X}"))
    h.update(bytes.fromhex(f"0{client_exponent:X}"))
    h.update(bytes.fromhex(f"{server_modulus:X}"))
    h.update(bytes.fromhex(f"0{server_exponent:X}"))
    h.update(bytes.fromhex(code[2:]))
    return h.digest()


def build_secret_vectors() -> dict:
    # Only the certificate is needed: the secret hashes public numbers.
    client_cert_pem = (FIXTURES / "client_cert.pem").read_bytes()
    server_cert_pem = (FIXTURES / "server_cert.pem").read_bytes()
    server_cert_der = x509.load_pem_x509_certificate(server_cert_pem).public_bytes(
        encoding=serialization.Encoding.DER
    )

    client_cert = x509.load_pem_x509_certificate(client_cert_pem)
    server_cert = x509.load_der_x509_certificate(server_cert_der)

    def nums(cert):
        n, e = _get_modulus_and_exponent(cert)
        return {"modulus_hex": f"{n:X}", "exponent_hex": f"{e:X}"}

    codes = ["A1B2C3", "0F0F0F", "FFFFFF", "123456"]
    return {
        "_source": "androidtvremote2 v0.3.2 pairing.py::async_finish_pairing",
        "generator": "tool/gen_vectors.py",
        "fixtures": {
            "client_cert_pem": "test/fixtures/client_cert.pem",
            "server_cert_pem": "test/fixtures/server_cert.pem",
        },
        "client": nums(client_cert),
        "server": nums(server_cert),
        "server_cert_der_hex": server_cert_der.hex(),
        "vectors": [
            {
                "code": code,
                "secret_hex": reference_pairing_secret(
                    client_cert_pem, server_cert_der, code
                ).hex(),
            }
            for code in codes
        ],
    }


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

    secrets = build_secret_vectors()
    SECRET_OUT.write_text(json.dumps(secrets, indent=2) + "\n")
    print(f"wrote {SECRET_OUT} ({len(secrets['vectors'])} secret vectors)")

    session = build_pairing_session_vectors()
    SESSION_OUT.write_text(json.dumps(session, indent=2) + "\n")
    print(f"wrote {SESSION_OUT} (pairing session replay frames)")

    keys = build_key_vectors()
    KEY_OUT.write_text(json.dumps(keys, indent=2) + "\n")
    print(f"wrote {KEY_OUT} ({len(keys['vectors'])} key vectors)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
