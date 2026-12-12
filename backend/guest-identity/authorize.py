"""Turns-only HTTP API authorizer for Cognito and scoped guest sessions."""

import os
import re
import time

import jwt
from telemetry import request, stage, Span
from jwt import PyJWKClient
from session import digest, get

ROUTE = "POST /v1/agent/turns"
GUEST_TOKEN = re.compile(r"[A-Za-z0-9_-]{43}")
INSTALLATION = re.compile(r"[a-f0-9]{64}")
SUBJECT = re.compile(r"[ -~]{1,255}")
ISSUER = os.environ["PIP_ISSUER"]
CLIENT_ID = os.environ["PIP_CLIENT_ID"]
KEYS = PyJWKClient(ISSUER + "/.well-known/jwks.json", timeout=2)


@stage("guest.authorize_token")
def authorize_token(token):
    if GUEST_TOKEN.fullmatch(token):
        session = get(os.environ["GUEST_IDENTITY_TABLE"], "session#" + digest(token))
        if session and int(session["deleteAt"]["N"]) > int(time.time()):
            installation = session["installation"]["S"]
            if INSTALLATION.fullmatch(installation):
                return {"identityType": "guest", "installation": installation}
        return None

    header = jwt.get_unverified_header(token)
    key_id = header.get("kid")
    if (
        header.get("alg") != "RS256"
        or not isinstance(key_id, str)
        or not 1 <= len(key_id) <= 128
    ):
        return None
    with Span("cognito.jwks"):
        signing_key = KEYS.get_signing_key(key_id)
    claims = jwt.decode(
        token,
        signing_key.key,
        algorithms=["RS256"],
        issuer=ISSUER,
        options={
            "verify_aud": False,
            "require": ["exp", "iss", "client_id", "sub", "token_use"],
        },
    )
    audience = claims.get("aud", CLIENT_ID)
    audiences = audience if isinstance(audience, list) else [audience]
    if (
        claims["token_use"] == "access"
        and claims["client_id"] == CLIENT_ID
        and CLIENT_ID in audiences
        and SUBJECT.fullmatch(claims["sub"])
    ):
        return {"identityType": "account", "issuer": ISSUER, "subject": claims["sub"]}
    return None


@request("pip-authorizer")
def handler(event, _context):
    value = event.get("headers", {}).get("authorization", "")
    scheme, _, token = value.partition(" ")
    if (
        event.get("routeKey") != ROUTE
        or scheme.lower() != "bearer"
        or not token
        or len(token) > 8192
        or any(character.isspace() for character in token)
    ):
        return {"isAuthorized": False}
    try:
        identity = authorize_token(token)
    except jwt.PyJWKClientConnectionError:
        # An infrastructure failure should be retried as a service failure.
        raise RuntimeError("Cognito key set unavailable") from None
    except jwt.PyJWTError:
        return {"isAuthorized": False}
    if identity is None:
        return {"isAuthorized": False}
    return {"isAuthorized": True, "context": identity}
