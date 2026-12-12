"""Public challenge and token exchange. No account access is granted here."""

import base64
import hashlib
import hmac
import ipaddress
import json
import os
import re
import secrets
import time
from binascii import Error as Base64Error

import boto3
from telemetry import request, stage, instrument
from attest import verify_assertion, verify_attestation
from botocore.config import Config
from botocore.exceptions import BotoCoreError, ClientError
from cbor2 import CBORDecodeError
from cryptography.exceptions import InvalidSignature, UnsupportedAlgorithm
from cryptography.x509 import ExtensionNotFound

CHALLENGE_LIFETIME = 120
SESSION_LIFETIME = 600
KEY_LIFETIME = 90 * 86400
MAX_BODY = 16 * 1024
RANDOM_VALUE = re.compile(r"[A-Za-z0-9_-]{43}")
DYNAMO = boto3.client(
    "dynamodb",
    config=Config(connect_timeout=1, read_timeout=2, retries={"total_max_attempts": 1}),
)


instrument(DYNAMO)

class Failure(Exception):
    def __init__(self, status, code, retry_after=None):
        super().__init__(code)
        self.status = status
        self.code = code
        self.retry_after = retry_after


def text(value):
    return {"S": value}


def number(value):
    return {"N": str(value)}


def digest(value):
    return hashlib.sha256(value.encode("ascii")).hexdigest()


def reply(status, body, retry_after=None):
    headers = {"content-type": "application/json", "cache-control": "no-store"}
    if retry_after:
        headers["retry-after"] = str(retry_after)
    return {"statusCode": status, "headers": headers, "body": json.dumps(body)}


@stage("guest.limit_network")
def limit_network(event, now):
    address = ipaddress.ip_address(event["requestContext"]["http"]["sourceIp"])
    if isinstance(address, ipaddress.IPv6Address) and address.ipv4_mapped:
        address = address.ipv4_mapped
    peer = (
        b"guest-v4\0" + address.packed
        if address.version == 4
        else b"guest-v6\0" + address.packed[:8]
    )
    bucket = now // 60
    mac = hmac.digest(
        bytes.fromhex(os.environ["RATE_GUEST_PEPPER"]),
        bucket.to_bytes(8, "big") + peer,
        "sha256",
    )
    try:
        DYNAMO.update_item(
            TableName=os.environ["RATE_TABLE"],
            Key={"pk": text(f"request#guest#{mac.hex()}#{bucket}")},
            ConditionExpression="attribute_not_exists(hits) OR hits < :cap",
            UpdateExpression="SET deleteAt = :delete ADD hits :one",
            ExpressionAttributeValues={
                ":cap": number(int(os.environ["RATE_GUEST_PER_MINUTE"])),
                ":delete": number((bucket + 2) * 60),
                ":one": number(1),
            },
        )
    except DYNAMO.exceptions.ConditionalCheckFailedException:
        raise Failure(429, "rate_limited", 60 - now % 60) from None


@stage("guest.new_challenge")
def new_challenge(table, now):
    challenge = secrets.token_urlsafe(32)
    DYNAMO.put_item(
        TableName=table,
        Item={
            "pk": text("challenge#" + digest(challenge)),
            "deleteAt": number(now + CHALLENGE_LIFETIME),
        },
        ConditionExpression="attribute_not_exists(pk)",
    )
    return reply(201, {"challenge": challenge, "expiresInSeconds": CHALLENGE_LIFETIME})


def decode_b64(value):
    decoded = base64.b64decode(value, validate=True)
    if base64.b64encode(decoded).decode("ascii") != value:
        raise ValueError("Noncanonical encoding")
    return decoded


def read_request(event):
    if event.get("isBase64Encoded") or not isinstance(event.get("body"), str):
        raise Failure(400, "invalid_request")
    if (
        event.get("headers", {}).get("content-type", "").split(";")[0].strip().lower()
        != "application/json"
    ):
        raise Failure(400, "invalid_request")
    body = event["body"]
    if len(body.encode("utf-8")) > MAX_BODY:
        raise Failure(400, "invalid_request")
    try:
        data = json.loads(body)
        if set(data) != {"challenge", "keyId", "proofType", "proof"}:
            raise ValueError()
        if not all(isinstance(value, str) for value in data.values()):
            raise ValueError()
        if not RANDOM_VALUE.fullmatch(data["challenge"]) or data["proofType"] not in (
            "attestation",
            "assertion",
        ):
            raise ValueError()
        key_id, proof = decode_b64(data["keyId"]), decode_b64(data["proof"])
        if len(key_id) != 32 or not proof:
            raise ValueError()
    except (ValueError, TypeError, Base64Error, RecursionError):
        raise Failure(400, "invalid_request") from None
    return data["challenge"], key_id, data["proofType"], proof


def get(table, key):
    return DYNAMO.get_item(
        TableName=table, Key={"pk": text(key)}, ConsistentRead=True
    ).get("Item")


@stage("guest.exchange")
def exchange(event, table, now):
    challenge, key_id, proof_type, proof = read_request(event)
    challenge_key = "challenge#" + digest(challenge)
    challenge_row = get(table, challenge_key)
    if (
        not challenge_row
        or "used" in challenge_row
        or int(challenge_row["deleteAt"]["N"]) <= now
    ):
        raise Failure(409, "challenge_unavailable")
    key = "key#" + key_id.hex()
    enrollment = get(table, key)
    active = enrollment and int(enrollment["deleteAt"]["N"]) > now
    registering = proof_type == "attestation"
    if registering and active:
        raise Failure(409, "key_already_registered")
    if not registering and not active:
        raise Failure(409, "key_not_registered")
    challenge_hash = hashlib.sha256(challenge.encode("ascii")).digest()
    app_id = os.environ["APP_ATTEST_APP_ID"]
    try:
        if registering:
            point = verify_attestation(
                proof,
                challenge_hash,
                key_id,
                app_id,
                os.environ["APP_ATTEST_ENVIRONMENT"],
            )
            counter = 0
        else:
            point = enrollment["point"]["B"]
            counter = verify_assertion(
                proof, challenge_hash, point, app_id, int(enrollment["counter"]["N"])
            )
    except (
        ValueError,
        TypeError,
        KeyError,
        InvalidSignature,
        ExtensionNotFound,
        UnsupportedAlgorithm,
        CBORDecodeError,
        RecursionError,
        OverflowError,
    ):
        raise Failure(401, "invalid_proof") from None

    now = int(time.time())
    if registering:
        change = {
            "Put": {
                "TableName": table,
                "Item": {
                    "pk": text(key),
                    "point": {"B": point},
                    "counter": number(counter),
                    "deleteAt": number(now + KEY_LIFETIME),
                },
                "ConditionExpression": "attribute_not_exists(pk) OR deleteAt <= :now",
                "ExpressionAttributeValues": {":now": number(now)},
            }
        }
    else:
        change = {
            "Update": {
                "TableName": table,
                "Key": {"pk": text(key)},
                "UpdateExpression": "SET #counter = :next, deleteAt = :delete",
                "ConditionExpression": "deleteAt > :now AND #counter < :next AND #point = :point",
                "ExpressionAttributeNames": {"#counter": "counter", "#point": "point"},
                "ExpressionAttributeValues": {
                    ":now": number(now),
                    ":next": number(counter),
                    ":delete": number(now + KEY_LIFETIME),
                    ":point": {"B": point},
                },
            }
        }
    token = secrets.token_urlsafe(32)
    try:
        DYNAMO.transact_write_items(
            TransactItems=[
                {
                    "Update": {
                        "TableName": table,
                        "Key": {"pk": text(challenge_key)},
                        "ConditionExpression": "deleteAt > :now AND attribute_not_exists(#used)",
                        "UpdateExpression": "SET #used = :used",
                        "ExpressionAttributeNames": {"#used": "used"},
                        "ExpressionAttributeValues": {
                            ":now": number(now),
                            ":used": {"BOOL": True},
                        },
                    }
                },
                change,
                {
                    "Put": {
                        "TableName": table,
                        "Item": {
                            "pk": text("session#" + digest(token)),
                            "installation": text(key_id.hex()),
                            "deleteAt": number(now + SESSION_LIFETIME),
                        },
                        "ConditionExpression": "attribute_not_exists(pk)",
                    }
                },
            ]
        )
    except DYNAMO.exceptions.TransactionCanceledException as exc:
        reasons = [
            reason.get("Code") for reason in exc.response.get("CancellationReasons", [])
        ]
        if reasons and reasons[0] == "ConditionalCheckFailed":
            raise Failure(409, "challenge_unavailable") from None
        if len(reasons) > 1 and reasons[1] == "ConditionalCheckFailed":
            if registering:
                raise Failure(409, "key_already_registered") from None
            if (current := get(table, key)) is None or int(
                current["deleteAt"]["N"]
            ) <= now:
                raise Failure(409, "key_not_registered") from None
            raise Failure(401, "invalid_proof") from None
        raise
    return reply(
        201,
        {
            "accessToken": token,
            "tokenType": "Bearer",
            "expiresInSeconds": SESSION_LIFETIME,
        },
    )


@request("guest-identity")
def handler(event, _context):
    try:
        route = event.get("routeKey")
        if route not in (
            "POST /v1/guest/challenges",
            "POST /v1/guest/sessions",
        ) or event.get("rawQueryString"):
            raise Failure(400, "invalid_request")
        now = int(time.time())
        limit_network(event, now)
        table = os.environ["GUEST_IDENTITY_TABLE"]
        if route == "POST /v1/guest/challenges":
            if event.get("body"):
                raise Failure(400, "invalid_request")
            return new_challenge(table, now)
        return exchange(event, table, now)
    except Failure as failure:
        return reply(
            failure.status, {"error": {"code": failure.code}}, failure.retry_after
        )
    except (BotoCoreError, ClientError, KeyError, ValueError):
        return reply(503, {"error": {"code": "guest_session_unavailable"}})
