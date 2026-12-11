use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use serde_json::{Value, json};

use crate::{Failure, Store, canonical_uuid, household_id, opaque_user_id, response, user_id};

pub enum Route {
    Profile,
    Households,
    Household,
    Caregivers,
}

impl Route {
    pub fn from_route_key(key: &str) -> Option<Self> {
        match key {
            "GET /v1/users/me" => Some(Self::Profile),
            "GET /v1/households" => Some(Self::Households),
            "GET /v1/households/{householdId}" => Some(Self::Household),
            "GET /v1/households/{householdId}/caregivers" => Some(Self::Caregivers),
            _ => None,
        }
    }
}

pub async fn dispatch(
    route: Route,
    event: &Value,
    store: &Store,
    principal: &str,
) -> Result<Value, Failure> {
    if !event["body"].is_null() && event["body"].as_str() != Some("") {
        return Err(Failure::InvalidRequest);
    }
    let query = &event["queryStringParameters"];
    let body = match route {
        Route::Profile => {
            require_no_query(query)?;
            if !store.has_profile(principal).await? {
                return Err(Failure::UserProfileUnavailable);
            }
            json!({"userId": principal})
        }
        Route::Household => {
            require_no_query(query)?;
            json!(store.get_household(household_id(event)?, principal).await?)
        }
        Route::Households => {
            let scope = user_id("household-list", principal);
            let page = PageRequest::parse(query, &scope, canonical_uuid)?;
            let result = store
                .list_households(principal, page.limit, page.after.as_deref())
                .await?;
            json!({"households": result.items, "nextCursor": next_cursor(&scope, result.after)})
        }
        Route::Caregivers => {
            let household = household_id(event)?;
            let scope = user_id(household, principal);
            let page = PageRequest::parse(query, &scope, opaque_user_id)?;
            let result = store
                .list_caregivers(household, principal, page.limit, page.after.as_deref())
                .await?;
            json!({"caregivers": result.items, "nextCursor": next_cursor(&scope, result.after)})
        }
    };
    Ok(response(200, body))
}

fn require_no_query(query: &Value) -> Result<(), Failure> {
    if query.is_null()
        || query
            .as_object()
            .is_some_and(|parameters| parameters.is_empty())
    {
        Ok(())
    } else {
        Err(Failure::InvalidRequest)
    }
}

struct PageRequest {
    limit: i32,
    after: Option<String>,
}

impl PageRequest {
    fn parse(
        query: &Value,
        scope: &str,
        valid_position: fn(&str) -> bool,
    ) -> Result<Self, Failure> {
        let mut page = Self {
            limit: 20,
            after: None,
        };
        if query.is_null() {
            return Ok(page);
        }
        let parameters = query.as_object().ok_or(Failure::InvalidRequest)?;
        for (key, value) in parameters {
            let value = value.as_str().ok_or(Failure::InvalidRequest)?;
            match key.as_str() {
                "limit" if value.len() <= 2 && value.bytes().all(|byte| byte.is_ascii_digit()) => {
                    page.limit = value
                        .parse()
                        .ok()
                        .filter(|limit| (1..=25).contains(limit))
                        .ok_or(Failure::InvalidRequest)?;
                }
                // The cursor is a scoped seek position. Storage authorization uses the JWT and base rows.
                "cursor" if value.len() <= 172 => {
                    let token = URL_SAFE_NO_PAD
                        .decode(value)
                        .map_err(|_| Failure::InvalidRequest)?;
                    let token = std::str::from_utf8(&token).map_err(|_| Failure::InvalidRequest)?;
                    let (cursor_scope, after) =
                        token.split_once('.').ok_or(Failure::InvalidRequest)?;
                    if cursor_scope != scope || !valid_position(after) {
                        return Err(Failure::InvalidRequest);
                    }
                    page.after = Some(after.to_owned());
                }
                _ => return Err(Failure::InvalidRequest),
            }
        }
        Ok(page)
    }
}

fn next_cursor(scope: &str, after: Option<String>) -> Option<String> {
    after.map(|after| URL_SAFE_NO_PAD.encode(format!("{scope}.{after}")))
}
