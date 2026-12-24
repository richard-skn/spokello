//! org.freedesktop.portal.GlobalShortcuts for desktops with an XDG backend.
//! GDBus delivers these subscriptions on GTK's main context. Only the registration
//! worker waits for the user's answer, never the application event loop.
use super::Binding;
use crate::Result;
use gtk::{
    gio,
    glib::{
        self, Variant,
        variant::{ObjectPath, ToVariant},
    },
};
use std::{
    collections::HashMap,
    sync::{
        Arc, Mutex,
        atomic::{AtomicBool, Ordering},
        mpsc,
    },
    time::Duration,
};

const PORTAL: &str = "org.freedesktop.portal.Desktop";
const OBJECT: &str = "/org/freedesktop/portal/desktop";
const GLOBAL: &str = "org.freedesktop.portal.GlobalShortcuts";
const REQUEST: &str = "org.freedesktop.portal.Request";
const SESSION: &str = "org.freedesktop.portal.Session";
const UNAVAILABLE: &str =
    "Dieser Desktop stellt keine globalen Kürzel bereit. Du kannst in der App diktieren.";
const REJECTED: &str = "Der Desktop hat die Tastenkürzel nicht vollständig bestätigt.";

type Properties = HashMap<String, Variant>;
fn token() -> String {
    format!("sp_{}", glib::uuid_string_random().replace('-', "_"))
}

fn close(bus: &gio::DBusConnection, path: &str, interface: &str) {
    let _ = bus.call_sync(
        Some(PORTAL),
        path,
        interface,
        "Close",
        None,
        None,
        gio::DBusCallFlags::NO_AUTO_START,
        500,
        gio::Cancellable::NONE,
    );
}

struct Session {
    bus: gio::DBusConnection,
    path: ObjectPath,
    live: Arc<AtomicBool>,
    signals: Vec<gio::SignalSubscription>,
}

impl Drop for Session {
    fn drop(&mut self) {
        self.live.store(false, Ordering::Release);
        self.signals.clear();
        close(&self.bus, self.path.as_str(), SESSION);
    }
}

fn request(
    bus: &gio::DBusConnection,
    sender: &str,
    method: &str,
    params: impl FnOnce(Properties) -> Variant,
) -> Result<Properties> {
    let token = token();
    let path = format!("{OBJECT}/request/{sender}/{token}");
    let args = params(HashMap::from([("handle_token".into(), token.to_variant())]));
    let (tx, rx) = mpsc::sync_channel(1);
    let _subscription = bus.subscribe_to_signal(
        Some(PORTAL),
        Some(REQUEST),
        Some("Response"),
        Some(&path),
        None,
        gio::DBusSignalFlags::NONE,
        move |event| {
            let _ = tx.try_send(event.parameters.get::<(u32, Properties)>());
        },
    );
    let reply = bus
        .call_sync(
            Some(PORTAL),
            OBJECT,
            GLOBAL,
            method,
            Some(&args),
            None,
            gio::DBusCallFlags::NONE,
            3000,
            gio::Cancellable::NONE,
        )
        .map_err(|_| UNAVAILABLE)?;
    if !reply
        .get::<(ObjectPath,)>()
        .is_some_and(|(p,)| p.as_str() == path)
    {
        return Err(UNAVAILABLE.into());
    }
    match rx.recv_timeout(Duration::from_secs(90)) {
        Ok(Some((0, data))) => Ok(data),
        Ok(_) => Err(REJECTED.into()),
        Err(_) => {
            close(bus, &path, REQUEST);
            Err(REJECTED.into())
        }
    }
}

fn describe(key: &Binding) -> (String, Properties) {
    let description = match key.mode.as_str() {
        "raw" => tr!("Originalgetreu"),
        "corrected" => tr!("Intelligent korrigiert"),
        "prompt" => tr!("KI-Prompt"),
        "note" => tr!("Schnelle Notiz"),
        "cancel" => tr!("Aufnahme abbrechen"),
        _ => tr!("Diktieren"),
    };
    (
        key.mode.clone(),
        HashMap::from([
            ("description".into(), description.to_variant()),
            ("preferred_trigger".into(), key.trigger().to_variant()),
        ]),
    )
}

fn activation(
    keys: &[Binding],
    path: &ObjectPath,
    args: &Variant,
    pressed: bool,
) -> Option<(&'static str, String)> {
    let (session, mode, _, _) = args.get::<(ObjectPath, String, u64, Properties)>()?;
    if &session != path {
        return None;
    }
    let binding = keys.iter().find(|b| b.mode == mode)?;
    Some((binding.action(pressed)?, mode))
}

pub(super) fn install(keys: &[Binding]) -> Result<()> {
    static ACTIVE: Mutex<Option<Session>> = Mutex::new(None);
    let mut active = ACTIVE.lock().map_err(|_| UNAVAILABLE)?;
    if keys.is_empty() {
        active.take();
        return Ok(());
    }
    if glib::MainContext::default().is_owner() {
        return Err(UNAVAILABLE.into());
    }
    let bus = gio::bus_get_sync(gio::BusType::Session, gio::Cancellable::NONE)
        .map_err(|_| UNAVAILABLE)?;
    let sender = bus
        .unique_name()
        .ok_or(UNAVAILABLE)?
        .trim_start_matches(':')
        .replace('.', "_");
    let token = token();
    let expected = format!("{OBJECT}/session/{sender}/{token}");
    let created = request(&bus, &sender, "CreateSession", |mut opts| {
        opts.insert("session_handle_token".into(), token.to_variant());
        (opts,).to_variant()
    })?;
    // For compatibility, session_handle is a string in the response but an object path in methods.
    if created.get("session_handle").and_then(Variant::str) != Some(expected.as_str()) {
        return Err(UNAVAILABLE.into());
    }
    let mut session = Session {
        bus,
        path: ObjectPath::try_from(expected).map_err(|_| UNAVAILABLE)?,
        live: Arc::new(AtomicBool::new(false)),
        signals: Vec::new(),
    };
    let descriptors = keys.iter().map(describe).collect::<Vec<_>>();
    let data = request(&session.bus, &sender, "BindShortcuts", |opts| {
        (&session.path, descriptors, "", opts).to_variant()
    })?;
    let registered = data
        .get("shortcuts")
        .and_then(|v| v.get::<Vec<(String, Properties)>>())
        .ok_or(REJECTED)?;
    if !keys.iter().all(|k| {
        registered.iter().any(|(id, info)| {
            *id == k.mode
                && info
                    .get("trigger_description")
                    .and_then(Variant::str)
                    .is_some_and(|s| !s.trim().is_empty())
        })
    }) {
        return Err(REJECTED.into());
    }
    for (event, pressed) in [("Activated", true), ("Deactivated", false)] {
        let actions = keys.to_vec();
        let path = session.path.clone();
        let live = session.live.clone();
        let signal = session.bus.subscribe_to_signal(
            Some(PORTAL),
            Some(GLOBAL),
            Some(event),
            Some(OBJECT),
            None,
            gio::DBusSignalFlags::NONE,
            move |signal| {
                if live.load(Ordering::Acquire)
                    && let Some((action, mode)) =
                        activation(&actions, &path, signal.parameters, pressed)
                {
                    super::shared::dispatch(action, &mode, super::KeyEdge::capture());
                }
            },
        );
        session.signals.push(signal);
    }
    active.take();
    session.live.store(true, Ordering::Release);
    *active = Some(session);
    Ok(())
}
