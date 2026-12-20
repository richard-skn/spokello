//! A local cut may move back into a pause. Nothing is discarded or sent twice.
use crate::safety::HZ;

const FRAME: usize = HZ * 2 / 50; // 20 ms, signed mono PCM16
const LOOKBACK: usize = HZ * 2 * 8;

fn voiced(frame: &[u8]) -> bool {
    let energy: i64 = frame
        .as_chunks::<2>()
        .0
        .iter()
        .map(|b| i64::from(i16::from_le_bytes(*b)).pow(2))
        .sum();
    energy > (frame.len() / 2) as i64 * 36 * 36
}

/// Number of trailing bytes to prepend to the next local recognition job.
/// Keep an already quiet boundary, and never move speech into a silent job.
/// Both inputs are little-endian, 24 kHz, mono PCM16.
pub fn meeting_tail_bytes(before: &[u8], after: &[u8]) -> usize {
    if before.len() < LOOKBACK + HZ * 4
        || !before.len().is_multiple_of(2)
        || !after.len().is_multiple_of(2)
        || after
            .as_chunks::<FRAME>()
            .0
            .iter()
            .take(50)
            .filter(|&b| voiced(b))
            .take(3)
            .count()
            < 3
    {
        return 0;
    }
    // Prefer a long pause over a short breath within a sentence. For equally
    // long pauses keep the one closest to the nominal section boundary.
    let (mut quiet, mut longest, mut tail) = (0, 0, 0);
    for (i, frame) in before
        .rchunks_exact(FRAME)
        .take(LOOKBACK / FRAME)
        .enumerate()
    {
        if voiced(frame) {
            quiet = 0;
            continue;
        }
        quiet += 1;
        if quiet == 8 && i == 7 {
            return 0; // at least 160 ms of silence directly before the cut
        }
        if quiet >= 15 && quiet > longest {
            longest = quiet;
            tail = (i + 1 - quiet / 2) * FRAME;
        }
    }
    tail
}
