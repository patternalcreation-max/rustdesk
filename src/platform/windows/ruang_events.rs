//! One pending foreground-change notification per authorized viewer.
//! No window titles, handles, keys, clipboard data or accessibility content
//! leave the callback. Events carry only a dirty flag, scoped by request ID.
use super::{Gate, Job};
use serde_json::json;
use std::{
    cell::Cell,
    ptr,
    sync::{
        mpsc::{sync_channel, SyncSender},
        Arc,
    },
    thread,
    time::{Duration, Instant},
};
use winapi::{
    shared::windef::{HWINEVENTHOOK, HWND},
    um::winuser::{
        MsgWaitForMultipleObjects, PeekMessageW, SetWinEventHook, UnhookWinEvent,
        EVENT_SYSTEM_FOREGROUND, MSG, PM_REMOVE, QS_ALLINPUT, WINEVENT_OUTOFCONTEXT,
    },
};
thread_local! {static DIRTY:Cell<bool>=const {Cell::new(false)};}
unsafe extern "system" fn changed(
    _: HWINEVENTHOOK,
    event: u32,
    _: HWND,
    _: i32,
    _: i32,
    _: u32,
    _: u32,
) {
    if event == EVENT_SYSTEM_FOREGROUND {
        let _ = DIRTY.try_with(|v| v.set(true));
    }
}
struct Observer(HWINEVENTHOOK);
impl Drop for Observer {
    fn drop(&mut self) {
        unsafe {
            UnhookWinEvent(self.0);
        }
    }
}

fn wait(gate: &Gate, job: &Job) -> Option<bool> {
    if !gate.valid(job) || !super::on_desktop() {
        return None;
    }
    DIRTY.with(|v| v.set(false));
    let raw = unsafe {
        SetWinEventHook(
            EVENT_SYSTEM_FOREGROUND,
            EVENT_SYSTEM_FOREGROUND,
            ptr::null_mut(),
            Some(changed),
            0,
            0,
            WINEVENT_OUTOFCONTEXT,
        )
    };
    if raw.is_null() {
        return None;
    }
    let _observer = Observer(raw);
    // Close the subscription race when switching apps before installation.
    let front = unsafe { winapi::um::winuser::GetForegroundWindow() };
    let mut first = None;
    while gate.valid(job) {
        if job.start.elapsed() >= Duration::from_secs(24) {
            return Some(false);
        }
        let mut msg: MSG = unsafe { std::mem::zeroed() };
        unsafe {
            if MsgWaitForMultipleObjects(
                0,
                ptr::null(),
                0,
                if first.is_some() { 40 } else { 200 },
                QS_ALLINPUT,
            ) == u32::MAX
            {
                return None;
            }
            // WinEvent callbacks execute while dispatching messages on this thread.
            for _ in 0..32 {
                if PeekMessageW(&mut msg, ptr::null_mut(), 0, 0, PM_REMOVE) == 0 {
                    break;
                }
            }
        }
        if DIRTY.with(|v| v.replace(false))
            || front != unsafe { winapi::um::winuser::GetForegroundWindow() }
        {
            first.get_or_insert_with(Instant::now);
        }
        if first.is_some_and(|t| t.elapsed() >= Duration::from_millis(40)) {
            return Some(true);
        }
    }
    None
}

pub(super) fn start(
    gate: Arc<Gate>,
    reply: Arc<dyn Fn(Instant, String) -> bool + Send + Sync>,
) -> Option<Arc<SyncSender<Option<Job>>>> {
    let (tx, rx) = sync_channel::<Option<Job>>(1);
    thread::Builder::new()
        .name("ruang-front".into())
        .spawn(move || {
            while let Ok(Some(job)) = rx.recv() {
                if !gate.valid(&job) {
                    continue;
                }
                let result = wait(&gate, &job);
                if !gate.valid(&job) {
                    continue;
                }
                let (op, id) = job.request.header();
                let live = super::on_desktop()
                    && !super::is_foreground_window_elevated().unwrap_or(true);
                let response = json!({
                    "op": op,
                    "id": id,
                    "ok": live && result.is_some(),
                    "changed": live && result == Some(true)
                });
                if !reply(job.start, response.to_string()) {
                    break;
                }
            }
        })
        .ok()?;
    Some(Arc::new(tx))
}
