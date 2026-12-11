use aws_lc_rs::signature::{ED25519, UnparsedPublicKey};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use sha2::{Digest, Sha256};

use crate::{Failure, canonical_uuid, preferences::header};

const PROOF_BYTES: usize = 4096;
const PROOF_SKEW: u64 = 60;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Jose {
    typ: String,
    alg: String,
    jwk: Jwk,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Jwk {
    crv: String,
    kty: String,
    x: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Claims {
    htm: String,
    htu: String,
    iat: u64,
    jti: String,
    ath: String,
    device_id: String,
    req: String,
}

pub(crate) struct Proof {
    pub key: String,
    pub device: String,
    pub thumbprint: String,
    pub jti: String,
    pub expires_at: u64,
}

pub(crate) fn verify(event: &Value, origin: &str, now: u64) -> Result<Proof, Failure> {
    let token = header(event, "authorization")?
        .and_then(|raw| raw.split_once(' '))
        .and_then(|(scheme, token)| scheme.eq_ignore_ascii_case("bearer").then_some(token))
        .filter(|value| !value.is_empty() && value.bytes().all(|byte| byte.is_ascii_graphic()))
        .ok_or(Failure::ProofRequired)?;
    let received = header(event, "dpop")?.ok_or(Failure::ProofRequired)?;
    let proof = parse_signed(received)?;
    let method = event["requestContext"]["http"]["method"]
        .as_str()
        .ok_or(Failure::InvalidRequest)?;
    let path = event["rawPath"]
        .as_str()
        .filter(|path| {
            path.starts_with("/v1/")
                && path
                    .bytes()
                    .all(|b| b.is_ascii_graphic() && !matches!(b, b'?' | b'#'))
        })
        .ok_or(Failure::InvalidRequest)?;
    let claims = proof.claims;
    if claims.htm != method
        || claims.htu != format!("{origin}{path}")
        || now.abs_diff(claims.iat) > PROOF_SKEW
        || !canonical_uuid(&claims.jti)
        || !canonical_uuid(&claims.device_id)
        || claims.ath != digest(token.as_bytes())
        || claims.req != request_digest(event)?
    {
        return Err(Failure::InvalidProof);
    }
    let thumbprint_document = serde_json::to_vec(&proof.key).map_err(|_| Failure::Unavailable)?;
    Ok(Proof {
        key: proof.key.x,
        device: claims.device_id,
        thumbprint: digest(&thumbprint_document),
        jti: claims.jti,
        expires_at: claims
            .iat
            .checked_add(2 * PROOF_SKEW + 1)
            .ok_or(Failure::InvalidProof)?,
    })
}

struct SignedProof {
    key: Jwk,
    claims: Claims,
}

fn parse_signed(token: &str) -> Result<SignedProof, Failure> {
    if token.len() > PROOF_BYTES {
        return Err(Failure::InvalidProof);
    }
    let (signed, sig) = token.rsplit_once('.').ok_or(Failure::InvalidProof)?;
    let (head, payload) = signed.split_once('.').ok_or(Failure::InvalidProof)?;
    let header: Jose =
        serde_json::from_slice(&decoded(head)?).map_err(|_| Failure::InvalidProof)?;
    let key = header.jwk;
    if header.typ != "dpop+jwt" || header.alg != "EdDSA" || key.crv != "Ed25519" || key.kty != "OKP"
    {
        return Err(Failure::InvalidProof);
    }
    verify_signature(&key.x, signed.as_bytes(), sig).map_err(|_| Failure::InvalidProof)?;
    let claims = serde_json::from_slice(&decoded(payload)?).map_err(|_| Failure::InvalidProof)?;
    Ok(SignedProof { key, claims })
}

fn decoded(value: &str) -> Result<Vec<u8>, Failure> {
    let decoded = URL_SAFE_NO_PAD
        .decode(value)
        .map_err(|_| Failure::InvalidProof)?;
    if URL_SAFE_NO_PAD.encode(&decoded) != value {
        return Err(Failure::InvalidProof);
    }
    Ok(decoded)
}

pub(crate) fn verify_signature(key: &str, message: &[u8], signature: &str) -> Result<(), Failure> {
    let public: [u8; 32] = decoded(key)?
        .try_into()
        .map_err(|_| Failure::InvalidProof)?;
    let signature: [u8; 64] = decoded(signature)?
        .try_into()
        .map_err(|_| Failure::InvalidProof)?;
    UnparsedPublicKey::new(&ED25519, public)
        .verify(message, &signature)
        .map_err(|_| Failure::InvalidProof)
}

pub(crate) fn request_digest(event: &Value) -> Result<String, Failure> {
    let body = match &event["body"] {
        Value::Null => "",
        Value::String(body) => body.as_str(),
        _ => return Err(Failure::InvalidRequest),
    };
    let query = match &event["rawQueryString"] {
        Value::Null => "",
        Value::String(query) => query.as_str(),
        _ => return Err(Failure::InvalidRequest),
    };
    let receipt = header(event, "x-erasure-receipt")?
        .map(|receipt| digest(receipt.as_bytes()))
        .unwrap_or_default();
    let fields = [
        query,
        &digest(body.as_bytes()),
        header(event, "idempotency-key")?.unwrap_or_default(),
        header(event, "if-match")?.unwrap_or_default(),
        header(event, "x-confirm-erasure")?.unwrap_or_default(),
        &receipt,
    ];
    // JCS has no property ordering step for this array of strings.
    let canonical = serde_json::to_vec(&fields).map_err(|_| Failure::InvalidRequest)?;
    Ok(digest(&canonical))
}

pub(crate) fn digest(bytes: &[u8]) -> String {
    URL_SAFE_NO_PAD.encode(Sha256::digest(bytes))
}
