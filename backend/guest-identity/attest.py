"""Server verification for Apple App Attest registration and assertions."""

from datetime import UTC, datetime
from hashlib import sha256
from io import BytesIO
from pathlib import Path

import cbor2
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import ObjectIdentifier

ROOT = x509.load_pem_x509_certificate(
    Path(__file__).with_name("apple-app-attestation-root.pem").read_bytes()
)
NONCE_OID = ObjectIdentifier("1.2.840.113635.100.8.2")
AAGUID = {
    "development": b"appattestdevelop",
    "production": b"appattest" + b"\0" * 7,
}


def require(condition):
    if not condition:
        raise ValueError("Invalid App Attest proof")


def cbor_map(stream):
    value = cbor2.load(
        stream, max_depth=16, allow_duplicate_keys=False, allow_indefinite=False
    )
    require(isinstance(value, dict))
    return value


def cbor(raw):
    require(isinstance(raw, bytes))
    stream = BytesIO(raw)
    value = cbor_map(stream)
    require(not stream.read(1))
    return value


def check_auth_data(auth_data, app_id):
    require(isinstance(auth_data, bytes) and len(auth_data) >= 37)
    require(auth_data[:32] == sha256(app_id.encode("ascii")).digest())
    return int.from_bytes(auth_data[33:37], "big")


def verify_attestation(proof, challenge_hash, key_id, app_id, environment):
    payload = cbor(proof)
    require(payload["fmt"] == "apple-appattest")
    chain = payload["attStmt"]["x5c"]
    require(isinstance(chain, list) and len(chain) == 2)
    leaf, intermediate = map(x509.load_der_x509_certificate, chain)
    leaf.verify_directly_issued_by(intermediate)
    intermediate.verify_directly_issued_by(ROOT)
    now = datetime.now(UTC)
    for cert in (leaf, intermediate, ROOT):
        require(cert.not_valid_before_utc <= now <= cert.not_valid_after_utc)
    require(
        intermediate.extensions.get_extension_for_class(x509.BasicConstraints).value.ca
    )
    try:
        require(
            not leaf.extensions.get_extension_for_class(x509.BasicConstraints).value.ca
        )
    except x509.ExtensionNotFound:
        pass

    auth_data = payload["authData"]
    require(check_auth_data(auth_data, app_id) == 0 and len(auth_data) > 87)
    require(auth_data[32] & 0x40 and auth_data[37:53] == AAGUID[environment])
    require(auth_data[53:55] == b"\0\x20" and auth_data[55:87] == key_id)
    nonce = sha256(auth_data + challenge_hash).digest()
    extension = leaf.extensions.get_extension_for_oid(NONCE_OID).value
    require(isinstance(extension, x509.UnrecognizedExtension))
    require(extension.value == b"\x30\x24\xa1\x22\x04\x20" + nonce)

    public_key = leaf.public_key()
    require(
        isinstance(public_key, ec.EllipticCurvePublicKey)
        and isinstance(public_key.curve, ec.SECP256R1)
    )
    point = public_key.public_bytes(
        serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint
    )
    require(sha256(point).digest() == key_id)
    key_data = BytesIO(auth_data[87:])
    cose = cbor_map(key_data)
    require(
        (cose[1], cose[3], cose[-1], cose[-2], cose[-3])
        == (2, -7, 1, point[1:33], point[33:])
    )
    if extensions := key_data.read():
        cbor(extensions)
    return point


def verify_assertion(proof, challenge_hash, point, app_id, previous_counter):
    payload = cbor(proof)
    auth_data = payload["authenticatorData"]
    counter = check_auth_data(auth_data, app_id)
    require(counter > previous_counter)
    if len(auth_data) > 37:
        cbor(auth_data[37:])
    public_key = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), point)
    public_key.verify(
        payload["signature"], auth_data + challenge_hash, ec.ECDSA(hashes.SHA256())
    )
    return counter
