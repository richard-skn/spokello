use super::*;
use base64::{Engine, engine::general_purpose::STANDARD};
use futures_util::{Sink, SinkExt, Stream, StreamExt};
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
        Error, Message, client::IntoClientRequest, error::ProtocolError,
        handshake::client::Request, protocol::WebSocketConfig,
    },
};

const ENDPOINT: &str = "wss://api.openai.com/v1/realtime?intent=transcription";
const FRAME: usize = RATE / 10;
const LIVE_START: Duration = Duration::from_secs(6);
const SETUP: &str = "Keine Verbindung zu OpenAI. Prüfe dein Netz.";
const SLOW_START: &str = "Der Verbindungsaufbau hat zu lange gedauert.";
const AUDIO: &str = "Die Verbindung ist beim Sprechen abgebrochen.";
const FINAL: &str = "Die Verbindung ist am Ende abgebrochen.";
const DEADLINE: &str = "Der fertige Text kam nicht rechtzeitig an.";
const AMBIGUOUS: &str = "OpenAI hat die Aufnahme nicht eindeutig zugeordnet.";
const SERVER: &str = "OpenAI hat gerade eine Störung. Versuche es später.";
const FAILURES: &[(&str, &str)] = &[
    ("SP-LIVE-01", SETUP),
    ("SP-LIVE-02", AUDIO),
    ("SP-LIVE-03", FINAL),
    ("SP-LIVE-04", DEADLINE),
    ("SP-LIVE-05", AMBIGUOUS),
    ("SP-LIVE-06", SERVER),
    ("SP-LIVE-09", SLOW_START),
];
type Socket = WebSocketStream<MaybeTlsStream<TcpStream>>;

fn finish_budget(samples: usize) -> Duration {
    Duration::from_secs(if samples <= 30 * RATE {
        12
    } else if samples <= 120 * RATE {
        25
    } else {
        45
    })
}

enum Input {
    Audio(Vec<u8>),
    Finish(Vec<u8>),
}

// Base64 contains no JSON escapes. Write directly into the outgoing frame.
fn audio_message(bytes: &[u8]) -> Message {
    let mut frame = String::with_capacity(64 + bytes.len().div_ceil(3) * 4);
    frame.push_str(r#"{"type":"input_audio_buffer.append","audio":""#);
    STANDARD.encode_string(bytes, &mut frame);
    frame.push_str(r#""}"#);
    Message::text(frame)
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
    ready: sync::Receiver<()>,
    audio: mpsc::UnboundedSender<Input>,
    result: sync::Receiver<Result<String, String>>,
    preview: Arc<Mutex<Preview>>,
    pending: Vec<u8>,
    samples: usize,
    signal: bool,
    sealed: Option<std::time::Instant>,
}

impl Live {
    /// Only fixed, locally authored errors can contribute a transport code.
    pub fn failure_code(reason: &str) -> Option<&'static str> {
        FAILURES
            .iter()
            .copied()
            .find_map(|(code, message)| (message == reason).then_some(code))
    }

    /// Recover a user-facing explanation without storing raw provider errors.
    pub fn failure_message(code: &str) -> Option<&'static str> {
        FAILURES
            .iter()
            .copied()
            .find_map(|(id, message)| (id == code).then_some(message))
    }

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
        let mut request = endpoint.into_client_request().map_err(|_| SETUP)?;
        request.headers_mut().insert("Authorization", auth(key)?);
        let settings = session(config)?;
        let preview = Arc::new(Mutex::new(Preview::default()));
        let state = preview.clone();
        // The frame size and eight-minute limit bound this queue to 4,800 audio frames.
        let (audio, mut rx) = mpsc::unbounded_channel();
        let (cancel, cancelled) = oneshot::channel::<()>();
        let (confirmed, ready) = sync::channel();
        let (done, result) = sync::channel();
        std::thread::Builder::new()
            .name("speech-live".into())
            .spawn(move || {
                let response = block_on(job.run(async {
                    tokio::select! {
                        biased;
                        _ = cancelled => Err(CANCELLED.to_owned()),
                        result = stream(request, settings, &mut rx, &state, &job, &confirmed) => result,
                    }
                }));
                // Publish the cause before the receiver closes, even if push races it.
                if let Err(error) = &response {
                    state.lock().unwrap_or_else(|e| e.into_inner()).error = Some(error.clone());
                }
                drop(confirmed);
                let _ = done.send(response);
            })
            .map_err(|_| "Live-Diktat konnte nicht gestartet werden.")?;
        Ok(Self {
            _cancel: cancel,
            ready,
            audio,
            result,
            preview,
            pending: Vec::with_capacity(FRAME * 2),
            samples: 0,
            signal: false,
            sealed: None,
        })
    }

    /// Wait on the startup worker only. The microphone keeps buffering in the core.
    pub fn wait_ready(self) -> Result<Self, String> {
        // The worker owns the deadline. A second timer here could fire just
        // before the worker publishes the actual cause or a valid confirmation.
        self.ready
            .recv()
            .map_err(|_| self.failure().unwrap_or_else(|| SETUP.to_owned()))?;
        Ok(self)
    }

    /// Accepts arbitrary callback sizes. No network calls on this thread.
    pub fn push(&mut self, pcm: &[i16]) -> Result<(), String> {
        if self.sealed.is_some() {
            return Err(FINAL.into());
        }
        if pcm.len() > MAX_SAMPLES - self.samples {
            self.preview.lock().map_err(|_| NETWORK)?.error = Some(TOO_LONG.to_owned());
            return Err(TOO_LONG.into());
        }
        if let Some(error) = self.failure() {
            return Err(error);
        }
        self.samples += pcm.len();
        self.signal |= pcm.iter().any(|&s| s != 0);
        let mut remaining = pcm;
        while !remaining.is_empty() {
            let offset = self.pending.len();
            let count = remaining.len().min(FRAME - offset / 2);
            self.pending.resize(offset + 2 * count, 0);
            for (dest, sample) in self.pending[offset..]
                .as_chunks_mut::<2>()
                .0
                .iter_mut()
                .zip(remaining)
            {
                *dest = sample.to_le_bytes();
            }
            remaining = &remaining[count..];
            if self.pending.len() == FRAME * 2 {
                let frame = std::mem::replace(&mut self.pending, Vec::with_capacity(FRAME * 2));
                self.audio
                    .send(Input::Audio(frame))
                    .map_err(|_| self.failure().unwrap_or_else(|| AUDIO.to_owned()))?;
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

    pub fn is_sealed(&self) -> bool {
        self.sealed.is_some()
    }

    /// The microphone has closed. Queue the tail and exactly one commit so the
    /// provider can work while the app validates the recipient. Never wait here.
    pub fn seal(&mut self) -> Result<(), String> {
        if self.sealed.is_some() {
            return Ok(());
        }
        if let Some(error) = self.failure() {
            return Err(error);
        }
        if !self.signal {
            return Err(EMPTY.into());
        }
        self.sealed = Some(std::time::Instant::now());
        let _ = self
            .audio
            .send(Input::Finish(std::mem::take(&mut self.pending)));
        Ok(())
    }

    /// Only the matching acknowledgement and final transcript can finish a turn.
    pub fn finish(mut self) -> Result<String, String> {
        self.seal()?;
        let elapsed = self.sealed.map_or(Duration::ZERO, |start| start.elapsed());
        self.result
            .recv_timeout(finish_budget(self.samples).saturating_sub(elapsed))
            .map_err(|e| match e {
                sync::RecvTimeoutError::Timeout => DEADLINE,
                sync::RecvTimeoutError::Disconnected => FINAL,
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

fn live_error(error: &Value, job: &Cancellation) -> String {
    job.provider_error(error);
    let code = error["code"].as_str();
    match code {
        Some("audio_unintelligible") => EMPTY.into(),
        Some("server_error" | "internal_server_error" | "service_unavailable") => SERVER.into(),
        None if error["type"] == "server_error" => SERVER.into(),
        _ if language_error(error) => LANGUAGE.into(),
        _ => api_error(Provider::OpenAI, 400, code),
    }
}

async fn next(
    socket: &mut (impl Stream<Item = Result<Message, Error>> + Unpin),
    disconnected: &str,
    job: &Cancellation,
) -> Result<Value, String> {
    loop {
        match socket.next().await {
            Some(Ok(Message::Text(message))) => {
                let event: Value = serde_json::from_str(&message).map_err(|_| AMBIGUOUS)?;
                return match event["type"].as_str().ok_or(AMBIGUOUS)? {
                    "error" => Err(live_error(&event["error"], job)),
                    _ => Ok(event),
                };
            }
            Some(Ok(Message::Ping(_) | Message::Pong(_))) => continue,
            _ => return Err(disconnected.into()),
        }
    }
}

async fn send(
    socket: &mut (impl Sink<Message, Error = Error> + Unpin),
    data: Message,
    disconnected: &str,
) -> Result<(), String> {
    timeout(CONNECT_TIMEOUT, socket.send(data))
        .await
        .map_err(|_| {
            if disconnected == FINAL {
                DEADLINE
            } else {
                disconnected
            }
        })?
        .map_err(|_| disconnected.into())
}

fn transient_upgrade(error: &Error) -> bool {
    use std::io::ErrorKind::*;
    match error {
        Error::Io(e) => matches!(
            e.kind(),
            ConnectionReset
                | ConnectionAborted
                | ConnectionRefused
                | TimedOut
                | BrokenPipe
                | Interrupted
                | UnexpectedEof
        ),
        Error::Protocol(ProtocolError::HandshakeIncomplete) => true,
        Error::Http(response) => {
            matches!(response.status().as_u16(), 408 | 502..=504)
                && !response.headers().contains_key("retry-after")
        }
        _ => false,
    }
}

async fn connect(request: Request, settings: Value, job: &Cancellation) -> Result<Socket, String> {
    let limits = WebSocketConfig::default()
        .max_message_size(Some(MAX_RESPONSE))
        .max_frame_size(Some(MAX_RESPONSE));
    let open = |req| async move {
        job.step("ws.open", None);
        let result = timeout(
            LIVE_START / 2,
            connect_async_with_config(req, Some(limits), true),
        )
        .await;
        match &result {
            Err(_) => job.step("ws.timeout", None),
            Ok(Err(Error::Http(response))) => job.step("http", Some(response.status().as_u16())),
            Ok(Err(Error::Tls(_))) => job.step("ws.tls_error", None),
            Ok(Err(Error::Io(_))) => job.step("ws.io_error", None),
            Ok(Err(_)) => job.step("ws.protocol_error", None),
            Ok(Ok(_)) => job.step("ws.opened", None),
        }
        result
    };
    let uri = request.uri().clone();
    let auth = request.headers().get("Authorization").ok_or(SETUP)?.clone();
    let mut result = open(request).await;
    // Retry only the HTTP upgrade, with a fresh handshake key. No session
    // settings, audio or commit have been sent at this point.
    if result.is_err() || matches!(&result, Ok(Err(e)) if transient_upgrade(e)) {
        job.step("ws.retry", None);
        tokio::time::sleep(Duration::from_millis(180)).await;
        let mut retry = uri.into_client_request().map_err(|_| SETUP)?;
        retry.headers_mut().insert("Authorization", auth);
        result = open(retry).await;
    }
    let (mut socket, _) = result.map_err(|_| SLOW_START)?.map_err(|e| match e {
        Error::Http(response) => match response.status().as_u16() {
            408 | 504 => SETUP.to_owned(),
            500..=599 => SERVER.to_owned(),
            status => {
                let body = response
                    .body()
                    .as_deref()
                    .filter(|bytes| bytes.len() <= MAX_RESPONSE)
                    .and_then(|bytes| serde_json::from_slice::<Value>(bytes).ok());
                if let Some(data) = &body {
                    job.provider_error(&data["error"]);
                }
                api_error(
                    Provider::OpenAI,
                    status,
                    body.as_ref().and_then(|v| v["error"]["code"].as_str()),
                )
            }
        },
        _ => SETUP.to_owned(),
    })?;
    let expected = settings["session"]["audio"]["input"]["transcription"]["model"]
        .as_str()
        .ok_or(AMBIGUOUS)?
        .to_owned();
    send(&mut socket, Message::text(settings.to_string()), SETUP).await?;
    job.step("session.wait", None);
    loop {
        let event = next(&mut socket, SETUP, job).await?;
        if event["type"] == "session.updated" {
            let session = &event["session"];
            let input = &session["audio"]["input"];
            let model = input["transcription"]["model"].as_str().ok_or(AMBIGUOUS)?;
            if !matches_model(model, &expected) {
                return Err(WRONG_MODEL.into());
            }
            if session.get("type").is_some_and(|v| v != "transcription")
                || !input["turn_detection"].is_null()
                || input["format"]
                    .get("type")
                    .is_some_and(|v| v != "audio/pcm")
                || input["format"].get("rate").is_some_and(|v| v != RATE)
            {
                return Err(AMBIGUOUS.into());
            }
            job.step("session.ready", None);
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
    confirmed: &sync::Sender<()>,
) -> Result<String, String> {
    let socket = timeout(LIVE_START, connect(request, settings, job))
        .await
        .map_err(|_| {
            job.step("start.timeout", None);
            SLOW_START
        })??;
    let _ = confirmed.send(());
    // A provider can stop reading audio but still return a useful error.
    // Keep polling the reader while a write waits for buffer space. Pin one
    // writer for the whole turn: receiving a preview must never cancel and
    // replay a partially flushed frame.
    let (mut writer, mut reader) = socket.split();
    let upload = async {
        while let Some(input) = audio.recv().await {
            job.check()?;
            match input {
                Input::Audio(bytes) => {
                    send(&mut writer, audio_message(&bytes), AUDIO).await?;
                }
                Input::Finish(tail) => {
                    // Flush the partial frame and the commit together, in wire order.
                    if !tail.is_empty() {
                        timeout(CONNECT_TIMEOUT, writer.feed(audio_message(&tail)))
                            .await
                            .map_err(|_| DEADLINE)?
                            .map_err(|_| AUDIO)?;
                    }
                    job.step("commit", None);
                    return send(
                        &mut writer,
                        Message::text(r#"{"type":"input_audio_buffer.commit"}"#),
                        FINAL,
                    )
                    .await;
                }
            }
        }
        Err(CANCELLED.into())
    };
    tokio::pin!(upload);
    let mut preview_id = None;
    let mut committed: Option<String> = None;
    let mut completed: Option<(String, Result<String, String>)> = None;
    let mut finishing = false;
    loop {
        let disconnected = if finishing { FINAL } else { AUDIO };
        let event = tokio::select! {
            // Observe a flushed commit before handling its acknowledgement.
            biased;
            result = &mut upload, if !finishing => {
                result?;
                finishing = true;
                continue;
            }
            event = next(&mut reader, disconnected, job) => event?,
        };
        let kind = event["type"].as_str().ok_or(AMBIGUOUS)?;
        if !matches!(
            kind,
            "conversation.item.input_audio_transcription.delta"
                | "conversation.item.input_audio_transcription.completed"
                | "conversation.item.input_audio_transcription.failed"
                | "input_audio_buffer.committed"
        ) {
            continue;
        }
        let id = event["item_id"]
            .as_str()
            .filter(|v| !v.trim().is_empty() && !v.chars().any(char::is_control));
        if kind == "conversation.item.input_audio_transcription.delta" {
            // The API allows a delta with no text. A provisional item never
            // selects the final result or invalidates an unrelated commit.
            let (Some(id), Some(delta)) = (id, event["delta"].as_str()) else {
                continue;
            };
            if delta.is_empty()
                || event.get("content_index").is_some_and(|v| v != 0)
                || committed.as_deref().is_some_and(|ack| ack != id)
                || preview_id.get_or_insert_with(|| id.to_owned()) != id
            {
                continue;
            }
            let mut state = preview.lock().map_err(|_| AUDIO)?;
            if state.text.len() + delta.len() <= MAX_RESPONSE {
                state.text.push_str(delta);
            }
            continue;
        }
        let id = id.ok_or(AMBIGUOUS)?;
        if !finishing || event.get("content_index").is_some_and(|v| v != 0) {
            return Err(AMBIGUOUS.into());
        }
        if kind == "input_audio_buffer.committed" {
            if committed.is_some() {
                return Err(AMBIGUOUS.into());
            }
            committed = Some(id.to_owned());
        } else {
            if completed.is_some() {
                return Err(AMBIGUOUS.into());
            }
            let result = if kind == "conversation.item.input_audio_transcription.failed" {
                Err(live_error(&event["error"], job))
            } else {
                transcript(event["transcript"].as_str().ok_or(AMBIGUOUS)?).map_err(|e| {
                    if e == INVALID {
                        AMBIGUOUS.to_owned()
                    } else {
                        e
                    }
                })
            };
            completed = Some((id.to_owned(), result));
        }
        // A single manual turn requires one acknowledgement and one result.
        // They may arrive in either order, but must name the same item.
        if let Some(ack) = &committed
            && let Some((id, result)) = completed.take()
        {
            if *ack != id {
                return Err(AMBIGUOUS.into());
            }
            job.step("final", None);
            return result;
        }
    }
}
