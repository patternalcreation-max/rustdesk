//! Short-lived per-connection snips. No disk writes, clipboard reads or polling.
use base::message_proto::DisplayInfo;
use image::{
    codecs::{png::PngEncoder, webp::WebPEncoder},
    ColorType, ImageEncoder, ImageFormat,
};
use serde_json::{json, Value};
use std::{
    collections::VecDeque,
    time::{Duration, Instant},
};
use tiny_skia::{Paint, PathBuilder, Pixmap, Rect, Stroke, Transform};
use uuid::Uuid;

const SLOTS: usize = 8;
const LIMIT: usize = 32 * 1024 * 1024;
const TTL: Duration = Duration::from_secs(180);
pub(super) type Mark = [u32; 6];

pub(super) fn valid(marks: &[Mark]) -> bool {
    marks.len() <= 12
        && marks.iter().all(|&[tool, x1, y1, x2, y2, color]| {
            tool <= 2
                && color <= 3
                && [x1, y1, x2, y2].iter().all(|v| *v <= 8192)
                && (x1 != x2 || y1 != y2)
                && (tool == 0 || (x1 != x2 && y1 != y2))
        })
}
struct Entry {
    slot: String,
    time: Instant,
    display: DisplayInfo,
    png: Vec<u8>,
    epoch: u64,
}
#[derive(Default)]
pub(super) struct Pins(VecDeque<Entry>);

impl Pins {
    pub(super) fn pending(&mut self, epoch: u64, now: Instant) -> bool {
        self.0
            .retain(|e| e.epoch == epoch && now.saturating_duration_since(e.time) < TTL);
        !self.0.is_empty()
    }
    pub(super) fn pin(
        &mut self,
        epoch: u64,
        display: &DisplayInfo,
        png: Vec<u8>,
        now: Instant,
    ) -> Option<Value> {
        if png.is_empty()
            || png.len() > 8 * 1024 * 1024
            || !display.online
            || display.name.is_empty()
        {
            return None;
        }
        // Only bytes encoded by Crop::capture from a bounded, verified GDI rectangle.
        let image = image::load_from_memory_with_format(&png, ImageFormat::Png).ok()?;
        let (w, h) = (image.width(), image.height());
        let mut thumb = Vec::new();
        for edge in [112, 64, 40] {
            let preview = image.thumbnail(edge.min(w), edge.min(h)).to_rgba8();
            thumb.clear();
            WebPEncoder::new_lossless(&mut thumb)
                .write_image(
                    preview.as_raw(),
                    preview.width(),
                    preview.height(),
                    ColorType::Rgba8,
                )
                .ok()?;
            if thumb.len() <= 11000 {
                break;
            }
        }
        if thumb.len() > 11000 {
            return None;
        }
        self.pending(epoch, now);
        while self.0.len() >= SLOTS
            || self.0.iter().map(|e| e.png.len()).sum::<usize>() + png.len() > LIMIT
        {
            self.0.pop_front()?;
        }
        let slot = Uuid::new_v4().to_string();
        let response = json!({"slot":slot,"thumb":crate::encode64(thumb),"w":w,"h":h});
        self.0.push_back(Entry {
            slot,
            time: now,
            display: display.clone(),
            png,
            epoch,
        });
        Some(response)
    }

    pub(super) fn open(
        &mut self,
        epoch: u64,
        display: &DisplayInfo,
        slot: &str,
        marks: &[Mark],
        now: Instant,
    ) -> Option<Vec<u8>> {
        if !self.pending(epoch, now) || !valid(marks) || !display.online {
            return None;
        }
        let e = self.0.iter().find(|e| {
            e.slot == slot
                && e.display.name == display.name
                && e.display.x == display.x
                && e.display.y == display.y
                && e.display.width == display.width
                && e.display.height == display.height
        })?;
        if marks.is_empty() {
            return Some(e.png.clone());
        }
        render(&e.png, marks)
    }
}

/// Rasterize on a fresh copy. Source pixels are opaque, so RGBA is premultiplied.
fn render(png: &[u8], marks: &[Mark]) -> Option<Vec<u8>> {
    let raw = image::load_from_memory_with_format(png, ImageFormat::Png)
        .ok()?
        .to_rgba8();
    let (w, h) = raw.dimensions();
    let mut canvas = Pixmap::from_vec(raw.into_raw(), tiny_skia::IntSize::from_wh(w, h)?)?;
    let width = (w.min(h) as f32 / 120.0).clamp(2., 18.);
    for &[tool, x1, y1, x2, y2, color] in marks {
        if x1.max(x2) > w || y1.max(y2) > h {
            return None;
        }
        let [r, g, b] = [
            [255, 80, 59],
            [255, 207, 41],
            [0, 189, 194],
            [255, 255, 255],
        ][color as usize];
        let mut paint = Paint::default();
        paint.set_color_rgba8(r, g, b, 255);
        let trans = Transform::identity();
        if tool == 2 {
            paint.set_color_rgba8(0, 0, 0, 255);
            paint.anti_alias = false;
            canvas.fill_rect(
                Rect::from_xywh(
                    x1.min(x2) as _,
                    y1.min(y2) as _,
                    x1.abs_diff(x2) as _,
                    y1.abs_diff(y2) as _,
                )?,
                &paint,
                trans,
                None,
            );
            continue;
        }
        let (a, b, x, y) = (x1 as f32, y1 as f32, x2 as f32, y2 as f32);
        let mut path = PathBuilder::new();
        path.move_to(a, b);
        if tool == 0 {
            path.line_to(x, y);
            let dx = x - a;
            let dy = y - b;
            let k = (width * 4.5 / dx.hypot(dy)).min(0.4);
            path.move_to(x - dx * k - dy * k * 0.6, y - dy * k + dx * k * 0.6);
            path.line_to(x, y);
            path.line_to(x - dx * k + dy * k * 0.6, y - dy * k - dx * k * 0.6);
        } else {
            path.line_to(x, b);
            path.line_to(x, y);
            path.line_to(a, y);
            path.close();
        }
        let stroke = Stroke {
            width,
            line_cap: tiny_skia::LineCap::Round,
            line_join: tiny_skia::LineJoin::Round,
            ..Default::default()
        };
        canvas.stroke_path(&path.finish()?, &paint, &stroke, trans, None);
    }
    let mut result = Vec::new();
    PngEncoder::new(&mut result)
        .write_image(canvas.data(), w, h, ColorType::Rgba8)
        .ok()?;
    Some(result)
}

#[cfg(test)]
mod tests {
    use super::*;
    fn example() -> (DisplayInfo, Vec<u8>) {
        let d = DisplayInfo {
            online: true,
            name: "view".into(),
            width: 80,
            height: 32,
            ..Default::default()
        };
        let mut png = vec![];
        PngEncoder::new(&mut png)
            .write_image(&[255; 32 * 32 * 4], 32, 32, ColorType::Rgba8)
            .unwrap();
        (d, png)
    }
    #[test]
    fn ruang_eight_webp_snips_expire_without_crossing_displays_or_epochs() {
        let mut cache = Pins::default();
        let (mut d, png) = example();
        let now = Instant::now();
        let mut ids = vec![];
        for _ in 0..9 {
            let v = cache.pin(3, &d, png.clone(), now).unwrap();
            assert!(v["thumb"].as_str().unwrap().starts_with("UklGR"));
            ids.push(v["slot"].as_str().unwrap().to_owned());
        }
        assert!(cache.open(3, &d, &ids[0], &[], now).is_none());
        assert_eq!(cache.open(3, &d, &ids[1], &[], now).unwrap(), png);
        d.x = 1;
        assert!(cache.open(3, &d, &ids[1], &[], now).is_none());
        assert!(!cache.pending(3, now + TTL));
        cache.pin(3, &d, png, now).unwrap();
        assert!(!cache.pending(4, now));
    }
    #[test]
    fn ruang_vector_marks_bound_cover_and_keep_original_immutable() {
        let mut cache = Pins::default();
        let (d, png) = example();
        let now = Instant::now();
        let v = cache.pin(3, &d, png.clone(), now).unwrap();
        let key = v["slot"].as_str().unwrap();
        let edited = cache
            .open(
                3,
                &d,
                key,
                &[
                    [0, 1, 1, 8, 3, 0],
                    [1, 2, 2, 21, 17, 1],
                    [2, 5, 5, 15, 15, 0],
                ],
                now,
            )
            .unwrap();
        let pixels = image::load_from_memory(&edited).unwrap().to_rgba8();
        assert_eq!(pixels.get_pixel(10, 10).0, [0, 0, 0, 255]);
        assert_eq!(pixels.get_pixel(31, 31).0, [255; 4]);
        assert_eq!(cache.open(3, &d, key, &[], now).unwrap(), png);
        assert!(cache
            .open(3, &d, key, &[[2, 0, 0, 33, 33, 0]], now)
            .is_none());
        assert!(!valid(&[[2, 0, 0, 1, 1, 0]; 13]));
    }
}
