//! A single expiring UTF-8 upload per session. Measure the decoded clipboard
//! payload in UTF-16 bytes, independently of the wire representation.
use std::time::{Duration, Instant};

const CHUNK: usize = 45_000;
const MAX_UNITS: usize = 1024 * 1024 / 2;
const IDLE: Duration = Duration::from_secs(15);

pub(super) fn valid_text(text: &str, terminal: bool) -> bool {
    !text.is_empty()
        && text.encode_utf16().count() <= MAX_UNITS
        && text.chars().all(|c| match c {
            '\n' | '\r' | '\t' => !terminal,
            '\u{2028}' | '\u{2029}' => false,
            _ => !c.is_control(),
        })
}

pub(super) fn chunk_len(index: usize, size: usize) -> Option<usize> {
    // Each UTF-16 code unit contributes at most three UTF-8 bytes.
    if size > MAX_UNITS * 3 {
        return None;
    }
    let start = index.checked_mul(CHUNK)?;
    (start < size).then(|| CHUNK.min(size - start))
}

struct Partial {
    epoch: u64,
    upload: String,
    size: usize,
    bytes: Vec<u8>,
    touched: Instant,
}

#[derive(Default)]
pub(super) struct Draft(Option<Partial>);

impl Draft {
    pub(super) fn pending(&mut self, epoch: u64, now: Instant) -> bool {
        if self
            .0
            .as_ref()
            .is_some_and(|p| p.epoch != epoch || now.saturating_duration_since(p.touched) >= IDLE)
        {
            self.0 = None;
        }
        self.0.is_some()
    }

    pub(super) fn push(
        &mut self,
        epoch: u64,
        upload: &str,
        index: usize,
        size: usize,
        data: &str,
    ) -> Option<()> {
        self.pending(epoch, Instant::now());
        let expected = chunk_len(index, size)?;
        let bytes = crate::decode64(data).ok()?;
        if bytes.len() != expected {
            return None;
        }
        if index == 0 {
            if self.0.as_ref().is_some_and(|p| p.upload == upload) {
                return None;
            }
            self.0 = Some(Partial {
                epoch,
                upload: upload.to_owned(),
                size,
                bytes: Vec::new(),
                touched: Instant::now(),
            });
        }
        let draft = self.0.as_mut()?;
        if draft.upload != upload || draft.size != size || draft.bytes.len() != index * CHUNK {
            return None;
        }
        draft.bytes.extend_from_slice(&bytes);
        draft.touched = Instant::now();
        Some(())
    }

    pub(super) fn take(&mut self, epoch: u64, upload: &str) -> Option<String> {
        if !self.pending(epoch, Instant::now()) || self.0.as_ref()?.upload != upload {
            return None;
        }
        let p = self.0.take()?;
        if p.bytes.len() != p.size {
            return None;
        }
        String::from_utf8(p.bytes).ok()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ruang_compose_preserves_multiline_unicode_and_caps_utf16() {
        let text = "satu\n😃\r\ndua\t";
        assert!(valid_text(text, false));
        assert!(!valid_text(text, true));
        assert!(valid_text("printf hello", true));
        assert!(!valid_text("a\u{2028}b", true));
        for bad in ["", "\0", "\u{1b}", "a\u{85}b"] {
            assert!(!valid_text(bad, false));
        }
        let limit = "😃".repeat(262144);
        assert!(valid_text(&limit, false));
        assert!(!valid_text(&(limit + "a"), false));
    }

    #[test]
    fn ruang_compose_reassembles_utf8_split_between_chunks_once() {
        let mut draft = Draft::default();
        let text = "a".repeat(44999) + "💬";
        let first = crate::encode64(&text.as_bytes()[..45000]);
        let last = crate::encode64(&text.as_bytes()[45000..]);
        assert!(draft.push(1, "a", 1, text.len(), &last).is_none());
        draft.push(1, "a", 0, text.len(), &first).unwrap();
        assert!(draft.push(1, "b", 1, text.len(), &last).is_none());
        draft.push(1, "a", 1, text.len(), &last).unwrap();
        assert_eq!(draft.take(1, "a"), Some(text.clone()));
        assert!(draft.take(1, "a").is_none());
        draft.push(1, "a", 0, text.len(), &first).unwrap();
        assert!(!draft.pending(2, Instant::now()));
        assert!(draft.push(2, "a", 1, text.len(), &last).is_none());
    }
}
