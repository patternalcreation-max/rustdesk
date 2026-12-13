//! Windows-only workspace controls for the local Flutter UI. There are no
//! session messages, remote identifiers, or changes to RustDesk permissions.

#[path = "ruang_layout.rs"]
mod layout;

use layout::{list_windows, Choice, Rect, Session};
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CString},
    panic::catch_unwind,
    sync::Mutex,
};

#[derive(Default)]
struct Workspace {
    choices: Vec<Choice>,
    active: Option<Session>,
    bounds: Option<(Rect, Rect)>,
}

static DESKTOP: Mutex<Option<Workspace>> = Mutex::new(None);

impl Workspace {
    fn stop(&mut self) -> Result<(), String> {
        self.bounds = None;
        if let Some(mut active) = self.active.take() {
            active.restore()?;
        }
        Ok(())
    }

    fn start(&mut self, first: i32, second: i32) -> Result<Value, String> {
        if self.active.is_some() {
            return Err("Pulihkan tata letak sebelumnya dulu.".into());
        }
        let selected = [first, second];
        let count = if second == -1 { 1 } else { 2 };
        let picks = selected[..count]
            .iter()
            .map(|idx| {
                self.choices
                    .get(*idx as usize)
                    .cloned()
                    .ok_or("Pilih aplikasi yang tersedia.")
            })
            .collect::<Result<Vec<_>, _>>()?;
        self.active = Some(Session::new(&picks)?);
        Ok(Value::Null)
    }

    fn arrange(
        &mut self,
        mode: i32,
        size: i32,
        share: i32,
        focus: i32,
        stacked: i32,
    ) -> Result<Value, String> {
        let session = self
            .active
            .as_mut()
            .ok_or("Pilih aplikasi terlebih dahulu.")?;
        let monitor = session.monitor()?;
        let bounds = (monitor, session.work_area()?);
        if mode == 3 && self.bounds == Some(bounds) {
            return Ok(Value::Null);
        }
        let (w, h) = match size {
            0 => (monitor.w, monitor.h),
            11 => (2420, 1668),
            -11 => (1668, 2420),
            13 => (2752, 2064),
            -13 => (2064, 2752),
            _ => return Err("Ukuran layar tidak tersedia.".into()),
        };
        if !(20..=80).contains(&share) || !(0..=1).contains(&stacked) {
            return Err("Pembagian panel tidak valid.".into());
        }
        let viewport = session.viewport(w, h)?;
        let area = match focus {
            -1 => {
                let area = session.apply(w, h, share as _, stacked == 1)?;
                if mode != 3 {
                    session.bring_forward()?;
                }
                area
            }
            0 | 1 => session.focus(focus as _, w, h)?,
            _ => return Err("Panel tidak tersedia.".into()),
        };
        let mut result = json!({
            "x": area.x, "y": area.y, "w": area.w, "h": area.h,
            "vw": viewport.w, "vh": viewport.h
        });
        if mode == 2 && focus >= 0 {
            result["keyboard"] = Value::Bool(session.request_keyboard_focus(focus as _)?);
        }
        self.bounds = Some(bounds);
        Ok(result)
    }

    fn call(&mut self, mode: i32, a: i32, b: i32, c: i32, d: i32) -> Result<Value, String> {
        match mode {
            0 if self.active.is_none() => {
                self.choices = list_windows()?;
                Ok(json!(self
                    .choices
                    .iter()
                    .map(|item| &item.title)
                    .collect::<Vec<_>>()))
            }
            1 => self.start(a, b),
            2 | 3 => self.arrange(mode, a, b, c, d),
            4 => {
                self.stop()?;
                Ok(Value::Null)
            }
            _ => Err("Tindakan tidak tersedia.".into()),
        }
    }
}

// Numeric UI actions refer only to indices in the last locally enumerated
// list. Never accept an HWND, process name or command from a caller.
#[no_mangle]
pub extern "C" fn ruang_desktop(mode: i32, a: i32, b: i32, c: i32, d: i32) -> *mut c_char {
    let result = catch_unwind(|| {
        let mut desktop = DESKTOP.try_lock().map_err(|_| "Ruang sedang sibuk.")?;
        desktop
            .get_or_insert_with(Workspace::default)
            .call(mode, a, b, c, d)
    });
    let response = match result {
        Ok(Ok(v)) => json!({"result":v}),
        Ok(Err(e)) => json!({"error":e}),
        Err(_) => json!({"error":"Tata letak tidak dapat diterapkan."}),
    };
    CString::new(response.to_string())
        .map(CString::into_raw)
        .unwrap_or_default()
}

/// # Safety
/// Pass only a live pointer returned by ruang_desktop, exactly once.
#[no_mangle]
pub unsafe extern "C" fn ruang_desktop_free(ptr: *mut c_char) {
    if !ptr.is_null() {
        drop(unsafe { CString::from_raw(ptr) });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn empty_picker_never_accepts_arbitrary_window_ids() {
        let mut w = Workspace::default();
        assert!(w.start(99999, -1).is_err());
        assert!(w.arrange(2, 11, 56, -1, 0).is_err());
        assert!(w.stop().is_ok());
    }
}
