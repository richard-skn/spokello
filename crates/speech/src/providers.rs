//! Fixed destinations and wire formats. A model ID is never a base URL.
use super::*;
use reqwest::multipart::Form;
use serde_json::Value;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Provider {
    OpenAI,
    Anthropic,
    Groq,
    Mistral,
    Deepgram,
    ElevenLabs,
    Xai,
}

impl Provider {
    pub(super) fn resolve(model: &str) -> Result<(Self, &str), String> {
        let provider = match credential_provider(model)? {
            "openai" => Self::OpenAI,
            "anthropic" => Self::Anthropic,
            "groq" => Self::Groq,
            "mistral" => Self::Mistral,
            "deepgram" => Self::Deepgram,
            "elevenlabs" => Self::ElevenLabs,
            "xai" => Self::Xai,
            _ => return Err(MODEL.into()),
        };
        Ok((provider, model.split_once('/').map_or(model, |(_, id)| id)))
    }

    pub(super) fn label(self) -> &'static str {
        match self {
            Self::OpenAI => "OpenAI",
            Self::Anthropic => "Anthropic",
            Self::Groq => "Groq",
            Self::Mistral => "Mistral",
            Self::Deepgram => "Deepgram",
            Self::ElevenLabs => "ElevenLabs",
            Self::Xai => "xAI",
        }
    }

    pub(super) fn base(self) -> &'static str {
        match self {
            Self::OpenAI => "https://api.openai.com/v1",
            Self::Anthropic => "https://api.anthropic.com/v1",
            Self::Groq => "https://api.groq.com/openai/v1",
            Self::Mistral => "https://api.mistral.ai/v1",
            Self::Deepgram => "https://api.deepgram.com/v1",
            Self::ElevenLabs => "https://api.elevenlabs.io/v1",
            Self::Xai => "https://api.x.ai/v1",
        }
    }

    pub(super) fn auth(self, key: &str) -> Result<HeaderValue, String> {
        use whisperless_credentials::{Credential, classify};
        let key = key.trim();
        if key.is_empty() || key.len() > 1024 || !key.bytes().all(|b| b.is_ascii_graphic()) {
            return Err("Bitte einen gültigen API-Schlüssel eingeben.".into());
        }
        // Reject assignments, bearer headers and unrelated tokens before any request.
        // Trailing base64 padding on an opaque credential is valid.
        let unpadded = key.trim_end_matches('=');
        if unpadded.is_empty()
            || key.len() - unpadded.len() > 2
            || unpadded.contains(['=', ':', '\'', '"'])
        {
            return Err("Bitte ausschließlich den Schlüssel einfügen.".into());
        }
        let matches = match classify(key) {
            Some(Credential::OpenAI) => self == Self::OpenAI,
            Some(Credential::Anthropic) => self == Self::Anthropic,
            Some(Credential::Groq) => self == Self::Groq,
            Some(Credential::ElevenLabs) => self == Self::ElevenLabs,
            Some(Credential::Xai) => self == Self::Xai,
            Some(Credential::Unsupported) => false,
            None => self != Self::Anthropic,
        };
        if !matches {
            return Err(format!(
                "Der Schlüssel passt nicht zu {}. Bitte Anbieter und Schlüssel prüfen.",
                self.label()
            ));
        }
        let prefix = match self {
            Self::Deepgram => "Token ",
            Self::ElevenLabs => "",
            _ => "Bearer ",
        };
        let token = Zeroizing::new(format!("{prefix}{key}"));
        let mut value = HeaderValue::from_str(&token).map_err(|_| INVALID)?;
        value.set_sensitive(true);
        Ok(value)
    }

    pub(super) fn check_path(self, model: &str) -> String {
        match self {
            Self::OpenAI | Self::Anthropic | Self::Groq | Self::Mistral => {
                format!("models/{model}")
            }
            Self::Deepgram => "auth/token".into(),
            Self::ElevenLabs => "models".into(),
            Self::Xai => "api-key".into(),
        }
    }

    fn confirms(self, actual: &str, requested: &str) -> bool {
        match self {
            Self::OpenAI => matches_model(actual, requested),
            // Mistral documents the -3 API aliases and the full -3-0 release IDs.
            Self::Mistral => actual == requested || actual.strip_suffix("-0") == Some(requested),
            _ => actual == requested,
        }
    }

    pub(super) fn check_response(self, model: &str, data: &Value) -> Result<(), String> {
        let nonempty = |field: &str| data[field].as_str().is_some_and(|s| !s.trim().is_empty());
        match self {
            Self::Anthropic => {
                if data["type"] != "model" || data["id"] != model {
                    return Err(WRONG_MODEL.into());
                }
            }
            Self::OpenAI | Self::Groq | Self::Mistral => {
                let id = data["id"].as_str().ok_or(INVALID)?;
                if data["object"] != "model" || !self.confirms(id, model) {
                    return Err(WRONG_MODEL.into());
                }
                if data["active"] == false
                    || (self == Self::Mistral
                        && data["capabilities"]["audio_transcription"] == false)
                {
                    return Err(MODEL.into());
                }
            }
            Self::Deepgram => {
                if !nonempty("api_key_id") && !nonempty("project_id") && !nonempty("key_id") {
                    return Err(INVALID.into());
                }
            }
            Self::ElevenLabs => {
                // The list also contains synthesis models and does not attest to Scribe access.
                if !data.as_array().is_some_and(|list| {
                    list.iter().any(|m| {
                        m["model_id"]
                            .as_str()
                            .is_some_and(|id| !id.trim().is_empty())
                    })
                }) {
                    return Err(INVALID.into());
                }
            }
            Self::Xai => {
                if !nonempty("api_key_id") {
                    return Err(INVALID.into());
                }
                for field in ["api_key_blocked", "api_key_disabled", "team_blocked"] {
                    if data[field].as_bool().ok_or(INVALID)? {
                        return Err(api_error(self, 403, None));
                    }
                }
            }
        }
        Ok(())
    }

    // Deliberately takes only language codes. Context and vocabulary never leave via this path.
    pub(super) fn file_form(
        self,
        model: &str,
        languages: &[String],
    ) -> Result<(&'static str, Form), String> {
        let mut form = Form::new();
        match self {
            Self::ElevenLabs => {
                form = form
                    .text("model_id", model.to_owned())
                    .text("tag_audio_events", "false")
                    .text("timestamps_granularity", "none");
                if let [primary, others @ ..] = languages
                    && (others.is_empty() || model == "scribe_v3")
                {
                    form = form.text("language_code", iso(primary).to_owned());
                    for language in others {
                        form = form.text("secondary_language_codes", iso(language).to_owned());
                    }
                }
                Ok(("speech-to-text", form))
            }
            Self::Groq | Self::Mistral | Self::Xai => {
                form = form.text("model", model.to_owned());
                if let [code] = languages
                    && (iso(code).len() == 2
                        || (self == Self::Xai && matches!(iso(code), "yue" | "fil")))
                {
                    form = form.text("language", iso(code).to_owned());
                }
                let path = if self == Self::Xai {
                    "stt"
                } else {
                    "audio/transcriptions"
                };
                Ok((path, form))
            }
            Self::OpenAI | Self::Anthropic | Self::Deepgram => Err(MODEL.into()),
        }
    }

    pub(super) fn transcript(self, model: &str, data: &Value) -> Result<String, String> {
        for field in ["model", "model_id"] {
            if !data[field].is_null()
                && !data[field]
                    .as_str()
                    .is_some_and(|id| self.confirms(id, model))
            {
                return Err(WRONG_MODEL.into());
            }
        }
        if !data["finish_reason"].is_null() && data["finish_reason"] != "stop" {
            return Err("Die Transkription blieb unvollständig.".into());
        }
        let text = if self == Self::Deepgram {
            if let Some(info) = data["metadata"].get("model_info") {
                for details in info.as_object().ok_or(INVALID)?.values() {
                    if details["arch"] != model {
                        return Err(WRONG_MODEL.into());
                    }
                }
            }
            &data["results"]["channels"][0]["alternatives"][0]["transcript"]
        } else {
            &data["text"]
        };
        transcript(text.as_str().ok_or(INVALID)?)
    }
}

fn iso(code: &str) -> &str {
    code.split_once('-').map_or(code, |(base, _)| base)
}
