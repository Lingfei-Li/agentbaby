use aws_sdk_bedrockruntime::{
    Client,
    config::{Credentials, Region, retry::RetryConfig},
    error::ProvideErrorMetadata,
    types::{
        ContentBlock, ConversationRole, ConverseOutput, InferenceConfiguration, Message, StopReason,
    },
};

use crate::Outcome;

const MODEL_ID: &str = "amazon.nova-lite-v1:0";
const MAX_OUTPUT_BYTES: usize = 16 * 1024;

pub struct Bedrock {
    client: Client,
    project_arn: String,
}

impl Bedrock {
    pub fn new(credentials: Credentials, region: Region, project_arn: String) -> Self {
        let config = aws_sdk_bedrockruntime::Config::builder()
            .behavior_version_latest()
            .region(region)
            .credentials_provider(credentials)
            .retry_config(RetryConfig::disabled())
            .build();
        Self {
            client: Client::from_conf(config),
            project_arn,
        }
    }

    pub async fn respond(&self, input: String) -> Outcome {
        let message = Message::builder()
            .role(ConversationRole::User)
            .content(ContentBlock::Text(input))
            .build();
        let Ok(message) = message else {
            return Outcome::ModelUnavailable;
        };
        let result = self
            .client
            .converse()
            .model_id(MODEL_ID)
            .project_identifier(&self.project_arn)
            .messages(message)
            .inference_config(
                InferenceConfiguration::builder()
                    .max_tokens(512)
                    .temperature(0.3)
                    .build(),
            )
            .send()
            .await;
        let result = match result {
            Ok(result) => result,
            Err(error) => {
                // Never format the SDK error, request, response, or service error message.
                let class = error
                    .as_service_error()
                    .and_then(ProvideErrorMetadata::code)
                    .unwrap_or("transport_error");
                let request_id = error
                    .raw_response()
                    .and_then(|response| response.headers().get("x-amzn-requestid"))
                    .unwrap_or("unknown");
                eprintln!("pip_model_error class={class} aws_request_id={request_id}");
                return Outcome::ModelUnavailable;
            }
        };
        if result.stop_reason() != &StopReason::EndTurn {
            return Outcome::InvalidModelResponse;
        }
        match result.output() {
            Some(ConverseOutput::Message(message)) => normalize(message.content()),
            _ => Outcome::InvalidModelResponse,
        }
    }
}

pub fn normalize(blocks: &[ContentBlock]) -> Outcome {
    let mut output = String::new();
    for block in blocks {
        let ContentBlock::Text(text) = block else {
            return Outcome::InvalidModelResponse;
        };
        if output.len() + text.len() > MAX_OUTPUT_BYTES {
            return Outcome::InvalidModelResponse;
        }
        output.push_str(text);
    }
    if output.trim().is_empty() {
        Outcome::InvalidModelResponse
    } else {
        Outcome::Output(output)
    }
}
