//! Inspect only focus metadata. In particular, do not invoke Value or GetText.
use super::Shelf;
use crate::{portable_service::client as portable, server::input_service::ruang_insert};
use serde_json::{json, Value};
use std::{thread, time::Duration};
use uuid::Uuid;
use winapi::um::winuser::{
    GetAsyncKeyState, GetForegroundWindow, GetWindowThreadProcessId, VK_CONTROL, VK_LBUTTON,
    VK_LWIN, VK_MENU, VK_RBUTTON, VK_RWIN, VK_SHIFT,
};
use windows::Win32::{
    Foundation::POINT,
    System::{
        Com::{
            CoCreateInstance, CoInitializeEx, CoUninitialize, CLSCTX_INPROC_SERVER,
            COINIT_MULTITHREADED,
        },
        Variant::VT_BOOL,
    },
    UI::Accessibility::{
        CUIAutomation8, IUIAutomation2, IUIAutomationElement, IUIAutomationTextPattern,
        IUIAutomationValuePattern, UIA_DocumentControlTypeId, UIA_EditControlTypeId,
        UIA_IsReadOnlyAttributeId, UIA_TextPatternId, UIA_ValuePatternId,
    },
};

struct Target {
    element: IUIAutomationElement,
    token: String,
    field: String,
}

pub(super) struct Focus {
    api: Option<IUIAutomation2>,
    target: Option<Target>,
    initialized: bool,
}

impl Drop for Focus {
    fn drop(&mut self) {
        self.target = None;
        self.api = None;
        if self.initialized {
            unsafe { CoUninitialize() };
        }
    }
}

impl Focus {
    pub(super) fn insert(
        &mut self,
        shelf: &mut Shelf,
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
            if target.token != token || target.field != field {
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
            target: None,
            initialized: false,
        }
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
        shelf: &mut Shelf,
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
        if click.is_some() {
            thread::sleep(Duration::from_millis(40));
        }
        let api = self.automation()?;
        if !current() {
            return None;
        }
        let hwnd = unsafe { GetForegroundWindow() };
        let mut pid = 0;
        if unsafe { GetWindowThreadProcessId(hwnd, &mut pid) } == 0 || pid == std::process::id() {
            return None;
        }
        let element = unsafe { api.GetFocusedElement().ok()? };
        let bounds = unsafe {
            if element.CurrentProcessId().ok()? as u32 != pid
                || !element.CurrentHasKeyboardFocus().ok()?.as_bool()
                || !element.CurrentIsEnabled().ok()?.as_bool()
                || element.CurrentIsOffscreen().ok()?.as_bool()
            {
                return None;
            }
            if element.CurrentIsPassword().ok()?.as_bool() {
                return Some(json!({"state":"protected"}));
            }
            let kind = element.CurrentControlType().ok()?;
            if kind != UIA_EditControlTypeId && kind != UIA_DocumentControlTypeId {
                return None;
            }
            let rect = element.CurrentBoundingRectangle().ok()?;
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
        let token = shelf.foreground_token(hwnd as isize)?;
        if verify.is_some_and(|t| t.token != token) || !current() {
            return None;
        }
        let field = verify
            .map(|t| t.field.clone())
            .unwrap_or_else(|| Uuid::new_v4().to_string());
        let data = json!({
            "state":"editable", "token":token, "field":field,
            "x":bounds.left, "y":bounds.top,
            "w":bounds.right.checked_sub(bounds.left)?,
            "h":bounds.bottom.checked_sub(bounds.top)?,
        });
        self.target = Some(Target {
            element,
            token,
            field,
        });
        Some(data)
    }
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
