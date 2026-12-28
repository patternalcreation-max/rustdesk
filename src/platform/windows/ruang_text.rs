//! A foreground paste transaction. No clipboard content is logged or returned.
use crate::clipboard::{ruang_lock, ruang_retry};
use std::{ptr, slice, thread, time::Duration};
use winapi::{
    shared::{minwindef::HGLOBAL, windef::HWND},
    um::{
        errhandlingapi::{GetLastError, SetLastError},
        winbase::{
            GlobalAlloc, GlobalFree, GlobalLock, GlobalSize, GlobalUnlock, GMEM_MOVEABLE,
            GMEM_ZEROINIT,
        },
        winuser::{
            CloseClipboard, CreateWindowExW, DestroyWindow, EmptyClipboard, EnumClipboardFormats,
            GetClipboardData, GetClipboardOwner, GetClipboardSequenceNumber,
            IsClipboardFormatAvailable, OpenClipboard, RegisterClipboardFormatW, SetClipboardData,
            CF_BITMAP, CF_DIB, CF_DIBV5, CF_HDROP, CF_LOCALE, CF_OEMTEXT, CF_TEXT, CF_UNICODETEXT,
            HWND_MESSAGE,
        },
    },
};

const PRIVACY: [&str; 4] = [
    "ExcludeClipboardContentFromMonitorProcessing",
    "CanUploadToCloudClipboard",
    "CanIncludeInClipboardHistory",
    "Clipboard Viewer Ignore",
];

fn format_id(name: &str) -> Option<u32> {
    let name: Vec<_> = name.encode_utf16().chain([0]).collect();
    let id = unsafe { RegisterClipboardFormatW(name.as_ptr()) };
    (id != 0).then_some(id)
}

// EmptyClipboard needs a real owner on this worker thread. A message-only
// window also lets us check ownership inside the restore lock.
struct Owner(HWND);

impl Owner {
    fn new() -> Option<Self> {
        let class: Vec<_> = "STATIC\0".encode_utf16().collect();
        let hwnd = unsafe {
            CreateWindowExW(
                0,
                class.as_ptr(),
                ptr::null(),
                0,
                0,
                0,
                0,
                0,
                HWND_MESSAGE,
                ptr::null_mut(),
                ptr::null_mut(),
                ptr::null_mut(),
            )
        };
        (!hwnd.is_null()).then(|| Self(hwnd))
    }

    fn open(&self, current: &impl Fn() -> bool) -> Option<Open> {
        ruang_retry(current, || {
            (unsafe { OpenClipboard(self.0) } != 0).then(|| Open)
        })
    }
}

impl Drop for Owner {
    fn drop(&mut self) {
        if unsafe { DestroyWindow(self.0) } == 0 {
            hbb_common::log::trace!("Ruang clipboard owner cleanup failed");
        }
    }
}

struct Open;
impl Drop for Open {
    fn drop(&mut self) {
        if unsafe { CloseClipboard() } == 0 {
            hbb_common::log::trace!("Ruang clipboard close failed");
        }
    }
}

struct Part(u32, HGLOBAL);

impl Part {
    fn new(format: u32, bytes: &[u8]) -> Option<Self> {
        unsafe {
            let memory = GlobalAlloc(GMEM_MOVEABLE | GMEM_ZEROINIT, bytes.len());
            if memory.is_null() {
                return None;
            }
            let part = Self(format, memory);
            let dst = GlobalLock(memory);
            if dst.is_null() {
                return None;
            }
            ptr::copy_nonoverlapping(bytes.as_ptr(), dst.cast(), bytes.len());
            GlobalUnlock(memory);
            Some(part)
        }
    }
}

impl Drop for Part {
    fn drop(&mut self) {
        if !self.1.is_null() && !unsafe { GlobalFree(self.1) }.is_null() {
            hbb_common::log::trace!("Ruang clipboard allocation cleanup failed");
        }
    }
}

impl Open {
    fn snapshot(&self) -> Option<Vec<Part>> {
        // Never empty a clipboard we cannot restore. GDI handles cannot be
        // copied as HGLOBAL; Windows synthesizes CF_BITMAP from either DIB.
        let mut left = 32 * 1024 * 1024;
        let mut parts = Vec::new();
        let mut format = 0;
        unsafe {
            loop {
                SetLastError(0);
                format = EnumClipboardFormats(format);
                match format {
                    0 => return (GetLastError() == 0).then_some(parts),
                    CF_BITMAP
                        if IsClipboardFormatAvailable(CF_DIB) != 0
                            || IsClipboardFormatAvailable(CF_DIBV5) != 0 =>
                    {
                        continue
                    }
                    CF_TEXT
                    | CF_OEMTEXT
                    | CF_LOCALE
                    | CF_UNICODETEXT
                    | CF_DIB
                    | CF_DIBV5
                    | CF_HDROP
                    | 0xc000..=0xffff => {}
                    _ => return None,
                }
                let memory = GetClipboardData(format);
                if memory.is_null() || parts.len() >= 64 {
                    return None;
                }
                let len = GlobalSize(memory);
                if len == 0 || len > left {
                    return None;
                }
                let src = GlobalLock(memory);
                if src.is_null() {
                    return None;
                }
                let copy = Part::new(format, slice::from_raw_parts(src.cast(), len));
                GlobalUnlock(memory);
                parts.push(copy?);
                left -= len;
            }
        }
    }

    fn replace(&self, parts: Vec<Part>) -> bool {
        if unsafe { EmptyClipboard() } == 0 {
            return false;
        }
        for mut part in parts {
            if unsafe { SetClipboardData(part.0, part.1) }.is_null() {
                return false;
            }
            // Windows owns each successfully published allocation.
            part.1 = ptr::null_mut();
        }
        true
    }
}

fn still_owned(written: u32, current: u32, ours: bool) -> bool {
    ours && written != 0 && written == current
}

fn restoration<T>(previous: T, pasted: bool, restore: bool) -> Option<T> {
    (!pasted || restore).then_some(previous)
}

pub(super) fn set_ruang_text_private_sync(
    text: &str,
    restore: bool,
    current: &impl Fn() -> bool,
    paste: impl FnOnce(u32) -> bool,
) -> Option<bool> {
    let owner = Owner::new()?;
    let mut parts = Vec::new();
    for format in PRIVACY {
        parts.push(Part::new(format_id(format)?, &0u32.to_le_bytes())?);
    }
    parts.push(Part::new(format_id("dyn.com.rustdesk.owner")?, &[1])?);
    let bytes: Vec<_> = text
        .encode_utf16()
        .chain([0])
        .flat_map(u16::to_le_bytes)
        .collect();
    parts.push(Part::new(CF_UNICODETEXT, &bytes)?);
    let _lock = ruang_lock(current)?;
    let open = owner.open(current)?;
    // Opting out of restoration applies only once the shortcut is committed.
    // Preflight rollback before EmptyClipboard even when restore is false.
    let previous = open.snapshot()?;
    if !current() {
        return None;
    }
    if !open.replace(parts) {
        if !open.replace(previous) {
            hbb_common::log::trace!("Ruang clipboard rollback failed");
        }
        return None;
    }
    drop(open);
    let sequence = unsafe { GetClipboardSequenceNumber() };
    let ours = || unsafe { GetClipboardOwner() == owner.0 };
    let pasted = sequence != 0 && ours() && current() && paste(sequence);
    if pasted {
        thread::sleep(Duration::from_millis(180));
    }
    // Revocation stops input immediately. Cleanup can only restore our own
    // clipboard, with the sequence checked while other writers are excluded.
    let restored = restoration(previous, pasted, restore).is_some_and(|previous| {
        owner.open(&super::on_desktop).is_some_and(|open| {
            still_owned(sequence, unsafe { GetClipboardSequenceNumber() }, ours())
                && open.replace(previous)
        })
    });
    pasted.then_some(restored)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ruang_failed_target_verification_rolls_back_even_with_restore_disabled() {
        assert_eq!(restoration("original", false, false), Some("original"));
        assert_eq!(restoration("original", true, false), None);
        assert_eq!(restoration("original", true, true), Some("original"));
    }

    #[test]
    fn ruang_private_text_never_restores_over_a_newer_clipboard() {
        assert!(still_owned(12, 12, true));
        assert!(!still_owned(12, 13, true));
        assert!(!still_owned(0, 0, true));
        assert!(!still_owned(12, 12, false));
        assert_eq!(PRIVACY.len(), 4);
    }
}
