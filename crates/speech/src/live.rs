use super::*;
use base64::{Engine, engine::general_purpose::STANDARD};
use futures_util::{SinkExt, StreamExt};
use serde_json::{Value, json};
use std::sync::{Arc, Mutex, mpsc as sync};
use tokio::{
    net::TcpStream,
    sync::{mpsc, oneshot},
    time::timeout,
};
use tokio_tungstenite::{
    MaybeTlsStream, WebSocketStream, connect_async_with_config,
    tungstenite::{
        Error, Message, client::IntoClientRequest, handshake::client::Request,
        protocol::WebSocketConfig,
    },
};

const ENDPOINT: &str = "wss://api.openai.com/v1/realtime?intent=transcription";
const FRAME: usize = RATE / 10;
type Socket = WebSocketStream<MaybeTlsStream<TcpStream>>;

enum Input {
    Audio(Vec<u8>),
    Finish,
}

#[derive(Default)]
struct Preview {
    text: String,
    error: Option<String>,
}

/// One turn per connection. Dropping the cancellation sender wakes the worker
/// even during connection setup. A closed audio channel never commits a turn.
pub struct Live {
    _cancel: oneshot::Sender<()>,
    audio: mpsc::UnboundedSender<Input>,
    result: sync::Receiver<Result<String, String>>,
    preview: Arc<Mutex<Preview>>,
    pending: Vec<u8>,
    samples: usize,
    signal: bool,
}

impl Live {
    /// Returns before DNS, TLS or any I/O. Push microphone data immediately.
    pub fn start(key: &str, config: &Config) -> Result<Self, String> {
        Self::start_with_cancel(key, config, &Cancellation::default())
    }

    pub fn start_with_cancel(
        key: &str,
        config: &Config,
        cancel: &Cancellation,
    ) -> Result<Self, String> {
        Self::start_at(key, config, ENDPOINT, cancel)
    }

    pub(super) fn start_at(
        key: &str,
        config: &Config,
        endpoint: &str,
        job: &Cancellation,
    ) -> Result<Self, String> {
        job.check()?;
        let job = job.clone();
        validate_model(&config.model)?;
        if !config.model.starts_with("gpt-live-transcribe") {
            return Err("Bitte für Live-Diktate das Modell gpt-live-transcribe wählen.".into());
        }
        let mut request = endpoint.into_client_request().map_err(|_| NETWORK)?;
        request.headers_mut().insert("Authorization", auth(key)?);
        let settings = session(config)?;
        let preview = Arc::new(Mutex::new(Preview::default()));
        let state = preview.clone();
        // The frame size and eight-minute limit bound this queue to 4,800 audio frames.
        let (audio, mut rx) = mpsc::unbounded_channel();
        let (cancel, cancelled) = oneshot::channel::<()>();
        let (done, result) = sync::channel();
        std::thread::Builder::new()
            .name("speech-live".into())
            .spawn(move || {
                let response = block_on(job.run(async {
                    tokio::select! {
                        biased;
                        _ = cancelled => Err(CANCELLED.to_owned()),
                        result = stream(request, settings, &mut rx, &state, &job) => result,
                    }
                }));
                // Publish the cause before the receiver closes, even if push races it.
                if let Err(error) = &response {
                    state.lock().unwrap_or_else(|e| e.into_inner()).error = Some(error.clone());
                }
                let _ = done.send(response);
            })
            .map_err(|_| "Live-Diktat konnte nicht gestartet werden.")?;
        Ok(Self {
            _cancel: cancel,
            audio,
            result,
            preview,
            pending: Vec::with_capacity(FRAME * 2),
            samples: 0,
            signal: false,
        })
    }

    /// Accepts arbitrary callback sizes. No network calls on this thread.
    pub fn push(&mut self, pcm: &[i16]) -> Result<(), String> {
        if pcm.len() > MAX_SAMPLES - self.samples {
            self.preview.lock().map_err(|_| NETWORK)?.error = Some(TOO_LONG.to_owned());
            return Err(TOO_LONG.into());
        }
        if let Some(error) = self.failure() {
            return Err(error);
        }
        self.samples += pcm.len();
        self.signal |= pcm.iter().any(|&s| s != 0);
        for sample in pcm {
            self.pending.extend_from_slice(&sample.to_le_bytes());
            if self.pending.len() == FRAME * 2 {
                let frame = std::mem::replace(&mut self.pending, Vec::with_capacity(FRAME * 2));
                self.audio
                    .send(Input::Audio(frame))
                    .map_err(|_| self.failure().unwrap_or_else(|| NETWORK.to_owned()))?;
            }
        }
        Ok(())
    }

    /// Return an already received, redacted error without sending a commit or waiting for I/O.
    pub fn failure(&self) -> Option<String> {
        self.preview
            .lock()
            .map_or_else(|_| Some(NETWORK.to_owned()), |p| p.error.clone())
    }

    /// A provisional preview, never a final result.
    pub fn partial(&self) -> String {
        self.preview
            .lock()
            .map(|p| p.text.clone())
            .unwrap_or_default()
    }

    /// Only explicit finish sends a commit. Run on the caller's background thread.
    pub fn finish(self) -> Result<String, String> {
        if let Some(error) = self.failure() {
            return Err(error);
        }
        if !self.signal {
            return Err(EMPTY.into());
        }
        if !self.pending.is_empty() {
            let _ = self.audio.send(Input::Audio(self.pending));
        }
        let _ = self.audio.send(Input::Finish);
        self.result
            .recv_timeout(Duration::from_secs(90))
            .map_err(|e| match e {
                sync::RecvTimeoutError::Timeout => TIMEOUT,
                sync::RecvTimeoutError::Disconnected => NETWORK,
            })?
    }
}

pub(super) fn session(config: &Config) -> Result<Value, String> {
    let hints = config.hints()?;
    let delay = config.live_delay.as_deref().unwrap_or("medium");
    if !matches!(delay, "low" | "medium" | "high") {
        return Err("Ungültige Einstellung für das Live-Tempo.".into());
    }
    let mut transcription = json!({"model":config.model, "delay":delay});
    if !hints.languages.is_empty() {
        transcription["languages"] = json!(hints.languages);
    }
    if !hints.keywords.is_empty() {
        transcription["keywords"] = json!(hints.keywords);
    }
    if !hints.context.is_empty() {
        transcription["prompt"] = json!(hints.context);
    }
    Ok(json!({"type":"session.update","session":{
        "type":"transcription","audio":{"input":{
            "format":{"type":"audio/pcm","rate":RATE},
            "transcription":transcription,
            "turn_detection":null
        }}
    }}))
}

async fn next(socket: &mut Socket) -> Result<Value, String> {
    loop {
        match socket.next().await {
            Some(Ok(Message::Text(message))) => {
                let event: Value = serde_json::from_str(&message).map_err(|_| INVALID)?;
                match event["type"].as_str().ok_or(INVALID)? {
                    "error" | "conversation.item.input_audio_transcription.failed" => {
                        return Err(api_error(
                            Provider::OpenAI,
                            400,
                            event["error"]["code"].as_str(),
                        ));
                    }
                    _ => return Ok(event),
                }
            }
            Some(Ok(Message::Ping(_) | Message::Pong(_))) => continue,
            _ => return Err(NETWORK.into()),
        }
    }
}

async fn send(socket: &mut Socket, data: Value) -> Result<(), String> {
    timeout(
        CONNECT_TIMEOUT,
        socket.send(Message::text(data.to_string())),
    )
    .await
    .map_err(|_| TIMEOUT)?
    .map_err(|_| NETWORK.into())
}

async fn connect(request: Request, settings: Value) -> Result<Socket, String> {
    let limits = WebSocketConfig::default()
        .max_message_size(Some(MAX_RESPONSE))
        .max_frame_size(Some(MAX_RESPONSE));
    let (mut socket, _) = connect_async_with_config(request, Some(limits), true)
        .await
        .map_err(|e| match e {
            Error::Http(response) => api_error(Provider::OpenAI, response.status().as_u16(), None),
            _ => NETWORK.to_owned(),
        })?;
    let expected = settings["session"]["audio"]["input"]["transcription"]["model"]
        .as_str()
        .ok_or(INVALID)?
        .to_owned();
    send(&mut socket, settings).await?;
    loop {
        let event = next(&mut socket).await?;
        if event["type"] == "session.updated" {
            let model = event["session"]["audio"]["input"]["transcription"]["model"]
                .as_str()
                .ok_or(INVALID)?;
            if !matches_model(model, &expected) {
                return Err(WRONG_MODEL.into());
            }
            return Ok(socket);
        }
    }
}

async fn stream(
    request: Request,
    settings: Value,
    audio: &mut mpsc::UnboundedReceiver<Input>,
    preview: &Mutex<Preview>,
    job: &Cancellation,
) -> Result<String, String> {
    let mut socket = timeout(CONNECT_TIMEOUT, connect(request, settings))
        .await
        .map_err(|_| TIMEOUT)??;
    let mut item = None;
    let mut committed = false;
    let mut completed = None;
    let mut finishing = false;
    loop {
        let event = tokio::select! {
            input = audio.recv(), if !finishing => {
                let message = match input {
                    Some(Input::Audio(bytes)) => json!({
                        "type":"input_audio_buffer.append", "audio": STANDARD.encode(bytes)
                    }),
                    Some(Input::Finish) => {
                        finishing = true;
                        json!({"type":"input_audio_buffer.commit"})
                    }
                    None => return Err(CANCELLED.into()),
                };
                job.check()?;
                send(&mut socket, message).await?;
                continue;
            }
            event = next(&mut socket) => event?,
        };
        let kind = event["type"].as_str().ok_or(INVALID)?;
        if !matches!(
            kind,
            "conversation.item.input_audio_transcription.delta"
                | "conversation.item.input_audio_transcription.completed"
                | "input_audio_buffer.committed"
        ) {
            continue;
        }
        let id = event["item_id"]
            .as_str()
            .filter(|v| !v.is_empty())
            .ok_or(INVALID)?;
        if item.get_or_insert_with(|| id.to_owned()) != id {
            return Err("OpenAI hat die Aufnahme nicht eindeutig zugeordnet.".into());
        }
        match kind {
            "conversation.item.input_audio_transcription.delta" => {
                let delta = event["delta"].as_str().ok_or(INVALID)?;
                let mut state = preview.lock().map_err(|_| NETWORK)?;
                if state.text.len() + delta.len() > MAX_RESPONSE {
                    return Err(INVALID.into());
                }
                state.text.push_str(delta);
            }
            "input_audio_buffer.committed" if finishing => committed = true,
            "conversation.item.input_audio_transcription.completed" if finishing => {
                completed = Some(transcript(event["transcript"].as_str().ok_or(INVALID)?)?);
            }
            _ => return Err(INVALID.into()),
        }
        if committed && let Some(final_text) = completed {
            return Ok(final_text);
        }
    }
}
