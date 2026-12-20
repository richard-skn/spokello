//! An optional label on a microphone hint, never authority to record. No
//! requests, links, room identifiers or participant data leave this function.
use reqwest::Url;

pub fn meeting_platform(address: &str) -> Option<&'static str> {
    let address = address.split(['?', '#']).next()?;
    if address.len() > 2048
        || address.contains(['@', '\\'])
        || address.chars().any(|c| c.is_control() || c.is_whitespace())
    {
        return None;
    }
    let (authority, original_path) = address.strip_prefix("https://")?.split_once('/')?;
    let url = Url::parse(address).ok()?;
    let host = url.host_str()?;
    // Avoid labeling non-room paths normalized by the URL parser (e.g. /../).
    if !authority
        .strip_suffix(":443")
        .unwrap_or(authority)
        .eq_ignore_ascii_case(host)
        || url.path().strip_prefix('/')? != original_path
    {
        return None;
    }
    let path = original_path.trim_end_matches('/');
    let segments = path.split('/').collect::<Vec<_>>();
    let numeric = |s: &str| (8..=20).contains(&s.len()) && s.bytes().all(|b| b.is_ascii_digit());
    let room = |s: &str| {
        (3..=160).contains(&s.len())
            && s.bytes()
                .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'_' | b'-'))
    };
    match host {
        "meet.google.com" => {
            let groups = path.split('-').collect::<Vec<_>>();
            (groups.len() == 3
                && groups
                    .iter()
                    .zip([3, 4, 3])
                    .all(|(s, len)| s.len() == len && s.bytes().all(|c| c.is_ascii_lowercase())))
            .then_some("Google Meet")
        }
        "teams.microsoft.com" | "teams.live.com" | "teams.cloud.microsoft" => {
            match segments.as_slice() {
                ["l", "meetup-join", id, ..] if id.len() >= 10 => Some("Microsoft Teams"),
                ["meet", id] if numeric(id) => Some("Microsoft Teams"),
                _ => None,
            }
        }
        h if h == "zoom.us" || h.ends_with(".zoom.us") => match segments.as_slice() {
            ["wc", id, "join" | "start"] | ["wc", "join", id] | ["j", id] if numeric(id) => {
                Some("Zoom")
            }
            _ => None,
        },
        h if h.ends_with(".webex.com") => match segments.as_slice() {
            ["meet" | "join", id] if room(id) => Some("Webex"),
            _ => None,
        },
        "meet.jit.si"
            if room(path)
                && !matches!(
                    path.to_ascii_lowercase().as_str(),
                    "static" | "about" | "login" | "help" | "config"
                ) =>
        {
            Some("Jitsi Meet")
        }
        "whereby.com"
            if room(path)
                && !matches!(
                    path.to_ascii_lowercase().as_str(),
                    "user"
                        | "login"
                        | "blog"
                        | "pricing"
                        | "information"
                        | "business"
                        | "meetings"
                        | "about"
                        | "features"
                        | "help"
                ) =>
        {
            Some("Whereby")
        }
        _ => None,
    }
}
