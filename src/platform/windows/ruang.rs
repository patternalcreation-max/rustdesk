//! The Windows picker owns the local workspace and grants optional, temporary
//! permission for a connected controller to arrange a separate workspace.

#[path = "ruang_layout.rs"]
mod layout;
#[cfg(feature = "flutter")]
#[path = "ruang_remote.rs"]
pub(crate) mod remote;

use layout::{list_windows, Choice, Rect, Session};
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CString},
    panic::catch_unwind,
    sync::{
        atomic::{AtomicI32, Ordering},
        Mutex,
    },
};

#[derive(Default)]
struct Workspace {
    choices: Vec<Choice>,
    active: Option<Session>,
    bounds: Option<(Rect, Rect)>,
    allow_remote: bool,
    #[cfg(feature = "flutter")]
    remote: Option<layout::windows::Pair>,
}

static DESKTOP: Mutex<Option<Workspace>> = Mutex::new(None);

// A separate service process has no local picker and must not claim a layout.
// The signed preset is published only after Windows successfully arranged it.
const UNSET: i32 = i32::MIN;
static PRESET: AtomicI32 = AtomicI32::new(UNSET);

const CAP_COMPOSE_TEXTPASTE: u32 = 1 << 0;

#[cfg(feature = "flutter")]
fn stage_supported() -> bool {
    use crate::virtual_display_manager as manager;
    manager::get_cur_device_string() == manager::RUSTDESK_IDD_DEVICE_STRING
        && manager::is_virtual_display_supported()
        && crate::platform::is_installed()
        && crate::platform::windows::is_self_service_running()
}

pub(crate) fn preset() -> i32 {
    PRESET.load(Ordering::Relaxed)
}

pub(crate) fn attach_layout(additions: &mut String, display_count: usize) {
    merge_layout(additions, display_count, preset());
    let mut map = if additions.is_empty() {
        serde_json::Map::new()
    } else if let Ok(Value::Object(map)) = serde_json::from_str(additions) {
        map
    } else {
        return;
    };
    // Focus, window cards, text insertion, layout, adaptive windows, PNG paste, selection copy.
    map.insert(
        "ruang_caps_v1".into(),
        Value::from(1 | 2 | 8 | 64 | 128 | 256 | 512),
    );
    if let (Some(sha), Some(number)) = (
        option_env!("RUANG_GIT_SHA"),
        option_env!("RUANG_BUILD_NUM").and_then(|n| n.parse::<u32>().ok()),
    ) {
        map.insert("ruang_host_sha".into(), Value::from(sha));
        map.insert("ruang_host_build".into(), Value::from(number));
        let capabilities = if cfg!(feature = "flutter") {
            CAP_COMPOSE_TEXTPASTE
        } else {
            0
        };
        map.insert("ruang_caps_v2".into(), Value::from(capabilities));
        #[cfg(feature = "flutter")]
        map.insert("ruang_snip_png_v1".into(), Value::Bool(true));
        #[cfg(feature = "flutter")]
        map.insert("ruang_pins_v1".into(), Value::Bool(true));
        #[cfg(feature = "flutter")]
        map.insert("ruang_front_v1".into(), Value::Bool(true));
        #[cfg(feature = "flutter")]
        map.insert("ruang_pace_v1".into(), Value::Bool(true));
        #[cfg(feature = "flutter")]
        if map.get("idd_impl").and_then(Value::as_str) == Some("rustdesk_idd") && stage_supported()
        {
            map.insert("ruang_stage_resize_v1".into(), Value::Bool(true));
        }
    }
    *additions = Value::Object(map).to_string();
}

fn merge_layout(additions: &mut String, display_count: usize, preset: i32) {
    let hint = match preset {
        -13 | -11 | 0 | 11 | 13 if display_count == 1 => preset,
        -13 | -11 | 0 | 11 | 13 => 0,
        _ => return,
    };
    let mut map = if additions.is_empty() {
        serde_json::Map::new()
    } else if let Ok(Value::Object(map)) = serde_json::from_str(additions) {
        map
    } else {
        return;
    };
    map.insert("ruang_layout".into(), Value::from(hint));
    *additions = Value::Object(map).to_string();
}

impl Workspace {
    fn stop(&mut self) -> Result<(), String> {
        self.bounds = None;
        if let Some(mut active) = self.active.take() {
            PRESET.store(0, Ordering::Relaxed);
            active.restore()?;
        }
        Ok(())
    }

    fn start(&mut self, first: i32, second: i32) -> Result<Value, String> {
        #[cfg(feature = "flutter")]
        if self.remote.is_some() {
            return Err("Pulihkan tata letak iPad terlebih dahulu.".into());
        }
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
        PRESET.store(size, Ordering::Relaxed);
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
            5 if (0..=2).contains(&a) => {
                if a != 2 {
                    self.allow_remote = a == 1;
                    #[cfg(feature = "flutter")]
                    if !self.allow_remote {
                        if let Some(mut pair) = self.remote.take() {
                            pair.restore()?;
                        }
                    }
                }
                Ok(Value::Bool(self.allow_remote))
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
    fn display_hint_is_optional_preserves_metadata_and_clears_on_multi_monitor() {
        let mut data = String::new();
        merge_layout(&mut data, 1, UNSET);
        assert!(data.is_empty());
        merge_layout(&mut data, 1, -11);
        assert_eq!(data, r#"{"ruang_layout":-11}"#);
        let mut data = r#"{"idd_impl":"rustdesk_idd"}"#.to_owned();
        for (count, input, expected) in [(1, 13, 13), (2, 13, 0), (1, 0, 0)] {
            merge_layout(&mut data, count, input);
            assert_eq!(
                serde_json::from_str::<Value>(&data).unwrap(),
                json!({"idd_impl": "rustdesk_idd", "ruang_layout": expected})
            );
        }
    }

    #[test]
    fn empty_picker_never_accepts_arbitrary_window_ids() {
        let mut w = Workspace::default();
        assert!(w.start(99999, -1).is_err());
        assert!(w.arrange(2, 11, 56, -1, 0).is_err());
        assert!(w.stop().is_ok());
    }

    #[test]
    fn ruang_capabilities_and_layout_permission_are_separate() {
        let mut data = r#"{"idd_impl":"legacy"}"#.to_owned();
        attach_layout(&mut data, 2);
        let info: Value = serde_json::from_str(&data).unwrap();
        assert_eq!(info["ruang_caps_v1"], 971);
        assert!(info.get("ruang_stage_resize_v1").is_none());
        if let (Some(sha), Some(build)) =
            (option_env!("RUANG_GIT_SHA"), option_env!("RUANG_BUILD_NUM"))
        {
            assert_eq!(info["ruang_host_sha"], sha);
            assert_eq!(info["ruang_host_build"], build.parse::<u32>().unwrap());
            assert_eq!(info["ruang_caps_v2"], u32::from(cfg!(feature = "flutter")));
            #[cfg(feature = "flutter")]
            assert_eq!(info["ruang_snip_png_v1"], true);
            #[cfg(feature = "flutter")]
            assert_eq!(info["ruang_pace_v1"], true);
        }
        assert_eq!(info["idd_impl"], "legacy");
        let mut w = Workspace::default();
        for (op, expected) in [(2, false), (1, true), (2, true), (0, false)] {
            assert_eq!(w.call(5, op, 0, 0, 0), Ok(json!(expected)));
        }
        assert!(w.call(5, 3, 0, 0, 0).is_err());
        assert_eq!(Workspace::default().call(5, 2, 0, 0, 0), Ok(json!(false)));
    }
}
