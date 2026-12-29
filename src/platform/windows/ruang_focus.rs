//! Inspect only focus metadata. In particular, do not invoke Value or GetText.
use super::{
    super::layout::windows::{AppProfile, FocusWindow, Shelf},
    compose,
    text::set_ruang_text_private_sync,
};
use crate::{
    clipboard::set_ruang_image_sync, portable_service::client as portable,
    server::input_service::ruang_insert,
};
use serde_json::{json, Value};
use std::{sync::Mutex, thread, time::Duration};
use uuid::Uuid;
use winapi::um::winuser::{
    GetAsyncKeyState, GetClipboardSequenceNumber, GetForegroundWindow, GetWindowThreadProcessId,
    INPUT_u, SendInput, INPUT, INPUT_KEYBOARD, KEYBDINPUT, KEYEVENTF_KEYUP, VK_CONTROL, VK_LBUTTON,
    VK_LWIN, VK_MENU, VK_RBUTTON, VK_RWIN, VK_SHIFT,
};
use windows::Win32::{
    Foundation::{POINT, RECT},
    System::{
        Com::{
            CoCreateInstance, CoInitializeEx, CoUninitialize, CLSCTX_INPROC_SERVER,
            COINIT_MULTITHREADED,
        },
        Variant::VT_BOOL,
    },
    UI::Accessibility::{
        AutomationElementMode_Full, CUIAutomation8, IUIAutomation2, IUIAutomationCacheRequest,
        IUIAutomationElement, IUIAutomationTextPattern, TreeScope_Element,
        UIA_BoundingRectanglePropertyId, UIA_ControlTypePropertyId, UIA_HasKeyboardFocusPropertyId,
        UIA_IsEnabledPropertyId, UIA_IsOffscreenPropertyId, UIA_IsPasswordPropertyId,
        UIA_ProcessIdPropertyId,
        IUIAutomationValuePattern, UIA_DocumentControlTypeId, UIA_EditControlTypeId,
        UIA_IsReadOnlyAttributeId, UIA_TextPatternId, UIA_ValuePatternId,
    },
};

#[test]
fn ruang_focus_metadata_properties_are_available_in_one_uia_request() {
    // Test against the desktop root only. No app text or user input is read.
    let mut focus = Focus::new();
    let (api, request) = focus.metadata().expect("UI Automation cache");
    unsafe {
        let root = api.GetRootElementBuildCache(request).expect("root metadata");
        assert!(root.CachedControlType().is_ok());
        assert!(root.CachedProcessId().is_ok());
        assert!(root.CachedHasKeyboardFocus().is_ok());
        assert!(root.CachedIsPassword().is_ok());
        assert!(root.CachedIsEnabled().is_ok());
        assert!(root.CachedIsOffscreen().is_ok());
        assert!(root.CachedBoundingRectangle().is_ok());
    }
}

struct Target {
    element: IUIAutomationElement,
    token: String,
    field: String,
    profile: AppProfile,
}

pub(super) struct Focus {
    api: Option<IUIAutomation2>,
    request: Option<IUIAutomationCacheRequest>,
    target: Option<Target>,
    initialized: bool,
}

impl Drop for Focus {
    fn drop(&mut self) {
        self.target = None;
        self.request = None;
        self.api = None;
        if self.initialized {
            unsafe { CoUninitialize() };
        }
    }
}

impl Focus {
    pub(super) fn copy_source(
        &mut self,
        shelf: &Mutex<Shelf>,
    ) -> Option<(isize, u32, AppProfile, IUIAutomationElement)> {
        let (api, request) = self.metadata()?;
        let mut pid = 0;
        let (hwnd, element) = unsafe {
            let hwnd = GetForegroundWindow();
            if GetWindowThreadProcessId(hwnd, &mut pid) == 0 || pid == std::process::id() {
                return None;
            }
            let element = api.GetFocusedElementBuildCache(request).ok()?;
            if element.CachedProcessId().ok()? as u32 != pid
                || !element.CachedHasKeyboardFocus().ok()?.as_bool()
                || !element.CachedIsEnabled().ok()?.as_bool()
                || element.CachedIsOffscreen().ok()?.as_bool()
                || element.CachedIsPassword().ok()?.as_bool()
            {
                return None;
            }
            (hwnd as isize, element)
        };
        let (_, profile) = shelf.lock().unwrap().focus_window(hwnd, pid)?;
        Some((hwnd, pid, profile, element))
    }

    pub(super) fn same_source(
        &mut self,
        shelf: &Mutex<Shelf>,
        source: &(isize, u32, AppProfile, IUIAutomationElement),
    ) -> Option<bool> {
        let (hwnd, pid, profile, element) = self.copy_source(shelf)?;
        Some(
            (hwnd, pid, profile) == (source.0, source.1, source.2)
                && unsafe {
                    self.automation()?
                        .CompareElements(&source.3, &element)
                        .ok()?
                        .as_bool()
                },
        )
    }

    pub(super) fn compose(
        &mut self,
        shelf: &Mutex<Shelf>,
        token: &str,
        field: &str,
        text: &str,
        restore: bool,
        current: &impl Fn() -> bool,
    ) -> Option<Value> {
        let target = self.target.as_ref()?;
        let shift = target.profile.shift_paste();
        if target.token != token || target.field != field || !compose::valid_text(text, shift) {
            return None;
        }
        let hwnd = unsafe { GetForegroundWindow() };
        let ready = || {
            current()
                && !portable::running()
                && !hwnd.is_null()
                && unsafe {
                    GetForegroundWindow() == hwnd
                        && [
                            VK_CONTROL,
                            VK_MENU,
                            VK_SHIFT,
                            VK_LWIN,
                            VK_RWIN,
                            VK_LBUTTON,
                            VK_RBUTTON,
                            i32::from(b'V'),
                        ]
                        .iter()
                        .all(|key| GetAsyncKeyState(*key) >= 0)
                }
        };
        let mut verified = || {
            ready()
                && self
                    .probe(shelf, None, Some(field), &ready)
                    .is_some_and(|v| {
                        v["state"] == "editable" && v["token"] == token && v["field"] == field
                    })
        };
        if !verified() {
            return None;
        }
        let restored = set_ruang_text_private_sync(text, restore, &ready, |sequence| {
            verified()
                && ready()
                && unsafe { GetClipboardSequenceNumber() } == sequence
                && send_chord(b'V', shift)
        })?;
        Some(json!({"pasted":true,"restored":restored}))
    }

    pub(super) fn image_paste(
        &mut self,
        shelf: &Mutex<Shelf>,
        token: Option<&str>,
        field: Option<&str>,
        pixels: image::RgbaImage,
        current: &impl Fn() -> bool,
        commit: impl FnOnce(),
    ) -> Option<Value> {
        let (token, field) = match (token, field) {
            (None, None) => {
                set_ruang_image_sync(pixels, current)?;
                commit();
                return current().then(|| json!({"pasted": false}));
            }
            (Some(token), Some(field)) => (token, field),
            _ => return None,
        };
        let target = self.target.as_ref()?;
        if target.token != token || target.field != field || target.profile == AppProfile::Terminal
        {
            return None;
        }
        let hwnd = unsafe { GetForegroundWindow() };
        let ready = || {
            current()
                && !portable::running()
                && !hwnd.is_null()
                && unsafe {
                    GetForegroundWindow() == hwnd
                        && [
                            VK_CONTROL,
                            VK_MENU,
                            VK_SHIFT,
                            VK_LWIN,
                            VK_RWIN,
                            VK_LBUTTON,
                            VK_RBUTTON,
                            b'V' as i32,
                        ]
                        .iter()
                        .all(|key| GetAsyncKeyState(*key) >= 0)
                }
        };
        checked_image_paste(
            || {
                ready()
                    && self
                        .probe(shelf, None, Some(field), &ready)
                        .is_some_and(|reply| {
                            reply["state"] == "editable"
                                && reply["token"] == token
                                && reply["field"] == field
                        })
            },
            || {
                let sequence = set_ruang_image_sync(pixels, &ready)?;
                commit();
                Some(sequence)
            },
            |sequence| {
                ready()
                    && unsafe { GetClipboardSequenceNumber() } == sequence
                    && send_control_letter(b'V')
            },
        )
    }

    pub(super) fn insert(
        &mut self,
        shelf: &Mutex<Shelf>,
        token: &str,
        field: &str,
        mut text: &str,
        current: &impl Fn() -> bool,
        allowed: impl Fn() -> bool,
    ) -> Option<Value> {
        // RustDesk's Windows text path emits one Unicode character at a time.
        // Check the actual focused element again during long, explicit inserts.
        while !text.is_empty() {
            if !current() || portable::running() {
                return None;
            }
            let target = self.target.as_ref()?;
            if target.token != token
                || target.field != field
                || target.profile == AppProfile::Terminal
            {
                return None;
            }
            let hwnd = unsafe { GetForegroundWindow() };
            let verified = self.probe(shelf, None, Some(field), current)?;
            if verified["state"] != "editable" || verified["token"] != token {
                return None;
            }
            let length = text.char_indices().nth(256).map_or(text.len(), |(i, _)| i);
            let (batch, rest) = text.split_at(length);
            if !ruang_insert(batch, || {
                allowed()
                    && unsafe {
                        GetForegroundWindow() == hwnd
                            && [
                                VK_CONTROL, VK_MENU, VK_SHIFT, VK_LWIN, VK_RWIN, VK_LBUTTON,
                                VK_RBUTTON,
                            ]
                            .iter()
                            .all(|key| GetAsyncKeyState(*key) >= 0)
                    }
            }) {
                return None;
            }
            text = rest;
        }
        Some(json!({}))
    }

    pub(super) fn new() -> Self {
        Self {
            api: None,
            request: None,
            target: None,
            initialized: false,
        }
    }

    // Reuse the shape of the request, never a previous focus snapshot.
    // Leave names, text, values and descendants out. Each call still obtains
    // a live element for the independent identity and writability checks.
    fn metadata(&mut self) -> Option<(&IUIAutomation2, &IUIAutomationCacheRequest)> {
        if self.request.is_none() {
            let api = self.automation()?;
            let request = unsafe {
                let r = api.CreateCacheRequest().ok()?;
                r.SetTreeScope(TreeScope_Element).ok()?;
                r.SetAutomationElementMode(AutomationElementMode_Full).ok()?;
                for property in [
                    UIA_ProcessIdPropertyId,
                    UIA_HasKeyboardFocusPropertyId,
                    UIA_IsEnabledPropertyId,
                    UIA_IsOffscreenPropertyId,
                    UIA_IsPasswordPropertyId,
                    UIA_ControlTypePropertyId,
                    UIA_BoundingRectanglePropertyId,
                ] {
                    r.AddProperty(property).ok()?;
                }
                r
            };
            self.request = Some(request);
        }
        Some((self.api.as_ref()?, self.request.as_ref()?))
    }

    fn automation(&mut self) -> Option<&IUIAutomation2> {
        if !self.initialized {
            unsafe { CoInitializeEx(None, COINIT_MULTITHREADED) }
                .ok()
                .ok()?;
            self.initialized = true;
        }
        if self.api.is_none() {
            unsafe {
                let api: IUIAutomation2 =
                    CoCreateInstance(&CUIAutomation8, None, CLSCTX_INPROC_SERVER).ok()?;
                api.SetConnectionTimeout(120).ok()?;
                api.SetTransactionTimeout(120).ok()?;
                self.api = Some(api);
            }
        }
        self.api.as_ref()
    }

    pub(super) fn probe(
        &mut self,
        shelf: &Mutex<Shelf>,
        click: Option<(i32, i32)>,
        field: Option<&str>,
        current: &impl Fn() -> bool,
    ) -> Option<Value> {
        let previous = self.target.take();
        let verify = match field {
            Some(key) => Some(previous.as_ref().filter(|p| p.field == key)?),
            None if click.is_some() => None,
            None => return None,
        };
        // User32 returns from SendInput before the destination processes the click.
        if click.is_some() && verify.is_none() {
            thread::sleep(Duration::from_millis(40));
            if !current() {
                return None;
            }
            let hwnd = unsafe { GetForegroundWindow() };
            let active =
                || current() && !portable::running() && unsafe { GetForegroundWindow() == hwnd };
            return confirm_click(&active, || self.inspect(shelf, click, None, &active));
        }
        self.inspect(shelf, click, verify, current)
    }

    fn inspect(
        &mut self,
        shelf: &Mutex<Shelf>,
        click: Option<(i32, i32)>,
        verify: Option<&Target>,
        current: &impl Fn() -> bool,
    ) -> Option<Value> {
        let (api, request) = self.metadata()?;
        if !current() {
            return None;
        }
        let hwnd = unsafe { GetForegroundWindow() };
        let mut pid = 0;
        if unsafe { GetWindowThreadProcessId(hwnd, &mut pid) } == 0 || pid == std::process::id() {
            return None;
        }
        let element = unsafe { api.GetFocusedElementBuildCache(request).ok()? };
        let bounds = unsafe {
            if element.CachedProcessId().ok()? as u32 != pid
                || !element.CachedHasKeyboardFocus().ok()?.as_bool()
                || !element.CachedIsEnabled().ok()?.as_bool()
                || element.CachedIsOffscreen().ok()?.as_bool()
            {
                return None;
            }
            if element.CachedIsPassword().ok()?.as_bool() {
                return Some(json!({"state":"protected"}));
            }
            let kind = element.CachedControlType().ok()?;
            if kind != UIA_EditControlTypeId && kind != UIA_DocumentControlTypeId {
                return None;
            }
            let rect = element.CachedBoundingRectangle().ok()?;
            if let Some((x, y)) = click {
                if x < rect.left || x >= rect.right || y < rect.top || y >= rect.bottom {
                    return None;
                }
                // Chromium frequently reports a Text descendant as the hit target.
                let mut hit = api.ElementFromPoint(POINT { x, y }).ok()?;
                let walker = api.RawViewWalker().ok()?;
                let mut steps = 0;
                while !api.CompareElements(&hit, &element).ok()?.as_bool() {
                    if steps == 5 {
                        return None;
                    }
                    hit = walker.GetParentElement(&hit).ok()?;
                    steps += 1;
                }
            }
            if let Some(target) = verify {
                if !api
                    .CompareElements(&element, &target.element)
                    .ok()?
                    .as_bool()
                {
                    return None;
                }
            }
            if read_only(&element)? {
                return Some(json!({"state":"readonly"}));
            }
            if !current()
                || GetForegroundWindow() != hwnd
                || !api
                    .CompareElements(&element, &api.GetFocusedElement().ok()?)
                    .ok()?
                    .as_bool()
            {
                return None;
            }
            rect
        };
        let (window, profile) = shelf.lock().unwrap().focus_window(hwnd as isize, pid)?;
        if !current() || verify.is_some_and(|t| t.profile != profile) {
            return None;
        }
        let token = match window {
            FocusWindow::KeyboardOnly if click.is_some() && verify.is_none() => {
                return editable_reply(bounds, None);
            }
            FocusWindow::Token(token) if !verify.is_some_and(|t| t.token != token) => token,
            _ => return None,
        };
        let field = verify
            .map(|t| t.field.clone())
            .unwrap_or_else(|| Uuid::new_v4().to_string());
        let mut data = editable_reply(bounds, Some((&token, &field)))?;
        if profile == AppProfile::Terminal {
            data["profile"] = json!("terminal");
        }
        self.target = Some(Target {
            element,
            token,
            field,
            profile,
        });
        Some(data)
    }
}

fn checked_image_paste(
    mut verified: impl FnMut() -> bool,
    write: impl FnOnce() -> Option<u32>,
    paste: impl FnOnce(u32) -> bool,
) -> Option<Value> {
    if !verified() {
        return None;
    }
    let sequence = write()?;
    // Encoding the bitmap may take long enough for a different field in
    // the same foreground window to gain focus. Never retry a paste.
    (verified() && paste(sequence)).then(|| json!({"pasted": true}))
}

pub(super) fn send_control_letter(letter: u8) -> bool {
    send_chord(letter, false)
}

fn send_chord(letter: u8, shift: bool) -> bool {
    // One ordered batch, with the same event marker as RustDesk's Enigo.
    // Enigo's key_click does not report whether Windows accepted the keys.
    fn key(code: u16, flags: u32) -> INPUT {
        let mut u = INPUT_u::default();
        unsafe {
            *u.ki_mut() = KEYBDINPUT {
                wVk: code,
                wScan: 0,
                dwFlags: flags,
                time: 0,
                dwExtraInfo: enigo::ENIGO_INPUT_EXTRA_VALUE,
            };
        }
        INPUT {
            type_: INPUT_KEYBOARD,
            u,
        }
    }
    let mut chord = vec![VK_CONTROL as u16];
    if shift {
        chord.push(VK_SHIFT as u16);
    }
    chord.push(u16::from(letter));
    let mut keys: Vec<_> = chord
        .iter()
        .map(|&code| key(code, 0))
        .chain(chord.iter().rev().map(|&code| key(code, KEYEVENTF_KEYUP)))
        .collect();
    let send = |events: &mut [INPUT]| unsafe {
        SendInput(
            events.len() as u32,
            events.as_mut_ptr(),
            std::mem::size_of::<INPUT>() as i32,
        )
    };
    let sent = send(&mut keys) as usize;
    if (1..keys.len()).contains(&sent) {
        // Only release keys that were pressed. Never repeat the shortcut.
        let start = sent.max(keys.len() - sent);
        let releases = &mut keys[start..];
        if send(releases) != releases.len() as u32 {
            hbb_common::log::trace!("Ruang could not release all shortcut keys");
        }
    }
    shortcut_issued(sent, keys.len())
}

fn shortcut_issued(sent: usize, total: usize) -> bool {
    // The letter is the final key-down. A short batch missing only releases
    // can already have initiated the paste, even if release cleanup failed.
    sent >= total / 2
}

fn confirm_click(
    current: &impl Fn() -> bool,
    mut inspect: impl FnMut() -> Option<Value>,
) -> Option<Value> {
    if !current() {
        return None;
    }
    // A provider may publish the new focus after the mouse-up. Never retry
    // a definitive response (including a password or read-only field).
    let mut result = inspect();
    if result.is_none() && current() {
        thread::sleep(Duration::from_millis(75));
        result = current().then(inspect).flatten();
    }
    result.filter(|_| current())
}

fn editable_reply(bounds: RECT, target: Option<(&str, &str)>) -> Option<Value> {
    let mut data = json!({
        "state":"editable",
        "x":bounds.left, "y":bounds.top,
        "w":bounds.right.checked_sub(bounds.left)?,
        "h":bounds.bottom.checked_sub(bounds.top)?,
    });
    if let Some((token, field)) = target {
        data["token"] = Value::from(token);
        data["field"] = Value::from(field);
    } else {
        data["keyboardOnly"] = Value::Bool(true);
    }
    Some(data)
}

fn read_only(element: &IUIAutomationElement) -> Option<bool> {
    unsafe {
        if let Ok(pattern) =
            element.GetCurrentPatternAs::<IUIAutomationValuePattern>(UIA_ValuePatternId)
        {
            return Some(pattern.CurrentIsReadOnly().ok()?.as_bool());
        }
        let pattern = element
            .GetCurrentPatternAs::<IUIAutomationTextPattern>(UIA_TextPatternId)
            .ok()?;
        let flag = pattern
            .DocumentRange()
            .ok()?
            .GetAttributeValue(UIA_IsReadOnlyAttributeId)
            .ok()?;
        if flag.vt() != VT_BOOL {
            return None;
        }
        bool::try_from(&flag).ok()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ruang_shortcut_counts_the_letter_down_even_if_key_up_is_partial() {
        for (total, letter_down) in [(4, 2), (6, 3)] {
            for sent in 0..=total {
                assert_eq!(shortcut_issued(sent, total), sent >= letter_down);
            }
        }
    }

    #[test]
    fn ruang_image_paste_rechecks_focus_and_never_retries() {
        let mut writes = 0;
        let mut pastes = 0;
        for (first, second, clipboard, seq, ok) in [
            (false, true, Some(12), 12, false),
            (true, true, None, 12, false),
            (true, false, Some(12), 12, false),
            (true, true, Some(12), 13, false),
            (true, true, Some(12), 12, true),
        ] {
            let mut checks = [first, second].into_iter();
            let result = checked_image_paste(
                || checks.next().unwrap(),
                || {
                    writes += 1;
                    clipboard
                },
                |written| {
                    pastes += 1;
                    written == seq
                },
            );
            assert_eq!(result, ok.then(|| json!({"pasted": true})));
        }
        assert_eq!(writes, 4);
        assert_eq!(pastes, 2);
    }

    #[test]
    fn verified_edit_outside_layout_allows_only_keyboard() {
        let bounds = RECT {
            left: -40,
            top: 10,
            right: 120,
            bottom: 38,
        };
        assert_eq!(
            editable_reply(bounds, None),
            Some(json!({
                "state":"editable", "keyboardOnly":true, "x":-40, "y":10, "w":160, "h":28
            }))
        );
        assert_eq!(
            editable_reply(bounds, Some(("window", "field"))),
            Some(json!({
                "state":"editable", "token":"window", "field":"field",
                "x":-40, "y":10, "w":160, "h":28
            }))
        );
    }

    #[test]
    fn delayed_focus_requires_a_still_authorized_click() {
        let hit = json!({"state":"editable","keyboardOnly":true});
        let mut events = [None, Some(hit.clone())].into_iter();
        assert_eq!(
            confirm_click(&|| true, || events.next().flatten()),
            Some(hit.clone())
        );
        let active = std::cell::Cell::new(true);
        assert_eq!(
            confirm_click(&|| active.get(), || {
                if active.replace(false) {
                    None
                } else {
                    Some(hit.clone())
                }
            }),
            None
        );
        active.set(true);
        let revoked = confirm_click(&|| active.get(), || {
            active.set(false);
            Some(hit.clone())
        });
        assert!(revoked.is_none());
    }
}
