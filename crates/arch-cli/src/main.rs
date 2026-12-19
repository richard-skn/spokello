//! One foreground invocation owns a dictation. The compositor starts the release command separately.
mod control;
mod record;
mod storage;
mod system;
mod terminal;

use control::Runtime;
use serde_json::Value;
use std::{env, path::PathBuf, process::ExitCode, sync::Arc};
use whisperless_core::{BATCH_MODELS as FILE_MODELS, Engine, LOCAL_MODELS, TEXT_MODELS};

type Result<T> = std::result::Result<T, String>;
const LIVE_MODEL: &str = "gpt-live-transcribe";
const LANGUAGES: &[&str] = &[
    "de", "en", "es", "fr", "it", "nl", "pl", "pt", "tr", "ar", "zh", "ja", "ru", "uk", "sv", "el",
    "da", "ko", "hi", "cs", "fi",
];
const HELP: &str = "Whisperless für Linux mit PipeWire und Wayland
  whisperless models | models download MODELL | models remove MODELL
  whisperless key set [MODELL] | key test [MODELL] | key remove [--model MODELL]
  whisperless mic test [--input NODE]
  whisperless status [--model MODELL] | stats | notes | cancel
  whisperless dictate [MODUS] (--copy | --note) [OPTIONEN]
  whisperless press [MODUS] (--copy | --note) [OPTIONEN]
  whisperless release [MODUS]
  whisperless toggle [MODUS] (--copy | --note) [OPTIONEN]

Ohne MODUS gilt standard. Weitere Modi sind raw, corrected und prompt.
raw behält den Wortlaut. Maximal acht Minuten pro Diktat.
dictate im Vordergrundterminal. Enter auf leerer Zeile verarbeitet, Strg+C bricht ab.
press läuft bis release, toggle bis zum zweiten Aufruf. Zum Abbrechen cancel.
mic test prüft nur den lokalen Pegel, ohne Speicherung und ohne Cloud.
key und status gelten ohne Modell für OpenAI. Alle Modelle eines Anbieters teilen einen Schlüssel.
Der gewählte Anbieter erhält Audio nach Aufnahmeende. --live sendet während der Aufnahme an OpenAI.
Lokale Modelle (local/...) verarbeiten das Diktat mit whisper-cli ohne API oder --text-model.
Bei OpenAI ist die Textbearbeitung außer für raw voreingestellt.
Bei anderen Anbietern bleibt die Textgliederung lokal, außer du wählst zusätzlich --text-model.
--copy ersetzt die Zwischenablage. --note speichert dauerhaft eine lokale Notiz.

Optionen nur für diesen Start
  --input NODE           PipeWire-Quelle
  --private              Ohne Statistik. Anbieter und Ziel bleiben aktiv.
  --languages de,en      Kommagetrennte Kürzel oder auto. Standard de,en.
  --model MODELL         Dateimodell, alternativ --live
  --text-model MODELL    Text für Korrektur zusätzlich an OpenAI senden (außer raw)";

#[derive(Debug, PartialEq)]
enum Action {
    Start(Request),
    Meter(Option<String>),
    Models,
    Download(&'static str),
    RemoveLocal(&'static str),
    Release(String),
    Cancel,
    Status(&'static str),
    Stats,
    Notes,
    Set(&'static str),
    Check(&'static str),
    Remove(&'static str),
    Help,
    Version,
}

#[derive(Debug, PartialEq)]
enum Trigger {
    Press,
    Toggle,
    Terminal,
}

#[derive(Debug, PartialEq)]
struct Request {
    mode: String,
    trigger: Trigger,
    note: bool,
    input: Option<String>,
    private: bool,
    languages: Vec<&'static str>,
    model: &'static str,
    text_model: &'static str,
}

impl Request {
    fn live(&self) -> bool {
        self.model == LIVE_MODEL
    }
}

fn preset(value: &str, choices: &[&'static str]) -> Option<&'static str> {
    choices.iter().copied().find(|&id| id == value)
}

// Only return a catalog literal. Never use an arbitrary command argument as a model or echo it.
fn key_model(value: &str) -> Result<&'static str> {
    preset(value, FILE_MODELS)
        .or_else(|| preset(value, TEXT_MODELS))
        .or((value == LIVE_MODEL).then_some(LIVE_MODEL))
        .ok_or_else(|| "Bitte ein Modell aus whisperless --help wählen.".into())
}

fn local_model(id: &str) -> Result<&'static str> {
    LOCAL_MODELS
        .iter()
        .find(|m| m.id == id)
        .map(|m| m.id)
        .ok_or_else(|| "Wähle ein lokales Modell aus whisperless models.".into())
}

fn valid_mode(mode: &str) -> bool {
    matches!(mode, "standard" | "raw" | "corrected" | "prompt")
}

fn languages(value: &str) -> Result<Vec<&'static str>> {
    let mut codes = Vec::new();
    if value == "auto" {
        return Ok(codes);
    }
    for code in value.split(',') {
        let code = preset(code, LANGUAGES)
            .ok_or("Wähle auto oder Sprachkürzel wie de,en aus whisperless --help.")?;
        if codes.contains(&code) {
            return Err("Bitte jedes Sprachkürzel nur einmal angeben.".into());
        }
        codes.push(code);
    }
    Ok(codes)
}

fn input_node(node: &str) -> Result<String> {
    if node.is_empty()
        || node == "0"
        || node.len() > 255
        || node.starts_with('-')
        || !node
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"._:-".contains(&b))
    {
        return Err("Bitte gib die PipeWire-Seriennummer oder den Knotennamen an.".into());
    }
    Ok(node.to_owned())
}

fn parse(args: &[&str]) -> Result<Action> {
    let invalid = "Ungültiger Aufruf. Hilfe mit whisperless --help.";
    Ok(match args {
        [] | ["--help" | "-h" | "help"] => Action::Help,
        ["--version"] => Action::Version,
        ["models"] => Action::Models,
        ["models", "download", id] => Action::Download(local_model(id)?),
        ["models", "remove", id] => Action::RemoveLocal(local_model(id)?),
        ["key", command @ ("set" | "test"), ids @ ..] => {
            let model = match ids {
                [] => FILE_MODELS[0],
                [id] => key_model(id)?,
                _ => return Err(invalid.into()),
            };
            if *command == "set" {
                Action::Set(model)
            } else {
                Action::Check(model)
            }
        }
        ["key", "remove"] => Action::Remove(FILE_MODELS[0]),
        ["key", "remove", "--model", model] => Action::Remove(key_model(model)?),
        ["mic", "test"] => Action::Meter(None),
        ["mic", "test", "--input", node] => Action::Meter(Some(input_node(node)?)),
        ["status"] => Action::Status(FILE_MODELS[0]),
        ["status", "--model", model] => Action::Status(key_model(model)?),
        ["stats"] => Action::Stats,
        ["notes"] => Action::Notes,
        ["cancel"] => Action::Cancel,
        ["release"] => Action::Release("standard".into()),
        ["release", mode] if valid_mode(mode) => Action::Release((*mode).into()),
        [command @ ("press" | "toggle" | "dictate"), args @ ..] => {
            let (mode, flags) = match args {
                [mode, flags @ ..] if valid_mode(mode) => (*mode, flags),
                _ => ("standard", args),
            };
            let mut target = None;
            let mut private = false;
            let mut model = None;
            let mut text_model = None;
            let mut codes = None;
            let mut input = None;
            let mut flags = flags.iter().copied();
            while let Some(flag) = flags.next() {
                match flag {
                    "--copy" | "--note" if target.is_none() => target = Some(flag == "--note"),
                    "--private" if !private => private = true,
                    "--live" if model.is_none() => model = Some(LIVE_MODEL),
                    "--model" if model.is_none() => {
                        let id = flags.next().ok_or(invalid)?;
                        model = Some(
                            preset(id, FILE_MODELS)
                                .or_else(|| local_model(id).ok())
                                .ok_or("Bitte ein Dateimodell aus whisperless --help wählen.")?,
                        );
                    }
                    "--live" | "--model" => {
                        return Err("Bitte nur ein Dateimodell oder --live wählen.".into());
                    }
                    "--text-model" if text_model.is_none() && mode != "raw" => {
                        text_model = Some(
                            preset(flags.next().ok_or(invalid)?, TEXT_MODELS)
                                .ok_or("Bitte ein Textmodell aus whisperless --help wählen.")?,
                        );
                    }
                    "--languages" if codes.is_none() => {
                        codes = Some(languages(flags.next().ok_or(invalid)?)?);
                    }
                    "--input" if input.is_none() => {
                        input = Some(input_node(flags.next().ok_or(invalid)?)?);
                    }
                    _ => return Err(invalid.into()),
                }
            }
            let model = model.unwrap_or(FILE_MODELS[0]);
            if model.starts_with("local/") && text_model.is_some() {
                return Err("Lokale Modelle verwenden keine Cloud-Textbearbeitung.".into());
            }
            Action::Start(Request {
                mode: mode.into(),
                trigger: match *command {
                    "dictate" => Trigger::Terminal,
                    "toggle" => Trigger::Toggle,
                    _ => Trigger::Press,
                },
                private,
                languages: codes.unwrap_or_else(|| vec!["de", "en"]),
                model,
                text_model: text_model.unwrap_or(if mode == "raw" || model.contains('/') {
                    ""
                } else {
                    TEXT_MODELS[0]
                }),
                input,
                note: target.ok_or("Wähle genau ein Ziel mit --copy oder --note.")?,
            })
        }
        _ => return Err(invalid.into()),
    })
}

fn data_path() -> Result<PathBuf> {
    let absolute = |key| {
        env::var_os(key)
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
    };
    let root = absolute("XDG_DATA_HOME")
        .or_else(|| absolute("HOME").map(|home| home.join(".local/share")))
        .ok_or("Kein privater Datenspeicher verfügbar.")?;
    Ok(root.join("whisperless/library.sqlite3"))
}

fn engine() -> Result<Engine> {
    storage::open(&data_path()?)
}

fn stats(value: &Value) -> String {
    let number = |field: &str| value[field].as_u64().unwrap_or(0);
    format!(
        "{} Wörter · {} Diktate · ca. {} s gespart",
        number("words"),
        number("dictations"),
        number("savedSeconds")
    )
}

fn download(id: &'static str) -> Result<()> {
    let _guard = Runtime::open()?.exclusive()?;
    system::watch_signals(true)?;
    let engine = engine()?;
    let args = serde_json::json!({"model":id});
    println!("Lade {id} von Hugging Face. Strg+C bricht ab.");
    std::thread::scope(|scope| {
        let task = scope.spawn(|| engine.call("localDownload", args.clone()));
        while !task.is_finished() {
            if system::interrupted() {
                let _ = engine.call("cancelDownload", args.clone());
            }
            std::thread::sleep(std::time::Duration::from_millis(150));
        }
        task.join().map_err(|_| "Download nicht abgeschlossen.")?
    })?;
    println!("{id} ist installiert und geprüft.");
    Ok(())
}

fn run(action: Action) -> Result<()> {
    if action == Action::Help {
        println!("{HELP}");
        println!(
            "Datei (erstes Modell ist Standard)  {}",
            FILE_MODELS.join(", ")
        );
        println!(
            "Lokal  {}",
            LOCAL_MODELS
                .iter()
                .map(|m| m.id)
                .collect::<Vec<_>>()
                .join(", ")
        );
        println!("Live  {LIVE_MODEL}");
        println!(
            "Text (erstes Modell ist Standard)   {}",
            TEXT_MODELS.join(", ")
        );
        println!("Sprachkürzel  {}", LANGUAGES.join(", "));
        return Ok(());
    }
    if action == Action::Version {
        println!("Whisperless {}", env!("CARGO_PKG_VERSION"));
        return Ok(());
    }
    if !cfg!(target_os = "linux") {
        return Err(
            "Dieser Client ist für Linux. Auf dem Mac bitte Whisperless.app öffnen.".into(),
        );
    }
    match action {
        Action::Models => {
            let data = engine()?.call("localModels", Value::Null)?;
            println!(
                "Lokale Spracherkennung · whisper-cli {}",
                if data["runtime"] == true {
                    "verfügbar"
                } else {
                    "fehlt"
                }
            );
            for model in LOCAL_MODELS {
                let found = data["models"]
                    .as_array()
                    .and_then(|all| all.iter().find(|row| row["id"] == model.id));
                let state = match found {
                    Some(row) if row["installed"] == true && row["sizeOK"] == false => {
                        "unvollständig"
                    }
                    Some(row) if row["installed"] == true => "vorhanden",
                    _ => "verfügbar",
                };
                println!(
                    "{:14} {:4} MB  {} · {}",
                    model.id,
                    model.bytes.div_ceil(1_000_000),
                    model.name,
                    state
                );
            }
        }
        Action::Download(id) => download(id)?,
        Action::RemoveLocal(id) => {
            let _guard = Runtime::open()?.exclusive()?;
            engine()?.call("removeLocalModel", serde_json::json!({"model":id}))?;
            println!("Lokales Modell {id} entfernt.");
        }
        Action::Meter(input) => {
            let mut tty = terminal::meter_tty()?;
            system::watch_signals(true)?;
            let control = Runtime::open()?.meter()?;
            record::meter(input.as_deref(), &control, &mut tty)?;
        }
        Action::Start(request) => {
            system::watch_signals(true)?;
            let tty = (request.trigger == Trigger::Terminal)
                .then(terminal::dictation_tty)
                .transpose()?;
            let runtime = Runtime::open()?;
            let Some(mut control) = runtime.start(&request)? else {
                return Ok(());
            };
            if !request.note {
                system::require_copy()?;
            }
            record::dictate(Arc::new(engine()?), &request, &mut control, tty)?;
        }
        Action::Release(mode) => Runtime::open()?.send(&format!("release {mode}"))?,
        Action::Cancel => Runtime::open()?.send("cancel")?,
        Action::Set(model) => {
            let _guard = Runtime::open()?.exclusive()?;
            let token = terminal::key(model)?;
            whisperless_core::validate_and_save_key(&token, model)?;
            println!("Schlüssel für {model} im Secret Service hinterlegt.");
            println!("{}", check_summary(model));
        }
        Action::Check(model) => {
            let _guard = Runtime::open()?.exclusive()?;
            whisperless_core::check_saved_key(model)?;
            println!("{model} · {}", check_summary(model));
        }
        Action::Remove(model) => {
            let _guard = Runtime::open()?.exclusive()?;
            whisperless_core::remove_model_key(model)?;
            println!("Gemeinsamen Anbieterschlüssel für {model} aus dem Secret Service entfernt.");
        }
        Action::Status(model) => {
            println!("{}", Runtime::open()?.activity()?);
            let key = whisperless_core::has_model_key(model)?;
            println!(
                "Schlüssel für {model} {}",
                if key {
                    "verfügbar"
                } else {
                    "fehlt oder ist gesperrt"
                }
            );
        }
        Action::Notes => terminal::notes(&engine()?)?,
        Action::Stats => {
            let value = engine()?.call("stats", Value::Null)?;
            println!(
                "Heute    {}\nGesamt   {}",
                stats(&value["today"]),
                stats(&value)
            );
        }
        Action::Help | Action::Version => unreachable!(),
    }
    Ok(())
}

fn check_summary(model: &str) -> &'static str {
    match model.split_once('/') {
        Some(("elevenlabs", _)) => {
            "Modellliste abgerufen. Erst ein kostenpflichtiges Diktat prüft die Gültigkeit des Schlüssels für Scribe."
        }
        Some(("deepgram" | "xai", _)) => {
            "Schlüsselstatus geprüft. Die Spracherkennung wurde nicht getestet."
        }
        _ => "Modell sichtbar. Die Verarbeitung wurde nicht getestet.",
    }
}

fn main() -> ExitCode {
    let args: Vec<_> = env::args_os().skip(1).collect();
    let args: Vec<_> = args.iter().map(|s| s.to_str().unwrap_or("")).collect();
    match parse(&args).and_then(run) {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            terminal::status(&format!("Whisperless: {error}"));
            if cfg!(target_os = "linux") {
                match args.first().copied() {
                    Some("press" | "toggle") if error == record::SESSION => {
                        system::notify(record::SESSION)
                    }
                    Some("press" | "toggle") if error == system::NO_DISPLAY => {
                        system::notify(system::NO_DISPLAY)
                    }
                    Some("press" | "toggle") if error == system::NO_COPY => {
                        system::notify(system::NO_COPY)
                    }
                    Some("press" | "toggle") => {
                        system::notify("Diktat fehlgeschlagen. Prüfe Mikrofon und Anbieterzugang.")
                    }
                    Some("cancel") if error == control::CANCEL_GUARD => {
                        system::notify(control::CANCEL_GUARD)
                    }
                    Some("cancel" | "release") => {
                        system::notify("Stopp nicht bestätigt. Prüfe, ob die Aufnahme noch läuft.")
                    }
                    _ => {}
                }
            }
            ExitCode::FAILURE
        }
    }
}
