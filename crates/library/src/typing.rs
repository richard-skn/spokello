//! Compute a proposed typing rate from the built-in sample only. Typed
//! characters and their timing never leave the local test control.
use super::*;
use unicode_segmentation::UnicodeSegmentation;

pub(super) fn rate(data: &Value) -> DbResult<Value> {
    if data.as_object().is_none_or(|fields| fields.len() != 2) {
        return Err(INVALID);
    }
    let sample = required(data, "sample", 1024)?;
    let ms = number(data, "elapsedMs", -1, 1, DAY * 1000)?;
    let scaled_words = sample.unicode_words().count() as i64 * 60_000;
    // A whole sentence pasted in one update or an abandoned run must not
    // turn into a valid setting by clamping to the allowed extremes.
    if ms < 2000 || !(ms..=500 * ms).contains(&scaled_words) {
        return Ok(Value::Null);
    }
    Ok(json!((scaled_words + ms / 2) / ms))
}
