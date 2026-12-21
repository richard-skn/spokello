//! Keep mono PCM in RAM until a separate transcription decision. A failed
//! section can be retried without resending earlier, successful sections.
use super::{APPROVED, CANCEL, Event, FAILED, HZ, Job, READY, Session};
use crate::{Engine, Result};
use serde_json::{Value, json};
use std::{
    collections::VecDeque,
    sync::{Arc, atomic::Ordering},
    thread,
    time::Duration,
};
use zeroize::{Zeroize, Zeroizing};

const SECOND: usize = HZ * 2;
const SECTION: usize = 180 * SECOND;
const MAX_BYTES: usize = 3600 * SECOND;
const SILENT: &str = "Es wurde keine Sprache erkannt.";
const INVALID: &str = "Wähle ein Modell für die Erkennung nach der Aufnahme.";

pub(super) fn check_privacy(engine: &Engine) -> Result<()> {
    if engine.call("settings", Value::Null)?["privateMode"] != false {
        return Err(tr!("Meetings sind im Privatmodus nicht verfügbar.").into());
    }
    Ok(())
}

pub(super) struct Recording {
    pub(super) system_audio: bool,
    request: Value,
    parts: VecDeque<Zeroizing<Vec<u8>>>,
    offsets: [usize; 2],
    processed_bytes: usize,
    text: String,
}

impl Recording {
    pub(super) fn new(request: Value, system_audio: bool) -> Result<Self> {
        let model = request["model"]
            .as_str()
            .filter(|s| !s.is_empty() && *s != "gpt-live-transcribe")
            .ok_or(INVALID)?;
        let languages = request["languages"].as_array().cloned().unwrap_or_default();
        // Only the chosen speech model and language codes enter the meeting job.
        let request = json!({"model":model, "languages":languages, "mode":"raw",
            "meeting":true, "test":true, "privateMode":true, "skipRewrite":true, "live":false});
        Ok(Self {
            request,
            system_audio,
            offsets: [0; 2],
            parts: VecDeque::new(),
            processed_bytes: 0,
            text: String::new(),
        })
    }

    /// Both sources use the same sample rate. Keep separate cursors so scheduling
    /// and pipe packet boundaries do not shift one channel relative to the other.
    pub(super) fn append(&mut self, track: usize, pcm: &[u8]) -> Result<()> {
        let offset = &mut self.offsets[track];
        let mut data = &pcm[..pcm.len().min(MAX_BYTES - *offset)];
        while !data.is_empty() {
            let at = *offset % SECTION;
            let n = (SECTION - at).min(data.len());
            if *offset / SECTION == self.parts.len() {
                self.parts
                    .push_back(Zeroizing::new(Vec::with_capacity(SECTION + SECOND * 2)));
            }
            let part = &mut self.parts[*offset / SECTION];
            if part.len() == at {
                part.extend_from_slice(&data[..n]);
            } else {
                if part.len() < at + n {
                    part.resize(at + n, 0);
                }
                for (a, b) in part[at..at + n]
                    .as_chunks_mut::<2>()
                    .0
                    .iter_mut()
                    .zip(data[..n].as_chunks::<2>().0)
                {
                    *a = i16::from_le_bytes(*a)
                        .saturating_add(i16::from_le_bytes(*b))
                        .to_le_bytes();
                }
            }
            data = &data[n..];
            *offset += n;
        }
        if self.system_audio && self.offsets[0].abs_diff(self.offsets[1]) > 2 * SECOND {
            return Err(tr!("Mikrofon und Systemton sind nicht mehr synchron.").into());
        }
        Ok(())
    }

    fn join_tail(&mut self) {
        if self.parts.len() > 1
            && self
                .parts
                .back()
                .is_some_and(|tail| tail.len() < SECOND * 2)
        {
            let tail = self.parts.pop_back().expect("tail");
            self.parts
                .back_mut()
                .expect("previous")
                .extend_from_slice(&tail);
        }
    }

    // Called once after approval. Retries use the exact same remaining parts.
    fn prepare_local_parts(&mut self) {
        if !self.request["model"]
            .as_str()
            .is_some_and(|m| m.starts_with("local/"))
        {
            return;
        }
        let parts = self.parts.make_contiguous();
        for index in 1..parts.len() {
            let (before, after) = parts.split_at_mut(index);
            let left = &mut before[index - 1];
            let right = &mut after[0];
            let carry = whisperless_core::meeting_tail_bytes(left, right);
            if carry > 0 {
                let cut = left.len() - carry;
                right.splice(..0, left[cut..].iter().copied());
                left[cut..].zeroize();
                left.truncate(cut);
            }
        }
    }

    pub(super) fn review(mut self, session: &mut Session, engine: &Arc<Engine>) -> Result<Value> {
        self.join_tail();
        let mut prepared = false;
        let mut next = Event::Recorded(Duration::from_secs_f64(
            self.offsets[0] as f64 / SECOND as f64,
        ));
        loop {
            session
                .state
                .try_update(Ordering::SeqCst, Ordering::SeqCst, |phase| {
                    (phase != CANCEL).then_some(READY)
                })
                .map_err(|_| FAILED)?;
            session.emit(next)?;
            while session.state() != APPROVED {
                session.check(false)?;
                thread::sleep(Duration::from_millis(60));
            }
            session.check(true)?;
            check_privacy(engine)?;
            session.emit(Event::Processing)?;
            if !prepared {
                self.prepare_local_parts();
                prepared = true;
            }
            match self.process(session, engine) {
                Ok(()) if self.text.is_empty() => return Err(SILENT.into()),
                Ok(()) => return Ok(json!({"text":self.text})),
                Err(reason) => {
                    session.check(true)?;
                    next = Event::Retry(reason);
                }
            }
        }
    }

    fn process(&mut self, session: &mut Session, engine: &Arc<Engine>) -> Result<()> {
        let mut checked_model = false;
        while let Some(part) = self.parts.front() {
            session.check(false)?;
            if audible(part) {
                if !checked_model {
                    session.check_model(engine, &self.request)?;
                    checked_model = true;
                }
                check_privacy(engine)?;
                let mut job = Job::begin(
                    session,
                    engine.clone(),
                    self.request.clone(),
                    false,
                    #[cfg(windows)]
                    None,
                )?;
                if engine.feed(&job.id, part) != 0 {
                    return Err(tr!("Ein Tonabschnitt war unvollständig.").into());
                }
                let value = job.finish(session)?;
                session.check(true)?;
                let text = value["text"].as_str().ok_or(FAILED)?.trim();
                if !text.is_empty() {
                    let seconds = self.processed_bytes / SECOND;
                    let line = format!("[{:02}:{:02}] {text}", seconds / 60, seconds % 60);
                    if !self.text.is_empty() {
                        self.text.push_str("\n\n");
                    }
                    self.text.push_str(&line);
                    session.emit(Event::Segment(line))?;
                } else if value["noSpeech"] != true {
                    return Err(tr!("Der Abschnitt hat keinen Text geliefert.").into());
                }
            }
            self.processed_bytes += part.len();
            self.parts.pop_front();
        }
        Ok(())
    }
}

// Same floor as the Rust core. Silent parts never leave the device.
fn audible(data: &[u8]) -> bool {
    data.len() >= SECOND / 6
        && data
            .as_chunks::<2>()
            .0
            .chunks(HZ / 50)
            .filter(|chunk| {
                let energy: i64 = chunk
                    .iter()
                    .map(|s| i64::from(i16::from_le_bytes(*s)).pow(2))
                    .sum();
                energy > (chunk.len() * 36 * 36) as i64
            })
            .take(3)
            .count()
            >= 3
}
