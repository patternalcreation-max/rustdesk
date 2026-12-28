//! A single fresh selection, private to the requesting session.
use super::{
    super::layout::windows::AppProfile,
    crop,
    focus::{send_control_letter, Focus},
    Shelf,
};
use crate::portable_service::client as portable;
use image::{
    codecs::{bmp::BmpDecoder, png::PngEncoder},
    ColorType, DynamicImage, ImageDecoder, ImageEncoder,
};
use serde_json::{json, Value};
use std::{
    io::Cursor,
    ptr, slice,
    sync::Mutex,
    thread,
    time::{Duration, Instant},
};
use uuid::Uuid;
use winapi::um::{
    winbase::{GlobalLock, GlobalSize, GlobalUnlock},
    winuser::{
        CloseClipboard, GetAsyncKeyState, GetClipboardData, GetClipboardOwner,
        GetClipboardSequenceNumber, GetForegroundWindow, GetWindowThreadProcessId,
        IsClipboardFormatAvailable, OpenClipboard, RegisterClipboardFormatW, CF_DIB, CF_DIBV5,
        CF_HDROP, CF_UNICODETEXT, VK_CONTROL, VK_LBUTTON, VK_LWIN, VK_MENU, VK_RBUTTON, VK_RWIN,
        VK_SHIFT,
    },
};
use windows::Win32::{
    System::Variant::VT_BOOL,
    UI::Accessibility::{
        IUIAutomationElement, IUIAutomationTextPattern, UIA_IsTextPatternAvailablePropertyId,
        UIA_TextPatternId,
    },
};

const CHUNK: usize = 12_000;
const MAX_BYTES: usize = 8 * 1024 * 1024;
const MAX_PIXELS: u64 = 16 * 1024 * 1024;
const IDLE: Duration = Duration::from_secs(15);
pub(super) const MAX_CHUNKS: usize = MAX_BYTES.div_ceil(CHUNK);

struct Pending {
    epoch: u64,
    ticket: String,
    bytes: Vec<u8>,
    next: usize,
    touched: Instant,
}

#[derive(Default)]
pub(super) struct Transfer(Option<Pending>);

impl Transfer {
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

    pub(super) fn start(
        &mut self,
        epoch: u64,
        focus: &mut Focus,
        shelf: &Mutex<Shelf>,
        current: &impl Fn() -> bool,
    ) -> Option<Value> {
        self.0 = None;
        let source = focus.copy_source(shelf)?;
        let (hwnd, pid, profile, ref element) = source;
        let active = || {
            current() && !portable::running() && unsafe { GetForegroundWindow() as isize == hwnd }
        };
        let ready = || {
            active()
                && unsafe {
                    [
                        VK_CONTROL,
                        VK_MENU,
                        VK_SHIFT,
                        VK_LWIN,
                        VK_RWIN,
                        VK_LBUTTON,
                        VK_RBUTTON,
                        i32::from(b'C'),
                    ]
                    .iter()
                    .all(|key| GetAsyncKeyState(*key) >= 0)
                }
        };
        if !ready() {
            return None;
        }
        let selected = selected_text(element)?;
        if !active() || !focus.same_source(shelf, &source)? || !active() {
            return None;
        }
        if let Selection::Text(text) = selected {
            return self.store(epoch, "text", text.into_bytes());
        }
        // Ctrl+C interrupts a process when no terminal selection exists.
        let before = unsafe { GetClipboardSequenceNumber() };
        if !profile.allow_ctrl_c() || before == 0 || !ready() || !send_control_letter(b'C') {
            return None;
        }
        let expiry = Instant::now() + Duration::from_millis(1200);
        while active() && Instant::now() < expiry {
            thread::sleep(Duration::from_millis(15));
            let sequence = unsafe { GetClipboardSequenceNumber() };
            if sequence == before {
                continue;
            }
            if !active() || sequence == 0 {
                return None;
            }
            let Some(open) = Open::try_open() else {
                continue;
            };
            let fresh = || active() && fresh_owner(before, sequence, pid);
            if !fresh() {
                return None;
            }
            let format = open.format(profile)?;
            let raw = open.bytes(format)?;
            if !fresh() {
                return None;
            }
            drop(open);
            let (kind, bytes) = decode(format, &raw)?;
            if !active() || !focus.same_source(shelf, &source)? || !active() {
                return None;
            }
            return self.store(epoch, kind, bytes);
        }
        None
    }

    pub(super) fn store(&mut self, epoch: u64, kind: &str, bytes: Vec<u8>) -> Option<Value> {
        if !(1..=MAX_BYTES).contains(&bytes.len()) {
            return None;
        }
        let ticket = Uuid::new_v4().to_string();
        let response = json!({"kind":kind,"size":bytes.len(),"ticket":ticket});
        self.0 = Some(Pending {
            epoch,
            ticket,
            bytes,
            next: 0,
            touched: Instant::now(),
        });
        Some(response)
    }

    pub(super) fn read(&mut self, epoch: u64, ticket: &str, index: usize) -> Option<Value> {
        if !self.pending(epoch, Instant::now()) {
            return None;
        }
        let pending = self.0.as_mut()?;
        if pending.ticket != ticket || pending.next != index {
            return None;
        }
        let start = index.checked_mul(CHUNK)?;
        let end = (start + CHUNK).min(pending.bytes.len());
        let data = crate::encode64(pending.bytes.get(start..end)?);
        pending.next += 1;
        pending.touched = Instant::now();
        if end == pending.bytes.len() {
            self.0 = None;
        }
        Some(json!({"index":index,"data":data}))
    }
}

enum Selection {
    Text(String),
    NoTextPattern,
}

fn selected_range(value: &[u16]) -> Option<Selection> {
    if value.is_empty() || value.len() > MAX_BYTES {
        return None;
    }
    let text = String::from_utf16(value).ok()?;
    (!text.contains('\0')).then_some(Selection::Text(text))
}

// Only this explicit copy request may read UIA text. Never ask for the
// entire document, value pattern or neighboring controls.
fn selected_text(element: &IUIAutomationElement) -> Option<Selection> {
    unsafe {
        // An empty selection or a failing provider must not fall through to
        // line copy or an integrated terminal's interrupt shortcut.
        let available = element
            .GetCurrentPropertyValue(UIA_IsTextPatternAvailablePropertyId)
            .ok()?;
        if available.vt() != VT_BOOL || element.CurrentIsPassword().ok()?.as_bool() {
            return None;
        }
        if !bool::try_from(&available).ok()? {
            return Some(Selection::NoTextPattern);
        }
        let pattern = element
            .GetCurrentPatternAs::<IUIAutomationTextPattern>(UIA_TextPatternId)
            .ok()?;
        let ranges = pattern.GetSelection().ok()?;
        if ranges.Length().ok()? != 1 || element.CurrentIsPassword().ok()?.as_bool() {
            return None;
        }
        let range = ranges.GetElement(0).ok()?;
        let value = range.GetText((MAX_BYTES + 1) as i32).ok()?;
        selected_range(&value)
    }
}

// A new sequence alone could also be a background password manager or clipboard sync.
fn fresh_owner(before: u32, sequence: u32, pid: u32) -> bool {
    let mut owner = 0;
    unsafe {
        sequence != before
            && sequence != 0
            && sequence == GetClipboardSequenceNumber()
            && GetWindowThreadProcessId(GetClipboardOwner(), &mut owner) != 0
            && owner == pid
    }
}

struct Open;

impl Drop for Open {
    fn drop(&mut self) {
        if unsafe { CloseClipboard() } == 0 {
            hbb_common::log::trace!("Ruang could not close the clipboard");
        }
    }
}

impl Open {
    fn try_open() -> Option<Self> {
        (unsafe { OpenClipboard(ptr::null_mut()) } != 0).then(|| Self)
    }

    fn format(&self, profile: AppProfile) -> Option<u32> {
        unsafe {
            if IsClipboardFormatAvailable(CF_HDROP) != 0 {
                return (profile == AppProfile::Explorer).then_some(CF_HDROP);
            }
            let png = RegisterClipboardFormatW([80u16, 78, 71, 0].as_ptr());
            [CF_UNICODETEXT, png, CF_DIBV5, CF_DIB]
                .into_iter()
                .find(|f| *f != 0 && IsClipboardFormatAvailable(*f) != 0)
        }
    }

    fn bytes(&self, format: u32) -> Option<Vec<u8>> {
        let max = match format {
            CF_UNICODETEXT => 2 * MAX_BYTES + 2,
            CF_DIB | CF_DIBV5 => 4 * MAX_PIXELS as usize + 4096,
            _ => MAX_BYTES,
        };
        unsafe {
            let handle = GetClipboardData(format);
            if handle.is_null() {
                return None;
            }
            let len = GlobalSize(handle);
            if !(1..=max).contains(&len) {
                return None;
            }
            let ptr = GlobalLock(handle);
            if ptr.is_null() {
                return None;
            }
            let bytes = slice::from_raw_parts(ptr.cast::<u8>(), len).to_vec();
            GlobalUnlock(handle);
            Some(bytes)
        }
    }
}

fn decode(format: u32, raw: &[u8]) -> Option<(&'static str, Vec<u8>)> {
    let pixels = match format {
        CF_HDROP => {
            // DROPFILES carries a double-NUL terminated list of paths. Never
            // open a file, follow a network path or disclose its parent.
            let offset = u32::from_le_bytes(raw.get(..4)?.try_into().ok()?) as usize;
            if offset < 20 || offset % 2 != 0 || raw.get(16..20)? == [0; 4] {
                return None;
            }
            let units: Vec<_> = raw
                .get(offset..)?
                .chunks_exact(2)
                .map(|p| u16::from_le_bytes([p[0], p[1]]))
                .collect();
            let end = units.windows(2).position(|w| w == [0, 0])?;
            let mut names = Vec::new();
            for item in units[..end].split(|u| *u == 0) {
                let path = String::from_utf16(item).ok()?;
                let name = path.rsplit(['\\', '/']).next()?;
                if names.len() >= 256
                    || matches!(name, "" | "." | "..")
                    || name.contains(':')
                    || name.chars().any(char::is_control)
                {
                    return None;
                }
                names.push(name.to_owned());
            }
            return Some(("text", names.join("\r\n").into_bytes()));
        }
        CF_UNICODETEXT => {
            let units: Vec<_> = raw
                .chunks_exact(2)
                .map(|p| u16::from_le_bytes([p[0], p[1]]))
                .collect();
            let end = units.iter().position(|u| *u == 0)?;
            let text = String::from_utf16(&units[..end]).ok()?;
            return (!text.is_empty()).then(|| ("text", text.into_bytes()));
        }
        CF_DIB | CF_DIBV5 => {
            let decoder = BmpDecoder::new_without_file_header(Cursor::new(raw)).ok()?;
            let (w, h) = decoder.dimensions();
            if w > 8192
                || h > 8192
                || u64::from(w) * u64::from(h) > MAX_PIXELS
                || decoder.total_bytes() > 4 * MAX_PIXELS
            {
                return None;
            }
            DynamicImage::from_decoder(decoder).ok()?.into_rgba8()
        }
        _ => crop::decode(raw)?,
    };
    // Only send decoded pixels, never ancillary metadata or allocation padding.
    let mut bytes = Vec::new();
    PngEncoder::new(&mut bytes)
        .write_image(&pixels, pixels.width(), pixels.height(), ColorType::Rgba8)
        .ok()?;
    Some(("png", bytes))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ruang_empty_or_invalid_range_declines_instead_of_copying_a_whole_line() {
        assert!(selected_range(&[]).is_none());
        assert!(selected_range(&[0xd800]).is_none());
        assert!(matches!(selected_range(&[65]), Some(Selection::Text(text)) if text == "A"));
    }

    #[test]
    fn ruang_explorer_selection_returns_names_only_and_rejects_malformed_lists() {
        let mut raw = vec![0; 20];
        raw[0] = 20;
        raw[16] = 1;
        raw.extend(
            "C:\\private\\draft.txt\0D:\\other\\photo.png\0\0padding"
                .encode_utf16()
                .flat_map(u16::to_le_bytes),
        );
        assert_eq!(
            decode(CF_HDROP, &raw),
            Some(("text", b"draft.txt\r\nphoto.png".to_vec()))
        );
        raw[0] = 12;
        assert!(decode(CF_HDROP, &raw).is_none());
        raw[0] = 20;
        raw[16] = 0;
        assert!(decode(CF_HDROP, &raw).is_none());
    }

    #[test]
    fn ruang_copy_text_and_bitmap_only_include_the_selected_payload() {
        let raw: Vec<_> = "Halo 😃\r\n\0padding"
            .encode_utf16()
            .flat_map(u16::to_le_bytes)
            .collect();
        assert_eq!(
            decode(CF_UNICODETEXT, &raw),
            Some(("text", "Halo 😃\r\n".as_bytes().to_vec()))
        );
        assert!(decode(CF_UNICODETEXT, b"a\0").is_none());
        assert!(decode(CF_UNICODETEXT, &[0, 216, 0, 0]).is_none());
        let mut bmp = Vec::new();
        image::codecs::bmp::BmpEncoder::new(&mut bmp)
            .encode(&[1, 2, 3], 1, 1, ColorType::Rgb8)
            .unwrap();
        let (kind, png) = decode(CF_DIB, &bmp[14..]).unwrap();
        assert_eq!(kind, "png");
        assert_eq!(crop::decode(&png).unwrap().into_raw(), [1, 2, 3, 255]);
    }

    #[test]
    fn ruang_copy_requires_correct_ticket_order_and_epoch_and_expires() {
        let mut copy = Transfer::default();
        let info = copy.store(1, "text", vec![65; CHUNK + 1]).unwrap();
        let id = info["ticket"].as_str().unwrap();
        assert_eq!(info["size"], CHUNK + 1);
        assert!(copy.read(1, "other", 0).is_none());
        assert!(copy.read(1, id, 1).is_none());
        let first = copy.read(1, id, 0).unwrap();
        assert!(first.to_string().len() + 128 < 16384);
        assert!(copy.read(1, id, 0).is_none());
        assert_eq!(copy.read(1, id, 1), Some(json!({"index":1,"data":"QQ=="})));
        assert!(copy.read(1, id, 1).is_none());
        copy.store(1, "text", vec![1]).unwrap();
        assert!(!copy.pending(2, Instant::now()));
        copy.store(2, "text", vec![2]).unwrap();
        assert!(!copy.pending(2, Instant::now() + IDLE));
    }
}
