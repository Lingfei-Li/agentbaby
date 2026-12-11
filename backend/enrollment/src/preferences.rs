use serde::Deserialize;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};

use crate::{
    Failure, MAX_BODY_BYTES, Store, canonical_uuid, decode, household_id, response,
    store::preferences::{Patch, Preference, Target},
};

const PATCH_USER: &str = "PATCH /v1/users/me";
const PATCH_HOUSEHOLD: &str = "PATCH /v1/households/{householdId}";
const GET_USER: &str = "GET /v1/users/me";
const GET_HOUSEHOLD: &str = "GET /v1/households/{householdId}";

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Request {
    locale: String,
}

pub(crate) fn is_request(event: &Value) -> bool {
    match event["routeKey"].as_str() {
        Some(PATCH_USER | PATCH_HOUSEHOLD) => true,
        Some(GET_USER | GET_HOUSEHOLD) => {
            event["queryStringParameters"]["view"].as_str() == Some("metadata")
        }
        _ => false,
    }
}

pub(crate) async fn dispatch(
    event: &Value,
    store: &Store,
    user: &str,
    now: u64,
) -> Result<Value, Failure> {
    let route = event["routeKey"].as_str().ok_or(Failure::InvalidRequest)?;
    let target = match route {
        PATCH_USER | GET_USER => Target::User,
        PATCH_HOUSEHOLD | GET_HOUSEHOLD => Target::Household(household_id(event)?),
        _ => return Err(Failure::InvalidRequest),
    };
    let query = &event["queryStringParameters"];
    if matches!(route, GET_USER | GET_HOUSEHOLD) {
        if !query.as_object().is_some_and(|values| values.len() == 1)
            || (!event["body"].is_null() && event["body"].as_str() != Some(""))
        {
            return Err(Failure::InvalidRequest);
        }
        return Ok(view(store.get_preference(target, user).await?));
    }
    if !query.is_null() && !query.as_object().is_some_and(|values| values.is_empty()) {
        return Err(Failure::InvalidRequest);
    }
    let idempotency_key = header(event, "idempotency-key")?
        .filter(|value| canonical_uuid(value))
        .ok_or(Failure::InvalidRequest)?;
    let tag = header(event, "if-match")?.ok_or(Failure::PreconditionRequired)?;
    let revision = etag_revision(tag).ok_or(Failure::InvalidRequest)?;
    let media_type = header(event, "content-type")?.ok_or(Failure::UnsupportedMediaType)?;
    if !media_type
        .split(';')
        .next()
        .is_some_and(|value| value.trim().eq_ignore_ascii_case("application/json"))
    {
        return Err(Failure::UnsupportedMediaType);
    }
    let body = event["body"].as_str().ok_or(Failure::InvalidRequest)?;
    if body.len() > MAX_BODY_BYTES {
        return Err(Failure::RequestTooLarge);
    }
    let request: Request = decode(body)?;
    if !locale_valid(&request.locale) {
        return Err(Failure::InvalidRequest);
    }
    let mut hash = Sha256::new();
    hash.update(route);
    hash.update([0]);
    if let Target::Household(household) = target {
        hash.update(household);
    }
    hash.update([0]);
    hash.update(tag);
    hash.update([0]);
    hash.update(body);
    let fingerprint = hex::encode(hash.finalize());
    let result = store
        .patch_preference(Patch {
            target,
            user,
            idempotency_key,
            fingerprint: &fingerprint,
            expected: revision,
            locale: &request.locale,
            now,
        })
        .await?;
    Ok(view(result))
}

fn view(value: Preference) -> Value {
    let mut reply = response(200, json!(value));
    reply["headers"]["etag"] = json!(format!("\"{}\"", value.revision));
    reply
}

pub(crate) fn header<'a>(event: &'a Value, name: &str) -> Result<Option<&'a str>, Failure> {
    let headers = &event["headers"];
    if headers.is_null() {
        return Ok(None);
    }
    let headers = headers.as_object().ok_or(Failure::InvalidRequest)?;
    let mut matches = headers
        .iter()
        .filter(|(key, _)| key.eq_ignore_ascii_case(name))
        .map(|(_, value)| value.as_str().ok_or(Failure::InvalidRequest));
    let first = matches.next().transpose()?;
    if matches.next().is_some() {
        return Err(Failure::InvalidRequest);
    }
    Ok(first)
}

pub(crate) fn etag_revision(tag: &str) -> Option<u64> {
    let digits = tag.strip_prefix('"')?.strip_suffix('"')?;
    let value = digits.parse::<u64>().ok()?;
    (digits == value.to_string()).then_some(value)
}

fn locale_valid(locale: &str) -> bool {
    let mut parts = locale.split('-');
    let Some(language) = parts.next() else {
        return false;
    };
    if !(2..=3).contains(&language.len()) || !language.bytes().all(|byte| byte.is_ascii_lowercase())
    {
        return false;
    }
    let next = parts.next();
    let script = next.is_some_and(|value| {
        let bytes = value.as_bytes();
        bytes.len() == 4
            && bytes[0].is_ascii_uppercase()
            && bytes[1..].iter().all(u8::is_ascii_lowercase)
    });
    let region = if script { parts.next() } else { next };
    region.is_none_or(|value| {
        (value.len() == 2 && value.bytes().all(|byte| byte.is_ascii_uppercase()))
            || (value.len() == 3 && value.bytes().all(|byte| byte.is_ascii_digit()))
    }) && parts.next().is_none()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validates_case_sensitive_locale_and_strong_canonical_etag() {
        for valid in ["en", "en-US", "yue-Hant-HK", "es-419"] {
            assert!(locale_valid(valid));
        }
        for invalid in [
            "en-us",
            "en USA",
            "und-x-secret",
            "en_US",
            "en-Latn-123-US",
            "EN-US",
        ] {
            assert!(!locale_valid(invalid));
        }
        for invalid in ["*", "W/\"0\"", "\"01\"", "\"1\",\"2\"", "\"+1\""] {
            assert!(etag_revision(invalid).is_none());
        }
        assert_eq!(etag_revision("\"0\""), Some(0));
        assert_eq!(etag_revision("\"123\""), Some(123));
    }
}
