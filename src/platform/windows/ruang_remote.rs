//! One bounded, lazily started desktop worker per authorized connection.
//! Markers pass through RustDesk's existing input queue, never a UI broadcast.
#[path = "ruang_focus.rs"]
mod focus;

use super::layout::windows::Shelf;
use crate::{
    common::input::{MOUSE_BUTTON_LEFT, MOUSE_TYPE_DOWN, MOUSE_TYPE_UP},
    platform::windows::{desktop_changed, is_foreground_window_elevated},
    portable_service::client as portable,
};
use serde_derive::Deserialize;
use serde_json::{json, Value};
use std::{
    sync::{
        atomic::{AtomicBool, AtomicU64, Ordering},
        mpsc::{sync_channel, SyncSender},
        Arc,
    },
    thread,
    time::{Duration, Instant},
};
use winapi::{
    shared::windef::POINT,
    um::{
        processthreadsapi::GetCurrentThreadId,
        winuser::{GetPhysicalCursorPos, GetThreadDesktop, GetUserObjectInformationW, UOI_NAME},
    },
};

const FOCUS_TIMEOUT: Duration = Duration::from_millis(650);
const DESKTOP_TIMEOUT: Duration = Duration::from_millis(2500);
pub(crate) const MAX_INSERT_BYTES: usize = 64 * 1024;
const INSERT_TIMEOUT: Duration = Duration::from_secs(29);
const QUEUE_LIMIT: usize = 4;

pub(crate) fn on_desktop() -> bool {
    if desktop_changed() {
        return false;
    }
    // Even if RustDesk has access to the UAC desktop, never probe it.
    let mut name = [0u16; 32];
    let mut size = 0;
    unsafe {
        GetUserObjectInformationW(
            GetThreadDesktop(GetCurrentThreadId()).cast(),
            UOI_NAME as i32,
            name.as_mut_ptr().cast(),
            std::mem::size_of_val(&name) as u32,
            &mut size,
        ) != 0
            && name
                .iter()
                .copied()
                .take_while(|c| *c != 0)
                .eq("Default".encode_utf16())
    }
}

#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "lowercase", deny_unknown_fields)]
enum Request {
    Focus {
        id: u64,
        field: Option<String>,
    },
    Windows {
        id: u64,
    },
    Activate {
        id: u64,
        token: String,
    },
    Foreground {
        id: u64,
    },
    Adapt {
        id: u64,
        token: String,
        width: u32,
        height: u32,
        #[serde(default, rename = "activeOnly")]
        active_only: bool,
    },
    Insert {
        id: u64,
        token: String,
        field: String,
        text: String,
    },
    Arrange {
        id: u64,
        tokens: Vec<String>,
        share: Option<u8>,
        stacked: Option<bool>,
        focus: Option<i8>,
    },
}

impl Request {
    fn parse(raw: &str, last: u64) -> Option<Self> {
        if raw.len() > MAX_INSERT_BYTES {
            return None;
        }
        let request: Self = serde_json::from_str(raw).ok()?;
        if raw.len() > 1024 && !matches!(request, Self::Insert { .. }) {
            return None;
        }
        let valid = |token: &str| uuid::Uuid::parse_str(token).is_ok();
        let allowed = match &request {
            Self::Focus { field: None, .. } | Self::Windows { .. } | Self::Foreground { .. } => {
                true
            }
            Self::Focus {
                field: Some(token), ..
            }
            | Self::Activate { token, .. } => valid(token),
            Self::Adapt {
                token,
                width,
                height,
                ..
            } => {
                valid(token)
                    && (160..=8192).contains(width)
                    && (160..=8192).contains(height)
                    && *width <= 5 * height
                    && *height <= 5 * width
            }
            Self::Insert {
                token, field, text, ..
            } => {
                valid(token)
                    && valid(field)
                    && !text.is_empty()
                    && !text
                        .chars()
                        .any(|c| c.is_control() || matches!(c, '\u{2028}' | '\u{2029}'))
            }
            Self::Arrange {
                tokens,
                share,
                focus,
                ..
            } => {
                tokens.len() <= 2
                    && tokens.iter().all(|t| valid(t))
                    && (tokens.len() < 2 || tokens[0] != tokens[1])
                    && (20..=80).contains(&share.unwrap_or(60))
                    && (-1..tokens.len() as i8).contains(&focus.unwrap_or(-1))
            }
        };
        (allowed && request.header().1 > last).then_some(request)
    }

    fn header(&self) -> (&'static str, u64) {
        match self {
            Self::Focus { id, .. } => ("focus", *id),
            Self::Windows { id } => ("windows", *id),
            Self::Activate { id, .. } => ("activate", *id),
            Self::Foreground { id } => ("foreground", *id),
            Self::Adapt { id, .. } => ("adapt", *id),
            Self::Insert { id, .. } => ("insert", *id),
            Self::Arrange { id, .. } => ("arrange", *id),
        }
    }
}

#[derive(Default)]
pub(crate) struct Click {
    down: bool,
    up: Option<Instant>,
}

impl Click {
    pub(crate) fn applied(&mut self, mask: i32, simulate: bool) {
        let up = simulate && self.down && mask == (MOUSE_BUTTON_LEFT << 3 | MOUSE_TYPE_UP);
        // A separate elevated helper acknowledges no individual mouse injections.
        self.up = (up && !portable::running()).then(Instant::now);
        self.down = simulate && mask == (MOUSE_BUTTON_LEFT << 3 | MOUSE_TYPE_DOWN);
    }

    fn take(&mut self) -> Option<(i32, i32)> {
        let up = self.up.take()?;
        if up.elapsed() >= FOCUS_TIMEOUT || portable::running() {
            return None;
        }
        let mut p = POINT { x: 0, y: 0 };
        (unsafe { GetPhysicalCursorPos(&mut p) } != 0).then_some((p.x, p.y))
    }
}

struct Job {
    request: Request,
    start: Instant,
    click: Option<(i32, i32)>,
}

pub(crate) struct Marker {
    sender: Arc<SyncSender<Option<Job>>>,
    job: Job,
}

impl Marker {
    pub(crate) fn dispatch(mut self, click: &mut Click) {
        if matches!(self.job.request, Request::Focus { field: None, .. }) {
            self.job.click = click.take();
        }
        // A full queue expires at the controller. Never block the input thread.
        if self.sender.try_send(Some(self.job)).is_err() {
            hbb_common::log::trace!("Ruang worker unavailable");
        }
    }
}

#[derive(Default)]
struct Gate {
    revoked: AtomicBool,
    clipboard: AtomicBool,
    focus: AtomicU64,
}

impl Gate {
    fn valid(&self, job: &Job) -> bool {
        if self.revoked.load(Ordering::Acquire) {
            return false;
        }
        match job.request {
            Request::Focus { id, .. } => {
                self.focus.load(Ordering::Acquire) == id && job.start.elapsed() < FOCUS_TIMEOUT
            }
            Request::Insert { id, .. } => {
                self.clipboard.load(Ordering::Acquire)
                    && self.focus.load(Ordering::Acquire) == id
                    && job.start.elapsed() < INSERT_TIMEOUT
            }
            _ => job.start.elapsed() < DESKTOP_TIMEOUT,
        }
    }
}

struct Worker {
    started: Instant,
    gate: Arc<Gate>,
    sender: Arc<SyncSender<Option<Job>>>,
}

impl Worker {
    fn start(reply: impl Fn(Instant, String) -> bool + Send + 'static) -> Option<Self> {
        let (sender, receiver) = sync_channel(QUEUE_LIMIT);
        let gate = Arc::new(Gate::default());
        let worker = Self {
            started: Instant::now(),
            gate: gate.clone(),
            sender: Arc::new(sender),
        };
        let result = thread::Builder::new().name("ruang".into()).spawn(move || {
            let mut shelf = Shelf::new();
            let mut focus = focus::Focus::new();
            while let Ok(Some(job)) = receiver.recv() {
                if gate.revoked.load(Ordering::Acquire) {
                    break;
                }
                if !gate.valid(&job) || job.start.elapsed() >= DESKTOP_TIMEOUT {
                    continue;
                }
                let current = || {
                    gate.valid(&job)
                        && on_desktop()
                        && !is_foreground_window_elevated().unwrap_or(true)
                };
                let (op, id) = job.request.header();
                let missing_click = matches!(job.request, Request::Focus { field: None, .. })
                    && job.click.is_none();
                let result = if !missing_click && current() {
                    match &job.request {
                        Request::Focus { field, .. } => {
                            focus.probe(&mut shelf, job.click, field.as_deref(), &current)
                        }
                        Request::Windows { .. } => shelf.list(),
                        Request::Activate { token, .. } => shelf.activate(token, &current),
                        Request::Foreground { .. } => shelf.foreground(),
                        Request::Adapt {
                            token,
                            width,
                            height,
                            active_only,
                            ..
                        } => shelf.adapt(token, *width, *height, *active_only, &current),
                        Request::Insert {
                            token, field, text, ..
                        } => focus.insert(&mut shelf, token, field, text, &current, || {
                            gate.valid(&job)
                        }),
                        Request::Arrange {
                            tokens,
                            share,
                            stacked,
                            focus,
                            ..
                        } => shelf.arrange(
                            tokens,
                            share.unwrap_or(60),
                            stacked.unwrap_or(false),
                            focus.unwrap_or(-1),
                            &current,
                        ),
                    }
                } else {
                    None
                };
                if !gate.valid(&job) {
                    continue;
                }
                let ok = result.is_some() && current();
                let result = result.filter(|_| ok);
                let mut data = result.unwrap_or_else(|| {
                    if op == "focus" {
                        json!({"state":"unknown"})
                    } else {
                        json!({})
                    }
                });
                data["op"] = Value::from(op);
                data["id"] = Value::from(id);
                data["ok"] = Value::from(ok);
                let payload = data.to_string();
                if payload.len() <= 16 * 1024 && !reply(job.start, payload) {
                    break;
                }
            }
        });
        if result.is_err() {
            hbb_common::log::trace!("Ruang worker could not start");
            return None;
        }
        Some(worker)
    }
}

impl Drop for Worker {
    fn drop(&mut self) {
        self.gate.revoked.store(true, Ordering::Release);
        // Wake an idle receiver even if there are markers behind a slow input
        // event. A full queue already wakes the worker and it observes revoked.
        let _ = self.sender.try_send(None);
    }
}

#[derive(Default)]
pub(crate) struct Host {
    last: u64,
    worker: Option<Worker>,
}

impl Host {
    pub(crate) fn request(
        &mut self,
        raw: &str,
        clipboard: bool,
        reply: impl Fn(Instant, String) -> bool + Send + 'static,
    ) -> Option<Marker> {
        let request = Request::parse(raw, self.last)?;
        self.last = request.header().1;
        if matches!(request, Request::Insert { .. }) && !clipboard {
            return None;
        }
        if self.worker.is_none() {
            self.worker = Worker::start(reply);
        }
        let worker = self.worker.as_ref()?;
        let focus = if matches!(request, Request::Focus { .. } | Request::Insert { .. }) {
            self.last
        } else {
            0
        };
        // A read-only poll must not invalidate the click currently being probed.
        if !matches!(request, Request::Foreground { .. }) {
            worker.gate.focus.store(focus, Ordering::Release);
        }
        worker.gate.clipboard.store(clipboard, Ordering::Release);
        // Bound markers even if RustDesk's ordinary input queue is backed up.
        if Arc::strong_count(&worker.sender) > QUEUE_LIMIT {
            return None;
        }
        Some(Marker {
            sender: worker.sender.clone(),
            job: Job {
                request,
                start: Instant::now(),
                click: None,
            },
        })
    }

    pub(crate) fn cancel_focus(&self) {
        if let Some(worker) = &self.worker {
            worker.gate.focus.store(0, Ordering::Release);
        }
    }

    pub(crate) fn revoke_clipboard(&self) {
        if let Some(worker) = &self.worker {
            worker.gate.clipboard.store(false, Ordering::Release);
        }
    }

    pub(crate) fn accepts_reply(&self, sent: Instant) -> bool {
        self.worker
            .as_ref()
            .is_some_and(|worker| sent >= worker.started)
    }

    pub(crate) fn revoke(&mut self) {
        self.worker = None;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ruang_b1_rejects_replays_wrong_direction_and_untrusted_targets() {
        assert!(Request::parse(r#"{"op":"focus","id":2}"#, 1).is_some());
        for raw in [
            r#"{"op":"windows","id":1}"#,
            r#"{"op":"windows","id":2,"session":3}"#,
            r#"{"op":"focus","id":2,"state":"editable"}"#,
            r#"{"op":"activate","id":2,"token":"12345"}"#,
            r#"{"op":"arrange","id":2,"tokens":[],"share":90}"#,
            r#"{"op":"input","id":2}"#,
        ] {
            assert!(Request::parse(raw, 1).is_none());
        }
        assert!(Request::parse(
            &format!(r#"{}{{"op":"focus","id":2}}"#, " ".repeat(1024)),
            0
        )
        .is_none());
    }

    #[test]
    fn ruang_adapt_requires_verified_shape_and_strict_request_fields() {
        let mut request = json!({
            "op":"adapt", "id":2, "token":"fb33dd19-b99c-4279-9b05-8443d7db8994",
            "width":1210, "height":834
        });
        assert!(Request::parse(&request.to_string(), 1).is_some());
        request["activeOnly"] = json!(true);
        assert!(matches!(
            Request::parse(&request.to_string(), 1),
            Some(Request::Adapt {
                active_only: true,
                ..
            })
        ));
        for (key, value) in [
            ("width", json!(0)),
            ("width", json!(8193)),
            ("height", json!(160)),
            ("height", json!(834.1)),
            ("token", json!("fake")),
            ("hwnd", json!(123)),
            ("activeOnly", json!("true")),
        ] {
            let mut malformed = request.clone();
            malformed[key] = value;
            assert!(Request::parse(&malformed.to_string(), 1).is_none());
        }
        assert!(Request::parse(r#"{"op":"foreground","id":2}"#, 1).is_some());
        assert!(Request::parse(r#"{"op":"foreground","id":2,"token":"other"}"#, 1).is_none());
    }

    #[test]
    fn ruang_b2_latest_click_only_and_revocation_cancels_queued_work() {
        let mut a = Host::default();
        let mut b = Host::default();
        let first = a
            .request(r#"{"op":"focus","id":1}"#, false, |_, _| false)
            .unwrap();
        let other = b
            .request(r#"{"op":"focus","id":1}"#, false, |_, _| false)
            .unwrap();
        let second = a
            .request(r#"{"op":"focus","id":2}"#, false, |_, _| false)
            .unwrap();
        let gate = a.worker.as_ref().unwrap().gate.clone();
        assert!(!gate.valid(&first.job));
        assert!(gate.valid(&second.job));
        let _poll = a
            .request(r#"{"op":"foreground","id":3}"#, false, |_, _| false)
            .unwrap();
        assert!(gate.valid(&second.job));
        a.revoke();
        assert!(!gate.valid(&second.job));
        assert!(b.worker.as_ref().unwrap().gate.valid(&other.job));
        assert!(a
            .request(r#"{"op":"focus","id":2}"#, false, |_, _| false)
            .is_none());
    }

    #[test]
    fn ruang_b1_reply_is_private_and_unconfirmed_click_fails_closed() {
        let mut a = Host::default();
        let mut b = Host::default();
        let (tx_a, rx_a) = std::sync::mpsc::channel();
        let (tx_b, rx_b) = std::sync::mpsc::channel();
        let request = r#"{"op":"focus","id":100}"#;
        let _queued = b
            .request(request, false, move |_, v| tx_b.send(v).is_ok())
            .unwrap();
        let marker = a
            .request(request, false, move |_, v| tx_a.send(v).is_ok())
            .unwrap();
        marker.dispatch(&mut Click::default());
        let payload = rx_a.recv_timeout(Duration::from_secs(2)).unwrap();
        assert_eq!(
            serde_json::from_str::<Value>(&payload).unwrap(),
            json!({"op":"focus","id":100,"ok":false,"state":"unknown"})
        );
        assert!(rx_b.try_recv().is_err());
    }

    #[test]
    fn ruang_d1_single_use_plain_text_with_live_permission_only() {
        let mut host = Host::default();
        let token = uuid::Uuid::new_v4().to_string();
        let field = uuid::Uuid::new_v4().to_string();
        let make = |id, text: &str| {
            json!({
                "op":"insert", "id":id, "token":token, "field":field, "text":text
            })
            .to_string()
        };
        for bad in ["", "a\r\n", "\t", "\0", "\u{2028}", "\u{2029}", "\u{85}"] {
            assert!(Request::parse(&make(1, bad), 0).is_none());
        }
        assert!(Request::parse(&make(1, &"a".repeat(MAX_INSERT_BYTES)), 0).is_none());
        assert!(host
            .request(&make(1, "tes 😃"), false, |_, _| false)
            .is_none());
        let raw = make(2, &"tes 😃".repeat(8000));
        let once = host.request(&raw, true, |_, _| false).unwrap();
        let gate = host.worker.as_ref().unwrap().gate.clone();
        assert!(gate.valid(&once.job));
        assert!(host.request(&raw, true, |_, _| false).is_none());
        host.revoke_clipboard();
        assert!(!gate.valid(&once.job));
        let later = host.request(&make(3, "teks"), true, |_, _| false).unwrap();
        assert!(!gate.valid(&once.job));
        host.cancel_focus();
        assert!(!gate.valid(&later.job));
    }
}
