//! Direct insertion targets an AT-SPI EditableText object, never a keyboard.
//! Only metadata is queried. Neither the field's text nor a clipboard is read.
use super::{Target, UNCERTAIN, hypr, hyprland};
use crate::{Result, system};
use gtk::{
    gio,
    glib::{
        Variant,
        variant::{FromVariant, ObjectPath, ToVariant},
    },
};
use std::{
    collections::{HashSet, VecDeque},
    fs,
    time::{Duration, Instant},
};

const ACCESSIBLE: &str = "org.a11y.atspi.Accessible";
const TEXT: &str = "org.a11y.atspi.Text";
const EDITABLE: &str = "org.a11y.atspi.EditableText";
const MANUAL: &str = "Kein eindeutiges, bearbeitbares Textfeld. Du kannst das Diktat kopieren.";
const MAX_NODES: usize = 256;

// AT-SPI StateType, represented by GetState as a pair of uint32 words.
const ACTIVE: u64 = 1 << 1;
const DEFUNCT: u64 = 1 << 6;
const EDITABLE_STATE: u64 = 1 << 7;
const FOCUSED: u64 = 1 << 12;
const MULTILINE: u64 = 1 << 17;
const SENSITIVE: u64 = 1 << 24;
const SHOWING: u64 = 1 << 25;
const VISIBLE: u64 = 1 << 30;
const READ_ONLY: u64 = 1 << 43;
const REQUIRED: u64 = EDITABLE_STATE | FOCUSED | SENSITIVE | SHOWING | VISIBLE;
const FRAME: u64 = ACTIVE | SHOWING | VISIBLE;

type Node = (String, ObjectPath);

struct Accessibility {
    bus: gio::DBusConnection,
    deadline: Instant,
}

impl Accessibility {
    fn connect(budget_ms: u64) -> Option<Self> {
        let deadline = Instant::now() + Duration::from_millis(budget_ms);
        let session = gio::bus_get_sync(gio::BusType::Session, gio::Cancellable::NONE).ok()?;
        let (address,) = session
            .call_sync(
                Some("org.a11y.Bus"),
                "/org/a11y/bus",
                "org.a11y.Bus",
                "GetAddress",
                None,
                None,
                gio::DBusCallFlags::NONE,
                130,
                gio::Cancellable::NONE,
            )
            .ok()?
            .get::<(String,)>()?;
        if !address.starts_with("unix:") || address.contains(';') {
            return None;
        }
        let bus = gio::DBusConnection::for_address_sync(
            &address,
            gio::DBusConnectionFlags::AUTHENTICATION_CLIENT
                | gio::DBusConnectionFlags::MESSAGE_BUS_CONNECTION,
            None,
            gio::Cancellable::NONE,
        )
        .ok()?;
        Some(Self { bus, deadline })
    }

    fn read<T: FromVariant>(
        &self,
        node: &Node,
        interface: &str,
        method: &str,
        args: Option<&Variant>,
    ) -> Option<T> {
        let left = self
            .deadline
            .checked_duration_since(Instant::now())?
            .as_millis();
        let reply = self
            .bus
            .call_sync(
                Some(&node.0),
                node.1.as_str(),
                interface,
                method,
                args,
                None,
                gio::DBusCallFlags::NO_AUTO_START,
                left.clamp(1, 130) as i32,
                gio::Cancellable::NONE,
            )
            .ok()?;
        if reply.size() > 128 * 1024 || reply.n_children() != 1 {
            return None;
        }
        reply.child_value(0).get::<T>()
    }

    fn pid(&self, owner: &str) -> Option<u32> {
        if !gio::dbus_is_unique_name(owner) {
            return None;
        }
        let broker = (
            "org.freedesktop.DBus".into(),
            ObjectPath::try_from("/org/freedesktop/DBus").ok()?,
        );
        self.read(
            &broker,
            "org.freedesktop.DBus",
            "GetConnectionUnixProcessID",
            Some(&(owner,).to_variant()),
        )
    }

    fn state(&self, node: &Node) -> Option<u64> {
        let words: Vec<u32> = self.read(node, ACCESSIBLE, "GetState", None)?;
        let [low, high] = words.as_slice() else {
            return None;
        };
        Some(u64::from(*low) | u64::from(*high) << 32)
    }

    fn children(&self, node: &Node) -> Option<Vec<Node>> {
        let nodes: Vec<Node> = self.read(node, ACCESSIBLE, "GetChildren", None)?;
        (nodes.len() <= MAX_NODES).then_some(nodes)
    }

    fn active(&self, wanted: Option<u32>) -> Option<(u32, Node)> {
        let registry = (
            "org.a11y.atspi.Registry".into(),
            ObjectPath::try_from("/org/a11y/atspi/accessible/root").ok()?,
        );
        let mut found = None;
        for app in self.children(&registry)? {
            let pid = self.pid(&app.0)?;
            if wanted.is_some_and(|id| pid != id) {
                continue;
            }
            for window in self.children(&app)? {
                if window.0 != app.0 || self.state(&window)? & (FRAME | DEFUNCT) != FRAME {
                    continue;
                }
                if found.is_some() {
                    return None;
                }
                found = Some((pid, window));
            }
        }
        found
    }

    fn editor(&self, frame: &Node) -> Option<Node> {
        let mut todo = VecDeque::from([frame.clone()]);
        let mut seen = HashSet::new();
        let mut found = None;
        while let Some(node) = todo.pop_front() {
            if !seen.insert(node.1.clone()) {
                continue;
            }
            if seen.len() > MAX_NODES {
                return None;
            }
            let state = self.state(&node)?;
            if state & DEFUNCT != 0 {
                return None;
            }
            if state & FOCUSED != 0 {
                if found.is_some() {
                    return None;
                }
                found = Some(node);
                continue;
            }
            if state & SHOWING == 0 {
                continue;
            }
            for child in self.children(&node)? {
                if child.0 != frame.0 || todo.len() >= MAX_NODES {
                    return None;
                }
                todo.push_back(child);
            }
        }
        found
    }

    fn integer(&self, node: &Node, property: &str) -> Option<i32> {
        self.read::<Variant>(
            node,
            "org.freedesktop.DBus.Properties",
            "Get",
            Some(&(TEXT, property).to_variant()),
        )?
        .get()
    }

    fn caret(&self, node: &Node, text: &str) -> Option<(i32, i32)> {
        let role: u32 = self.read(node, ACCESSIBLE, "GetRole", None)?;
        let state = self.state(node)?;
        if !safe_field(state, role, text) {
            return None;
        }
        let interfaces: Vec<String> = self.read(node, ACCESSIBLE, "GetInterfaces", None)?;
        if !interfaces.iter().any(|s| s == EDITABLE)
            || self.read::<i32>(node, TEXT, "GetNSelections", None)? != 0
        {
            return None;
        }
        let count = self.integer(node, "CharacterCount")?;
        let caret = self.integer(node, "CaretOffset")?;
        (0..=count).contains(&caret).then_some((caret, count))
    }
}

fn safe_field(state: u64, role: u32, text: &str) -> bool {
    // Positive allowlist: text, paragraph, entry. Password (40) and terminal (60) never qualify.
    matches!(role, 61 | 73 | 79)
        && state & (REQUIRED | READ_ONLY | DEFUNCT) == REQUIRED
        && (state & MULTILINE != 0 || !text.contains(['\r', '\n']))
}

fn app_for_window(pid: u32, frame: &Node) -> Option<Target> {
    let exe = fs::read_link(format!("/proc/{pid}/exe")).ok()?;
    Target::new(
        pid,
        format!("{}{}", frame.0, frame.1),
        exe.file_name()?.to_str()?,
    )
}

pub(super) fn active_app() -> Option<Target> {
    let at = Accessibility::connect(160)?;
    let (pid, frame) = at.active(None)?;
    app_for_window(pid, &frame)
}

#[derive(Debug, Eq, PartialEq)]
pub struct Editor {
    pub(crate) target: Target,
    node: Node,
    caret: (i32, i32),
}

fn editor(at: &Accessibility, text: &str) -> Option<(Editor, Node)> {
    let requested = if hyprland() {
        Some(hypr::focus()?)
    } else {
        None
    };
    let (pid, frame) = at.active(requested.as_ref().map(|t| t.pid))?;
    let target = requested.or_else(|| app_for_window(pid, &frame))?;
    if target.profile() == "terminal" {
        return None;
    }
    let node = at.editor(&frame)?;
    let caret = at.caret(&node, text)?;
    Some((
        Editor {
            target,
            node,
            caret,
        },
        frame,
    ))
}

pub fn editor_at_stop() -> Option<Editor> {
    let at = Accessibility::connect(300)?;
    editor(&at, "").map(|(field, _)| field)
}

pub fn insert(
    text: &str,
    session: &str,
    expected: &Editor,
    permitted: impl Fn() -> bool,
) -> Result<()> {
    if text.trim().is_empty()
        || text.len() > 1024 * 1024
        || text.contains('\0')
        || system::active_session().as_deref() != Some(session)
    {
        return Err(MANUAL.into());
    }
    let at = Accessibility::connect(900).ok_or(MANUAL)?;
    let (current, frame) = editor(&at, text).ok_or(MANUAL)?;
    if &current != expected {
        return Err(MANUAL.into());
    }
    let Editor {
        target,
        node,
        caret: (offset, before),
    } = current;
    let pid = target.pid;
    let filter = hyprland().then_some(pid);
    let after = before
        .checked_add(text.chars().count() as i32)
        .ok_or(MANUAL)?;
    if system::active_session().as_deref() != Some(session)
        || at.active(filter).as_ref() != Some(&(pid, frame))
        || (filter.is_some() && hypr::focus().as_ref() != Some(&target))
        || at.caret(&node, text) != Some((offset, before))
        || at
            .state(&node)
            .is_none_or(|s| s & (REQUIRED | DEFUNCT | READ_ONLY) != REQUIRED)
    {
        return Err(MANUAL.into());
    }
    // Position is a Unicode character offset. AT-SPI specifies UTF-8 bytes for length.
    // Never retry a possibly executed method, even if the reply was lost.
    let args = (offset, text, text.len() as i32).to_variant();
    if !permitted() {
        return Err(MANUAL.into());
    }
    if at.read::<bool>(&node, EDITABLE, "InsertText", Some(&args)) != Some(true)
        || at.integer(&node, "CharacterCount") != Some(after)
    {
        return Err(UNCERTAIN.into());
    }
    Ok(())
}
