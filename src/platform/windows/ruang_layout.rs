//! Local, reversible tiling for windows chosen in the Windows picker.
//! Coordinates are outer window bounds in physical screen pixels.

use std::{mem, process};

#[cfg(feature = "flutter")]
#[path = "ruang_snip.rs"]
pub(crate) mod snip;
#[cfg(feature = "flutter")]
#[path = "ruang_windows.rs"]
pub(crate) mod windows;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Choice {
    pub hwnd: isize,
    pub pid: u32,
    pub title: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Rect {
    pub x: i32,
    pub y: i32,
    pub w: u32,
    pub h: u32,
}

const UNAVAILABLE: &str = "Jendela ditutup, disembunyikan, atau tidak merespons.";
const TOO_SMALL: &str = "Ukuran aplikasi tidak cocok. Coba satu jendela atau ubah orientasi.";
const GAP: u32 = 8;

impl Rect {
    fn right(self) -> i32 {
        self.x.saturating_add(self.w as i32)
    }

    fn bottom(self) -> i32 {
        self.y.saturating_add(self.h as i32)
    }

    fn union(self, other: Self) -> Result<Self, String> {
        Bounds {
            left: self.x.min(other.x),
            top: self.y.min(other.y),
            right: self.right().max(other.right()),
            bottom: self.bottom().max(other.bottom()),
        }
        .rect()
    }

    fn fit(self, width: u32, height: u32) -> Result<Self, String> {
        if width == 0 || height == 0 {
            return Err("Ukuran layar tidak valid.".into());
        }
        let scale = (self.w as f64 / width as f64).min(self.h as f64 / height as f64);
        let w = (width as f64 * scale).round() as u32;
        let h = (height as f64 * scale).round() as u32;
        if w == 0 || h == 0 {
            return Err(TOO_SMALL.into());
        }
        Ok(Self {
            x: self.x + ((self.w - w) / 2) as i32,
            y: self.y + ((self.h - h) / 2) as i32,
            w,
            h,
        })
    }

    fn split(self, percent: u32, stacked: bool, a: Limits, b: Limits) -> Result<[Self; 2], String> {
        if !(1..100).contains(&percent) {
            return Err("Porsi panel harus di antara 1 dan 99 persen.".into());
        }
        let span = (if stacked { self.h } else { self.w }).saturating_sub(GAP);
        let (a_min, a_max) = a.range(stacked);
        let (b_min, b_max) = b.range(stacked);
        let lo = a_min.max(span.saturating_sub(b_max));
        let hi = a_max.min(span.saturating_sub(b_min));
        if lo > hi {
            return Err(TOO_SMALL.into());
        }
        let first = (((span as u64 * percent as u64 + 50) / 100) as u32).clamp(lo, hi);
        let second = span - first;
        let offset = (first + GAP) as i32;
        let mut panels = [self; 2];
        if stacked {
            panels[0].h = first;
            panels[1].y += offset;
            panels[1].h = second;
        } else {
            panels[0].w = first;
            panels[1].x += offset;
            panels[1].w = second;
        }
        a.check(panels[0])?;
        b.check(panels[1])?;
        Ok(panels)
    }
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct Point {
    x: i32,
    y: i32,
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct Bounds {
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
}

impl Bounds {
    fn rect(self) -> Result<Rect, String> {
        let w = self.right.saturating_sub(self.left);
        let h = self.bottom.saturating_sub(self.top);
        if w <= 0 || h <= 0 {
            return Err("Area layar tidak tersedia.".into());
        }
        Ok(Rect {
            x: self.left,
            y: self.top,
            w: w as u32,
            h: h as u32,
        })
    }
}

#[repr(C)]
#[derive(Default)]
struct Monitor {
    size: u32,
    screen: Bounds,
    work: Bounds,
    flags: u32,
}

impl Monitor {
    fn available(self, width: u32, height: u32) -> Result<Rect, String> {
        // Match the tablet's crop of the full desktop, then exclude the taskbar.
        // Centering in the work area instead would give the client a different crop.
        let crop = self.screen.rect()?.fit(width, height)?;
        Bounds {
            left: crop.x.max(self.work.left),
            top: crop.y.max(self.work.top),
            right: crop.right().min(self.work.right),
            bottom: crop.bottom().min(self.work.bottom),
        }
        .rect()
    }
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct Placement {
    size: u32,
    flags: u32,
    show: u32,
    min: Point,
    max: Point,
    normal: Bounds,
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct Limits {
    reserved: [Point; 3],
    min: Point,
    max: Point,
}

impl Limits {
    fn range(self, vertical: bool) -> (u32, u32) {
        let axis = |p: Point| if vertical { p.y } else { p.x };
        let high = axis(self.max);
        (
            axis(self.min).max(1) as u32,
            if high > 0 { high as u32 } else { u32::MAX },
        )
    }

    fn check(self, rect: Rect) -> Result<(), String> {
        let (min_w, max_w) = self.range(false);
        let (min_h, max_h) = self.range(true);
        if !(min_w..=max_w).contains(&rect.w) || !(min_h..=max_h).contains(&rect.h) {
            return Err(TOO_SMALL.into());
        }
        Ok(())
    }
}

// Keep the Win32 boundary local so this file also builds in the standalone picker.
#[link(name = "user32")]
extern "system" {
    fn EnumWindows(callback: unsafe extern "system" fn(isize, isize) -> i32, data: isize) -> i32;
    fn GetWindowThreadProcessId(hwnd: isize, pid: *mut u32) -> u32;
    fn GetForegroundWindow() -> isize;
    fn SetForegroundWindow(hwnd: isize) -> i32;
    fn GetWindowLongW(hwnd: isize, index: i32) -> i32;
    fn GetWindow(hwnd: isize, cmd: u32) -> isize;
    fn GetWindowTextW(hwnd: isize, text: *mut u16, limit: i32) -> i32;
    fn GetClassNameW(hwnd: isize, text: *mut u16, limit: i32) -> i32;
    fn IsWindowVisible(hwnd: isize) -> i32;
    fn IsHungAppWindow(hwnd: isize) -> i32;
    fn IsIconic(hwnd: isize) -> i32;
    fn IsZoomed(hwnd: isize) -> i32;
    fn MonitorFromWindow(hwnd: isize, fallback: u32) -> isize;
    fn GetMonitorInfoW(monitor: isize, info: *mut Monitor) -> i32;
    fn GetWindowPlacement(hwnd: isize, placement: *mut Placement) -> i32;
    fn SetWindowPlacement(hwnd: isize, placement: *const Placement) -> i32;
    fn GetWindowRect(hwnd: isize, bounds: *mut Bounds) -> i32;
    fn SetWindowPos(hwnd: isize, after: isize, x: i32, y: i32, w: i32, h: i32, flags: u32) -> i32;
    fn SendMessageTimeoutW(
        hwnd: isize,
        message: u32,
        wparam: usize,
        lparam: isize,
        flags: u32,
        ms: u32,
        result: *mut usize,
    ) -> isize;
}

#[link(name = "dwmapi")]
extern "system" {
    fn DwmGetWindowAttribute(hwnd: isize, attr: u32, value: *mut u32, size: u32) -> i32;
}

#[link(name = "kernel32")]
extern "system" {
    fn GetModuleHandleA(name: *const u8) -> isize;
    fn GetProcAddress(module: isize, name: *const u8) -> *const ();
}

type SetDpi = unsafe extern "system" fn(isize) -> isize;

fn physical<T>(work: impl FnOnce() -> Result<T, String>) -> Result<T, String> {
    // Avoid introducing a Windows 10-only import in the shared RustDesk binary.
    struct Reset(SetDpi, isize);
    impl Drop for Reset {
        fn drop(&mut self) {
            unsafe { (self.0)(self.1) };
        }
    }
    let _reset = unsafe {
        const USER32: &[u8] = b"user32.dll\0";
        const SET_DPI: &[u8] = b"SetThreadDpiAwarenessContext\0";
        let module = GetModuleHandleA(USER32.as_ptr());
        let addr = GetProcAddress(module, SET_DPI.as_ptr());
        if addr.is_null() {
            return Err("Mode ini perlu Windows 10 versi 1703 atau yang lebih baru.".into());
        }
        let set: SetDpi = mem::transmute(addr);
        let previous = set(-4); // DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2
        if previous == 0 {
            return Err("Skala DPI monitor tidak tersedia.".into());
        }
        Reset(set, previous)
    };
    work()
}

#[derive(PartialEq, Eq)]
struct Identity {
    pid: u32,
    thread: u32,
    class: String,
}

fn identity(hwnd: isize) -> Option<Identity> {
    let mut pid = 0;
    let thread = unsafe { GetWindowThreadProcessId(hwnd, &mut pid) };
    if thread == 0 || pid == 0 || pid == process::id() {
        return None;
    }
    let mut buf = [0u16; 256];
    let len = unsafe { GetClassNameW(hwnd, buf.as_mut_ptr(), buf.len() as i32) };
    if len <= 0 {
        return None;
    }
    let class = String::from_utf16_lossy(&buf[..len as usize]);
    Some(Identity { pid, thread, class })
}

fn visible(hwnd: isize) -> bool {
    visible_state(hwnd, false)
}

fn visible_state(hwnd: isize, minimized: bool) -> bool {
    let mut cloaked = 0;
    unsafe {
        IsWindowVisible(hwnd) != 0
            && (IsIconic(hwnd) != 0) == minimized
            && IsHungAppWindow(hwnd) == 0
            && DwmGetWindowAttribute(hwnd, 14, &mut cloaked, 4) == 0
            && cloaked == 0
    }
}

fn selectable(hwnd: isize) -> bool {
    selectable_state(hwnd, false)
}

fn selectable_state(hwnd: isize, minimized: bool) -> bool {
    const FRAME: i32 = 0x00040000;
    const CHILD: i32 = 0x40000000;
    const TOOL_OR_NOACTIVATE: i32 = 0x08000080;
    unsafe {
        GetWindowLongW(hwnd, -16) & (FRAME | CHILD) == FRAME
            && GetWindowLongW(hwnd, -20) & TOOL_OR_NOACTIVATE == 0
            && GetWindow(hwnd, 4) == 0 // GW_OWNER
            && visible_state(hwnd, minimized)
    }
}

fn describe(hwnd: isize) -> Option<(Choice, Identity)> {
    if !selectable(hwnd) {
        return None;
    }
    let id = identity(hwnd)?;
    if matches!(
        id.class.as_str(),
        "Shell_TrayWnd"
            | "Shell_SecondaryTrayWnd"
            | "WorkerW"
            | "Progman"
            | "Windows.UI.Core.CoreWindow"
            | "#32769"
    ) {
        return None;
    }
    let mut buf = [0u16; 1024];
    let len = unsafe { GetWindowTextW(hwnd, buf.as_mut_ptr(), buf.len() as i32) };
    if len <= 0 {
        return None;
    }
    let title = String::from_utf16_lossy(&buf[..len as usize]);
    if title.trim().is_empty() {
        return None;
    }
    Some((
        Choice {
            hwnd,
            title,
            pid: id.pid,
        },
        id,
    ))
}

/// Enumerate only on the PC. The picker must not transmit this list to peers.
pub fn list_windows() -> Result<Vec<Choice>, String> {
    unsafe extern "system" fn visit(hwnd: isize, data: isize) -> i32 {
        if let Some((choice, _)) = describe(hwnd) {
            // EnumWindows is synchronous. The Vec outlives the entire traversal.
            unsafe { &mut *(data as *mut Vec<Choice>) }.push(choice);
        }
        1
    }
    let mut choices = Vec::<Choice>::new();
    if unsafe { EnumWindows(visit, &mut choices as *mut _ as isize) } == 0 {
        return Err("Daftar jendela tidak tersedia.".into());
    }
    Ok(choices)
}

// WORKSPACE coordinates in WINDOWPLACEMENT may be rounded by the window
// after WM_DPICHANGED. Keep its actual outer rectangle separately in RAM.
#[derive(Clone, Copy, PartialEq, Eq)]
struct WindowPosition {
    monitor: isize,
    screen: Rect,
    work: Rect,
    actual: Rect,
}

impl WindowPosition {
    fn read(hwnd: isize) -> Option<Self> {
        if unsafe { IsZoomed(hwnd) != 0 || IsIconic(hwnd) != 0 } {
            return None;
        }
        let monitor = unsafe { MonitorFromWindow(hwnd, 0) };
        let mut info = Monitor {
            size: mem::size_of::<Monitor>() as u32,
            ..Default::default()
        };
        let mut rect = Bounds::default();
        if monitor == 0
            || unsafe {
                GetMonitorInfoW(monitor, &mut info) == 0 || GetWindowRect(hwnd, &mut rect) == 0
            }
        {
            return None;
        }
        Some(Self {
            monitor,
            screen: info.screen.rect().ok()?,
            work: info.work.rect().ok()?,
            actual: rect.rect().ok()?,
        })
    }

    fn correct(self, first: Self, settled: Self) -> bool {
        self.monitor == first.monitor
            && self.work == first.work
            && self.screen == first.screen
            && first == settled
            && self.actual != settled.actual
            && self.actual.x < self.screen.right()
            && self.actual.right() > self.screen.x
            && self.actual.y < self.screen.bottom()
            && self.actual.bottom() > self.screen.y
    }
}

struct Window {
    hwnd: isize,
    id: Identity,
    original: Placement,
    position: Option<WindowPosition>,
    changed: bool,
}

impl Window {
    fn open(choice: &Choice) -> Result<Self, String> {
        let hwnd = choice.hwnd;
        let (current, id) = describe(hwnd).ok_or(UNAVAILABLE)?;
        if current != *choice {
            return Err("Daftar aplikasi berubah. Muat ulang dan pilih kembali.".into());
        }
        Self::from_identity(hwnd, id)
    }

    fn from_identity(hwnd: isize, id: Identity) -> Result<Self, String> {
        let mut original = Placement {
            size: mem::size_of::<Placement>() as u32,
            ..Default::default()
        };
        if unsafe { GetWindowPlacement(hwnd, &mut original) } == 0 {
            return Err("Posisi awal jendela tidak tersedia.".into());
        }
        Ok(Self {
            hwnd,
            id,
            original,
            position: if original.show == 1 {
                WindowPosition::read(hwnd)
            } else {
                None
            },
            changed: false,
        })
    }

    fn check(&self) -> Result<(), String> {
        if identity(self.hwnd).as_ref() != Some(&self.id) || !selectable(self.hwnd) {
            return Err(UNAVAILABLE.into());
        }
        Ok(())
    }

    fn limits(&self) -> Result<Limits, String> {
        self.check()?;
        let mut limits = Limits::default();
        let mut reply = 0;
        // WM_GETMINMAXINFO with SMTO_ABORTIFHUNG | SMTO_ERRORONEXIT.
        if unsafe {
            SendMessageTimeoutW(
                self.hwnd,
                0x24,
                0,
                &mut limits as *mut _ as isize,
                0x22,
                450,
                &mut reply,
            )
        } == 0
        {
            return Err("Jendela tidak merespons atau akses ditolak.".into());
        }
        Ok(limits)
    }

    fn place(&mut self, target: Rect) -> Result<Rect, String> {
        self.check()?;
        if unsafe { IsZoomed(self.hwnd) } != 0 {
            let mut normal = self.original;
            normal.show = 4; // SW_SHOWNOACTIVATE
            if unsafe { SetWindowPlacement(self.hwnd, &normal) } == 0 {
                return Err("Jendela tidak dapat keluar dari mode layar penuh.".into());
            }
            self.changed = true;
            self.check()?;
        }
        // SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER
        if unsafe {
            SetWindowPos(
                self.hwnd,
                0,
                target.x,
                target.y,
                target.w as i32,
                target.h as i32,
                0x0214,
            )
        } == 0
        {
            return Err("Jendela tidak dapat diubah ukurannya.".into());
        }
        self.changed = true;
        let mut bounds = Bounds::default();
        if unsafe { GetWindowRect(self.hwnd, &mut bounds) } == 0 {
            return Err(UNAVAILABLE.into());
        }
        let actual = bounds.rect()?;
        if actual.x.abs_diff(target.x) > 2
            || actual.y.abs_diff(target.y) > 2
            || actual.w.abs_diff(target.w) > 2
            || actual.h.abs_diff(target.h) > 2
        {
            return Err(TOO_SMALL.into());
        }
        Ok(actual)
    }

    fn bring_forward(&self) -> Result<(), String> {
        self.check()?;
        // HWND_TOP, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER.
        if unsafe { SetWindowPos(self.hwnd, 0, 0, 0, 0, 0, 0x0213) } == 0 {
            return Err("Jendela tidak dapat ditampilkan di depan.".into());
        }
        Ok(())
    }

    fn restore(&mut self) -> Result<(), String> {
        if !self.changed {
            return Ok(());
        }
        if identity(self.hwnd).as_ref() != Some(&self.id) {
            self.changed = false;
            return Ok(());
        }
        let mut previous = self.original;
        if unsafe { IsIconic(self.hwnd) } != 0 {
            previous.flags = if previous.show == 3 { 2 } else { 0 };
            previous.show = 7; // SW_SHOWMINNOACTIVE, respect a user's minimize command.
        } else if !visible(self.hwnd) {
            return Err(UNAVAILABLE.into());
        } else if previous.show == 1 {
            previous.show = 4;
        }
        if unsafe { SetWindowPlacement(self.hwnd, &previous) } == 0 {
            return Err("Posisi jendela tidak dapat dipulihkan.".into());
        }
        // The standard restore is complete. Do not retry it on drop if the
        // user or Windows takes ownership in the following 30 ms.
        self.changed = false;
        if let (Some(saved), Some(first)) = (self.position, WindowPosition::read(self.hwnd)) {
            if saved.correct(first, first) {
                std::thread::sleep(std::time::Duration::from_millis(30));
                if self.check().is_ok()
                    && WindowPosition::read(self.hwnd).is_some_and(|now| saved.correct(first, now))
                {
                    let r = saved.actual;
                    if unsafe {
                        SetWindowPos(self.hwnd, 0, r.x, r.y, r.w as i32, r.h as i32, 0x0214)
                    } == 0
                        || WindowPosition::read(self.hwnd) != Some(saved)
                    {
                        return Err("Posisi jendela berubah saat pemulihan DPI.".into());
                    }
                }
            }
        }
        Ok(())
    }
}

pub struct Session {
    windows: Vec<Window>,
}

impl Session {
    pub fn new(choices: &[Choice]) -> Result<Self, String> {
        if !(1..=2).contains(&choices.len())
            || (choices.len() == 2 && choices[0].hwnd == choices[1].hwnd)
        {
            return Err("Pilih satu atau dua jendela berbeda.".into());
        }
        physical(|| {
            let windows = choices
                .iter()
                .map(Window::open)
                .collect::<Result<Vec<_>, _>>()?;
            let session = Self { windows };
            session.display()?;
            Ok(session)
        })
    }

    fn display(&self) -> Result<Monitor, String> {
        let mut monitor = 0;
        for window in &self.windows {
            window.check()?;
            let current = unsafe { MonitorFromWindow(window.hwnd, 2) };
            if current == 0 {
                return Err("Monitor tidak tersedia.".into());
            }
            if monitor != 0 && current != monitor {
                return Err("Pindahkan kedua jendela ke monitor yang sama.".into());
            }
            monitor = current;
        }
        let mut info = Monitor {
            size: mem::size_of::<Monitor>() as u32,
            ..Default::default()
        };
        if unsafe { GetMonitorInfoW(monitor, &mut info) } == 0 {
            return Err("Area monitor tidak tersedia.".into());
        }
        Ok(info)
    }

    pub fn monitor(&self) -> Result<Rect, String> {
        physical(|| self.display()?.screen.rect())
    }

    pub fn work_area(&self) -> Result<Rect, String> {
        physical(|| self.display()?.work.rect())
    }

    pub fn viewport(&self, width: u32, height: u32) -> Result<Rect, String> {
        physical(|| self.display()?.screen.rect()?.fit(width, height))
    }

    pub fn apply(
        &mut self,
        width: u32,
        height: u32,
        split_percent: u32,
        stacked: bool,
    ) -> Result<Rect, String> {
        physical(|| {
            let viewport = self.display()?.available(width, height)?;
            if self.windows.len() == 1 {
                return self.position(0, viewport);
            }
            let [a, b] = viewport.split(
                split_percent,
                stacked,
                self.windows[0].limits()?,
                self.windows[1].limits()?,
            )?;
            let result = self.windows[0].place(a).and_then(|first| {
                let last = self.windows[1].place(b)?;
                first.union(last)
            });
            self.rollback_on_error(result)
        })
    }

    /// Expand one selected window without minimizing the other one.
    pub fn focus(&mut self, index: usize, width: u32, height: u32) -> Result<Rect, String> {
        physical(|| {
            let viewport = self.display()?.available(width, height)?;
            let actual = self.position(index, viewport)?;
            let result = self.windows[index].bring_forward().map(|_| actual);
            self.rollback_on_error(result)
        })
    }

    fn position(&mut self, index: usize, target: Rect) -> Result<Rect, String> {
        let window = self
            .windows
            .get_mut(index)
            .ok_or("Jendela tidak ditemukan.")?;
        window.limits()?.check(target)?;
        let result = window.place(target);
        self.rollback_on_error(result)
    }

    fn rollback_on_error(&mut self, result: Result<Rect, String>) -> Result<Rect, String> {
        if let Err(error) = result {
            if let Err(restore) = self.restore() {
                return Err(format!("{error} {restore}"));
            }
            return Err(error);
        }
        result
    }

    pub fn bring_forward(&self) -> Result<(), String> {
        for window in self.windows.iter().rev() {
            window.bring_forward()?;
        }
        Ok(())
    }

    /// A manual A/B tap can move keyboard focus between the selected apps.
    /// Never divert typing from an unrelated foreground application.
    pub fn request_keyboard_focus(&self, index: usize) -> Result<bool, String> {
        let target = self.windows.get(index).ok_or(UNAVAILABLE)?;
        target.check()?;
        let current = unsafe { GetForegroundWindow() };
        if current == target.hwnd {
            return Ok(true);
        }
        if !self.windows.iter().any(|w| w.hwnd == current) {
            let mut pid = 0;
            unsafe { GetWindowThreadProcessId(current, &mut pid) };
            if pid != process::id() {
                return Ok(false);
            }
        }
        // Respect Windows' foreground activation policy. A refused request
        // leaves the layout intact and the user can click the app directly.
        Ok(unsafe { SetForegroundWindow(target.hwnd) } != 0)
    }

    pub fn restore(&mut self) -> Result<(), String> {
        physical(|| {
            let mut result = Ok(());
            for window in &mut self.windows {
                if let Err(error) = window.restore() {
                    result = Err(error);
                }
            }
            result
        })
    }
}

impl Drop for Session {
    fn drop(&mut self) {
        if self.windows.iter().any(|w| w.changed) {
            if let Err(error) = self.restore() {
                eprintln!("Ruang: {error}");
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ruang_second_pass_only_corrects_settled_normal_windows_on_unchanged_monitors() {
        let screen = Rect {
            x: -1920,
            y: 0,
            w: 1920,
            h: 1080,
        };
        let work = Rect { h: 1032, ..screen };
        let actual = Rect {
            x: -1700,
            y: 52,
            w: 840,
            h: 700,
        };
        let original = WindowPosition {
            monitor: 1,
            screen,
            work,
            actual,
        };
        let scaled = WindowPosition {
            actual: Rect { w: 740, ..actual },
            ..original
        };
        assert!(original.correct(scaled, scaled));
        assert!(!original.correct(original, original));
        assert!(!original.correct(scaled, original));
        for changed in [
            WindowPosition {
                monitor: 2,
                ..scaled
            },
            WindowPosition {
                screen: work,
                ..scaled
            },
            WindowPosition {
                work: screen,
                ..scaled
            },
        ] {
            assert!(!original.correct(changed, changed));
        }
        let parked = WindowPosition {
            actual: Rect { x: 1, ..actual },
            ..original
        };
        assert!(!parked.correct(scaled, scaled));
    }

    #[test]
    fn crop_uses_full_monitor_then_excludes_taskbar() {
        let screen = Bounds {
            left: -2560,
            top: 0,
            right: 0,
            bottom: 1440,
        };
        let display = Monitor {
            screen,
            work: Bounds {
                bottom: 1392,
                ..screen
            },
            ..Default::default()
        };
        let r = screen.rect().unwrap();
        let crop = r.fit(2420, 1668).unwrap();
        assert_eq!(
            crop,
            Rect {
                x: -2325,
                y: 0,
                w: 2089,
                h: 1440
            }
        );
        assert_eq!(
            display.available(2420, 1668).unwrap(),
            Rect { h: 1392, ..crop }
        );
        assert_eq!(
            r.fit(2064, 2752).unwrap(),
            Rect {
                x: -1820,
                y: 0,
                w: 1080,
                h: 1440
            }
        );
        assert!(r.fit(0, 500).is_err());
    }

    #[test]
    fn horizontal_and_vertical_tiles_preserve_gap_and_minimum_size() {
        let area = Rect {
            x: 0,
            y: 0,
            w: 1208,
            h: 1008,
        };
        let limits = Limits {
            min: Point { x: 320, y: 250 },
            ..Default::default()
        };
        let [a, b] = area.split(56, false, limits, limits).unwrap();
        assert_eq!((a.w, b.w, b.x), (672, 528, 680));
        assert_eq!(a.union(b).unwrap(), area);
        let [a, b] = area.split(90, true, limits, limits).unwrap();
        assert_eq!((a.h, b.h, b.y), (750, 250, 758));
        assert_eq!(a.union(b).unwrap(), area);
        assert!(Rect { w: 647, ..area }
            .split(50, false, limits, limits)
            .is_err());
        assert!(area.split(0, true, limits, limits).is_err());
    }
}
