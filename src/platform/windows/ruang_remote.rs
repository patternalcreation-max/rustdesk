//! Bounded poll and transfer workers private to each authorized connection.
//! Markers pass through RustDesk's existing input queue, never a UI broadcast.
#[path = "ruang_compose.rs"]
mod compose;
#[path = "ruang_image.rs"]
mod crop;
#[path = "ruang_events.rs"]
mod events;
#[path = "ruang_focus.rs"]
mod focus;
#[path = "ruang_pins.rs"]
mod pins;
#[path = "ruang_copy.rs"]
mod selection;
#[path = "ruang_text.rs"]
mod text;

use super::layout::{snip::Crop, windows::Shelf};
use crate::{
    common::input::{MOUSE_BUTTON_LEFT, MOUSE_TYPE_DOWN, MOUSE_TYPE_UP},
    platform::windows::{desktop_changed, is_foreground_window_elevated},
    portable_service::client as portable,
};
use base::message_proto::DisplayInfo;
use serde_derive::Deserialize;
use serde_json::{json, Value};
use std::{
    sync::{
        atomic::{AtomicBool, AtomicU64, Ordering},
        mpsc::{sync_channel, RecvTimeoutError, SyncSender},
        Arc, Mutex,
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

pub(crate) fn passive_clipboard(platform: &str) -> bool {
    !platform.eq_ignore_ascii_case("ios") && !platform.eq_ignore_ascii_case("ipados")
}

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
    #[serde(rename = "video_pace")]
    VideoPace { id: u64, idle: u32 },
    #[serde(rename = "front_wait")]
    FrontWait {
        id: u64,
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
    #[serde(rename = "stage_resize")]
    StageResize {
        id: u64,
        display: usize,
        #[serde(rename = "fromW")]
        from_w: i32,
        #[serde(rename = "fromH")]
        from_h: i32,
        w: u32,
        h: u32,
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
    #[serde(rename = "compose_chunk")]
    ComposeChunk {
        id: u64,
        upload: String,
        index: usize,
        size: usize,
        data: String,
    },
    #[serde(rename = "compose_deliver")]
    ComposeDeliver {
        id: u64,
        token: String,
        field: String,
        text: Option<String>,
        upload: Option<String>,
        restore: Option<bool>,
    },
    Copy {
        id: u64,
    },
    #[serde(rename = "selection_capture")]
    SelectionCapture {
        id: u64,
    },
    #[serde(rename = "snip_capture")]
    SnipCapture {
        id: u64,
        display: usize,
        x: i32,
        y: i32,
        w: u32,
        h: u32,
    },
    #[serde(rename = "snip_pin")]
    SnipPin {
        id: u64,
        display: usize,
        x: i32,
        y: i32,
        w: u32,
        h: u32,
    },
    #[serde(rename = "snip_open")]
    SnipOpen {
        id: u64,
        display: usize,
        slot: String,
        #[serde(default)]
        marks: Vec<pins::Mark>,
    },
    #[serde(rename = "snip_clear")]
    SnipClear {
        id: u64,
    },
    ReadCopy {
        id: u64,
        ticket: String,
        index: usize,
    },
    Image {
        id: u64,
        upload: String,
        index: usize,
        size: usize,
        data: String,
    },
    ImagePaste {
        id: u64,
        upload: String,
        token: Option<String>,
        field: Option<String>,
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
    fn reads_clipboard(&self) -> bool {
        matches!(
            self,
            Self::Copy { .. }
                | Self::ReadCopy { .. }
                | Self::SelectionCapture { .. }
                | Self::SnipCapture { .. }
                | Self::SnipPin { .. }
                | Self::SnipOpen { .. }
                | Self::SnipClear { .. }
        )
    }

    fn poll(&self) -> bool {
        matches!(self, Self::Windows { .. } | Self::Foreground { .. } | Self::VideoPace { .. })
    }

    fn parse(raw: &str, last: u64) -> Option<Self> {
        if raw.len() > MAX_INSERT_BYTES {
            return None;
        }
        let request: Self = serde_json::from_str(raw).ok()?;
        if raw.len() > 1024
            && !matches!(
                request,
                Self::Insert { .. }
                    | Self::Image { .. }
                    | Self::ComposeChunk { .. }
                    | Self::ComposeDeliver { text: Some(_), .. }
            )
        {
            return None;
        }
        let valid = |token: &str| uuid::Uuid::parse_str(token).is_ok();
        let allowed = match &request {
            Self::VideoPace { idle, .. } => matches!(*idle, 0 | 8 | 15),
            Self::Focus { field: None, .. }
            | Self::FrontWait { .. }
            | Self::Windows { .. }
            | Self::Foreground { .. } => true,
            Self::Focus {
                field: Some(token), ..
            }
            | Self::Activate { token, .. } => valid(token),
            Self::StageResize {
                from_w,
                from_h,
                w,
                h,
                ..
            } => *from_w > 0 && *from_h > 0 && (480..=3840).contains(w) && (480..=3840).contains(h),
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
            Self::ComposeChunk {
                upload,
                index,
                size,
                data,
                ..
            } => {
                valid(upload)
                    && compose::chunk_len(*index, *size)
                        .is_some_and(|len| data.len() == len.div_ceil(3) * 4)
            }
            Self::ComposeDeliver {
                token,
                field,
                text,
                upload,
                ..
            } => {
                valid(token)
                    && valid(field)
                    && match (text, upload) {
                        (Some(text), None) => compose::valid_text(text, false),
                        (None, Some(upload)) => valid(upload),
                        _ => false,
                    }
            }
            Self::Copy { .. } | Self::SelectionCapture { .. } => true,
            Self::SnipOpen { slot, marks, .. } => valid(slot) && pins::valid(marks),
            Self::SnipClear { .. } => true,
            Self::SnipCapture { x, y, w, h, .. } | Self::SnipPin { x, y, w, h, .. } => Crop {
                x: *x,
                y: *y,
                w: *w,
                h: *h,
            }
            .bounded(),
            Self::ReadCopy { ticket, index, .. } => valid(ticket) && *index < selection::MAX_CHUNKS,
            Self::Image {
                upload,
                index,
                size,
                data,
                ..
            } => {
                valid(upload)
                    && crop::chunk_len(*index, *size)
                        .is_some_and(|n| data.len() == n.div_ceil(3) * 4)
            }
            Self::ImagePaste {
                upload,
                token,
                field,
                ..
            } => {
                valid(upload)
                    && match (token, field) {
                        (Some(t), Some(f)) => valid(t) && valid(f),
                        (None, None) => true,
                        _ => false,
                    }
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
            Self::VideoPace { id, .. } => ("video_pace", *id),
            Self::FrontWait { id } => ("front_wait", *id),
            Self::Windows { id } => ("windows", *id),
            Self::Activate { id, .. } => ("activate", *id),
            Self::Foreground { id } => ("foreground", *id),
            Self::StageResize { id, .. } => ("stage_resize", *id),
            Self::Adapt { id, .. } => ("adapt", *id),
            Self::Insert { id, .. } => ("insert", *id),
            Self::ComposeChunk { id, .. } => ("compose_chunk", *id),
            Self::ComposeDeliver { id, .. } => ("compose_deliver", *id),
            Self::Copy { id } => ("copy", *id),
            Self::SelectionCapture { id } => ("selection_capture", *id),
            Self::SnipPin { id, .. } => ("snip_pin", *id),
            Self::SnipOpen { id, .. } => ("snip_open", *id),
            Self::SnipClear { id } => ("snip_clear", *id),
            Self::SnipCapture { id, .. } => ("snip_capture", *id),
            Self::ReadCopy { id, .. } => ("readcopy", *id),
            Self::Image { id, .. } => ("image", *id),
            Self::ImagePaste { id, .. } => ("imagepaste", *id),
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
    display: Option<DisplayInfo>,
    start: Instant,
    clipboard_epoch: u64,
    click: Option<(i32, i32)>,
}

pub(crate) struct Marker {
    sender: Arc<SyncSender<Option<Job>>>,
    job: Job,
}

impl Marker {
    pub(crate) fn video_pace(&self) -> Option<(u64, u32)> {
        if let Request::VideoPace { id, idle } = self.job.request {
            Some((id, idle))
        } else {
            None
        }
    }

    pub(crate) fn bind_display(
        &mut self,
        active: usize,
        lookup: impl FnOnce(usize) -> Option<DisplayInfo>,
    ) {
        if let Request::SnipCapture { display, .. }
        | Request::SnipPin { display, .. }
        | Request::SnipOpen { display, .. }
        | Request::StageResize { display, .. } = self.job.request
        {
            if display == active {
                self.job.display = lookup(active);
            }
        }
    }

    pub(crate) fn reads_clipboard(&self) -> bool {
        self.job.request.reads_clipboard()
    }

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
    clipboard_epoch: AtomicU64,
    capture_epoch: AtomicU64,
    focus: AtomicU64,
    front: AtomicU64,
}

impl Gate {
    fn set_clipboard(&self, enabled: bool) {
        if self.clipboard.swap(enabled, Ordering::AcqRel) && !enabled {
            self.clipboard_epoch.fetch_add(1, Ordering::AcqRel);
            self.capture_epoch.fetch_add(1, Ordering::AcqRel);
        }
    }

    fn epoch(&self, request: &Request) -> u64 {
        if request.reads_clipboard() || matches!(request, Request::StageResize { .. }) {
            self.capture_epoch.load(Ordering::Acquire)
        } else {
            self.clipboard_epoch.load(Ordering::Acquire)
        }
    }

    fn clipboard_allowed(&self, job: &Job) -> bool {
        self.clipboard.load(Ordering::Acquire) && self.epoch(&job.request) == job.clipboard_epoch
    }

    fn valid(&self, job: &Job) -> bool {
        if self.revoked.load(Ordering::Acquire) {
            return false;
        }
        let clipboard = || self.clipboard_allowed(job);
        match job.request {
            Request::FrontWait { id } => {
                self.front.load(Ordering::Acquire) == id
                    && job.start.elapsed() < Duration::from_secs(26)
            }
            Request::StageResize { .. } => {
                self.epoch(&job.request) == job.clipboard_epoch
                    && job.start.elapsed() < DESKTOP_TIMEOUT
            }
            Request::Focus { id, .. } => {
                self.focus.load(Ordering::Acquire) == id && job.start.elapsed() < FOCUS_TIMEOUT
            }
            Request::Copy { id }
            | Request::SelectionCapture { id }
            | Request::SnipPin { id, .. }
            | Request::SnipOpen { id, .. }
            | Request::SnipCapture { id, .. } => {
                clipboard()
                    && self.focus.load(Ordering::Acquire) == id
                    && job.start.elapsed() < Duration::from_secs(5)
            }
            Request::Image { .. } | Request::ReadCopy { .. } | Request::ComposeChunk { .. } => {
                clipboard() && job.start.elapsed() < DESKTOP_TIMEOUT
            }
            Request::Insert { id, .. }
            | Request::ImagePaste { id, .. }
            | Request::ComposeDeliver { id, .. } => {
                clipboard()
                    && self.focus.load(Ordering::Acquire) == id
                    && job.start.elapsed() < INSERT_TIMEOUT
            }
            _ => job.start.elapsed() < DESKTOP_TIMEOUT,
        }
    }

    fn reply_ok(
        &self,
        job: &Job,
        result: Option<&Value>,
        current: impl FnOnce() -> bool,
    ) -> Option<bool> {
        // Once Windows has queued the shortcut, later input can cancel another
        // paste but cannot undo this one. Never suggest retrying it.
        if matches!(
            job.request,
            Request::ComposeDeliver { .. } | Request::ImagePaste { .. }
        ) && result.is_some_and(|v| v["pasted"] == true)
        {
            return (!self.revoked.load(Ordering::Acquire) && self.clipboard_allowed(job))
                .then_some(true);
        }
        if !self.valid(job) {
            return None;
        }
        Some(result.is_some() && current())
    }
}

struct Worker {
    started: Instant,
    gate: Arc<Gate>,
    fast: Arc<SyncSender<Option<Job>>>,
    transfer: Arc<SyncSender<Option<Job>>>,
    events: Option<Arc<SyncSender<Option<Job>>>>,
    event_reply: Arc<dyn Fn(Instant, String) -> bool + Send + Sync>,
}

impl Worker {
    fn start(reply: impl Fn(Instant, String) -> bool + Send + Sync + 'static) -> Option<Self> {
        let gate = Arc::new(Gate::default());
        let shelf = Arc::new(Mutex::new(Shelf::new()));
        let reply = Arc::new(reply);
        Some(Self {
            started: Instant::now(),
            fast: Self::spawn("ruang-fast", gate.clone(), shelf.clone(), reply.clone())?,
            transfer: Self::spawn("ruang-transfer", gate.clone(), shelf, reply.clone())?,
            events: None,
            event_reply: reply,
            gate,
        })
    }

    fn spawn(
        name: &str,
        gate: Arc<Gate>,
        shelf: Arc<Mutex<Shelf>>,
        reply: Arc<dyn Fn(Instant, String) -> bool + Send + Sync>,
    ) -> Option<Arc<SyncSender<Option<Job>>>> {
        let (sender, receiver) = sync_channel::<Option<Job>>(QUEUE_LIMIT);
        let result = thread::Builder::new().name(name.into()).spawn(move || {
            let mut focus = focus::Focus::new();
            let mut image = crop::Upload::default();
            let mut draft = compose::Draft::default();
            let mut copy = selection::Transfer::default();
            let mut pins = pins::Pins::default();
            loop {
                // An abandoned upload must expire even on an otherwise idle connection.
                let epoch = || gate.clipboard_epoch.load(Ordering::Acquire);
                let pending_copy =
                    copy.pending(gate.capture_epoch.load(Ordering::Acquire), Instant::now());
                let pending_pins =
                    pins.pending(gate.capture_epoch.load(Ordering::Acquire), Instant::now());
                let pending_draft = draft.pending(epoch(), Instant::now());
                let next = if image.pending(epoch(), Instant::now())
                    || pending_copy
                    || pending_draft
                    || pending_pins
                {
                    match receiver.recv_timeout(Duration::from_millis(250)) {
                        Ok(item) => item,
                        Err(RecvTimeoutError::Timeout) => continue,
                        Err(RecvTimeoutError::Disconnected) => break,
                    }
                } else {
                    receiver.recv().ok().flatten()
                };
                let Some(job) = next else { break };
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
                            focus.probe(&shelf, job.click, field.as_deref(), &current)
                        }
                        Request::FrontWait { .. } | Request::VideoPace { .. } => None,
                        Request::Windows { .. } => shelf.lock().unwrap().list(),
                        Request::Activate { token, .. } => {
                            shelf.lock().unwrap().activate(token, &current)
                        }
                        Request::Foreground { .. } => shelf.lock().unwrap().foreground(),
                        Request::StageResize {
                            display,
                            from_w,
                            from_h,
                            w,
                            h,
                            ..
                        } => job.display.as_ref().and_then(|info| {
                            shelf.lock().unwrap().stage_resize(
                                *display,
                                info,
                                (*from_w, *from_h),
                                (*w, *h),
                                &current,
                            )
                        }),
                        Request::Adapt {
                            token,
                            width,
                            height,
                            active_only,
                            ..
                        } => shelf.lock().unwrap().adapt(
                            token,
                            *width,
                            *height,
                            *active_only,
                            &current,
                        ),
                        Request::Insert {
                            token, field, text, ..
                        } => {
                            focus.insert(&shelf, token, field, text, &current, || gate.valid(&job))
                        }
                        Request::ComposeChunk {
                            upload,
                            index,
                            size,
                            data,
                            ..
                        } => draft
                            .push(job.clipboard_epoch, upload, *index, *size, data)
                            .map(|_| json!({"index":index})),
                        Request::ComposeDeliver {
                            token,
                            field,
                            text,
                            upload,
                            restore,
                            ..
                        } => {
                            let uploaded = upload
                                .as_deref()
                                .and_then(|key| draft.take(job.clipboard_epoch, key));
                            text.as_deref().or(uploaded.as_deref()).and_then(|text| {
                                focus.compose(
                                    &shelf,
                                    token,
                                    field,
                                    text,
                                    restore.unwrap_or(true),
                                    &current,
                                )
                            })
                        }
                        Request::Copy { .. } | Request::SelectionCapture { .. } => {
                            copy.start(job.clipboard_epoch, &mut focus, &shelf, &current)
                        }
                        Request::SnipClear { .. } => {
                            pins = pins::Pins::default();
                            copy = selection::Transfer::default();
                            Some(json!({}))
                        }
                        Request::SnipOpen { slot, marks, .. } => job
                            .display
                            .as_ref()
                            .and_then(|display| {
                                pins.open(job.clipboard_epoch, display, slot, marks, Instant::now())
                            })
                            .filter(|_| current())
                            .and_then(|png| copy.store(job.clipboard_epoch, "png", png)),
                        Request::SnipPin { x, y, w, h, .. }
                        | Request::SnipCapture { x, y, w, h, .. } => {
                            let crop = Crop {
                                x: *x,
                                y: *y,
                                w: *w,
                                h: *h,
                            };
                            job.display.as_ref().and_then(|display| {
                                let png = crop.capture(display, &current)?;
                                if op == "snip_pin" {
                                    pins.pin(job.clipboard_epoch, display, png, job.start)
                                } else {
                                    copy.store(job.clipboard_epoch, "png", png)
                                }
                            })
                        }
                        Request::ReadCopy { ticket, index, .. } => {
                            copy.read(job.clipboard_epoch, ticket, *index)
                        }
                        Request::Image {
                            upload,
                            index,
                            size,
                            data,
                            ..
                        } => image
                            .push(job.clipboard_epoch, upload, *index, *size, data)
                            .map(|_| json!({"index":index})),
                        Request::ImagePaste {
                            upload,
                            token,
                            field,
                            ..
                        } => image
                            .peek_decoded(job.clipboard_epoch, upload)
                            .filter(|_| current())
                            .and_then(|pixels| {
                                focus.image_paste(
                                    &shelf,
                                    token.as_deref(),
                                    field.as_deref(),
                                    pixels,
                                    &current,
                                    || image.commit(),
                                )
                            }),
                        Request::Arrange {
                            tokens,
                            share,
                            stacked,
                            focus,
                            ..
                        } => shelf.lock().unwrap().arrange(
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
                let Some(ok) = gate.reply_ok(&job, result.as_ref(), current) else {
                    continue;
                };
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
        Some(Arc::new(sender))
    }
}

impl Drop for Worker {
    fn drop(&mut self) {
        self.gate.revoked.store(true, Ordering::Release);
        // Wake an idle receiver even if there are markers behind a slow input
        // event. A full queue already wakes the worker and it observes revoked.
        if let Some(tx) = &self.events {
            let _ = tx.try_send(None);
        }
        let _ = self.fast.try_send(None);
        let _ = self.transfer.try_send(None);
    }
}

// The connection owns this clock. The capture service only borrows it
// weakly, so revocation also drops the rate cap without a cross-thread lock.
#[derive(Debug)]
pub(crate) struct RuangPace {
    idle: u32,
    origin: Instant,
    last_ms: AtomicU64,
}

impl RuangPace {
    pub(crate) fn new(idle: u32, origin: Instant) -> Self {
        Self { idle, origin, last_ms: AtomicU64::new(0) }
    }

    pub(crate) fn touch(&self, now: Instant) {
        self.last_ms.store(
            now.saturating_duration_since(self.origin).as_millis() as u64,
            Ordering::Relaxed,
        );
    }

    pub(crate) fn limit(&self, fps: u32, now: Instant) -> u32 {
        let ms = now.saturating_duration_since(self.origin).as_millis() as u64;
        if self.idle > 0 && ms.saturating_sub(self.last_ms.load(Ordering::Relaxed)) >= 2000 {
            fps.min(self.idle)
        } else {
            fps
        }
    }
}

#[derive(Default)]
pub(crate) struct Host {
    last: u64,
    pace: Option<Arc<RuangPace>>,
    worker: Option<Worker>,
    clipboard_revoked: Option<Instant>,
    capture_revoked: Option<Instant>,
}

impl Host {
    pub(crate) fn start_pace(&mut self, idle: u32) -> Arc<RuangPace> {
        let pace = Arc::new(RuangPace::new(idle, Instant::now()));
        self.pace = (idle != 0).then(|| pace.clone());
        pace
    }

    pub(crate) fn input_activity(&self) {
        self.cancel_focus();
        if let Some(pace) = &self.pace {
            pace.touch(Instant::now());
        }
    }

    pub(crate) fn request(
        &mut self,
        raw: &str,
        clipboard: bool,
        reply: impl Fn(Instant, String) -> bool + Send + Sync + 'static,
    ) -> Option<Marker> {
        let request = Request::parse(raw, self.last)?;
        self.last = request.header().1;
        if !clipboard {
            self.revoke_clipboard();
            if matches!(
                request,
                Request::Insert { .. }
                    | Request::ComposeChunk { .. }
                    | Request::ComposeDeliver { .. }
                    | Request::Image { .. }
                    | Request::ImagePaste { .. }
                    | Request::Copy { .. }
                    | Request::SelectionCapture { .. }
                    | Request::SnipCapture { .. }
                    | Request::SnipOpen { .. }
                    | Request::SnipPin { .. }
                    | Request::SnipClear { .. }
                    | Request::ReadCopy { .. }
            ) {
                return None;
            }
        }
        if self.worker.is_none() {
            self.worker = Worker::start(reply);
        }
        let worker = self.worker.as_mut()?;
        let focus = if matches!(
            request,
            Request::Focus { .. }
                | Request::Insert { .. }
                | Request::ComposeDeliver { .. }
                | Request::ImagePaste { .. }
                | Request::Copy { .. }
                | Request::SelectionCapture { .. }
                | Request::SnipCapture { .. }
                | Request::SnipPin { .. }
                | Request::SnipOpen { .. }
        ) {
            self.last
        } else {
            0
        };
        // A read-only poll must not invalidate the click currently being probed.
        let sender = if let Request::FrontWait { id } = request {
            if worker.events.is_none() {
                worker.events = events::start(worker.gate.clone(), worker.event_reply.clone());
            }
            worker.gate.front.store(id, Ordering::Release);
            worker.events.as_ref()?
        } else if request.poll() {
            &worker.fast
        } else {
            worker.gate.focus.store(focus, Ordering::Release);
            &worker.transfer
        };
        worker.gate.set_clipboard(clipboard);
        // Bound markers even if RustDesk's ordinary input queue is backed up.
        if Arc::strong_count(sender) > QUEUE_LIMIT {
            return None;
        }
        Some(Marker {
            sender: sender.clone(),
            job: Job {
                clipboard_epoch: worker.gate.epoch(&request),
                request,
                display: None,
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

    pub(crate) fn revoke_clipboard(&mut self) {
        self.clipboard_revoked = Some(Instant::now());
        if let Some(worker) = &self.worker {
            worker.gate.set_clipboard(false);
        }
    }

    pub(crate) fn invalidate_captures(&mut self) {
        self.capture_revoked = Some(Instant::now());
        if let Some(worker) = &self.worker {
            worker.gate.capture_epoch.fetch_add(1, Ordering::AcqRel);
        }
    }

    pub(crate) fn accepts_reply(&self, sent: Instant, payload: &str, can_copy: bool) -> bool {
        if !self
            .worker
            .as_ref()
            .is_some_and(|worker| sent >= worker.started)
        {
            return false;
        }
        // Revocation can race a completed reply already waiting in the network queue.
        let revoked = self.clipboard_revoked.is_some_and(|when| sent <= when);
        if can_copy && !revoked && !self.capture_revoked.is_some_and(|when| sent <= when) {
            return true;
        }
        #[derive(Deserialize)]
        struct Header<'a> {
            op: &'a str,
        }
        serde_json::from_str::<Header>(payload).is_ok_and(|h| match h.op {
            "copy" | "readcopy" | "selection_capture" | "snip_capture" | "snip_open"
            | "snip_pin" => false,
            "compose_deliver" | "imagepaste" => !revoked,
            _ => true,
        })
    }

    pub(crate) fn revoke(&mut self) {
        self.pace = None;
        self.worker = None;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ruang_pace_is_bounded_and_does_not_cancel_a_pending_selection() {
        for invalid in ["-1", "7", "16", "60", "true", "\"8\""] {
            assert!(Request::parse(&format!(
                r#"{{"op":"video_pace","id":1,"idle":{invalid}}}"#
            ), 0).is_none());
        }
        let mut host = Host::default();
        let first = host.request(r#"{"op":"copy","id":1}"#, true, |_, _| true).unwrap();
        let raw = r#"{"op":"video_pace","id":2,"idle":15}"#;
        let message = host.request(raw, true, |_, _| true).unwrap();
        assert_eq!(message.video_pace(), Some((2, 15)));
        assert!(host.worker.as_ref().unwrap().gate.valid(&first.job));
        assert!(host.request(raw, true, |_, _| true).is_none());
        let pace = host.start_pace(15);
        let weak = Arc::downgrade(&pace);
        drop(pace);
        host.revoke();
        assert!(weak.upgrade().is_none());
    }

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
    fn ruang_windows_and_foreground_polls_leave_transfers_valid() {
        let mut host = Host::default();
        let copy = host
            .request(r#"{"op":"copy","id":1}"#, true, |_, _| false)
            .unwrap();
        let poll = host
            .request(r#"{"op":"windows","id":2}"#, true, |_, _| false)
            .unwrap();
        let gate = &host.worker.as_ref().unwrap().gate;
        assert!(gate.valid(&copy.job));
        assert!(!Arc::ptr_eq(&copy.sender, &poll.sender));
        let _foreground = host
            .request(r#"{"op":"foreground","id":3}"#, true, |_, _| false)
            .unwrap();
        assert!(host.worker.as_ref().unwrap().gate.valid(&copy.job));
        host.cancel_focus();
        assert!(!host.worker.as_ref().unwrap().gate.valid(&copy.job));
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
    fn ruang_stage_resize_is_bounded_and_tied_to_one_monitor_subscription() {
        let request = json!({"op":"stage_resize", "id":1, "display":1,
            "fromW":1920,"fromH":1080,"w":1816,"h":1252});
        let raw = request.to_string();
        assert!(Request::parse(&raw, 0).is_some());
        for (key, value) in [
            ("display", -1),
            ("fromW", 0),
            ("fromH", -1),
            ("w", 479),
            ("h", 3841),
            ("force", 1),
        ] {
            let mut bad = request.clone();
            bad[key] = json!(value);
            assert!(Request::parse(&bad.to_string(), 0).is_none());
        }
        let mut host = Host::default();
        let mut marker = host.request(&raw, false, |_, _| false).unwrap();
        marker.bind_display(0, |_| panic!("cannot bind a different display"));
        assert!(marker.job.display.is_none());
        marker.bind_display(1, |_| Some(DisplayInfo::default()));
        assert!(marker.job.display.is_some());
        let gate = host.worker.as_ref().unwrap().gate.clone();
        assert!(gate.valid(&marker.job));
        host.invalidate_captures();
        assert!(!gate.valid(&marker.job));
    }

    #[test]
    fn ruang_foreground_one_shot_never_cancels_an_active_paste() {
        let mut host = Host::default();
        let active = host
            .request(r#"{"op":"copy","id":1}"#, true, |_, _| false)
            .unwrap();
        let watch = host
            .request(r#"{"op":"front_wait","id":2}"#, true, |_, _| false)
            .unwrap();
        let gate = &host.worker.as_ref().unwrap().gate;
        assert!(gate.valid(&active.job));
        assert!(gate.valid(&watch.job));
        let _next = host
            .request(r#"{"op":"front_wait","id":3}"#, true, |_, _| false)
            .unwrap();
        assert!(!host.worker.as_ref().unwrap().gate.valid(&watch.job));
        assert!(host.worker.as_ref().unwrap().gate.valid(&active.job));
        assert!(Request::parse(r#"{"op":"front_wait","id":4,"keys":true}"#, 0).is_none());
    }

    #[test]
    fn ruang_recent_capture_requires_consent_epoch_and_same_display() {
        let slot = uuid::Uuid::new_v4().to_string();
        let raw = json!({"op":"snip_open","id":5,"display":2,"slot":slot,"marks":[[2,0,0,5,5,0]]});
        assert!(Request::parse(&raw.to_string(), 0).is_some());
        assert!(Host::default()
            .request(&raw.to_string(), false, |_, _| false)
            .is_none());
        let mut host = Host::default();
        let mut marker = host.request(&raw.to_string(), true, |_, _| false).unwrap();
        assert!(marker.reads_clipboard());
        marker.bind_display(1, |_| panic!("cross-display lookup"));
        assert!(marker.job.display.is_none());
        assert!(!host.accepts_reply(marker.job.start, &raw.to_string(), false));
        host.invalidate_captures();
        assert!(!host.worker.as_ref().unwrap().gate.valid(&marker.job));
        let mut bad = raw.clone();
        bad["marks"] = json!([[9, 0, 0, 9999, 9999, 8]]);
        assert!(Request::parse(&bad.to_string(), 0).is_none());
    }

    #[test]
    fn ruang_removed_display_invalidates_in_flight_snips_and_queued_ticket_replies() {
        let mut host = Host::default();
        let raw = r#"{"op":"snip_capture","id":1,"display":0,"x":0,"y":0,"w":5,"h":5}"#;
        let job = host.request(raw, true, |_, _| false).unwrap().job;
        let gate = host.worker.as_ref().unwrap().gate.clone();
        assert!(gate.valid(&job));
        let mut copy = selection::Transfer::default();
        let ticket = copy.store(job.clipboard_epoch, "png", vec![1]).unwrap();
        host.invalidate_captures();
        assert!(!gate.valid(&job));
        assert!(!host.accepts_reply(job.start, raw, true));
        assert!(!host.accepts_reply(job.start, r#"{"op":"readcopy","id":2}"#, true));
        let read = json!({"op":"readcopy","id":3,"ticket":ticket["ticket"],"index":0});
        let next = host
            .request(&read.to_string(), true, |_, _| false)
            .unwrap()
            .job;
        assert!(copy
            .read(next.clipboard_epoch, ticket["ticket"].as_str().unwrap(), 0)
            .is_none());
    }

    #[test]
    fn ruang_snip_and_selection_use_only_current_authorized_display_and_clipboard() {
        let snip = r#"{"op":"snip_capture","id":1,"display":1,"x":-25,"y":20,"w":25,"h":20}"#;
        let selection = r#"{"op":"selection_capture","id":2}"#;
        let mut host = Host::default();
        for raw in [snip, selection] {
            assert!(Host::default().request(raw, false, |_, _| false).is_none());
            let mut marker = host.request(raw, true, |_, _| false).unwrap();
            assert!(marker.reads_clipboard());
            marker.bind_display(0, |_| panic!("foreign display queried"));
            assert!(marker.job.display.is_none());
            assert!(!host.accepts_reply(marker.job.start, raw, false));
            host.revoke_clipboard();
            assert!(!host.worker.as_ref().unwrap().gate.valid(&marker.job));
        }
    }

    #[test]
    fn ruang_copy_is_explicit_and_cannot_outlive_clipboard_permission() {
        let mut host = Host::default();
        let copy = r#"{"op":"copy","id":1}"#;
        assert!(host.request(copy, false, |_, _| false).is_none());
        for invalid in [
            r#"{"op":"copy","id":2,"clipboard":true}"#,
            r#"{"op":"readcopy","id":2,"index":0}"#,
            r#"{"op":"readcopy","id":2,"ticket":"not-a-ticket","index":0}"#,
        ] {
            assert!(Request::parse(invalid, 1).is_none());
        }
        let copy = host
            .request(r#"{"op":"copy","id":2}"#, true, |_, _| false)
            .unwrap();
        let gate = host.worker.as_ref().unwrap().gate.clone();
        assert!(copy.reads_clipboard() && gate.valid(&copy.job));
        let packet =
            json!({"op":"readcopy","id":3,"ticket":uuid::Uuid::new_v4().to_string(),"index":0});
        let read = host
            .request(&packet.to_string(), true, |_, _| false)
            .unwrap();
        assert!(read.reads_clipboard() && gate.valid(&read.job));
        let sent = read.job.start;
        let payload = r#"{"op":"readcopy","id":3,"ok":true,"data":"QUJD"}"#;
        assert!(host.accepts_reply(sent, payload, true));
        assert!(!host.accepts_reply(sent, payload, false));
        host.revoke_clipboard();
        assert!(!gate.valid(&read.job));
        assert!(!host.accepts_reply(sent, payload, true));
    }

    #[test]
    fn ruang_image_shape_permissions_and_revocation() {
        let upload = uuid::Uuid::new_v4().to_string();
        let token = uuid::Uuid::new_v4().to_string();
        let field = uuid::Uuid::new_v4().to_string();
        let packet = json!({
            "op":"image", "id":1, "upload":upload, "index":0,
            "size":45000, "data":crate::encode64(vec![0; 45000])
        });
        let raw = packet.to_string();
        assert!(Request::parse(&raw, 0).is_some());
        assert!(Request::parse(&raw, 1).is_none());
        for (key, value) in [
            ("upload", json!("unknown")),
            ("index", json!(1)),
            ("index", json!(-1)),
            ("size", json!(8 * 1024 * 1024 + 1)),
            ("data", json!("abcd")),
            ("file", json!("extra")),
        ] {
            let mut malformed = packet.clone();
            malformed[key] = value;
            assert!(Request::parse(&malformed.to_string(), 0).is_none());
        }
        let mut paste = json!({"op":"imagepaste", "id":2, "upload":upload});
        assert!(Request::parse(&paste.to_string(), 1).is_some());
        paste["token"] = json!(token);
        assert!(Request::parse(&paste.to_string(), 1).is_none());
        paste["field"] = json!(field);
        let target = paste.to_string();
        assert!(Request::parse(&target, 1).is_some());
        let mut denied = Host::default();
        assert!(denied.request(&raw, false, |_, _| false).is_none());
        assert!(denied.request(&target, false, |_, _| false).is_none());
        assert!(denied.worker.is_none());

        let mut host = Host::default();
        let chunk = host.request(&raw, true, |_, _| false).unwrap();
        let gate = host.worker.as_ref().unwrap().gate.clone();
        assert!(gate.valid(&chunk.job));
        host.revoke_clipboard();
        assert!(!gate.valid(&chunk.job));
        let image = host.request(&target, true, |_, _| false).unwrap();
        assert!(!gate.valid(&chunk.job));
        assert!(gate.valid(&image.job));
        host.cancel_focus();
        assert!(!gate.valid(&image.job));
    }

    #[test]
    fn ruang_compose_receipt_survives_later_input_but_not_revocation() {
        let mut host = Host::default();
        let key = uuid::Uuid::new_v4().to_string();
        let request = json!({"op":"compose_deliver","id":1,"token":key,"field":key,"text":"draft"});
        let job = host
            .request(&request.to_string(), true, |_, _| false)
            .unwrap()
            .job;
        let gate = host.worker.as_ref().unwrap().gate.clone();
        let committed = json!({"pasted":true,"restored":false});
        host.cancel_focus();
        assert!(!gate.valid(&job));
        assert_eq!(gate.reply_ok(&job, None, || false), None);
        assert_eq!(gate.reply_ok(&job, Some(&committed), || false), Some(true));
        host.invalidate_captures();
        let receipt = r#"{"op":"compose_deliver","id":1,"pasted":true}"#;
        assert!(host.accepts_reply(job.start, receipt, false));
        host.revoke_clipboard();
        assert!(!host.accepts_reply(job.start, receipt, true));
        assert_eq!(gate.reply_ok(&job, Some(&committed), || true), None);
        host.revoke();
        assert_eq!(gate.reply_ok(&job, Some(&committed), || true), None);
    }

    #[test]
    fn ruang_compose_requires_one_payload_target_and_live_permission() {
        let id = uuid::Uuid::new_v4().to_string();
        let message = json!({
            "op":"compose_deliver","id":1,"token":id,"field":id,
            "text":"a\nb", "restore":true
        });
        for (key, value) in [
            ("upload", json!(id)),
            ("field", json!("")),
            ("token", json!(12)),
            ("text", json!("\u{0}")),
            ("send", json!(true)),
        ] {
            let mut invalid = message.clone();
            invalid[key] = value;
            assert!(Request::parse(&invalid.to_string(), 0).is_none());
        }
        let mut host = Host::default();
        let raw = message.to_string();
        assert!(Host::default().request(&raw, false, |_, _| false).is_none());
        let compose = host.request(&raw, true, |_, _| false).unwrap();
        let _poll = host
            .request(r#"{"op":"windows","id":2}"#, true, |_, _| false)
            .unwrap();
        let gate = host.worker.as_ref().unwrap().gate.clone();
        assert!(gate.valid(&compose.job));
        host.revoke_clipboard();
        assert!(!gate.valid(&compose.job));
        let chunk =
            json!({"op":"compose_chunk","id":3,"upload":id,"size":1,"index":0,"data":"YQ=="});
        assert!(Request::parse(&chunk.to_string(), 2).is_some());
        assert!(host
            .request(&chunk.to_string(), false, |_, _| false)
            .is_none());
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
