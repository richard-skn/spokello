//! Shared paste guard for model IDs, authorization, saved text and optional context.
//! Opaque keys are not identifiable. A match never selects a network destination.
#![forbid(unsafe_code)]

#[derive(Debug, PartialEq, Eq)]
pub enum Credential {
    OpenAI,
    ElevenLabs,
    Groq,
    Xai,
    Unsupported,
}

pub fn classify(value: &str) -> Option<Credential> {
    use Credential::*;
    let starts = |prefix: &str| {
        value
            .get(..prefix.len())
            .is_some_and(|s| s.eq_ignore_ascii_case(prefix))
    };
    if starts("sk-admin-") || starts("sutkn_") || starts("hf_") {
        return Some(Unsupported);
    }
    if starts("sk-") {
        return Some(OpenAI);
    }
    if starts("sk_") {
        return Some(ElevenLabs);
    }
    if starts("gsk_") {
        return Some(Groq);
    }
    if starts("xai-") {
        return Some(Xai);
    }
    let git_key = [
        "ghp_",
        "github_pat_",
        "ghs_",
        "gho_",
        "ghu_",
        "ghr_",
        "glpat-",
        "gloas-",
        "gldt-",
        "glrt-",
        "glrtr-",
        "glcbt-",
        "gljsrt-",
        "glptt-",
        "glft-",
        "glimt-",
        "glagent-",
        "glwt-",
        "glsoat-",
        "glffct-",
    ]
    .into_iter()
    .any(starts)
        || value
            .as_bytes()
            .windows(7)
            .any(|s| s.eq_ignore_ascii_case(b"-glpat-"));
    git_key.then_some(Unsupported)
}

/// A conservative minimum length limits false positives in ordinary prose.
pub fn sensitive(s: &str) -> bool {
    s.contains("PRIVATE KEY-----")
        || s.split(|c: char| !(c.is_ascii_alphanumeric() || matches!(c, '-' | '_')))
            .any(|part| part.len() >= 20 && classify(part).is_some())
}
