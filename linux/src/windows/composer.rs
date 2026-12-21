//! UI Automation supplements Win32 Edit for modern chat composers. ValuePattern
//! replaces the whole value, so a nonempty draft is *never* eligible here.
//! Neither COM pointers nor the field's contents leave the worker apartment.
use super::{MANUAL, Target, UNCERTAIN};
use crate::Result;
use std::time::{Duration, Instant};
use windows::{
    Win32::{
        System::{
            Com::{
                CLSCTX_INPROC_SERVER, COINIT_MULTITHREADED, CoCreateInstance, CoInitializeEx,
                CoUninitialize,
            },
            Ole::{
                SafeArrayDestroy, SafeArrayGetDim, SafeArrayGetElement, SafeArrayGetElemsize,
                SafeArrayGetLBound, SafeArrayGetUBound, SafeArrayGetVartype,
            },
            Variant::VT_I4,
        },
        UI::Accessibility::*,
    },
    core::BSTR,
};

struct Apartment;
impl Drop for Apartment {
    fn drop(&mut self) {
        // SAFETY: constructed only after successful worker-local COM initialization.
        unsafe { CoUninitialize() }
    }
}

fn with_client<T>(f: impl FnOnce(&IUIAutomation2) -> Option<T>) -> Option<T> {
    // SAFETY: no automation calls on GTK's UI thread. All returned objects
    // belong to this apartment and are dropped before it.
    unsafe {
        CoInitializeEx(None, COINIT_MULTITHREADED).ok().ok()?;
        let _apartment = Apartment;
        let client: IUIAutomation2 =
            CoCreateInstance(&CUIAutomation8, None, CLSCTX_INPROC_SERVER).ok()?;
        client.SetConnectionTimeout(180).ok()?;
        client.SetTransactionTimeout(180).ok()?;
        f(&client)
    }
}

fn runtime_id(element: &IUIAutomationElement) -> Option<Vec<i32>> {
    // SAFETY: GetRuntimeId transfers an owned SAFEARRAY. Check its shape, element
    // type and size before copying the bounded integer ID. Always destroy it.
    unsafe {
        let array = element.GetRuntimeId().ok()?;
        if array.is_null() {
            return None;
        }
        let id = (|| {
            if SafeArrayGetDim(array) != 1
                || SafeArrayGetVartype(array).ok()? != VT_I4
                || SafeArrayGetElemsize(array) as usize != size_of::<i32>()
            {
                return None;
            }
            let lo = SafeArrayGetLBound(array, 1).ok()?;
            let hi = SafeArrayGetUBound(array, 1).ok()?;
            if !(0..64).contains(&hi.checked_sub(lo)?) {
                return None;
            }
            (lo..=hi)
                .map(|index| {
                    let mut value = 0i32;
                    SafeArrayGetElement(array, &index, (&raw mut value).cast()).ok()?;
                    Some(value)
                })
                .collect()
        })();
        let _ = SafeArrayDestroy(array);
        id
    }
}

fn supported(target: &Target) -> bool {
    target.assistant().is_some()
        || matches!(
            target.icon.to_ascii_lowercase().as_str(),
            "chrome"
                | "msedge"
                | "firefox"
                | "brave"
                | "vivaldi"
                | "opera"
                | "zen"
                | "slack"
                | "discord"
                | "ms-teams"
                | "teams"
                | "whatsapp"
                | "signal"
        )
}

// Some sites expose a code box as an ordinary multiline edit. Use only
// the automation identifier, never its visible name or value, to exclude it.
fn protected_id(id: &str) -> bool {
    // Keep short tokens distinct in both "enterPin" and "OTPEntry" without
    // treating the letters in ordinary words such as "typing" as a PIN.
    let mut lower = String::with_capacity(id.len());
    let mut chars = id.chars().peekable();
    let mut previous_lowercase = false;
    while let Some(c) = chars.next() {
        if c.is_control() {
            return true;
        }
        if c.is_uppercase()
            && (previous_lowercase || chars.peek().is_some_and(|n| n.is_lowercase()))
        {
            lower.push(' ');
        }
        lower.extend(c.to_lowercase());
        previous_lowercase = c.is_lowercase();
    }
    const CODES: &[&str] = &[
        "pin", "otp", "totp", "hotp", "tan", "mtan", "itan", "mfa", "cvv", "cvc", "pwd",
    ];
    if lower
        .split(|c: char| !c.is_alphabetic())
        .any(|word| CODES.contains(&word))
    {
        return true;
    }
    let compact: String = lower.chars().filter(|c| c.is_alphanumeric()).collect();
    compact.ends_with("pin")
        || compact.ends_with("otp")
        || [
            "password",
            "passwort",
            "kennwort",
            "passcode",
            "securetext",
            "secret",
            "credential",
            "apikey",
            "privatekey",
            "accesskey",
            "authkey",
            "sessionkey",
            "apitoken",
            "accesstoken",
            "authtoken",
            "sessiontoken",
            "pininput",
            "pinfield",
            "pincode",
            "otpinput",
            "otpfield",
            "otpcode",
            "2fa",
            "onetimecode",
            "twofactorcode",
            "securitycode",
            "verificationcode",
            "authcode",
            "smscode",
            "authenticationcode",
            "logincode",
            "recoverycode",
            "backupcode",
            "accesscode",
            "kenncode",
            "zugangscode",
            "einwahlcode",
            "meetingcode",
            "besprechungscode",
            "anmeldecode",
            "sicherheitscode",
            "bestätigungscode",
            "bestaetigungscode",
            "authentifizierungscode",
            "wiederherstellungscode",
            "verifizierungscode",
            "einmalcode",
        ]
        .iter()
        .any(|name| compact.contains(name))
}

fn composer(id: &str, role: &str, properties: &str) -> bool {
    let role = role.trim();
    if protected_id(id) || (!role.is_empty() && !role.eq_ignore_ascii_case("textbox")) {
        return false;
    }
    let mut multiline = false;
    for (key, value) in properties.split(';').filter_map(|p| p.split_once('=')) {
        if key.trim().eq_ignore_ascii_case("multiline") {
            if !value.trim().eq_ignore_ascii_case("true") {
                return false;
            }
            multiline = true;
        }
    }
    matches!(
        id,
        "prompt-textarea" | "chat-input" | "message-input" | "chatInput"
    ) || (role.eq_ignore_ascii_case("textbox") && multiline)
}

// Identify the field before inspecting its properties. A pinned, verified
// composer must already be empty at key-down. Never inspect browser siblings.
fn focused_field(client: &IUIAutomation2, pid: u32) -> Option<(Instant, IUIAutomationElement)> {
    // SAFETY: typed UIA methods on a worker-local MTA. Inspect only the focused
    // control. Never traverse the browser tree or read names, URLs or messages.
    unsafe {
        let field = client.GetFocusedElement().ok()?;
        // Timestamp the actual focus observation, before the slower metadata calls.
        let observed = Instant::now();
        if field.CurrentProcessId().ok()? as u32 != pid
            || field.CurrentControlType().ok()? != UIA_EditControlTypeId
            || !field.CurrentHasKeyboardFocus().ok()?.as_bool()
            || !field.CurrentIsEnabled().ok()?.as_bool()
            || field.CurrentIsOffscreen().ok()?.as_bool()
            || field.CurrentIsPassword().ok()?.as_bool()
        {
            return None;
        }
        Some((observed, field))
    }
}

pub(super) struct Source<'a> {
    client: &'a IUIAutomation2,
    field: &'a IUIAutomationElement,
}

pub(super) fn with_source(
    target: &Target,
    serve: impl FnOnce(Instant, Vec<i32>, Source<'_>) -> Option<()>,
) -> Option<()> {
    if !supported(target) {
        return None;
    }
    with_client(|client| {
        let (observed, field) = focused_field(client, target.pid)?;
        serve(
            observed,
            runtime_id(&field)?,
            Source {
                client,
                field: &field,
            },
        )
    })
}

// Batch guard properties on the single focused control. Requesting the
// value, name, ancestors or children here would collect unverified content.
fn metadata(client: &IUIAutomation2) -> Option<IUIAutomationCacheRequest> {
    // SAFETY: this request is local to the worker's COM apartment.
    unsafe {
        let request = client.CreateCacheRequest().ok()?;
        request.SetTreeScope(TreeScope_Element).ok()?;
        for property in [
            UIA_ProcessIdPropertyId,
            UIA_ControlTypePropertyId,
            UIA_HasKeyboardFocusPropertyId,
            UIA_IsEnabledPropertyId,
            UIA_IsOffscreenPropertyId,
            UIA_IsPasswordPropertyId,
            UIA_AutomationIdPropertyId,
            UIA_AriaRolePropertyId,
            UIA_AriaPropertiesPropertyId,
        ] {
            request.AddProperty(property).ok()?;
        }
        Some(request)
    }
}

fn eligible(field: &IUIAutomationElement, pid: u32, background: bool) -> Option<()> {
    // SAFETY: inspect only the explicitly requested snapshot. Failure to
    // obtain any required property is a reason to keep a manual draft.
    unsafe {
        (field.CachedProcessId().ok()? as u32 == pid
            && field.CachedControlType().ok()? == UIA_EditControlTypeId
            && (background || field.CachedHasKeyboardFocus().ok()?.as_bool())
            && field.CachedIsEnabled().ok()?.as_bool()
            && !field.CachedIsOffscreen().ok()?.as_bool()
            && !field.CachedIsPassword().ok()?.as_bool()
            && composer(
                &String::from_utf16(&field.CachedAutomationId().ok()?).ok()?,
                &String::from_utf16(&field.CachedAriaRole().ok()?).ok()?,
                &String::from_utf16(&field.CachedAriaProperties().ok()?).ok()?,
            ))
        .then_some(())
    }
}

fn checked_field(
    access: &super::Access<'_>,
    request: &IUIAutomationCacheRequest,
    pid: u32,
    expected: &[i32],
    written: Option<&IUIAutomationElement>,
) -> Option<(IUIAutomationElement, IUIAutomationValuePattern)> {
    let source = access.source.as_ref()?;
    let client = source.client;
    let background = access.background()?;
    // SAFETY: never request the new app's focused element in background mode.
    // Runtime IDs can be reused. Refresh and compare the retained COM object.
    unsafe {
        let field = if background {
            source.field.BuildUpdatedCache(request).ok()?
        } else {
            client.GetFocusedElementBuildCache(request).ok()?
        };
        eligible(&field, pid, background)?;
        if runtime_id(&field)? != expected
            || !client.CompareElements(source.field, &field).ok()?.as_bool()
        {
            return None;
        }
        // Do the post-write comparison before the final focus and protection
        // checks so the comparison itself cannot leave us with stale metadata.
        if let Some(original) = written
            && !client.CompareElements(original, &field).ok()?.as_bool()
        {
            return None;
        }
        let pattern: IUIAutomationValuePattern =
            field.GetCurrentPatternAs(UIA_ValuePatternId).ok()?;
        if pattern.CurrentIsReadOnly().ok()?.as_bool()
            || (!background
                && !client
                    .CompareElements(&field, &client.GetFocusedElement().ok()?)
                    .ok()?
                    .as_bool())
        {
            return None;
        }
        eligible(&field.BuildUpdatedCache(request).ok()?, pid, background)?;
        (access.background()? == background).then_some((field, pattern))
    }
}

pub(super) fn capture(
    access: &super::Access<'_>,
    target: &Target,
    expected: &[i32],
    permitted: impl Fn() -> bool,
) -> Option<Vec<i32>> {
    if !supported(target) || !permitted() {
        return None;
    }
    let request = metadata(access.source.as_ref()?.client)?;
    let (_, pattern) = checked_field(access, &request, target.pid, expected, None)?;
    // SAFETY: only read a verified, writable, unprotected composer.
    unsafe {
        (permitted() && pattern.CurrentValue().ok()?.is_empty() && permitted())
            .then(|| expected.to_vec())
    }
}

pub(super) fn insert(
    access: &super::Access<'_>,
    text: &str,
    target: &Target,
    id: &[i32],
    current_target: impl Fn() -> bool,
    permitted: impl Fn() -> bool,
) -> Result<()> {
    (|| {
        let client = access.source.as_ref()?.client;
        let background = access.background()?;
        let value = BSTR::from(text);
        let request = metadata(client)?;
        // Either the window lookup or the provider can block. A cancellation
        // or session revocation during either check invalidates the result.
        let active = || {
            permitted()
                && current_target()
                && access.background() == Some(background)
                && permitted()
        };
        let checked = |written: Option<&IUIAutomationElement>| {
            if !active() {
                return None;
            }
            let pair = checked_field(access, &request, target.pid, id, written)?;
            active().then_some(pair)
        };
        let (field, pattern) = checked(None)?;
        // SAFETY: validate the same focused, still-empty composer immediately
        // before the only write. Ambiguous results only permit read-back.
        unsafe {
            let tick = access.activity()?;
            if !permitted() || !pattern.CurrentValue().ok()?.is_empty() {
                return None;
            }
            // ValuePattern replaces the entire draft. Reacquire the same
            // empty editor and reject intervening input, even in the same HWND.
            let (current, writable) = checked(None)?;
            if !client.CompareElements(&field, &current).ok()?.as_bool()
                || !permitted()
                || access.activity()? != tick
                || !writable.CurrentValue().ok()?.is_empty()
                || !permitted()
                || writable.CurrentIsReadOnly().ok()?.as_bool()
                || !active()
            {
                return None;
            }
            eligible(
                &current.BuildUpdatedCache(&request).ok()?,
                target.pid,
                background,
            )?;
            if access.activity()? != tick || !permitted() {
                return None;
            }
            if writable.SetValue(&value).is_err() {
                return Some(Err(UNCERTAIN.into()));
            }
            // SetValue can return before the provider publishes the value.
            // Count provider latency towards the read-back schedule and never
            // repeat the write. Only retry a still-empty, untouched field.
            let began = Instant::now();
            for at in [0, 35, 110, 300] {
                if at != 0 {
                    if !permitted() || access.activity() != Some(tick) {
                        break;
                    }
                    let Some(wait) = Duration::from_millis(at).checked_sub(began.elapsed()) else {
                        continue;
                    };
                    std::thread::sleep(wait);
                    if access.activity() != Some(tick) {
                        break;
                    }
                }
                let Some((current, readable)) = checked(Some(&field)) else {
                    break;
                };
                let Some(before_read) = access.activity() else {
                    break;
                };
                if (at != 0 && before_read != tick) || !permitted() {
                    break;
                }
                let Ok(actual) = readable.CurrentValue() else {
                    break;
                };
                if !active() {
                    break;
                }
                if actual == value || (text.contains(['\n', '\r']) && same_lines(&actual, &value)) {
                    if readable
                        .CurrentIsReadOnly()
                        .is_ok_and(|flag| !flag.as_bool())
                        && current
                            .BuildUpdatedCache(&request)
                            .is_ok_and(|field| eligible(&field, target.pid, background).is_some())
                        && active()
                        && access.activity() == Some(before_read)
                        && permitted()
                    {
                        return Some(Ok(()));
                    }
                    break;
                }
                if !actual.is_empty() {
                    break;
                }
            }
        }
        Some(Err(UNCERTAIN.into()))
    })()
    .unwrap_or_else(|| Err(MANUAL.into()))
}

/// Optional, once per sustained browser microphone hint. Only Chromium
/// publishes a document URL in this pattern on the supported Windows path.
/// Never request the value of a focused edit, title, tab or sibling element.
pub(crate) fn meeting_platform(browser: &Target) -> Option<&'static str> {
    with_client(|client| {
        // SAFETY: use worker-local COM objects and stop at the document or
        // process boundary. No URL or part of the page enters a notification.
        unsafe {
            let focused = client.GetFocusedElement().ok()?;
            if focused.CurrentIsPassword().ok()?.as_bool() {
                return None;
            }
            let mut node = focused.clone();
            let walker = client.ControlViewWalker().ok()?;
            for _ in 0..14 {
                if node.CurrentProcessId().ok()? as u32 != browser.pid {
                    return None;
                }
                if node.CurrentControlType().ok()? == UIA_DocumentControlTypeId {
                    let framework = String::from_utf16(&node.CurrentFrameworkId().ok()?).ok()?;
                    if !framework.eq_ignore_ascii_case("chrome")
                        || node.CurrentIsOffscreen().ok()?.as_bool()
                        || node.CurrentIsPassword().ok()?.as_bool()
                    {
                        return None;
                    }
                    let value: IUIAutomationValuePattern =
                        node.GetCurrentPatternAs(UIA_ValuePatternId).ok()?;
                    if !value.CurrentIsReadOnly().ok()?.as_bool()
                        || !client
                            .CompareElements(&focused, &client.GetFocusedElement().ok()?)
                            .ok()?
                            .as_bool()
                        || super::target().as_ref() != Some(browser)
                    {
                        return None;
                    }
                    let raw = value.CurrentValue().ok()?;
                    if raw.len() > 8192 {
                        return None;
                    }
                    return whisperless_core::meeting_platform(&String::from_utf16(&raw).ok()?);
                }
                node = walker.GetParentElement(&node).ok()?;
            }
            None
        }
    })
}

pub(super) fn same_lines(a: &[u16], b: &[u16]) -> bool {
    fn normalized(s: &[u16]) -> impl Iterator<Item = u16> + '_ {
        let mut units = s.iter().copied().peekable();
        std::iter::from_fn(move || match units.next()? {
            13 => {
                units.next_if_eq(&10);
                Some(10)
            }
            c => Some(c),
        })
    }
    normalized(a).eq(normalized(b))
}
