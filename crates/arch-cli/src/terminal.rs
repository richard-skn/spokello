//! Read and display confidential information on the controlling terminal only.
use crate::{Engine, Result, control::Event, system};
use serde_json::json;
use std::{
    fs::{File, OpenOptions},
    io::{self, IsTerminal, Read, Write},
    os::fd::AsRawFd,
};
use zeroize::Zeroizing;

pub const TTY: &str = "Bitte öffne für diese Aktion ein eigenes Terminal im Vordergrund.";

fn open() -> Result<File> {
    let file = OpenOptions::new()
        .read(true)
        .write(true)
        .open("/dev/tty")
        .map_err(|_| TTY)?;
    foreground(&file)?;
    Ok(file)
}

fn foreground(file: &File) -> Result<()> {
    // SAFETY: the descriptor is open and belongs to this process.
    if unsafe { libc::tcgetpgrp(file.as_raw_fd()) != libc::getpgrp() } {
        return Err(TTY.into());
    }
    Ok(())
}

pub fn status(message: &str) {
    // A stopped or disconnected console must not block cleanup.
    if !io::stderr().is_terminal() {
        let _ = writeln!(io::stderr(), "{message}");
    } else if let Ok(mut tty) = open()
        && system::nonblocking(&tty).is_ok()
    {
        let _ = writeln!(tty, "{message}");
    }
}

pub fn meter_tty() -> Result<File> {
    if !io::stdin().is_terminal() || !io::stdout().is_terminal() {
        return Err(TTY.into());
    }
    let tty = open()?;
    // A paused terminal must not keep the microphone alive.
    system::nonblocking(&tty).map_err(|_| TTY)?;
    Ok(tty)
}

pub fn dictation_tty() -> Result<File> {
    if !io::stderr().is_terminal() {
        return Err(TTY.into());
    }
    let tty = meter_tty()?;
    let mut attrs = std::mem::MaybeUninit::uninit();
    let needed = libc::ICANON | libc::ISIG;
    // SAFETY: tcgetattr initializes attrs on success. Leave the shell's line editing intact.
    if unsafe {
        libc::tcgetattr(tty.as_raw_fd(), attrs.as_mut_ptr()) != 0
            || attrs.assume_init().c_lflag & needed != needed
    } {
        return Err(TTY.into());
    }
    system::watch_terminal()?;
    Ok(tty)
}

pub fn dictation_event(tty: &mut File) -> Result<Event> {
    foreground(tty)?;
    // Consume one canonical line only. Never log or reuse input as dictation text.
    let mut line = Zeroizing::new([0u8; 4096]);
    match tty.read(&mut *line) {
        Err(e) if e.kind() == io::ErrorKind::WouldBlock => Ok(Event::Continue),
        Ok(1) if line[0] == b'\n' => Ok(Event::Finish),
        Ok(0) => Err("Diktat abgebrochen. Die Terminaleingabe wurde beendet.".into()),
        Err(_) => Err(TTY.into()),
        _ => Err("Diktat abgebrochen. Bestätige nur mit Enter auf leerer Zeile.".into()),
    }
}

struct Hidden(File, libc::termios);
impl Drop for Hidden {
    fn drop(&mut self) {
        // SAFETY: restore the terminal attributes saved for this same open descriptor.
        unsafe {
            libc::tcsetattr(self.0.as_raw_fd(), libc::TCSAFLUSH, &self.1);
        }
        let _ = writeln!(self.0);
    }
}

pub fn key(model: &str) -> Result<Zeroizing<String>> {
    let tty = open()?;
    system::watch_signals(true)?;
    let key = read_key(tty, model);
    system::watch_signals(false)?;
    key
}

pub fn read_key(tty: File, model: &str) -> Result<Zeroizing<String>> {
    let fd = tty.as_raw_fd();
    let mut settings = std::mem::MaybeUninit::uninit();
    // SAFETY: tcgetattr initializes settings on success.
    if unsafe { libc::tcgetattr(fd, settings.as_mut_ptr()) } != 0 {
        return Err(TTY.into());
    }
    // SAFETY: the call above succeeded.
    let mut settings = unsafe { settings.assume_init() };
    let mut restore = Hidden(tty, settings);
    settings.c_lflag &= !(libc::ECHO | libc::ECHONL | libc::ICANON | libc::ISIG);
    settings.c_cc[libc::VMIN] = 0;
    settings.c_cc[libc::VTIME] = 1;
    // SAFETY: settings is valid and the descriptor remains owned by the guard.
    if unsafe { libc::tcsetattr(fd, libc::TCSAFLUSH, &settings) } != 0 {
        return Err(TTY.into());
    }
    if model.starts_with("elevenlabs/") {
        writeln!(restore.0, "Vor dem Speichern ruft Whisperless nur die ElevenLabs-Modellliste ab. Erst ein kostenpflichtiges Diktat prüft die Gültigkeit des Schlüssels für Scribe. Mit Escape abbrechen.")
            .map_err(|_| TTY)?;
    }
    write!(
        restore.0,
        "API-Schlüssel für {model} (unsichtbar, Eingabetaste zum Prüfen und Speichern): "
    )
    .map_err(|_| TTY)?;
    let mut value = Zeroizing::new(String::with_capacity(512));
    let mut byte = Zeroizing::new([0u8; 1]);
    while !system::interrupted() {
        if restore.0.read(&mut *byte).map_err(|_| TTY)? == 0 {
            continue;
        }
        match byte[0] {
            b'\r' | b'\n' => return Ok(value),
            3 | 4 | 26 | 27 => break,
            8 | 127 => {
                value.pop();
            }
            c if c.is_ascii_graphic() && value.len() < 512 => value.push(char::from(c)),
            _ => return Err("Ungültiger oder zu langer Schlüssel.".into()),
        }
    }
    Err("Eingabe abgebrochen.".into())
}

pub fn printable(text: &str) -> String {
    text.chars()
        .map(|c| match c {
            '\n' => c,
            '\u{061c}'
            | '\u{200e}'
            | '\u{200f}'
            | '\u{202a}'..='\u{202e}'
            | '\u{2066}'..='\u{2069}' => ' ',
            _ if c.is_control() => ' ',
            _ => c,
        })
        .collect()
}

pub fn notes(engine: &Engine) -> Result<()> {
    let mut tty = open()?;
    let mut offset = 0;
    loop {
        let question = if offset == 0 {
            "Lokale Notizen im Terminal anzeigen?"
        } else {
            "Weitere Notizen anzeigen?"
        };
        write!(tty, "{question} [j/N] ").map_err(|_| TTY)?;
        let mut answer = [0u8; 8];
        let n = tty.read(&mut answer).map_err(|_| TTY)?;
        if !matches!(&answer[..n], b"j\n" | b"J\n" | b"ja\n") {
            return Ok(());
        }
        let page = engine.call("notes", json!({"limit": 6, "offset":offset}))?;
        let rows = page.as_array().ok_or("Notizen nicht verfügbar.")?;
        if rows.is_empty() {
            writeln!(tty, "Keine Notizen vorhanden.").map_err(|_| TTY)?;
        }
        for row in rows.iter().take(5) {
            offset += 1;
            let text = printable(row["text"].as_str().unwrap_or_default());
            writeln!(tty, "\n── Notiz {offset} ──\n{text}\n").map_err(|_| TTY)?;
        }
        if rows.len() <= 5 {
            return Ok(());
        }
    }
}
