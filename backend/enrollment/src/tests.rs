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
    assert_eq!(profile.len(), 2);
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
