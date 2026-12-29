//! Remote selection deliberately bypasses the local title-bearing picker.
use super::{
    super::{Workspace, DESKTOP},
    identity, physical, selectable, selectable_state, visible, Bounds, EnumWindows,
    GetForegroundWindow, GetMonitorInfoW, GetWindowLongW, GetWindowPlacement, GetWindowRect,
    Identity, IsIconic, Monitor, MonitorFromWindow, Placement, Rect, Session, SetForegroundWindow,
    Window,
};
use crate::{
    platform::windows::{get_process_executable_path, is_elevated},
    virtual_display_manager::rustdesk_idd,
};
use base::message_proto::DisplayInfo;
use serde_json::{json, Value};
use std::{
    cmp::Reverse,
    mem, thread,
    time::{Duration, Instant},
};
use uuid::Uuid;
use winapi::um::winuser::{
    ShowWindowAsync, GWL_EXSTYLE, GWL_STYLE, SW_RESTORE, WS_CHILD, WS_EX_NOACTIVATE,
    WS_EX_TOOLWINDOW, WS_VISIBLE,
};
use windows::Win32::{
    Foundation::{CloseHandle, FILETIME},
    System::Threading::{GetProcessTimes, OpenProcess, PROCESS_QUERY_LIMITED_INFORMATION},
};

const MAX_CARDS: usize = 48;
const TOKEN_TTL: Duration = Duration::from_secs(60);

fn stage_rightmost(left: i32, others: impl IntoIterator<Item = (i32, usize)>) -> bool {
    others.into_iter().all(|(x, width)| {
        i32::try_from(width)
            .ok()
            .and_then(|w| x.checked_add(w))
            .is_some_and(|right| right <= left)
    })
}

fn stage_matches(
    display: &DisplayInfo,
    from: (i32, i32),
    name: &str,
    origin: (i32, i32),
    size: (usize, usize),
    online: bool,
) -> bool {
    online
        && display.online
        && !name.is_empty()
        && display.name == name
        && display.x >= 0
        && display.y >= 0
        && origin == (display.x, display.y)
        && from.0 > 0
        && from.1 > 0
        && (display.width, display.height) == from
        && size == (from.0 as usize, from.1 as usize)
}

fn application(pid: u32) -> &'static str {
    let path = get_process_executable_path(pid).ok();
    let base = path
        .as_deref()
        .and_then(|p| p.file_stem())
        .and_then(|s| s.to_str());
    match base.unwrap_or_default().to_ascii_lowercase().as_str() {
        "codex" => "Codex",
        "claude" => "Claude",
        "gemini" => "Gemini",
        "chatgpt" => "ChatGPT",
        "chrome" => "Chrome",
        "msedge" => "Edge",
        "firefox" => "Firefox",
        "brave" => "Brave",
        "code" => "VS Code",
        "cursor" => "Cursor",
        "windowsterminal" | "conhost" | "openconsole" | "wezterm-gui" | "alacritty" | "mintty" => {
            "Terminal"
        }
        "notepad" => "Notepad",
        "explorer" => "Explorer",
        "winword" => "Word",
        "excel" => "Excel",
        "powerpnt" => "PowerPoint",
        "devenv" => "Visual Studio",
        "obsidian" => "Obsidian",
        "notion" => "Notion",
        "slack" => "Slack",
        "discord" => "Discord",
        "telegram" => "Telegram",
        "spotify" => "Spotify",
        "mspaint" => "Paint",
        "photoshop" => "Photoshop",
        "resolve" => "DaVinci Resolve",
        _ => "App",
    }
}

fn created(pid: u32) -> Option<u64> {
    unsafe {
        let handle = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid).ok()?;
        let mut start = FILETIME::default();
        let result = GetProcessTimes(
            handle,
            &mut start,
            &mut FILETIME::default(),
            &mut FILETIME::default(),
            &mut FILETIME::default(),
        );
        CloseHandle(handle).ok()?;
        result.ok()?;
        Some((start.dwHighDateTime as u64) << 32 | start.dwLowDateTime as u64)
    }
}

fn bounds(hwnd: isize) -> Option<Rect> {
    let mut r = Bounds::default();
    if unsafe { GetWindowRect(hwnd, &mut r) } == 0 {
        return None;
    }
    r.rect().ok()
}

fn normal_bounds(hwnd: isize) -> Option<Rect> {
    let mut placement = Placement {
        size: mem::size_of::<Placement>() as u32,
        ..Default::default()
    };
    if unsafe { GetWindowPlacement(hwnd, &mut placement) } == 0 {
        return None;
    }
    placement.normal.rect().ok()
}

fn area(rect: Rect) -> Value {
    json!({"x":rect.x, "y":rect.y, "w":rect.w, "h":rect.h})
}

#[derive(PartialEq, Eq)]
struct Pin {
    hwnd: isize,
    id: Identity,
    created: u64,
    monitor: isize,
    screen: Rect,
}

impl Pin {
    fn inspect(hwnd: isize) -> Option<Self> {
        if !selectable(hwnd) {
            return None;
        }
        Self::inspect_visible(hwnd)
    }

    fn inspect_visible(hwnd: isize) -> Option<Self> {
        let id = identity(hwnd)?;
        if matches!(
            id.class.as_str(),
            "Shell_TrayWnd"
                | "Shell_SecondaryTrayWnd"
                | "WorkerW"
                | "Progman"
                | "Windows.UI.Core.CoreWindow"
                | "#32769"
        ) || is_elevated(Some(id.pid)).unwrap_or(true)
        {
            return None;
        }
        let monitor = unsafe { MonitorFromWindow(hwnd, 0) };
        let mut info = Monitor {
            size: mem::size_of::<Monitor>() as u32,
            ..Default::default()
        };
        if monitor == 0 || unsafe { GetMonitorInfoW(monitor, &mut info) } == 0 {
            return None;
        }
        Some(Self {
            hwnd,
            created: created(id.pid)?,
            id,
            monitor,
            screen: info.screen.rect().ok()?,
        })
    }

    fn current(&self) -> bool {
        Pin::inspect(self.hwnd).as_ref() == Some(self)
    }

    fn same_display(pins: &[Pin]) -> bool {
        match pins {
            [_] => true,
            [a, b] => a.hwnd != b.hwnd && a.monitor == b.monitor && a.screen == b.screen,
            _ => false,
        }
    }
}

struct Card {
    pin: Pin,
    token: String,
    issued: Instant,
    window_id: String,
    label: String,
    minimized: bool,
    last_active: Option<Instant>,
}

impl Card {
    fn fresh(&self) -> bool {
        self.issued.elapsed() < TOKEN_TTL
    }
}

#[path = "ruang_stage.rs"]
mod stage;

pub(crate) struct Shelf {
    stage: Option<stage::Lease>,
    owner: Uuid,
    cards: Vec<Card>,
}

pub(crate) enum FocusWindow {
    KeyboardOnly,
    Token(String),
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub(crate) enum AppProfile {
    Standard,
    CopySafe,
    Explorer,
    Terminal,
}

impl AppProfile {
    fn detect(application: &str, class: &str) -> Self {
        if application == "Terminal"
            || matches!(
                class,
                "ConsoleWindowClass" | "CASCADIA_HOSTING_WINDOW_CLASS"
            )
        {
            Self::Terminal
        } else if application == "Explorer" && class == "CabinetWClass" {
            Self::Explorer
        } else if matches!(application, "Notepad" | "Paint") {
            Self::CopySafe
        } else {
            Self::Standard
        }
    }

    pub(crate) fn shift_paste(self) -> bool {
        self == Self::Terminal
    }

    pub(crate) fn allow_ctrl_c(self) -> bool {
        matches!(self, Self::CopySafe | Self::Explorer)
    }
}

impl Shelf {
    pub(crate) fn new() -> Self {
        Self {
            owner: Uuid::new_v4(),
            stage: None,
            cards: Vec::new(),
        }
    }

    fn remember(&mut self, pin: Pin) -> String {
        let app = application(pin.id.pid);
        self.card(pin, app).token.clone()
    }

    fn card(&mut self, pin: Pin, app: &str) -> &mut Card {
        let card = if let Some(index) = self.cards.iter().position(|c| {
            c.pin.hwnd == pin.hwnd && c.pin.id == pin.id && c.pin.created == pin.created
        }) {
            let mut card = self.cards.remove(index);
            // Display identity survives a monitor move or token expiry. Authority does not.
            if !card.fresh() || card.pin != pin {
                card.pin = pin;
                card.token = Uuid::new_v4().to_string();
                card.issued = Instant::now();
            }
            card
        } else {
            if self.cards.len() >= MAX_CARDS {
                self.cards.remove(0);
            }
            let mut ordinal = 1;
            let label = loop {
                let label = format!("{app} {ordinal}");
                if !self.cards.iter().any(|c| c.label == label) {
                    break label;
                }
                ordinal += 1;
            };
            Card {
                pin,
                token: Uuid::new_v4().to_string(),
                issued: Instant::now(),
                window_id: format!("w-{}", Uuid::new_v4()),
                label,
                minimized: false,
                last_active: None,
            }
        };
        let index = self.cards.len();
        self.cards.push(card);
        &mut self.cards[index]
    }

    fn resolve(&self, token: &str) -> Option<Pin> {
        let card = self.cards.iter().find(|c| c.token == token && c.fresh())?;
        Pin::inspect(card.pin.hwnd).filter(|pin| *pin == card.pin)
    }

    pub(crate) fn focus_window(
        &mut self,
        hwnd: isize,
        pid: u32,
    ) -> Option<(FocusWindow, AppProfile)> {
        physical(|| {
            // Owned dialogs and fixed-size windows may accept typing without being
            // eligible for window management or targeted insertion.
            let layout = selectable(hwnd);
            if !layout {
                let style = unsafe { GetWindowLongW(hwnd, GWL_STYLE) } as u32;
                let ex = unsafe { GetWindowLongW(hwnd, GWL_EXSTYLE) } as u32;
                if style & (WS_VISIBLE | WS_CHILD) != WS_VISIBLE
                    || ex & (WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW) != 0
                    || !visible(hwnd)
                {
                    return Err(String::new());
                }
            }
            let pin = Pin::inspect_visible(hwnd).ok_or_else(String::new)?;
            if pin.id.pid != pid || unsafe { GetForegroundWindow() } != hwnd {
                return Err(String::new());
            }
            let profile = AppProfile::detect(application(pid), &pin.id.class);
            let window = if layout {
                FocusWindow::Token(self.remember(pin))
            } else {
                FocusWindow::KeyboardOnly
            };
            Ok((window, profile))
        })
        .ok()
    }

    pub(crate) fn list(&mut self) -> Option<Value> {
        unsafe extern "system" fn visit(hwnd: isize, data: isize) -> i32 {
            let windows = unsafe { &mut *(data as *mut Vec<isize>) };
            if windows.len() < MAX_CARDS && selectable_state(hwnd, unsafe { IsIconic(hwnd) != 0 }) {
                windows.push(hwnd);
            }
            1
        }
        physical(|| {
            let mut handles = Vec::<isize>::new();
            if unsafe { EnumWindows(visit, &mut handles as *mut _ as isize) } == 0 {
                return Err(String::new());
            }
            let front = unsafe { GetForegroundWindow() };
            let mut ranked = Vec::new();
            for hwnd in handles {
                let minimized = unsafe { IsIconic(hwnd) != 0 };
                if !selectable_state(hwnd, minimized) {
                    continue;
                }
                let rect = if minimized {
                    normal_bounds(hwnd)
                } else {
                    bounds(hwnd)
                };
                let (Some(pin), Some(rect)) = (Pin::inspect_visible(hwnd), rect) else {
                    continue;
                };
                let app = application(pin.id.pid);
                let card = self.card(pin, app);
                card.minimized = minimized;
                if front == hwnd {
                    card.last_active = Some(Instant::now());
                }
                let mut item = area(rect);
                item["app"] = Value::from(app);
                item["label"] = Value::from(card.label.as_str());
                item["windowId"] = Value::from(card.window_id.as_str());
                item["active"] = Value::from(front == hwnd);
                item["minimized"] = Value::from(minimized);
                item["token"] = Value::from(card.token.as_str());
                ranked.push((Reverse(card.last_active), item));
            }
            // Stable sort retains the OS order for windows we have not seen in front.
            ranked.sort_by_key(|(rank, _)| *rank);
            let items: Vec<_> = ranked.into_iter().map(|(_, item)| item).collect();
            let (allowed, arranged) = DESKTOP
                .try_lock()
                .ok()
                .and_then(|d| {
                    d.as_ref().map(|w| {
                        let mine = w
                            .remote
                            .as_ref()
                            .is_some_and(|pair| pair.owner == self.owner);
                        (
                            w.allow_remote && w.active.is_none() && (w.remote.is_none() || mine),
                            mine,
                        )
                    })
                })
                .unwrap_or_default();
            Ok(json!({"items":items,"layoutAllowed":allowed,"arranged":arranged}))
        })
        .ok()
    }

    fn restore_minimized(&self, token: &str, current: &impl Fn() -> bool) -> Option<Pin> {
        let card = self
            .cards
            .iter()
            .find(|c| c.minimized && c.token == token && c.fresh())?;
        let hwnd = card.pin.hwnd;
        if !selectable_state(hwnd, true)
            || Pin::inspect_visible(hwnd)? != card.pin
            || !current()
            || unsafe { ShowWindowAsync(hwnd as _, SW_RESTORE) } == 0
        {
            return None;
        }
        for _ in 0..20 {
            if !current() {
                return None;
            }
            if unsafe { IsIconic(hwnd) } == 0 {
                return self.resolve(token);
            }
            thread::sleep(Duration::from_millis(15));
        }
        None
    }

    pub(crate) fn activate(&self, token: &str, current: &impl Fn() -> bool) -> Option<Value> {
        physical(|| {
            let pin = self
                .resolve(token)
                .or_else(|| self.restore_minimized(token, current))
                .ok_or_else(String::new)?;
            if !current() {
                return Err(String::new());
            }
            unsafe {
                if GetForegroundWindow() != pin.hwnd && SetForegroundWindow(pin.hwnd) == 0 {
                    return Err(String::new());
                }
                for _ in 0..8 {
                    if GetForegroundWindow() == pin.hwnd && current() && pin.current() {
                        return bounds(pin.hwnd).map(area).ok_or_else(String::new);
                    }
                    thread::sleep(Duration::from_millis(15));
                }
            }
            Err(String::new())
        })
        .ok()
    }

    fn can_adapt(&self, workspace: &Workspace) -> bool {
        workspace.allow_remote
            && workspace.active.is_none()
            && !workspace
                .remote
                .as_ref()
                .is_some_and(|pair| pair.owner != self.owner || pair.viewport.is_none())
    }

    pub(crate) fn stage_resize(
        &mut self,
        index: usize,
        display: &DisplayInfo,
        from: (i32, i32),
        target: (u32, u32),
        current: &impl Fn() -> bool,
    ) -> Option<Value> {
        if !super::super::stage_supported() || !current() {
            return None;
        }
        let guard = DESKTOP.try_lock().ok()?;
        guard.as_ref().filter(|w| self.can_adapt(w))?;
        // try_get_displays may provision a headless display. Only enumerate here.
        let displays = scrap::Display::all().ok()?;
        let live = displays.get(index)?;
        let name = live.name();
        if !stage_matches(
            display,
            from,
            &name,
            live.origin(),
            (live.width(), live.height()),
            live.is_online(),
        ) || !stage_rightmost(
            display.x,
            displays
                .iter()
                .enumerate()
                .filter(|(i, d)| *i != index && d.is_online())
                .map(|(_, d)| (d.origin().0, d.width())),
        ) || !current()
        {
            return None;
        }
        let topology = stage::Topology::read(index, &displays)?;
        let mut version = 0;
        let previous = (from.0 as u32, from.1 as u32);
        let restoring = self.stage.as_ref().and_then(|lease| {
            lease.restore_version(&topology, previous, target)
        });
        let peer = rustdesk_idd::ResizeTarget::Peer(&name, current, restoring, &mut version);
        if rustdesk_idd::change_resolution_if_is_virtual_display(peer, target.0, target.1)
            != Some(true)
        {
            return None;
        }
        self.stage = stage::Lease::next(self.stage.take(), topology, previous, target, version);
        Some(json!({}))
    }

    pub(crate) fn foreground(&mut self) -> Option<Value> {
        physical(|| {
            let guard = DESKTOP.try_lock().map_err(|_| String::new())?;
            let workspace = guard
                .as_ref()
                .filter(|w| self.can_adapt(w))
                .ok_or_else(String::new)?;
            let hwnd = unsafe { GetForegroundWindow() };
            let pin = Pin::inspect(hwnd).ok_or_else(String::new)?;
            let rect = bounds(hwnd).ok_or_else(String::new)?;
            let mut data = area(rect);
            data["adapted"] = Value::Bool(false);
            if let Some(pair) = workspace.remote.as_ref().and_then(|p| p.find(hwnd)) {
                if pair.pins[0] != pin || pair.applied.first() != Some(&rect) {
                    data["overridden"] = Value::Bool(true);
                } else if let Some((width, height)) = pair.viewport {
                    data["adapted"] = Value::Bool(true);
                    data["width"] = Value::from(width);
                    data["height"] = Value::from(height);
                }
            }
            if unsafe { GetForegroundWindow() } != hwnd {
                return Err(String::new());
            }
            let app = application(pin.id.pid);
            let card = self.card(pin, app);
            card.last_active = Some(Instant::now());
            card.minimized = false;
            data["windowId"] = Value::from(card.window_id.as_str());
            data["token"] = Value::from(card.token.as_str());
            Ok(data)
        })
        .ok()
    }

    pub(crate) fn adapt(
        &self,
        token: &str,
        width: u32,
        height: u32,
        active_only: bool,
        current: &impl Fn() -> bool,
    ) -> Option<Value> {
        physical(|| {
            let mut guard = DESKTOP.try_lock().map_err(|_| String::new())?;
            let workspace = guard
                .as_mut()
                .filter(|w| self.can_adapt(w))
                .ok_or_else(String::new)?;
            let pin = self.resolve(token).ok_or_else(String::new)?;
            let hwnd = pin.hwnd;
            let active = || current() && unsafe { GetForegroundWindow() } == hwnd;
            if !current() || active_only && !active() {
                return Err(String::new());
            }
            if let Some(pair) = workspace.remote.as_ref() {
                let previous = pair.find(hwnd);
                let unchanged = previous.is_some_and(|p| {
                    p.pins[0] == pin && bounds(hwnd).as_ref() == p.applied.first()
                });
                if active_only {
                    // A local move is authoritative until an explicit selection.
                    if previous.is_some() && !unchanged
                        || previous.is_none() && pair.deferred.len() + 1 >= MAX_CARDS
                    {
                        return Err(String::new());
                    }
                } else if !unchanged || pair.pins[0].hwnd != hwnd {
                    Self::restore_owned(workspace, self.owner)?;
                }
            }
            if !active_only {
                self.activate(token, current).ok_or_else(String::new)?;
            }
            if !active() || !pin.current() {
                return Err(String::new());
            }
            let mut pair = Pair::new(self.owner, vec![pin])?;
            // Fit *inside* the work area. Cropping a full-screen fit to the taskbar
            // would change the requested ratio and leave strips on the iPad.
            let target = pair.session.work_area()?.fit(width, height)?;
            let window = &mut pair.session.windows[0];
            window.limits()?.check(target)?;
            if !active() || !pair.pins[0].current() {
                return Err(String::new());
            }
            let actual = window.place(target)?;
            pair.applied.push(actual);
            if !active() || !pair.pins[0].current() || bounds(hwnd) != Some(actual) {
                return Err(String::new());
            }
            pair.viewport = Some((width, height));
            if let Some(mut previous) = workspace.remote.take() {
                let deferred = mem::take(&mut previous.deferred);
                for mut old in std::iter::once(previous).chain(deferred) {
                    let window = &mut old.session.windows[0];
                    if old.pins == pair.pins {
                        // Rotation must preserve the very first desktop placement.
                        pair.session.windows[0].original = window.original;
                        window.changed = false;
                    } else if window.original.show == 3 {
                        // SW_SHOWMAXIMIZED would steal focus after an Alt+Tab.
                        // Retain until explicit selection, reset or disconnect.
                        pair.deferred.push(old);
                    }
                    // Drop restores a normal window with SW_SHOWNOACTIVATE.
                }
            }
            workspace.remote = Some(pair);
            Ok(area(actual))
        })
        .ok()
    }

    pub(crate) fn arrange(
        &self,
        tokens: &[String],
        share: u8,
        stacked: bool,
        focus: i8,
        current: &impl Fn() -> bool,
    ) -> Option<Value> {
        physical(|| {
            let mut guard = DESKTOP.try_lock().map_err(|_| String::new())?;
            let workspace = guard.as_mut().ok_or_else(String::new)?;
            if !workspace.allow_remote
                || workspace.active.is_some()
                || workspace
                    .remote
                    .as_ref()
                    .is_some_and(|pair| pair.owner != self.owner)
            {
                return Err(String::new());
            }
            if tokens.is_empty() {
                Self::restore_owned(workspace, self.owner)?;
                return Ok(json!({}));
            }
            let pins = tokens
                .iter()
                .map(|token| self.resolve(token))
                .collect::<Option<Vec<_>>>()
                .ok_or_else(String::new)?;
            if !Pin::same_display(&pins) {
                return Err(String::new());
            }
            if workspace
                .remote
                .as_ref()
                .is_some_and(|pair| pair.pins != pins || pair.viewport.is_some())
            {
                Self::restore_owned(workspace, self.owner)?;
            }
            let mut pair = match workspace.remote.take() {
                Some(pair) => pair,
                None => Pair::new(self.owner, pins)?,
            };
            let result = pair.apply(share, stacked, focus, current)?;
            pair.viewport = None;
            workspace.remote = Some(pair);
            Ok(area(result))
        })
        .ok()
    }

    fn restore_owned(w: &mut Workspace, owner: Uuid) -> Result<(), String> {
        if w.remote.as_ref().is_some_and(|pair| pair.owner == owner) {
            if let Some(mut pair) = w.remote.take() {
                pair.restore()?;
            }
        }
        Ok(())
    }
}

impl Drop for Shelf {
    fn drop(&mut self) {
        if let Some(lease) = self.stage.take() {
            lease.expire_after_disconnect();
        }
        if let Some(w) = DESKTOP.lock().unwrap().as_mut() {
            if Self::restore_owned(w, self.owner).is_err() {
                hbb_common::log::trace!("Ruang layout could not be fully restored");
            }
        }
    }
}

pub(crate) struct Pair {
    owner: Uuid,
    pins: Vec<Pin>,
    session: Session,
    applied: Vec<Rect>,
    viewport: Option<(u32, u32)>,
    deferred: Vec<Pair>,
}

impl Pair {
    fn new(owner: Uuid, pins: Vec<Pin>) -> Result<Self, String> {
        let mut windows = Vec::new();
        for pin in &pins {
            let id = identity(pin.hwnd)
                .filter(|id| *id == pin.id)
                .ok_or_else(String::new)?;
            windows.push(Window::from_identity(pin.hwnd, id)?);
        }
        Ok(Self {
            owner,
            pins,
            session: Session { windows },
            applied: Vec::new(),
            viewport: None,
            deferred: Vec::new(),
        })
    }

    fn find(&self, hwnd: isize) -> Option<&Pair> {
        std::iter::once(self)
            .chain(&self.deferred)
            .find(|pair| pair.pins[0].hwnd == hwnd)
    }

    fn apply(
        &mut self,
        share: u8,
        stacked: bool,
        focus: i8,
        current: &impl Fn() -> bool,
    ) -> Result<Rect, String> {
        if !current()
            || !self.pins.iter().all(Pin::current)
            || self
                .pins
                .iter()
                .zip(&self.applied)
                .any(|(p, r)| bounds(p.hwnd) != Some(*r))
        {
            return Err(String::new());
        }
        let screen = self.pins[0].screen;
        self.applied.clear();
        let result = if focus >= 0 {
            self.session.focus(focus as usize, screen.w, screen.h)?
        } else {
            let rect = self
                .session
                .apply(screen.w, screen.h, share.into(), stacked)?;
            self.session.bring_forward()?;
            rect
        };
        self.applied = self
            .pins
            .iter()
            .map(|pin| bounds(pin.hwnd))
            .collect::<Option<Vec<_>>>()
            .ok_or_else(String::new)?;
        if !current() || !self.pins.iter().all(Pin::current) {
            return Err(String::new());
        }
        Ok(result)
    }

    pub(crate) fn restore(&mut self) -> Result<(), String> {
        physical(|| {
            let mut result = Ok(());
            for mut deferred in self.deferred.drain(..) {
                if let Err(error) = deferred.restore() {
                    result = Err(error);
                }
            }
            for (i, (win, pin)) in self.session.windows.iter_mut().zip(&self.pins).enumerate() {
                // A local move, changed owner or changed monitor releases this window.
                if !pin.current()
                    || self
                        .applied
                        .get(i)
                        .is_some_and(|r| bounds(pin.hwnd) != Some(*r))
                {
                    win.changed = false;
                }
            }
            self.session.restore().and(result)
        })
    }
}

impl Drop for Pair {
    fn drop(&mut self) {
        if self.session.windows.iter().any(|w| w.changed) && self.restore().is_err() {
            hbb_common::log::trace!("Ruang layout cleanup failed");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pin(hwnd: isize, monitor: isize) -> Pin {
        Pin {
            hwnd,
            monitor,
            created: 10,
            id: Identity {
                pid: 1,
                thread: 2,
                class: String::new(),
            },
            screen: Rect {
                x: -1600,
                y: 0,
                w: 1600,
                h: 1200,
            },
        }
    }

    #[test]
    fn ruang_stage_only_resizes_to_the_right_of_other_online_displays() {
        assert!(stage_rightmost(1920, [(-1920, 1920), (0, 1920)]));
        assert!(!stage_rightmost(1919, [(0, 1920)]));
        assert!(!stage_rightmost(0, [(1920, 1920)]));
        assert!(!stage_rightmost(0, [(i32::MAX, usize::MAX)]));
    }

    #[test]
    fn ruang_stage_requires_matching_online_virtual_geometry_and_layout_permission() {
        let display = DisplayInfo {
            name: "virtual".into(),
            online: true,
            x: 1920,
            y: 0,
            width: 1920,
            height: 1080,
            ..Default::default()
        };
        let size = (1920, 1080);
        let origin = (1920, 0);
        let matches = |display, name, origin, live, online| {
            stage_matches(display, size, name, origin, live, online)
        };
        let live = (1920, 1080);
        assert!(matches(&display, "virtual", origin, live, true));
        assert!(!matches(&display, "physical", origin, live, true));
        assert!(!matches(&display, "virtual", origin, live, false));
        assert!(!matches(&display, "virtual", origin, (1080, 1920), true));
        assert!(!matches(&display, "virtual", (0, 0), live, true));
        assert!(!stage_matches(
            &display,
            (1080, 1920),
            "virtual",
            origin,
            live,
            true
        ));
        let offline = DisplayInfo {
            online: false,
            ..display.clone()
        };
        assert!(!matches(&offline, "virtual", origin, live, true));
        let negative = DisplayInfo {
            x: -1920,
            ..display.clone()
        };
        assert!(!matches(&negative, "virtual", (-1920, 0), live, true));
        assert!(!Shelf::new().can_adapt(&Workspace::default()));
    }

    #[test]
    fn ruang_copy_never_sends_ctrl_c_to_unknown_or_integrated_terminal_hosts() {
        for app in ["VS Code", "Cursor", "Visual Studio", "App", "Terminal"] {
            assert!(!AppProfile::detect(app, "").allow_ctrl_c());
        }
        assert!(AppProfile::detect("Explorer", "CabinetWClass").allow_ctrl_c());
    }

    #[test]
    fn ruang_terminal_profile_never_sends_plain_ctrl_c_or_ctrl_v() {
        for profile in [
            AppProfile::detect("Terminal", ""),
            AppProfile::detect("App", "ConsoleWindowClass"),
            AppProfile::detect("App", "CASCADIA_HOSTING_WINDOW_CLASS"),
        ] {
            assert!(profile.shift_paste());
            assert!(!profile.allow_ctrl_c());
        }
        let editor = AppProfile::detect("Notepad", "Notepad");
        assert!(!editor.shift_paste() && editor.allow_ctrl_c());
    }

    #[test]
    fn ruang_c3_expired_foreign_and_reused_process_tokens_are_not_reissued() {
        let mut a = Shelf::new();
        let mut b = Shelf::new();
        let token = a.remember(pin(0, 1));
        assert_eq!(token, a.remember(pin(0, 1)));
        assert_ne!(token, b.remember(pin(0, 1)));
        assert!(b.resolve(&token).is_none());
        let reused = Pin {
            created: 20,
            ..pin(0, 1)
        };
        assert_ne!(token, a.remember(reused));
        a.cards[0].issued -= TOKEN_TTL;
        assert!(a.resolve(&token).is_none());
        assert_ne!(token, a.remember(pin(0, 1)));
    }

    #[test]
    fn ruang_window_labels_survive_reordering_and_action_token_expiry() {
        let mut shelf = Shelf::new();
        let first = shelf.card(pin(1, 1), "Chrome");
        let (id, label, token) = (
            first.window_id.clone(),
            first.label.clone(),
            first.token.clone(),
        );
        assert_eq!(label, "Chrome 1");
        assert_eq!(shelf.card(pin(2, 1), "Chrome").label, "Chrome 2");
        shelf.cards[0].issued -= TOKEN_TTL;
        let again = shelf.card(pin(1, 1), "Chrome");
        assert_eq!(again.window_id, id);
        assert_eq!(again.label, label);
        assert_ne!(again.token, token);
        assert!(Uuid::parse_str(&id).is_err());
        assert_ne!(Shelf::new().card(pin(1, 1), "Chrome").window_id, id);
    }

    #[test]
    fn ruang_adapt_preserves_viewport_ratio_after_excluding_the_taskbar() {
        let work = Rect {
            x: -2560,
            y: 48,
            w: 2560,
            h: 1392,
        };
        for (width, height) in [(1210, 834), (834, 1210), (1440, 512)] {
            let rect = work.fit(width, height).unwrap();
            assert!(rect.x >= work.x && rect.right() <= work.right());
            assert!(rect.y >= work.y && rect.bottom() <= work.bottom());
            assert!(rect.h == work.h || rect.w == work.w);
            assert!((rect.w * height).abs_diff(rect.h * width) <= width.max(height) / 2);
        }
    }

    #[test]
    fn ruang_c5_rejects_duplicate_or_cross_monitor_selections() {
        assert!(Pin::same_display(&[pin(1, 1), pin(2, 1)]));
        assert!(!Pin::same_display(&[pin(1, 1), pin(1, 1)]));
        assert!(!Pin::same_display(&[pin(1, 1), pin(2, 2)]));
    }
}
