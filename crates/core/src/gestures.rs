//! One voice action at a time, regardless of key repeat or interleaved shortcuts.
use serde::Deserialize;

#[derive(Default, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Style {
    #[default]
    Hold,
    Toggle,
    Hybrid,
}

#[derive(Default)]
pub struct Gestures {
    state: State,
    down: std::collections::HashSet<u32>,
}

#[derive(Default)]
enum State {
    #[default]
    Idle,
    Held(u32, Style, u64),
    Waiting(u32, u64),
    HandsFree(u32, u64),
}

#[derive(Deserialize)]
pub struct KeyEvent {
    pub id: u32,
    pub style: Style,
    pub event: String,
    pub ms: u64,
}

impl Gestures {
    pub fn change(&mut self, e: KeyEvent) -> &'static str {
        use State::*;
        let KeyEvent {
            id,
            style,
            event,
            ms,
        } = e;
        let (next, command) = match event.as_str() {
            "reset" => {
                self.down.clear();
                (Idle, "none")
            }
            "down" if self.down.insert(id) => match self.state {
                Idle if style == Style::Toggle => (HandsFree(id, ms), "start"),
                Idle => (Held(id, style, ms), "start"),
                HandsFree(n, _) if n == id => (Idle, "finish"),
                Waiting(n, last) if n == id && ms.saturating_sub(last) <= 310 => {
                    (HandsFree(id, ms), "latched")
                }
                _ => return "none",
            },
            "up" if self.down.remove(&id) => match self.state {
                Held(n, Style::Hybrid, start) if n == id && ms.saturating_sub(start) < 210 => {
                    (Waiting(id, ms), "wait")
                }
                Held(n, _, _) if n == id => (Idle, "finish"),
                _ => return "none",
            },
            // A queued Windows hotkey can arrive after its physical release.
            // Never start or latch from this weaker signal, or end a newer take.
            "released" => match self.state {
                HandsFree(n, since) if n == id && ms > since && !self.down.contains(&id) => {
                    (Idle, "finish")
                }
                _ => return "none",
            },
            "timeout" => match self.state {
                Waiting(n, stamp) if n == id && ms.saturating_sub(stamp) >= 310 => (Idle, "finish"),
                _ => return "none",
            },
            _ => return "none",
        };
        self.state = next;
        command
    }
}
