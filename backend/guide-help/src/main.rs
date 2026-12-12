use std::{env, future::Future, time::Duration};

use aws_sdk_bedrockruntime::{
    Client,
    config::{Credentials, Region, retry::RetryConfig},
    types::{
        ContentBlock, ConversationRole, ConverseOutput, InferenceConfiguration, Message, StopReason,
    },
};
use lambda_runtime::{Error, LambdaEvent, run, service_fn};
use serde::Deserialize;
use serde_json::{Value, json};
use tokio::time::timeout;

const MODEL_ID: &str = "amazon.nova-lite-v1:0";
const MAX_BODY: usize = 160;
const MODEL_TIMEOUT: Duration = Duration::from_millis(1600);

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq)]
#[serde(rename_all = "snake_case")]
enum Topic {
    TrackOverview,
    DraftConfirmation,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct HelpRequest {
    schema_version: u8,
    topic: Topic,
}

struct Reply {
    id: &'static str,
    text: &'static str,
}

const TRACK: [Reply; 2] = [
    Reply {
        id: "track_capture",
        text: "Open Track and use the camera, voice, or text to show Pip what happened.",
    },
    Reply {
        id: "track_review",
        text: "Start in Track. If Pip offers a suggestion, review it before you save.",
    },
];
const DRAFT: [Reply; 2] = [
    Reply {
        id: "draft_review",
        text: "Check the details in the draft, then tap Save when they’re right.",
    },
    Reply {
        id: "draft_edit",
        text: "You can change the details in a draft before you save it.",
    },
];

impl Topic {
    fn replies(self) -> &'static [Reply; 2] {
        match self {
            Self::TrackOverview => &TRACK,
            Self::DraftConfirmation => &DRAFT,
        }
    }

    fn prompt(self) -> String {
        let question = match self {
            Self::TrackOverview => "Where do I start in Track?",
            Self::DraftConfirmation => "How do I confirm a draft?",
        };
        let [first, second] = self.replies();
        format!(
            "Select the clearest first reply to this generic app help question: {question}\n\
             {}: {}\n{}: {}\nReturn the chosen ID only, with no other text.",
            first.id, first.text, second.id, second.text,
        )
    }
}

async fn guide<F, Fut>(event: LambdaEvent<Value>, issuer: &str, choose: F) -> Result<Value, Error>
where
    F: FnOnce(Topic) -> Fut,
    Fut: Future<Output = Option<String>>,
{
    if agentbaby_rate_limit::Actor::account(&event.payload, issuer).is_none() {
        return Ok(response(401, json!({"error": "authentication_required"})));
    }
    let Some(topic) = parse_topic(&event.payload) else {
        return Ok(response(400, json!({"error": "invalid_request"})));
    };

    let selected = timeout(MODEL_TIMEOUT, choose(topic)).await.ok().flatten();
    let reply = selected.as_deref().and_then(|selection| {
        topic
            .replies()
            .iter()
            .find(|reply| reply.id == selection.trim())
    });
    Ok(match reply {
        Some(reply) => response(
            200,
            json!({"schemaVersion": 1, "replyId": reply.id, "text": reply.text}),
        ),
        None => response(503, json!({"error": "guide_unavailable"})),
    })
}

fn parse_topic(event: &Value) -> Option<Topic> {
    let query = &event["queryStringParameters"];
    if event["routeKey"] != "POST /v1/guide/help"
        || event["isBase64Encoded"] != false
        || (!query.is_null() && !query.as_object().is_some_and(|keys| keys.is_empty()))
    {
        return None;
    }
    let body = event["body"].as_str()?;
    if body.len() > MAX_BODY || !body.trim_start().starts_with('{') {
        return None;
    }
    let request: HelpRequest = serde_json::from_str(body).ok()?;
    (request.schema_version == 1).then_some(request.topic)
}

async fn choose_reply(client: &Client, topic: Topic) -> Option<String> {
    // The Bedrock request is built only from the validated enum and server-owned copy.
    let message = Message::builder()
        .role(ConversationRole::User)
        .content(ContentBlock::Text(topic.prompt()))
        .build()
        .ok()?;
    let result = agentbaby_telemetry::measure_result(
        "bedrock.converse",
        client
            .converse()
            .model_id(MODEL_ID)
            .messages(message)
            .inference_config(
                InferenceConfiguration::builder()
                    .max_tokens(16)
                    .temperature(0.0)
                    .build(),
            )
            .send(),
    )
    .await
    .ok()?;
    if result.stop_reason() != &StopReason::EndTurn {
        return None;
    }
    let ConverseOutput::Message(message) = result.output()? else {
        return None;
    };
    match message.content() {
        [ContentBlock::Text(selection)] => Some(selection.clone()),
        _ => None,
    }
}

fn response(status: u16, body: Value) -> Value {
    json!({
        "statusCode": status,
        "headers": {"content-type": "application/json", "cache-control": "no-store"},
        "body": body.to_string(),
    })
}

#[tokio::main(flavor = "current_thread")]
async fn main() -> Result<(), Error> {
    let credentials = Credentials::new(
        env::var("AWS_ACCESS_KEY_ID")?,
        env::var("AWS_SECRET_ACCESS_KEY")?,
        Some(env::var("AWS_SESSION_TOKEN")?),
        None,
        "LambdaExecutionRole",
    );
    let config = aws_sdk_bedrockruntime::Config::builder()
        .behavior_version_latest()
        .region(Region::new(env::var("AWS_REGION")?))
        .credentials_provider(credentials)
        .retry_config(RetryConfig::disabled())
        .build();
    let client = Client::from_conf(config);
    let issuer = env::var("GUIDE_ISSUER")?;
    let limiter = agentbaby_rate_limit::Limiter::configured()?;
    run(service_fn(|event: LambdaEvent<Value>| {
        let (limiter, client, issuer) = (&limiter, &client, &issuer);
        agentbaby_telemetry::request(event, "guide-help", move |event| async move {
            if let Err(error) = limiter.admit_verified(&event.payload, issuer).await {
                return Ok(error.reply());
            }
            guide(event, issuer, |topic| choose_reply(client, topic)).await
        })
    }))
    .await
}

#[cfg(test)]
mod tests;
