"""Turns-only authorizer for Cognito and scoped guest sessions."""

import os
import re
import time

import jwt
from telemetry import request, stage, Span
from jwt import PyJWKClient
from session import digest, get

PATH = "/v1/agent/turns"
ROUTE = f"POST {PATH}"
GUEST_TOKEN = re.compile(r"[A-Za-z0-9_-]{43}")
INSTALLATION = re.compile(r"[a-f0-9]{64}")
SUBJECT = re.compile(r"[ -~]{1,255}")
ISSUER = os.environ["PIP_ISSUER"]
CLIENT_ID = os.environ["PIP_CLIENT_ID"]
KEYS = PyJWKClient(ISSUER + "/.well-known/jwks.json", timeout=2)
GUEST_TABLE = os.environ.get("GUEST_IDENTITY_TABLE")


def prefetch_keys():
    start = time.monotonic()
    try:
        KEYS.get_signing_keys()
        ok = True
    except (jwt.PyJWTError, ValueError, TypeError, AttributeError, KeyError):
        # PyJWKClient may have cached a malformed response before validating it.
        KEYS.jwk_set_cache.put(None)
        ok = False
    print(
        f"api_init stage=cognito.jwks ok={str(ok).lower()} "
        f"duration_ms={(time.monotonic() - start) * 1000:.2f}"
    )


if os.environ.get("AWS_LAMBDA_RUNTIME_API"):
    prefetch_keys()


@stage("guest.authorize_token")
def authorize_token(token):
    if GUEST_TOKEN.fullmatch(token):
        if not GUEST_TABLE:
            return None
        session = get(GUEST_TABLE, "session#" + digest(token))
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


def rest_route(event):
    """Scope the REST policy to the gateway-supplied method for this route."""
    arn = event.get("methodArn", "")
    context = event.get("requestContext", {})
    prefix, _, resource = arn.rpartition(":")
    api_id, _, method = resource.partition("/")
    if (
        event.get("type") == "REQUEST"
        and event.get("resource") == PATH
        and event.get("httpMethod") == "POST"
        and context.get("apiId") == api_id
        and re.fullmatch(r"arn:[a-z-]+:execute-api:[a-z0-9-]+:[0-9]{12}", prefix)
        and re.fullmatch(r"[a-z0-9]+", api_id)
        and method == f"dev/POST{PATH}"
    ):
        return arn
    return None


def authorization_header(event):
    for name in ("multiValueHeaders", "headers"):
        values = [
            item
            for key, value in (event.get(name) or {}).items()
            if key.lower() == "authorization"
            for item in (value if isinstance(value, list) else [value])
        ]
        if values:
            return values[0] if len(values) == 1 and isinstance(values[0], str) else ""
    return ""


def result(rest, identity):
    if not rest:
        if identity is None:
            return {"isAuthorized": False}
        return {"isAuthorized": True, "context": identity}
    policy = {
        "principalId": "pip-turn",
        "policyDocument": {
            "Version": "2012-10-17",
            "Statement": [{
                "Action": "execute-api:Invoke",
                "Effect": "Allow" if identity else "Deny",
                "Resource": rest,
            }],
        },
    }
    if identity:
        policy["context"] = identity
    return policy


@request("pip-authorizer")
def handler(event, _context):
    rest = rest_route(event)
    scheme, _, token = authorization_header(event).partition(" ")
    if (
        (not rest and (event.get("version") != "2.0" or event.get("routeKey") != ROUTE))
        or scheme.lower() != "bearer"
        or not token
        or len(token) > 8192
        or any(character.isspace() for character in token)
    ):
        return result(rest, None)
    try:
        identity = authorize_token(token)
    except jwt.PyJWKClientConnectionError:
        # An infrastructure failure should be retried as a service failure.
        raise RuntimeError("Cognito key set unavailable") from None
    except jwt.PyJWTError:
        return result(rest, None)
    return result(rest, identity)
