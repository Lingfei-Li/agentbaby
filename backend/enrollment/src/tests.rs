use super::*;
use aws_sdk_dynamodb::types::{
    AttributeDefinition, AttributeValue, BillingMode, CreateGlobalSecondaryIndexAction,
    GlobalSecondaryIndex, GlobalSecondaryIndexUpdate, KeySchemaElement, KeyType, Projection,
    ProjectionType, ScalarAttributeType,
};

const OWNER: &str = "00000000-0000-7000-8000-000000000001";
const OTHER_OWNER: &str = "00000000-0000-4000-8000-000000000002";
const CAREGIVER: &str = "Cognito.Caregiver-Test_03";
const HOUSEHOLD: &str = "00000000-0000-4000-8000-000000000010";
const OTHER_HOUSEHOLD: &str = "00000000-0000-4000-8000-000000000020";
const BLOCKED_HOUSEHOLD: &str = "00000000-0000-4000-8000-000000000021";
const DEVICE: &str = "00000000-0000-4000-8000-000000000030";
const OTHER_DEVICE: &str = "00000000-0000-4000-8000-000000000040";
const NOW: u64 = 2_000_000_000;
const ISSUER: &str = "https://cognito-idp.us-east-1.amazonaws.com/us-east-1_fixture";
const PROFILE_READ: &str = "GET /v1/users/me";
const HOUSEHOLDS_READ: &str = "GET /v1/households";
const HOUSEHOLD_READ: &str = "GET /v1/households/{householdId}";
const CAREGIVERS_READ: &str = "GET /v1/households/{householdId}/caregivers";

fn local_client() -> Client {
    let config = aws_sdk_dynamodb::Config::builder()
        .behavior_version_latest()
        .region(Region::new("us-east-1"))
        .credentials_provider(Credentials::new("fixture", "fixture", None, None, "test"))
        .endpoint_url("http://127.0.0.1:8440")
        .build();
    Client::from_conf(config)
}

fn event(route: &str, household: &str, subject: &str, body: Value) -> Value {
    json!({
        "routeKey": route,
        "pathParameters": {"householdId": household},
        "isBase64Encoded": false,
        "body": body.to_string(),
        "requestContext": {
            "authorizer": {"jwt": {"claims": {"iss": ISSUER, "sub": subject, "token_use": "access"}}}
        }
    })
}

fn read_event(route: &str, household: &str, subject: &str, query: Value) -> Value {
    let mut request = event(route, household, subject, Value::Null);
    request.as_object_mut().unwrap().remove("body");
    request["queryStringParameters"] = query;
    request
}

fn token(byte: u8) -> String {
    URL_SAFE_NO_PAD.encode([byte; 32])
}

fn invite(household: &str, issuer: &str, target: &str, code: &str) -> Value {
    event(
        ISSUE,
        household,
        issuer,
        json!({"targetSubject": target, "inviteToken": code}),
    )
}

fn claim(household: &str, subject: &str, code: &str, device: &str, key: &str) -> Value {
    event(
        CLAIM,
        household,
        subject,
        json!({
            "inviteToken": code, "deviceId": device, "signingPublicKey": key
        }),
    )
}

async fn call(event: &Value, store: &Store, now: u64) -> (u64, Value) {
    let response = dispatch(event, store, ISSUER, now)
        .await
        .unwrap_or_else(Failure::response);
    (
        response["statusCode"].as_u64().unwrap(),
        serde_json::from_str(response["body"].as_str().unwrap()).unwrap(),
    )
}

#[test]
fn shared_dispatch_keeps_lifecycle_and_erasure_routes_gated() {
    let request = |route| json!({"routeKey": route});
    let mut api = Enrollment {
        store: Store::new(local_client(), "unused".into()),
        lifecycle_enabled: false,
        erasure_enabled: false,
    };
    for route in [PROVISION, PROFILE_READ, "PATCH /v1/users/me"] {
        assert!(api.is_request(&request(route)));
    }
    let lifecycle = request("GET /v1/users/me/devices");
    let erase = request(lifecycle::erasure::STATUS);
    assert!(!api.is_request(&lifecycle));
    assert!(!api.is_request(&erase));
    api.lifecycle_enabled = true;
    assert!(api.is_request(&lifecycle));
    assert!(!api.is_request(&erase));
    api.erasure_enabled = true;
    assert!(api.is_request(&erase));
    assert!(!api.is_request(&request("POST /unknown")));
}

#[tokio::test]
async fn requires_an_access_token_and_rejects_body_identity() {
    let store = Store::new(local_client(), "unused".into());
    let mut request = event(CREATE, HOUSEHOLD, OWNER, json!({"householdId": HOUSEHOLD}));
    request["requestContext"] = Value::Null;
    assert_eq!(call(&request, &store, NOW).await.0, 401);

    let mut request = event(CREATE, HOUSEHOLD, OWNER, json!({"householdId": HOUSEHOLD}));
    request["requestContext"]["authorizer"]["jwt"]["claims"]["token_use"] = json!("id");
    assert_eq!(call(&request, &store, NOW).await.0, 401);

    let request = event(
        CREATE,
        HOUSEHOLD,
        OWNER,
        json!({
            "householdId": HOUSEHOLD, "ownerSub": OTHER_OWNER
        }),
    );
    assert_eq!(call(&request, &store, NOW).await.0, 400);
    let request = event(PROVISION, "", OWNER, json!({"sub": OTHER_OWNER}));
    assert_eq!(call(&request, &store, NOW).await.0, 400);
    assert_eq!(
        call(&event(PROVISION, "", OWNER, json!([])), &store, NOW)
            .await
            .0,
        400
    );
    let mut request = event(PROVISION, "", OWNER, json!({}));
    request["requestContext"]["authorizer"]["jwt"]["claims"]["iss"] =
        json!("https://wrong.example");
    assert_eq!(call(&request, &store, NOW).await.0, 401);
    assert_ne!(
        user_id(ISSUER, OWNER),
        user_id("https://wrong.example", OWNER)
    );
    assert!(valid_subject(OWNER));
    assert!(valid_subject(CAREGIVER));
    assert!(!valid_subject(""));
    assert!(!valid_subject(&"a".repeat(256)));
    assert!(!valid_subject("provider\nsubject"));
    assert_eq!(
        call(
            &event(CREATE, OWNER, OWNER, json!({"householdId": OWNER})),
            &store,
            NOW
        )
        .await
        .0,
        400
    );
    assert!(digest("short-token").is_err());
}

async fn create_table(client: &Client, indexed: bool) -> String {
    let test_run = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let table = format!("agentbaby-enrollment-{}", test_run);
    let mut request = client
        .create_table()
        .table_name(&table)
        .billing_mode(BillingMode::PayPerRequest)
        .attribute_definitions(attribute("pk"))
        .attribute_definitions(attribute("sk"))
        .key_schema(key_schema("pk", KeyType::Hash))
        .key_schema(key_schema("sk", KeyType::Range));
    if indexed {
        request = request.global_secondary_indexes(
            GlobalSecondaryIndex::builder()
                .index_name("MembershipByUser")
                .key_schema(key_schema("sk", KeyType::Hash))
                .key_schema(key_schema("pk", KeyType::Range))
                .projection(keys_only())
                .build()
                .unwrap(),
        );
    }
    request.send().await.unwrap();
    table
}

#[tokio::test]
#[ignore = "requires the DynamoDB Local emulator at 127.0.0.1:8440"]
async fn enrollment_with_dynamodb_transactions() {
    let client = local_client();
    let table = create_table(&client, false).await;
    let store = Store::new(client.clone(), table.clone());
    let owner_create = event(CREATE, HOUSEHOLD, OWNER, json!({"householdId": HOUSEHOLD}));
    let owner_id = user_id(ISSUER, OWNER);
    assert_eq!(
        call(&owner_create, &store, NOW).await,
        (409, json!({"error": "user_profile_required"}))
    );
    assert!(
        row(
            &client,
            &table,
            &format!("HOUSEHOLD#{HOUSEHOLD}"),
            "METADATA"
        )
        .await
        .is_none()
    );
    assert!(
        row(
            &client,
            &table,
            &format!("HOUSEHOLD#{HOUSEHOLD}"),
            &format!("MEMBER#{owner_id}")
        )
        .await
        .is_none()
    );

    let provision = event(PROVISION, "", OWNER, json!({}));
    let (first, second) =
        tokio::join!(call(&provision, &store, NOW), call(&provision, &store, NOW));
    assert!(matches!((first.0, second.0), (201, 200) | (200, 201)));
    assert_eq!(first.1, json!({"userId": owner_id}));
    assert_eq!(first.1, second.1);
    let profile = row(&client, &table, &format!("USER#{owner_id}"), "PROFILE")
        .await
        .unwrap();
    assert_eq!(profile.len(), 3);
    assert_eq!(
        profile.get("ownedHouseholds"),
        Some(&AttributeValue::N("0".into()))
    );
    let mut other_provision = event(PROVISION, "", OTHER_OWNER, json!({}));
    other_provision.as_object_mut().unwrap().remove("body");
    assert_eq!(call(&other_provision, &store, NOW).await.0, 201);

    let blocker_key = format!("HOUSEHOLD#{BLOCKED_HOUSEHOLD}");
    client
        .put_item()
        .table_name(&table)
        .item("pk", AttributeValue::S(blocker_key.clone()))
        .item("sk", AttributeValue::S(format!("MEMBER#{owner_id}")))
        .item("memberRole", AttributeValue::S("revoked".into()))
        .send()
        .await
        .unwrap();
    let blocked = event(
        CREATE,
        BLOCKED_HOUSEHOLD,
        OWNER,
        json!({"householdId": BLOCKED_HOUSEHOLD}),
    );
    assert_eq!(call(&blocked, &store, NOW).await.0, 503);
    assert!(
        row(&client, &table, &blocker_key, "METADATA")
            .await
            .is_none()
    );

    assert_eq!(call(&owner_create, &store, NOW).await.0, 201);
    assert_eq!(call(&owner_create, &store, NOW).await.0, 200);
    let metadata = row(
        &client,
        &table,
        &format!("HOUSEHOLD#{HOUSEHOLD}"),
        "METADATA",
    )
    .await
    .unwrap();
    let membership = row(
        &client,
        &table,
        &format!("HOUSEHOLD#{HOUSEHOLD}"),
        &format!("MEMBER#{owner_id}"),
    )
    .await
    .unwrap();
    assert_eq!(metadata["ownerUserId"].as_s().unwrap(), &owner_id);
    assert_eq!(membership["memberRole"].as_s().unwrap(), "owner");
    let overwrite = event(
        CREATE,
        HOUSEHOLD,
        OTHER_OWNER,
        json!({"householdId": HOUSEHOLD}),
    );
    assert_eq!(call(&overwrite, &store, NOW).await.0, 409);
    let other_create = event(
        CREATE,
        OTHER_HOUSEHOLD,
        OTHER_OWNER,
        json!({"householdId": OTHER_HOUSEHOLD}),
    );
    assert_eq!(call(&other_create, &store, NOW).await.0, 201);

    let code = token(1);
    let signing_key = token(40);
    let other_key = token(41);
    assert_eq!(
        call(
            &invite(HOUSEHOLD, OTHER_OWNER, CAREGIVER, &code),
            &store,
            NOW
        )
        .await
        .0,
        404
    );
    let issue = invite(HOUSEHOLD, OWNER, CAREGIVER, &code);
    let (status, receipt) = call(&issue, &store, NOW).await;
    assert_eq!(status, 201);
    assert_eq!(
        receipt,
        json!({"householdId": HOUSEHOLD, "expiresAt": NOW + 900})
    );
    assert_eq!(call(&issue, &store, NOW + 5).await, (200, receipt));
    assert_eq!(
        call(
            &invite(HOUSEHOLD, OWNER, OTHER_OWNER, &code),
            &store,
            NOW + 5
        )
        .await
        .0,
        409
    );
    assert_eq!(
        call(
            &claim(HOUSEHOLD, OTHER_OWNER, &code, DEVICE, &signing_key),
            &store,
            NOW + 1
        )
        .await
        .0,
        404
    );
    assert_eq!(
        call(
            &claim(
                HOUSEHOLD,
                &CAREGIVER.to_ascii_lowercase(),
                &code,
                DEVICE,
                &signing_key
            ),
            &store,
            NOW + 1
        )
        .await
        .0,
        404
    );
    assert_eq!(
        call(
            &claim(OTHER_HOUSEHOLD, CAREGIVER, &code, DEVICE, &signing_key),
            &store,
            NOW + 1
        )
        .await
        .0,
        404
    );

    let exact = claim(HOUSEHOLD, CAREGIVER, &code, DEVICE, &signing_key);
    let competing = claim(HOUSEHOLD, CAREGIVER, &code, OTHER_DEVICE, &other_key);
    let (first, second) = tokio::join!(
        call(&exact, &store, NOW + 1),
        call(&competing, &store, NOW + 1)
    );
    let (winner, loser, device, public_key) = if first.0 == 201 {
        assert!(matches!(second.0, 409 | 503));
        (&exact, &competing, DEVICE, &signing_key)
    } else {
        assert_eq!(second.0, 201);
        assert!(matches!(first.0, 409 | 503));
        (&competing, &exact, OTHER_DEVICE, &other_key)
    };
    let pending =
        json!({"householdId": HOUSEHOLD, "deviceId": device, "status": "pending_owner_review"});
    assert_eq!(call(winner, &store, NOW + 2).await, (200, pending));
    assert_eq!(call(loser, &store, NOW + 2).await.0, 409);
    assert_eq!(call(winner, &store, NOW + 901).await.0, 200);

    let expiry_code = token(2);
    assert_eq!(
        call(
            &invite(HOUSEHOLD, OWNER, CAREGIVER, &expiry_code),
            &store,
            NOW
        )
        .await
        .0,
        201
    );
    assert_eq!(
        call(
            &claim(HOUSEHOLD, CAREGIVER, &expiry_code, device, public_key),
            &store,
            NOW + 900
        )
        .await
        .0,
        404
    );

    let reuse_code = token(3);
    assert_eq!(
        call(
            &invite(HOUSEHOLD, OWNER, CAREGIVER, &reuse_code),
            &store,
            NOW
        )
        .await
        .0,
        201
    );
    assert_eq!(
        call(
            &claim(HOUSEHOLD, CAREGIVER, &reuse_code, device, public_key),
            &store,
            NOW + 1
        )
        .await
        .0,
        409
    );
    let changed_key = token(99);
    assert_eq!(
        call(
            &claim(HOUSEHOLD, CAREGIVER, &code, device, &changed_key),
            &store,
            NOW + 2
        )
        .await
        .0,
        409
    );

    let candidate_key = format!("DEVICE#{device}");
    let candidate = client
        .get_item()
        .table_name(&table)
        .key("pk", AttributeValue::S(format!("HOUSEHOLD#{HOUSEHOLD}")))
        .key("sk", AttributeValue::S(candidate_key.clone()))
        .consistent_read(true)
        .send()
        .await
        .unwrap()
        .item
        .unwrap();
    assert_eq!(candidate["signingPublicKey"].as_s().unwrap(), public_key);
    assert!(!candidate.contains_key("inviteToken"));
    assert!(!candidate.contains_key("grant"));
    client
        .update_item()
        .table_name(&table)
        .key("pk", AttributeValue::S(format!("HOUSEHOLD#{HOUSEHOLD}")))
        .key("sk", AttributeValue::S(candidate_key))
        .update_expression("SET candidateStatus = :revoked")
        .expression_attribute_values(":revoked", AttributeValue::S("revoked".into()))
        .send()
        .await
        .unwrap();
    assert_eq!(call(winner, &store, NOW + 2).await.0, 409);
    assert_eq!(
        call(
            &claim(HOUSEHOLD, CAREGIVER, &reuse_code, device, public_key),
            &store,
            NOW + 2
        )
        .await
        .0,
        409
    );
    assert_eq!(call(winner, &store, NOW + 8 * 24 * 60 * 60).await.0, 404);

    let former_owner_code = token(4);
    let former_owner_invite = invite(HOUSEHOLD, OWNER, CAREGIVER, &former_owner_code);
    assert_eq!(call(&former_owner_invite, &store, NOW).await.0, 201);
    client
        .update_item()
        .table_name(&table)
        .key("pk", AttributeValue::S(format!("HOUSEHOLD#{HOUSEHOLD}")))
        .key("sk", AttributeValue::S(format!("MEMBER#{owner_id}")))
        .update_expression("SET memberRole = :role")
        .expression_attribute_values(":role", AttributeValue::S("revoked".into()))
        .send()
        .await
        .unwrap();
    assert_eq!(call(&former_owner_invite, &store, NOW + 1).await.0, 404);
    let stale_claim = claim(
        HOUSEHOLD,
        CAREGIVER,
        &former_owner_code,
        "00000000-0000-4000-8000-000000000050",
        public_key,
    );
    assert_eq!(call(&stale_claim, &store, NOW + 1).await.0, 404);

    client
        .delete_table()
        .table_name(&table)
        .send()
        .await
        .unwrap();
}

fn attribute(name: &str) -> AttributeDefinition {
    AttributeDefinition::builder()
        .attribute_name(name)
        .attribute_type(ScalarAttributeType::S)
        .build()
        .unwrap()
}

async fn row(
    client: &Client,
    table: &str,
    partition: &str,
    sort: &str,
) -> Option<std::collections::HashMap<String, AttributeValue>> {
    client
        .get_item()
        .table_name(table)
        .key("pk", AttributeValue::S(partition.into()))
        .key("sk", AttributeValue::S(sort.into()))
        .consistent_read(true)
        .send()
        .await
        .unwrap()
        .item
}

fn key_schema(name: &str, kind: KeyType) -> KeySchemaElement {
    KeySchemaElement::builder()
        .attribute_name(name)
        .key_type(kind)
        .build()
        .unwrap()
}

async fn read_call(
    store: &Store,
    route: &str,
    household: &str,
    subject: &str,
    query: Value,
) -> (u64, Value) {
    call(&read_event(route, household, subject, query), store, NOW).await
}

#[tokio::test]
#[ignore = "requires the DynamoDB Local emulator at 127.0.0.1:8440"]
async fn household_reads_paginate_and_keep_access_scoped() {
    let client = local_client();
    let table = create_table(&client, true).await;
    let store = Store::new(client.clone(), table.clone());
    let read =
        |route, household, subject, query| read_call(&store, route, household, subject, query);
    let owner_id = user_id(ISSUER, OWNER);
    let other_id = user_id(ISSUER, OTHER_OWNER);

    assert_eq!(
        read(PROFILE_READ, "", OWNER, Value::Null).await,
        (404, json!({"error": "user_profile_unavailable"}))
    );
    for subject in [OWNER, OTHER_OWNER] {
        let provision = event(PROVISION, "", subject, json!({}));
        assert_eq!(call(&provision, &store, NOW).await.0, 201);
        assert_eq!(call(&provision, &store, NOW).await.0, 200);
    }
    assert_eq!(
        read(PROFILE_READ, "", OWNER, Value::Null).await,
        (200, json!({"userId": owner_id}))
    );
    for (household, subject) in [
        (HOUSEHOLD, OWNER),
        (BLOCKED_HOUSEHOLD, OWNER),
        (OTHER_HOUSEHOLD, OTHER_OWNER),
    ] {
        let create = event(
            CREATE,
            household,
            subject,
            json!({"householdId": household}),
        );
        assert_eq!(call(&create, &store, NOW).await.0, 201);
        assert_eq!(call(&create, &store, NOW).await.0, 200);
    }
    let first_household = json!({"householdId": HOUSEHOLD, "role": "owner"});
    assert_eq!(
        read(HOUSEHOLD_READ, HOUSEHOLD, OWNER, Value::Null).await,
        (200, first_household.clone())
    );
    let (code, first) = read(HOUSEHOLDS_READ, "", OWNER, json!({"limit": "1"})).await;
    assert_eq!(code, 200);
    assert_eq!(first["households"], json!([first_household]));
    let cursor = first["nextCursor"].as_str().unwrap();
    assert_eq!(
        read(HOUSEHOLDS_READ, "", OWNER, json!({"limit": "1"})).await,
        (200, first.clone())
    );
    let (code, second) = read(
        HOUSEHOLDS_READ,
        "",
        OWNER,
        json!({"limit": "2", "cursor": cursor}),
    )
    .await;
    assert_eq!(code, 200);
    assert_eq!(
        second,
        json!({"households": [{"householdId": BLOCKED_HOUSEHOLD, "role": "owner"}], "nextCursor": null})
    );
    assert_eq!(
        read(HOUSEHOLDS_READ, "", OTHER_OWNER, json!({"cursor": cursor}))
            .await
            .0,
        400
    );
    assert_eq!(
        read(HOUSEHOLDS_READ, "", OWNER, json!({"limit": "26"}))
            .await
            .0,
        400
    );
    assert_eq!(
        read(HOUSEHOLDS_READ, "", OWNER, json!({"cursor": "% malformed"}))
            .await
            .0,
        400
    );
    assert_eq!(
        read(PROFILE_READ, "", OWNER, json!({"userId": other_id}))
            .await
            .0,
        400
    );
    assert_eq!(
        read(HOUSEHOLDS_READ, "", OTHER_OWNER, Value::Null).await,
        (
            200,
            json!({"households": [{"householdId": OTHER_HOUSEHOLD, "role": "owner"}], "nextCursor": null})
        )
    );
    for route in [HOUSEHOLD_READ, CAREGIVERS_READ] {
        assert_eq!(
            read(route, HOUSEHOLD, OTHER_OWNER, Value::Null).await,
            (404, json!({"error": "household_unavailable"}))
        );
    }
    assert_eq!(
        read(CAREGIVERS_READ, HOUSEHOLD, OWNER, Value::Null).await,
        (
            200,
            json!({"caregivers": [{"userId": owner_id, "role": "owner"}], "nextCursor": null})
        )
    );

    // The writable API currently creates owner memberships. Seed a caregiver to exercise multi-page roster reads.
    client
        .put_item()
        .table_name(&table)
        .item("pk", AttributeValue::S(format!("HOUSEHOLD#{HOUSEHOLD}")))
        .item("sk", AttributeValue::S(format!("MEMBER#{other_id}")))
        .item("memberRole", AttributeValue::S("caregiver".into()))
        .send()
        .await
        .unwrap();
    assert_eq!(
        read(HOUSEHOLD_READ, HOUSEHOLD, OTHER_OWNER, Value::Null).await,
        (200, json!({"householdId": HOUSEHOLD, "role": "caregiver"}))
    );
    let (code, first) = read(CAREGIVERS_READ, HOUSEHOLD, OWNER, json!({"limit": "1"})).await;
    assert_eq!(code, 200);
    let roster_cursor = first["nextCursor"].as_str().unwrap();
    let (code, second) = read(
        CAREGIVERS_READ,
        HOUSEHOLD,
        OWNER,
        json!({"cursor": roster_cursor}),
    )
    .await;
    assert_eq!(code, 200);
    assert!(second["nextCursor"].is_null());
    let mut caregivers = first["caregivers"].as_array().unwrap().clone();
    caregivers.extend(second["caregivers"].as_array().unwrap().clone());
    assert_eq!(caregivers.len(), 2);
    assert!(caregivers.contains(&json!({"userId": owner_id, "role": "owner"})));
    assert!(caregivers.contains(&json!({"userId": other_id, "role": "caregiver"})));
    assert_eq!(
        read(
            CAREGIVERS_READ,
            BLOCKED_HOUSEHOLD,
            OWNER,
            json!({"cursor": roster_cursor})
        )
        .await
        .0,
        400
    );
    assert_eq!(
        read(
            CAREGIVERS_READ,
            HOUSEHOLD,
            OTHER_OWNER,
            json!({"cursor": roster_cursor})
        )
        .await
        .0,
        400
    );

    client
        .update_item()
        .table_name(&table)
        .key("pk", AttributeValue::S(format!("HOUSEHOLD#{HOUSEHOLD}")))
        .key("sk", AttributeValue::S(format!("MEMBER#{other_id}")))
        .update_expression("SET memberRole = :role")
        .expression_attribute_values(":role", AttributeValue::S("revoked".into()))
        .send()
        .await
        .unwrap();
    // The GSI still has the same key. The base-table check must suppress the stale authorization.
    assert_eq!(
        read(HOUSEHOLDS_READ, "", OTHER_OWNER, Value::Null).await,
        (
            200,
            json!({"households": [{"householdId": OTHER_HOUSEHOLD, "role": "owner"}], "nextCursor": null})
        )
    );
    assert_eq!(
        read(CAREGIVERS_READ, HOUSEHOLD, OTHER_OWNER, Value::Null)
            .await
            .0,
        404
    );

    client
        .delete_table()
        .table_name(&table)
        .send()
        .await
        .unwrap();
}

fn keys_only() -> Projection {
    Projection::builder()
        .projection_type(ProjectionType::KeysOnly)
        .build()
}

#[tokio::test]
#[ignore = "requires the DynamoDB Local emulator at 127.0.0.1:8440"]
async fn household_index_discovers_memberships_created_before_it() {
    let client = local_client();
    let table = create_table(&client, false).await;
    let store = Store::new(client.clone(), table.clone());
    let provision = event(PROVISION, "", OWNER, json!({}));
    assert_eq!(call(&provision, &store, NOW).await.0, 201);
    let create = event(CREATE, HOUSEHOLD, OWNER, json!({"householdId": HOUSEHOLD}));
    assert_eq!(call(&create, &store, NOW).await.0, 201);
    assert_eq!(
        read_call(&store, HOUSEHOLDS_READ, "", OWNER, Value::Null)
            .await
            .0,
        503
    );

    // Backfill an existing table, as in an in-place dev update.
    client
        .update_table()
        .table_name(&table)
        .attribute_definitions(attribute("pk"))
        .attribute_definitions(attribute("sk"))
        .global_secondary_index_updates(
            GlobalSecondaryIndexUpdate::builder()
                .create(
                    CreateGlobalSecondaryIndexAction::builder()
                        .index_name("MembershipByUser")
                        .key_schema(key_schema("sk", KeyType::Hash))
                        .key_schema(key_schema("pk", KeyType::Range))
                        .projection(keys_only())
                        .build()
                        .unwrap(),
                )
                .build(),
        )
        .send()
        .await
        .unwrap();
    let expected =
        json!({"households": [{"householdId": HOUSEHOLD, "role": "owner"}], "nextCursor": null});
    assert_eq!(
        read_call(&store, HOUSEHOLDS_READ, "", OWNER, Value::Null).await,
        (200, expected)
    );
    client
        .delete_table()
        .table_name(&table)
        .send()
        .await
        .unwrap();
}

#[tokio::test]
#[ignore = "requires the DynamoDB Local emulator at 127.0.0.1:8440"]
async fn preference_revisions_are_atomic_idempotent_and_keep_default_reads() {
    let client = local_client();
    let table = create_table(&client, true).await;
    let store = Store::new(client.clone(), table.clone());
    let owner = user_id(ISSUER, OWNER);
    store.provision_user(&owner).await.unwrap();
    store.create_household(HOUSEHOLD, &owner).await.unwrap();
    let profile = read_event(PROFILE_READ, HOUSEHOLD, OWNER, json!({"view":"metadata"}));
    let household = read_event(HOUSEHOLD_READ, HOUSEHOLD, OWNER, json!({"view":"metadata"}));
    for query in [&profile, &household] {
        let initial = dispatch(query, &store, ISSUER, NOW).await.unwrap();
        assert_eq!(initial["headers"]["etag"], "\"0\"");
        assert_eq!(
            serde_json::from_str::<Value>(initial["body"].as_str().unwrap()).unwrap(),
            json!({"locale":null,"revision":0})
        );
    }
    let mut patch = event(
        "PATCH /v1/users/me",
        HOUSEHOLD,
        OWNER,
        json!({"locale":"en-US"}),
    );
    patch["headers"] = json!({
        "content-type":"application/json",
        "idempotency-key":"00000000-0000-4000-8000-000000000075",
        "if-match":"\"0\""
    });
    let result = dispatch(&patch, &store, ISSUER, NOW).await.unwrap();
    assert_eq!(result["headers"]["etag"], "\"1\"");
    assert_eq!(
        dispatch(&patch, &store, ISSUER, NOW + 10).await.unwrap(),
        result
    );
    let mut conflict = patch.clone();
    conflict["body"] = json!("{ \"locale\":\"en-US\" }");
    assert_eq!(
        dispatch(&conflict, &store, ISSUER, NOW + 10)
            .await
            .unwrap_err(),
        Failure::IdempotencyConflict
    );
    conflict["headers"]["idempotency-key"] = json!("00000000-0000-4000-8000-000000000076");
    assert_eq!(
        dispatch(&conflict, &store, ISSUER, NOW + 10)
            .await
            .unwrap_err(),
        Failure::PreconditionFailed
    );
    conflict["headers"]
        .as_object_mut()
        .unwrap()
        .remove("if-match");
    assert_eq!(
        dispatch(&conflict, &store, ISSUER, NOW + 10)
            .await
            .unwrap_err(),
        Failure::PreconditionRequired
    );
    assert_eq!(
        call(
            &read_event(PROFILE_READ, HOUSEHOLD, OWNER, Value::Null),
            &store,
            NOW
        )
        .await,
        (200, json!({"userId":owner}))
    );
    let mut household_patch = patch.clone();
    household_patch["routeKey"] = json!("PATCH /v1/households/{householdId}");
    let updated = dispatch(&household_patch, &store, ISSUER, NOW)
        .await
        .unwrap();
    assert_eq!(updated["headers"]["etag"], "\"1\"");
    household_patch["requestContext"]["authorizer"]["jwt"]["claims"]["sub"] = json!(OTHER_OWNER);
    assert_eq!(
        dispatch(&household_patch, &store, ISSUER, NOW)
            .await
            .unwrap_err(),
        Failure::NotFound
    );
    let mut r1 = patch.clone();
    r1["headers"]["if-match"] = json!("\"1\"");
    r1["headers"]["idempotency-key"] = json!("00000000-0000-4000-8000-000000000077");
    r1["body"] = json!("{\"locale\":\"fr-FR\"}");
    let mut r2 = r1.clone();
    r2["headers"]["idempotency-key"] = json!("00000000-0000-4000-8000-000000000078");
    let (first, second) = tokio::join!(
        dispatch(&r1, &store, ISSUER, NOW),
        dispatch(&r2, &store, ISSUER, NOW)
    );
    assert_eq!(
        [first.is_ok(), second.is_ok()]
            .into_iter()
            .filter(|success| *success)
            .count(),
        1
    );
    assert_eq!(
        dispatch(&profile, &store, ISSUER, NOW).await.unwrap()["headers"]["etag"],
        "\"2\""
    );
    client
        .delete_table()
        .table_name(table)
        .send()
        .await
        .unwrap();
}

fn device_proof(
    event: &mut Value,
    key: &aws_lc_rs::signature::Ed25519KeyPair,
    id: &str,
    jti: &str,
    issued: u64,
) {
    use aws_lc_rs::signature::KeyPair;
    let body = lifecycle::proof::request_digest(event).unwrap();
    let authorization = event["headers"]["authorization"].as_str().unwrap();
    let auth = URL_SAFE_NO_PAD.encode(Sha256::digest(
        authorization.strip_prefix("Bearer ").unwrap().as_bytes(),
    ));
    let jose = URL_SAFE_NO_PAD.encode(json!({
        "typ":"dpop+jwt","alg":"EdDSA",
        "jwk":{"crv":"Ed25519","kty":"OKP","x":URL_SAFE_NO_PAD.encode(key.public_key().as_ref())}
    }).to_string());
    let payload=URL_SAFE_NO_PAD.encode(json!({
        "htm":event["requestContext"]["http"]["method"],"htu":format!("https://dev.example.invalid{}",event["rawPath"].as_str().unwrap()),
        "iat":issued,"jti":jti,"ath":auth,"device_id":id,"req":body
    }).to_string());
    let signed = format!("{jose}.{payload}");
    event["headers"]["dpop"] = json!(format!(
        "{signed}.{}",
        URL_SAFE_NO_PAD.encode(key.sign(signed.as_bytes()).as_ref())
    ));
}

fn synthetic_lifecycle_event(method: &str, path: &str, body: Value) -> Value {
    let mut event = event("", HOUSEHOLD, OWNER, body);
    event["rawPath"] = json!(path);
    event["rawQueryString"] = json!("");
    event["requestContext"]["http"]["method"] = json!(method);
    event["requestContext"]["authorizer"]["jwt"]["claims"]["auth_time"] = json!(NOW.to_string());
    event["headers"] = json!({
      "authorization":"Bearer synthetic-access-token",
      "content-type":"application/json",
      "idempotency-key":"00000000-0000-4000-8000-000000000086"
    });
    event
}

#[test]
fn device_proof_binds_origin_method_token_body_and_freshness() {
    use aws_lc_rs::signature::Ed25519KeyPair;
    let key = Ed25519KeyPair::from_seed_unchecked(&[7; 32]).unwrap();
    let mut event = synthetic_lifecycle_event(
        "PUT",
        &format!("/v1/users/me/devices/{DEVICE}"),
        json!({"fixture":true}),
    );
    device_proof(
        &mut event,
        &key,
        DEVICE,
        "00000000-0000-4000-8000-000000000087",
        NOW,
    );
    let valid = lifecycle::proof::verify(&event, "https://dev.example.invalid", NOW).unwrap();
    assert_eq!(valid.device, DEVICE);
    for (origin, now) in [
        ("https://other.invalid", NOW),
        ("https://dev.example.invalid", NOW + 61),
    ] {
        assert_eq!(
            lifecycle::proof::verify(&event, origin, now).err(),
            Some(Failure::InvalidProof)
        );
    }
    for (field, value) in [
        ("authorization", "Bearer different-token"),
        ("if-match", "\"0\""),
        ("x-erasure-receipt", "test-other"),
        ("idempotency-key", "999"),
    ] {
        let mut changed = event.clone();
        changed["headers"][field] = json!(value);
        assert!(lifecycle::proof::verify(&changed, "https://dev.example.invalid", NOW).is_err());
    }
    event["body"] = json!("{ \"fixture\": true }");
    assert_eq!(
        lifecycle::proof::verify(&event, "https://dev.example.invalid", NOW).err(),
        Some(Failure::InvalidProof)
    );
}

#[tokio::test]
#[ignore = "requires the DynamoDB Local emulator at 127.0.0.1:8440"]
async fn personal_bootstrap_reserves_proofs_and_records_replay() {
    use aws_lc_rs::signature::{Ed25519KeyPair, KeyPair};
    let client = local_client();
    let table = create_table(&client, true).await;
    let store = Store::new(client.clone(), table.clone());
    let owner = user_id(ISSUER, OWNER);
    store.provision_user(&owner).await.unwrap();
    let key = Ed25519KeyPair::from_seed_unchecked(&[7; 32]).unwrap();
    let public_key = URL_SAFE_NO_PAD.encode(key.public_key().as_ref());
    let binding = json!({
        "deviceId":DEVICE,"expiresAt":NOW+180,"purpose":"account","scopeId":null,
        "signingKey":public_key,"userId":owner,"version":1,"wrappingKey":token(8)
    });
    let signature = URL_SAFE_NO_PAD.encode(key.sign(binding.to_string().as_bytes()).as_ref());
    let body = json!({"mode":"bootstrap","candidate":{"binding":binding,"signature":signature}});
    let mut event =
        synthetic_lifecycle_event("PUT", &format!("/v1/users/me/devices/{DEVICE}"), body);
    let origin = "https://dev.example.invalid";
    let route = "PUT /v1/users/me/devices/{id}";
    device_proof(
        &mut event,
        &key,
        DEVICE,
        "00000000-0000-4000-8000-000000000088",
        NOW,
    );
    let result = lifecycle::accounts::enroll(
        &store,
        &lifecycle::Request {
            event: &event,
            user: &owner,
            now: NOW,
            origin,
            route,
        },
        DEVICE,
    )
    .await
    .unwrap();
    assert_eq!(result["statusCode"], 201);
    assert_eq!(
        lifecycle::accounts::enroll(
            &store,
            &lifecycle::Request {
                event: &event,
                user: &owner,
                now: NOW,
                origin,
                route
            },
            DEVICE
        )
        .await
        .unwrap_err(),
        Failure::InvalidProof
    );
    device_proof(
        &mut event,
        &key,
        DEVICE,
        "00000000-0000-4000-8000-000000000089",
        NOW + 181,
    );
    assert_eq!(
        lifecycle::accounts::enroll(
            &store,
            &lifecycle::Request {
                event: &event,
                user: &owner,
                now: NOW + 181,
                origin,
                route
            },
            DEVICE
        )
        .await
        .unwrap(),
        result
    );
    let mut read = synthetic_lifecycle_event("GET", "/v1/users/me/devices", Value::Null);
    read.as_object_mut().unwrap().remove("body");
    device_proof(
        &mut read,
        &key,
        DEVICE,
        "00000000-0000-4000-8000-000000000090",
        NOW + 182,
    );
    let listing = lifecycle::accounts::list(
        &store,
        &lifecycle::Request {
            event: &read,
            user: &owner,
            now: NOW + 182,
            origin,
            route: "GET /v1/users/me/devices",
        },
    )
    .await
    .unwrap();
    let listing: Value = serde_json::from_str(listing["body"].as_str().unwrap()).unwrap();
    assert_eq!(listing["items"].as_array().unwrap().len(), 1);
    client
        .delete_table()
        .table_name(table)
        .send()
        .await
        .unwrap();
}

#[tokio::test]
#[ignore = "requires the DynamoDB Local emulator at 127.0.0.1:8440"]
async fn erasure_closes_access_before_progress_and_preserves_lost_receipt() {
    use lifecycle::erasure::{HOUSEHOLD as ERASE_HOUSEHOLD, PROFILE as ERASE_PROFILE};
    let client = local_client();
    let table = create_table(&client, true).await;
    let ledger = create_table(&client, false).await;
    let store = Store::new(client.clone(), table.clone()).with_erasure_ledger(Some(ledger.clone()));
    let owner = user_id(ISSUER, OWNER);
    store.provision_user(&owner).await.unwrap();
    store.create_household(HOUSEHOLD, &owner).await.unwrap();

    let make_delete = |target: &str, route: &str, path: &str, id: &str| {
        let mut event = synthetic_lifecycle_event("DELETE", path, Value::Null);
        event["body"] = Value::Null;
        event["routeKey"] = json!(route);
        event["headers"]["idempotency-key"] = json!(id);
        event["headers"]["x-confirm-erasure"] = json!(target);
        event["headers"]["x-erasure-receipt"] = json!(token(25));
        event["headers"]["if-match"] = json!("\"0\"");
        event
    };
    let origin = "https://dev.example.invalid";
    let profile_job = "00000000-0000-4000-8000-000000000088";
    let mut delete_profile = make_delete(&owner, ERASE_PROFILE, "/v1/users/me", profile_job);
    delete_profile["requestContext"]["authorizer"]["jwt"]["claims"]["username"] =
        json!("agentbaby-erasure-smoke-00000000bbbbbbbbccccccccdddddddd");
    let context = lifecycle::Request {
        event: &delete_profile,
        user: &owner,
        now: NOW,
        origin,
        route: ERASE_PROFILE,
    };
    assert_eq!(
        lifecycle::erasure::accept(&store, &context).await,
        Err(Failure::StateConflict)
    );

    let household_job = "00000000-0000-4000-8000-000000000089";
    let delete_household = make_delete(
        HOUSEHOLD,
        ERASE_HOUSEHOLD,
        &format!("/v1/households/{HOUSEHOLD}"),
        household_job,
    );
    let household = lifecycle::Request {
        event: &delete_household,
        route: ERASE_HOUSEHOLD,
        ..context
    };
    assert_eq!(
        lifecycle::erasure::accept(&store, &household)
            .await
            .unwrap()["statusCode"],
        202
    );
    assert!(matches!(
        store.get_household(HOUSEHOLD, &owner).await,
        Err(Failure::HouseholdUnavailable)
    ));

    assert_eq!(
        store.create_household(HOUSEHOLD, &owner).await,
        Err(Failure::HouseholdConflict)
    );
    let household_partition = format!("HOUSEHOLD#{HOUSEHOLD}");
    assert!(
        !store
            .erase_partition_page(&household_partition, None)
            .await
            .unwrap()
    );
    assert!(
        store
            .erase_partition_page(&household_partition, None)
            .await
            .unwrap()
    );
    assert_eq!(
        store.create_household(HOUSEHOLD, &owner).await,
        Err(Failure::HouseholdConflict)
    );

    let accepted = lifecycle::erasure::accept(&store, &context).await.unwrap();
    assert_eq!(accepted["statusCode"], 202);
    assert_eq!(
        lifecycle::erasure::accept(&store, &context).await.unwrap(),
        accepted
    );
    assert!(!store.has_profile(&owner).await.unwrap());
    assert_eq!(
        store.provision_user(&owner).await,
        Err(Failure::UserProfileUnavailable)
    );
    assert_eq!(
        call(
            &read_event(PROFILE_READ, HOUSEHOLD, OWNER, Value::Null),
            &store,
            NOW
        )
        .await
        .0,
        404
    );

    let mut poll = json!({"isBase64Encoded":false,"pathParameters":{"erasureId":profile_job},
      "headers":{"x-erasure-receipt":token(25)}});
    let found = lifecycle::erasure::poll(&store, &poll, NOW).await.unwrap();
    let body: Value = serde_json::from_str(found["body"].as_str().unwrap()).unwrap();
    assert_eq!(
        body,
        json!({"erasureId":profile_job,"state":"pending","acceptedAt":NOW})
    );
    poll["headers"]["x-erasure-receipt"] = json!(token(24));
    assert_eq!(
        lifecycle::erasure::poll(&store, &poll, NOW).await,
        Err(Failure::NotFound)
    );
    // Simulate an earlier Enrollment snapshot with none of the newly written local markers.
    let restored_table = create_table(&client, true).await;
    let old = Store::new(client.clone(), restored_table.clone());
    old.provision_user(&owner).await.unwrap();
    old.create_household(HOUSEHOLD, &owner).await.unwrap();
    let restored = old.with_erasure_ledger(Some(ledger.clone()));
    assert!(restored.erasure_blocked(&owner).await.unwrap());
    assert!(matches!(
        restored.get_household(HOUSEHOLD, &owner).await,
        Err(Failure::HouseholdUnavailable)
    ));
    assert_eq!(
        restored.provision_user(&owner).await,
        Err(Failure::UserProfileUnavailable)
    );
    client
        .delete_table()
        .table_name(restored_table)
        .send()
        .await
        .unwrap();
    client
        .delete_table()
        .table_name(ledger)
        .send()
        .await
        .unwrap();
    client
        .delete_table()
        .table_name(table)
        .send()
        .await
        .unwrap();
}

#[tokio::test]
#[ignore = "requires the DynamoDB Local emulator at 127.0.0.1:8440"]
async fn epoch_and_feed_replay_bind_concrete_resource_and_device() {
    use aws_lc_rs::signature::{Ed25519KeyPair, KeyPair};
    use lifecycle::accounts::{Account, Device, account_key};
    use lifecycle::scopes::{Scope, key as scope_key};

    let client = local_client();
    let table = create_table(&client, true).await;
    let store = Store::new(client.clone(), table.clone());
    let owner = user_id(ISSUER, OWNER);
    store.provision_user(&owner).await.unwrap();
    let first = Ed25519KeyPair::from_seed_unchecked(&[11; 32]).unwrap();
    let second = Ed25519KeyPair::from_seed_unchecked(&[12; 32]).unwrap();
    let make_device = |id: &str, key: &Ed25519KeyPair, wrapping: u8| Device {
        id: id.into(),
        user_id: owner.clone(),
        status: "approved".into(),
        revision: 1,
        signing_key: URL_SAFE_NO_PAD.encode(key.public_key().as_ref()),
        wrapping_key: Some(token(wrapping)),
        scope_id: None,
        grant_version: None,
    };
    let mut account = Account::default();
    account
        .active
        .insert(DEVICE.into(), make_device(DEVICE, &first, 17));
    account
        .active
        .insert(OTHER_DEVICE.into(), make_device(OTHER_DEVICE, &second, 18));
    assert!(
        store
            .protocol_transact(vec![
                store
                    .protocol_write(&account_key(&owner), None, &account)
                    .unwrap(),
                store
                    .protocol_write(&scope_key(HOUSEHOLD), None, &Scope::new(&owner, None))
                    .unwrap(),
            ])
            .await
            .unwrap()
    );

    let esc = URL_SAFE_NO_PAD.encode([22; 48]);
    let body = json!({"recipientSetRevision":0,"wraps":[
        {"recipientId":DEVICE,"enc":token(15),"wrappedKey":esc},
        {"recipientId":OTHER_DEVICE,"enc":token(16),"wrappedKey":esc}
    ]});
    let path = format!("/v1/crypto/scopes/{HOUSEHOLD}/epochs/1");
    let mut write = synthetic_lifecycle_event("PUT", &path, body);
    write["headers"]["if-match"] = json!("\"0\"");
    device_proof(
        &mut write,
        &first,
        DEVICE,
        "00000000-0000-4000-8000-000000000081",
        NOW,
    );
    let origin = "https://dev.example.invalid";
    let epoch_route = "PUT /v1/crypto/scopes/{scopeId}/epochs/{epoch}";
    let context = lifecycle::Request {
        event: &write,
        user: &owner,
        now: NOW,
        origin,
        route: epoch_route,
    };
    let accepted = lifecycle::scopes::put_epoch(&store, &context, HOUSEHOLD, 1)
        .await
        .unwrap();
    assert_eq!(accepted["statusCode"], 200);

    let mut replay = write.clone();
    device_proof(
        &mut replay,
        &first,
        DEVICE,
        "00000000-0000-4000-8000-000000000082",
        NOW,
    );
    let exact = lifecycle::Request {
        event: &replay,
        ..context
    };
    assert_eq!(
        lifecycle::scopes::put_epoch(&store, &exact, HOUSEHOLD, 1)
            .await
            .unwrap(),
        accepted
    );

    let mut other_epoch = replay.clone();
    other_epoch["rawPath"] = json!(format!("/v1/crypto/scopes/{HOUSEHOLD}/epochs/2"));
    device_proof(
        &mut other_epoch,
        &first,
        DEVICE,
        "00000000-0000-4000-8000-000000000083",
        NOW,
    );
    let changed = lifecycle::Request {
        event: &other_epoch,
        ..context
    };
    assert_eq!(
        lifecycle::scopes::put_epoch(&store, &changed, HOUSEHOLD, 2).await,
        Err(Failure::IdempotencyConflict)
    );
    let mut other_device = replay.clone();
    device_proof(
        &mut other_device,
        &second,
        OTHER_DEVICE,
        "00000000-0000-4000-8000-000000000084",
        NOW,
    );
    let changed = lifecycle::Request {
        event: &other_device,
        ..context
    };
    assert_eq!(
        lifecycle::scopes::put_epoch(&store, &changed, HOUSEHOLD, 1).await,
        Err(Failure::IdempotencyConflict)
    );

    // Seed an already committed synthetic migration before exercising the private feed.
    let activated = lifecycle::scopes::raw_scope(&store, HOUSEHOLD)
        .await
        .unwrap();
    let mut scope = activated.data;
    scope.generation = 1;
    assert!(
        store
            .protocol_transact(vec![
                store
                    .protocol_write(&scope_key(HOUSEHOLD), Some(activated.version), &scope)
                    .unwrap(),
            ])
            .await
            .unwrap()
    );

    let nonce = [23; 12];
    let ciphertext = [24; 17];
    let digest = hex::encode(Sha256::digest(
        [nonce.as_slice(), ciphertext.as_slice()].concat(),
    ));
    let operation = "00000000-0000-4000-8000-000000000086";
    let body = json!({"operationId":operation,"scopeId":HOUSEHOLD,"envelope":{
        "version":1,"epoch":1,"nonce":URL_SAFE_NO_PAD.encode(nonce),
        "ciphertext":URL_SAFE_NO_PAD.encode(ciphertext),"digest":digest
    }});
    let mut change = synthetic_lifecycle_event(
        "POST",
        &format!("/v1/memory/scopes/{HOUSEHOLD}/changes"),
        body,
    );
    let mut duplicate = change.clone();
    device_proof(
        &mut change,
        &first,
        DEVICE,
        "00000000-0000-4000-8000-000000000085",
        NOW,
    );
    device_proof(
        &mut duplicate,
        &first,
        DEVICE,
        "00000000-0000-4000-8000-000000000087",
        NOW,
    );
    let feed_route = "POST /v1/memory/scopes/{scopeId}/changes";
    let create = lifecycle::Request {
        event: &change,
        route: feed_route,
        ..context
    };
    let retry = lifecycle::Request {
        event: &duplicate,
        ..create
    };
    let (inserted, replayed) = tokio::join!(
        lifecycle::feed::append(&store, &create, HOUSEHOLD, None),
        lifecycle::feed::append(&store, &retry, HOUSEHOLD, None),
    );
    let inserted = inserted.unwrap();
    assert_eq!(inserted["statusCode"], 201);
    assert_eq!(inserted, replayed.unwrap());
    assert_eq!(
        lifecycle::scopes::raw_scope(&store, HOUSEHOLD)
            .await
            .unwrap()
            .data
            .head,
        1
    );
    client
        .delete_table()
        .table_name(table)
        .send()
        .await
        .unwrap();
}

#[tokio::test]
#[ignore = "requires DynamoDB Local and the synthetic delivery flags"]
async fn synthetic_generation_replays_once_and_keeps_current_results_per_device() {
    use aws_lc_rs::signature::{Ed25519KeyPair, KeyPair};
    use hpke::{
        Deserializable, OpModeR, Serializable,
        aead::AesGcm256,
        kdf::HkdfSha256,
        kem::{Kem, X25519HkdfSha256},
        setup_receiver,
    };
    use lifecycle::{
        Request,
        accounts::{Account, Device, account_key},
        generation::{self, RESULTS, SUBMIT},
        scopes::{Scope, key as scope_key},
    };
    use store::protocol::Key;

    let client = local_client();
    let table = create_table(&client, true).await;
    let store = Store::new(client.clone(), table.clone());
    let owner = user_id(ISSUER, OWNER);
    let stranger = user_id(ISSUER, OTHER_OWNER);
    store.provision_user(&owner).await.unwrap();
    store.provision_user(&stranger).await.unwrap();
    let first = Ed25519KeyPair::from_seed_unchecked(&[11; 32]).unwrap();
    let second = Ed25519KeyPair::from_seed_unchecked(&[12; 32]).unwrap();
    let (own_private, own_public) = X25519HkdfSha256::gen_keypair(&mut rand::rng());
    let (peer_private, peer_public) = X25519HkdfSha256::gen_keypair(&mut rand::rng());
    let device = |id: &str, signing: &Ed25519KeyPair, wrapping: &[u8]| Device {
        id: id.into(),
        user_id: owner.clone(),
        status: "approved".into(),
        revision: 1,
        signing_key: URL_SAFE_NO_PAD.encode(signing.public_key().as_ref()),
        wrapping_key: Some(URL_SAFE_NO_PAD.encode(wrapping)),
        scope_id: None,
        grant_version: None,
    };
    let mut account = Account::default();
    account.active.insert(
        DEVICE.into(),
        device(DEVICE, &first, &own_public.to_bytes()),
    );
    account.active.insert(
        OTHER_DEVICE.into(),
        device(OTHER_DEVICE, &second, &peer_public.to_bytes()),
    );

    let mut scope = Scope::new(&owner, None);
    scope.epoch = 1;
    scope.head = 1;
    scope.rotation_required = false;
    scope.personal_roster_version = Some(0);
    let key = scope_key(HOUSEHOLD);
    let wraps = json!({
        DEVICE: {"recipientId": DEVICE, "enc": token(15), "wrappedKey": URL_SAFE_NO_PAD.encode([22; 48])},
        OTHER_DEVICE: {"recipientId": OTHER_DEVICE, "enc": token(16), "wrappedKey": URL_SAFE_NO_PAD.encode([23; 48])},
    });
    assert!(
        store
            .protocol_transact(vec![
                store
                    .protocol_write(&account_key(&owner), None, &account)
                    .unwrap(),
                store.protocol_write(&key, None, &scope).unwrap(),
                store
                    .protocol_write(
                        &Key::new(&key.pk, "EPOCH#00000000000000000001"),
                        None,
                        &wraps
                    )
                    .unwrap(),
            ])
            .await
            .unwrap()
    );

    let request_path = format!("/v1/memory/scopes/{HOUSEHOLD}/generation-requests");
    let read_path = format!("/v1/memory/scopes/{HOUSEHOLD}/generation-results");
    let signed = |method: &str, path: &str, body: Value, op: u64, jti: u64, device, key| {
        let mut event = synthetic_lifecycle_event(method, path, body);
        if method == "GET" {
            event["body"] = Value::Null;
        }
        event["headers"]["idempotency-key"] = json!(format!("00000000-0000-4000-8000-{op:012}"));
        device_proof(
            &mut event,
            key,
            device,
            &format!("00000000-0000-4000-8000-{jti:012}"),
            NOW,
        );
        event
    };
    let fixture = |name: &str, head: u64, action: &str| json!({"fixture": name, "sourceHead": head, "scopeEpoch": 1, "consentEpoch": 1, "action": action});
    let invoke = async |event: &Value, user: &str, route: &str| {
        generation::dispatch(
            &store,
            &Request {
                event,
                user,
                now: NOW,
                origin: "https://dev.example.invalid",
                route,
            },
            HOUSEHOLD,
        )
        .await
    };
    let body =
        |reply: &Value| serde_json::from_str::<Value>(reply["body"].as_str().unwrap()).unwrap();

    let feed = fixture("bottle_recap_v1", 1, "generate");
    let start = signed("POST", &request_path, feed.clone(), 1, 101, DEVICE, &first);
    let initial = invoke(&start, &owner, SUBMIT).await.unwrap();
    assert_eq!(initial["statusCode"], 202);
    let queued = body(&initial);
    let id = queued["jobId"].as_str().unwrap();
    let retry = signed("POST", &request_path, feed, 1, 102, DEVICE, &first);
    assert_eq!(invoke(&retry, &owner, SUBMIT).await.unwrap(), initial);

    let http = reqwest::Client::new();
    assert!(generation::work(&store, &http, id, NOW).await.unwrap());
    assert!(generation::work(&store, &http, id, NOW).await.unwrap());
    for (device_id, signer, recipient, proof_id) in [
        (DEVICE, &first, &own_private, 103),
        (OTHER_DEVICE, &second, &peer_private, 104),
    ] {
        let get = signed(
            "GET",
            &read_path,
            Value::Null,
            0,
            proof_id,
            device_id,
            signer,
        );
        let page = body(&invoke(&get, &owner, RESULTS).await.unwrap());
        assert_eq!(page["items"].as_array().unwrap().len(), 1);
        let result = &page["items"][0];
        assert_eq!(result["jobId"], id);
        assert_eq!(result["sequence"], 1);
        let envelope = &result["envelope"];
        let enc = URL_SAFE_NO_PAD
            .decode(envelope["enc"].as_str().unwrap())
            .unwrap();
        let enc = <X25519HkdfSha256 as Kem>::EncappedKey::from_bytes(&enc).unwrap();
        let ciphertext = URL_SAFE_NO_PAD
            .decode(envelope["ciphertext"].as_str().unwrap())
            .unwrap();
        let info = json!([1, HOUSEHOLD, 1, id, device_id]).to_string();
        let mut ctx = setup_receiver::<AesGcm256, HkdfSha256, X25519HkdfSha256>(
            &OpModeR::Base,
            recipient,
            &enc,
            info.as_bytes(),
        )
        .unwrap();
        let plaintext = ctx.open(&ciphertext, b"").unwrap();
        let recap: Value = serde_json::from_slice(&plaintext).unwrap();
        assert_eq!(recap["totalMl"], 215);
        assert_eq!(recap["count"], 3);
    }
    let read_as_stranger = signed("GET", &read_path, Value::Null, 0, 105, DEVICE, &first);
    assert_eq!(
        invoke(&read_as_stranger, &stranger, RESULTS).await,
        Err(Failure::NotFound)
    );

    let suppress = signed(
        "POST",
        &request_path,
        fixture("bottle_recap_v1", 1, "suppress"),
        2,
        106,
        DEVICE,
        &first,
    );
    assert_eq!(
        invoke(&suppress, &owner, SUBMIT).await.unwrap()["statusCode"],
        204
    );
    let read = signed("GET", &read_path, Value::Null, 0, 107, DEVICE, &first);
    let suppressed = body(&invoke(&read, &owner, RESULTS).await.unwrap());
    assert_eq!(suppressed["items"], json!([]));
    assert_eq!(suppressed["suppressedFixtures"], json!(["bottle_recap_v1"]));

    scope.head = 2;
    assert!(
        store
            .protocol_transact(vec![store.protocol_write(&key, Some(0), &scope).unwrap()])
            .await
            .unwrap()
    );
    let second_job = signed(
        "POST",
        &request_path,
        fixture("overnight_routine_v1", 2, "generate"),
        3,
        108,
        DEVICE,
        &first,
    );
    let queued = body(&invoke(&second_job, &owner, SUBMIT).await.unwrap());
    let next = queued["jobId"].as_str().unwrap();
    scope.head = 3;
    assert!(
        store
            .protocol_transact(vec![store.protocol_write(&key, Some(1), &scope).unwrap()])
            .await
            .unwrap()
    );
    assert!(generation::work(&store, &http, next, NOW).await.unwrap());
    let read = signed("GET", &read_path, Value::Null, 0, 109, DEVICE, &first);
    let page = body(&invoke(&read, &owner, RESULTS).await.unwrap());
    assert_eq!(page["sourceHead"], 3);
    assert_eq!(page["items"], json!([]));
    client
        .delete_table()
        .table_name(table)
        .send()
        .await
        .unwrap();
}
