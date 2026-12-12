"""App Attest and guest authorization checks using synthetic keys and DynamoDB Local."""

import base64
import json
import os
import time
import unittest
from datetime import UTC, datetime, timedelta
from hashlib import sha256
from unittest.mock import patch
from uuid import uuid4

import boto3
import cbor2
import jwt
from cryptography import x509
from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, rsa
from cryptography.x509.oid import NameOID

os.environ.setdefault("AWS_DEFAULT_REGION", "us-west-2")
os.environ.setdefault("AWS_EC2_METADATA_DISABLED", "true")
os.environ.setdefault("PIP_ISSUER", "https://example.invalid")
os.environ.setdefault("PIP_CLIENT_ID", "fixture-client")

import attest
import authorize
import session

APP_ID = "5V6E6Z26D5.com.agentbaby.ios"
ROUTE = "POST /v1/agent/turns"


def b64(value):
    return base64.b64encode(value).decode("ascii")


def certificate(name, key, parent, signer, ca, nonce=None):
    subject = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, name)])
    now = datetime.now(UTC)
    builder = (
        x509.CertificateBuilder()
        .subject_name(subject)
        .issuer_name(parent.subject if parent else subject)
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - timedelta(minutes=1))
        .not_valid_after(now + timedelta(days=1))
        .add_extension(x509.BasicConstraints(ca=ca, path_length=None), critical=True)
    )
    if nonce is not None:
        builder = builder.add_extension(
            x509.UnrecognizedExtension(
                attest.NONCE_OID, b"\x30\x24\xa1\x22\x04\x20" + nonce
            ),
            critical=False,
        )
    return builder.sign(signer, hashes.SHA256())


class Device:
    def __init__(self):
        self.root_key = ec.generate_private_key(ec.SECP256R1())
        self.root = certificate(
            "Test root", self.root_key, None, self.root_key, ca=True
        )
        self.intermediate_key = ec.generate_private_key(ec.SECP256R1())
        self.intermediate = certificate(
            "Test intermediate",
            self.intermediate_key,
            self.root,
            self.root_key,
            ca=True,
        )
        self.key = ec.generate_private_key(ec.SECP256R1())
        self.point = self.key.public_key().public_bytes(
            serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint
        )
        self.key_id = sha256(self.point).digest()

    def registration(self, challenge, environment="development"):
        cose = {1: 2, 3: -7, -1: 1, -2: self.point[1:33], -3: self.point[33:]}
        auth = (
            sha256(APP_ID.encode()).digest()
            + b"\x40"
            + bytes(4)
            + attest.AAGUID[environment]
            + b"\0\x20"
            + self.key_id
            + cbor2.dumps(cose)
        )
        leaf = certificate(
            "Test leaf",
            self.key,
            self.intermediate,
            self.intermediate_key,
            ca=False,
            nonce=sha256(auth + challenge).digest(),
        )
        return cbor2.dumps(
            {
                "fmt": "apple-appattest",
                "authData": auth,
                "attStmt": {
                    "x5c": [
                        cert.public_bytes(serialization.Encoding.DER)
                        for cert in (leaf, self.intermediate)
                    ]
                },
            }
        )

    def assertion(self, challenge, counter):
        auth = sha256(APP_ID.encode()).digest() + b"\0" + counter.to_bytes(4, "big")
        signature = self.key.sign(auth + challenge, ec.ECDSA(hashes.SHA256()))
        return cbor2.dumps({"authenticatorData": auth, "signature": signature})


class VerificationTests(unittest.TestCase):
    def test_attestation_binds_root_app_environment_key_and_challenge(self):
        device = Device()
        challenge = sha256(b"test challenge").digest()
        proof = device.registration(challenge)
        with self.assertRaises((ValueError, InvalidSignature)):
            attest.verify_attestation(
                proof, challenge, device.key_id, APP_ID, "development"
            )
        with patch.object(attest, "ROOT", device.root):
            self.assertEqual(
                attest.verify_attestation(
                    proof, challenge, device.key_id, APP_ID, "development"
                ),
                device.point,
            )
            for invalid in [
                (bytes(32), device.key_id, APP_ID, "development"),
                (challenge, bytes(32), APP_ID, "development"),
                (challenge, device.key_id, "wrong.app", "development"),
                (challenge, device.key_id, APP_ID, "production"),
            ]:
                with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                    attest.verify_attestation(proof, *invalid)

    def test_assertion_binds_challenge_and_increases_counter(self):
        device = Device()
        challenge = sha256(b"renewal challenge").digest()
        proof = device.assertion(challenge, 2)
        self.assertEqual(
            attest.verify_assertion(proof, challenge, device.point, APP_ID, 1), 2
        )
        with self.assertRaises(ValueError):
            attest.verify_assertion(proof, challenge, device.point, APP_ID, 2)
        with self.assertRaises(InvalidSignature):
            attest.verify_assertion(proof, bytes(32), device.point, APP_ID, 1)

    def test_cognito_access_token_validates_client_type_expiry_and_route(self):
        key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        base = {
            "sub": "tester",
            "iss": authorize.ISSUER,
            "client_id": authorize.CLIENT_ID,
            "token_use": "access",
            "exp": int(time.time()) + 60,
        }
        with patch.object(
            authorize.KEYS,
            "get_signing_key",
            return_value=jwt.PyJWK.from_json(
                jwt.algorithms.RSAAlgorithm.to_jwk(key.public_key())
            ),
        ):
            for changes, allowed in [
                ({}, True),
                ({"token_use": "id"}, False),
                ({"client_id": "wrong"}, False),
                ({"aud": "wrong"}, False),
                ({"exp": 1}, False),
                ({"iss": "wrong"}, False),
            ]:
                token = jwt.encode(
                    {**base, **changes},
                    key,
                    algorithm="RS256",
                    headers={"kid": "fixture"},
                )
                event = {
                    "version": "2.0",
                    "routeKey": ROUTE,
                    "headers": {"authorization": "Bearer " + token},
                }
                with self.subTest(changes=changes):
                    self.assertEqual(
                        authorize.handler(event, None)["isAuthorized"], allowed
                    )
                    self.assertFalse(
                        authorize.handler(
                            {**event, "routeKey": "GET /v1/users/me"}, None
                        )["isAuthorized"]
                    )
                    rest = {
                        "type": "REQUEST",
                        "resource": "/v1/agent/turns",
                        "httpMethod": "POST",
                        "methodArn": (
                            "arn:aws:execute-api:us-west-2:123456789012:"
                            "api123/dev/POST/v1/agent/turns"
                        ),
                        "headers": {"Authorization": "Bearer " + token},
                        "requestContext": {"apiId": "api123"},
                    }
                    policy = authorize.handler(rest, None)
                    self.assertEqual(
                        policy["policyDocument"]["Statement"],
                        [{
                            "Action": "execute-api:Invoke",
                            "Effect": "Allow" if allowed else "Deny",
                            "Resource": rest["methodArn"],
                        }],
                    )
                    if allowed:
                        self.assertEqual(policy["context"]["subject"], "tester")
                        wrong = {**rest, "methodArn": rest["methodArn"].replace("/dev/", "/wrong/")}
                        self.assertFalse(authorize.handler(wrong, None)["isAuthorized"])
                        rest["multiValueHeaders"] = {
                            "Authorization": ["Bearer " + token, "Bearer " + token],
                        }
                        self.assertEqual(
                            authorize.handler(rest, None)["policyDocument"]["Statement"][0]["Effect"],
                            "Deny",
                        )

    def test_jwks_prefetch_failure_does_not_prevent_authorization(self):
        with patch.object(authorize.KEYS, "get_signing_keys", side_effect=ValueError):
            authorize.prefetch_keys()
        self.assertIsNone(authorize.KEYS.jwk_set_cache.get())


@unittest.skipUnless(os.getenv("TEST_DYNAMO_ENDPOINT"), "requires DynamoDB Local")
class SessionTests(unittest.TestCase):
    def setUp(self):
        self.dynamo = boto3.client(
            "dynamodb",
            endpoint_url=os.environ["TEST_DYNAMO_ENDPOINT"],
            aws_access_key_id="local",
            aws_secret_access_key="local",
        )
        self.table = "guest-test-" + uuid4().hex
        self.rate = "guest-rate-" + uuid4().hex
        self.device = Device()
        for table in (self.table, self.rate):
            self.dynamo.create_table(
                TableName=table,
                BillingMode="PAY_PER_REQUEST",
                AttributeDefinitions=[{"AttributeName": "pk", "AttributeType": "S"}],
                KeySchema=[{"AttributeName": "pk", "KeyType": "HASH"}],
            )
            self.addCleanup(self.dynamo.delete_table, TableName=table)
        for patcher in (
            patch.object(session, "DYNAMO", self.dynamo),
            patch.object(authorize, "GUEST_TABLE", self.table),
            patch.object(attest, "ROOT", self.device.root),
            patch.dict(
                os.environ,
                {
                    "GUEST_IDENTITY_TABLE": self.table,
                    "RATE_TABLE": self.rate,
                    "RATE_GUEST_PEPPER": "ab" * 32,
                    "RATE_GUEST_PER_MINUTE": "100",
                    "APP_ATTEST_APP_ID": APP_ID,
                    "APP_ATTEST_ENVIRONMENT": "development",
                },
            ),
        ):
            patcher.start()
            self.addCleanup(patcher.stop)

    def call(self, suffix, body=None):
        return session.handler(
            {
                "routeKey": "POST /v1/guest/" + suffix,
                "body": json.dumps(body) if body else None,
                "headers": {"content-type": "application/json"},
                "requestContext": {"http": {"sourceIp": "192.0.2.1"}},
            },
            None,
        )

    def challenge(self):
        reply = self.call("challenges")
        self.assertEqual(reply["statusCode"], 201)
        return json.loads(reply["body"])["challenge"]

    def proof_request(self, challenge, counter=None):
        hashed = sha256(challenge.encode()).digest()
        proof = (
            self.device.registration(hashed)
            if counter is None
            else self.device.assertion(hashed, counter)
        )
        return {
            "challenge": challenge,
            "keyId": b64(self.device.key_id),
            "proof": b64(proof),
            "proofType": "attestation" if counter is None else "assertion",
        }

    def allowed(self, token, route=ROUTE):
        return authorize.handler(
            {
                "version": "2.0",
                "routeKey": route,
                "headers": {"authorization": "Bearer " + token},
            },
            None
        )

    def test_register_retry_renew_and_expiry(self):
        registration = self.proof_request(self.challenge())
        response = self.call("sessions", registration)
        self.assertEqual(response["statusCode"], 201)
        token = json.loads(response["body"])["accessToken"]
        self.assertEqual(
            self.allowed(token)["context"]["installation"], self.device.key_id.hex()
        )
        self.assertFalse(self.allowed(token, "GET /v1/users/me")["isAuthorized"])
        self.assertIsNone(session.get(self.table, "session#" + token))

        self.assertEqual(self.call("sessions", registration)["statusCode"], 409)
        duplicate = self.call("sessions", self.proof_request(self.challenge()))
        self.assertEqual(
            json.loads(duplicate["body"])["error"]["code"], "key_already_registered"
        )
        renewal = self.call("sessions", self.proof_request(self.challenge(), 1))
        self.assertEqual(renewal["statusCode"], 201)
        renewed_token = json.loads(renewal["body"])["accessToken"]
        self.assertNotEqual(token, renewed_token)
        self.assertEqual(
            self.allowed(renewed_token)["context"], self.allowed(token)["context"]
        )
        self.assertEqual(
            self.call("sessions", self.proof_request(self.challenge(), 1))[
                "statusCode"
            ],
            401,
        )
        with patch.object(authorize.time, "time", return_value=time.time() + 601):
            self.assertFalse(self.allowed(token)["isAuthorized"])

    def test_expired_challenge_and_shared_network_limit(self):
        now = int(time.time()) // 60 * 60
        with patch.object(session.time, "time", return_value=now):
            request = self.proof_request(self.challenge())
        with patch.object(session.time, "time", return_value=now + 121):
            response = self.call("sessions", request)
            self.assertEqual(
                json.loads(response["body"])["error"]["code"], "challenge_unavailable"
            )
        with (
            patch.object(session.time, "time", return_value=now + 122),
            patch.dict(os.environ, {"RATE_GUEST_PER_MINUTE": "1"}),
        ):
            self.assertEqual(self.call("challenges")["statusCode"], 429)


if __name__ == "__main__":
    unittest.main()
