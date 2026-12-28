//! One in-memory PNG per authorized session. The controller sends the exact
//! reviewed crop, so a later change of foreground window cannot change it.
use image::{codecs::png::PngDecoder, io::Limits, DynamicImage, ImageDecoder, RgbaImage};
use std::time::{Duration, Instant};

const CHUNK: usize = 45_000;
const MAX_BYTES: usize = 8 * 1024 * 1024;
const MAX_PIXELS: u64 = 16 * 1024 * 1024;
const IDLE: Duration = Duration::from_secs(15);
const SIGNATURE: &[u8] = b"\x89PNG\r\n\x1a\n";
const END: &[u8] = b"\0\0\0\0IEND\xae\x42\x60\x82";

pub(super) fn chunk_len(index: usize, size: usize) -> Option<usize> {
    if !(SIGNATURE.len() + END.len()..=MAX_BYTES).contains(&size) {
        return None;
    }
    let offset = index.checked_mul(CHUNK)?;
    (offset < size).then(|| CHUNK.min(size - offset))
}

struct Partial {
    epoch: u64,
    upload: String,
    size: usize,
    bytes: Vec<u8>,
    touched: Instant,
}

#[derive(Default)]
pub(super) struct Upload(Option<Partial>);

impl Upload {
    pub(super) fn pending(&mut self, epoch: u64, now: Instant) -> bool {
        if self
            .0
            .as_ref()
            .is_some_and(|p| p.epoch != epoch || now.saturating_duration_since(p.touched) >= IDLE)
        {
            self.0 = None;
        }
        self.0.is_some()
    }

    pub(super) fn push(
        &mut self,
        epoch: u64,
        upload: &str,
        index: usize,
        size: usize,
        data: &str,
    ) -> Option<()> {
        self.pending(epoch, Instant::now());
        let expected = chunk_len(index, size)?;
        let part = crate::decode64(data).ok()?;
        if part.len() != expected {
            return None;
        }
        if index == 0 {
            if !part.starts_with(SIGNATURE) || self.0.as_ref().is_some_and(|p| p.upload == upload) {
                return None;
            }
            self.0 = Some(Partial {
                epoch,
                upload: upload.to_owned(),
                size,
                bytes: Vec::new(),
                touched: Instant::now(),
            });
        }
        let pending = self.0.as_mut()?;
        if pending.upload != upload || pending.size != size || pending.bytes.len() != index * CHUNK
        {
            return None;
        }
        pending.bytes.extend_from_slice(&part);
        pending.touched = Instant::now();
        Some(())
    }

    pub(super) fn peek_decoded(&mut self, epoch: u64, upload: &str) -> Option<RgbaImage> {
        if !self.pending(epoch, Instant::now()) || self.0.as_ref()?.upload != upload {
            return None;
        }
        let p = self.0.as_ref()?;
        if p.bytes.len() != p.size || !p.bytes.ends_with(END) {
            return None;
        }
        decode(&p.bytes)
    }

    pub(super) fn commit(&mut self) {
        self.0 = None;
    }
}

pub(super) fn decode(bytes: &[u8]) -> Option<RgbaImage> {
    let mut limits = Limits::default();
    limits.max_image_width = Some(8192);
    limits.max_image_height = Some(8192);
    limits.max_alloc = Some(MAX_PIXELS * 4);
    let decoder = PngDecoder::with_limits(bytes, limits).ok()?;
    let (w, h) = decoder.dimensions();
    if decoder.is_apng()
        || u64::from(w) * u64::from(h) > MAX_PIXELS
        || decoder.total_bytes() > MAX_PIXELS * 4
    {
        return None;
    }
    Some(DynamicImage::from_decoder(decoder).ok()?.into_rgba8())
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::{codecs::png::PngEncoder, ColorType, ImageEncoder};

    fn sample(w: u32, h: u32) -> Vec<u8> {
        let mut bytes = Vec::new();
        PngEncoder::new(&mut bytes)
            .write_image(&vec![37; (w * h * 4) as usize], w, h, ColorType::Rgba8)
            .unwrap();
        bytes
    }

    #[test]
    fn ruang_image_is_single_use_and_only_decodes_static_png() {
        let mut image = Upload::default();
        let png = sample(3, 2);
        image
            .push(1, "a", 0, png.len(), &crate::encode64(&png))
            .unwrap();
        assert!(image.peek_decoded(1, "b").is_none());
        let pixels = image.peek_decoded(1, "a").unwrap();
        assert_eq!(pixels.dimensions(), (3, 2));
        assert_eq!(pixels.into_raw(), vec![37; 24]);
        // A failed clipboard open must allow retrying the same reviewed upload.
        assert!(image.peek_decoded(1, "a").is_some());
        image.commit();
        assert!(image.peek_decoded(1, "a").is_none());

        let mut bad = png.clone();
        bad.pop();
        image
            .push(1, "b", 0, bad.len(), &crate::encode64(&bad))
            .unwrap();
        assert!(image.peek_decoded(1, "b").is_none());
        assert!(decode(&sample(8193, 1)).is_none());
        assert!(decode(b"not a png").is_none());
    }

    #[test]
    fn ruang_image_chunks_are_ordered_bounded_and_scoped() {
        let mut image = Upload::default();
        let mut first = vec![0; CHUNK];
        first[..SIGNATURE.len()].copy_from_slice(SIGNATURE);
        let data = crate::encode64(first);
        let last = crate::encode64(b"x");
        let size = CHUNK * 2 + 1;
        assert_eq!(chunk_len(2, size), Some(1));
        assert_eq!(chunk_len(3, size), None);
        assert_eq!(chunk_len(usize::MAX, size), None);
        assert_eq!(chunk_len(0, MAX_BYTES + 1), None);
        assert!(image.push(1, "a", 1, size, &data).is_none());
        assert!(image.push(1, "a", 0, size, &last).is_none());
        assert!(image.push(1, "a", 0, size, &data).is_some());
        assert!(image.push(1, "a", 0, size, &data).is_none());
        assert!(image.push(1, "b", 1, size, &data).is_none());
        assert!(image.push(1, "a", 2, size, &last).is_none());
        assert!(image.push(1, "a", 1, size + 1, &data).is_none());
        assert!(image.push(1, "a", 1, size, &data).is_some());
        assert!(image.push(1, "a", 1, size, &data).is_none());
        assert!(image.push(1, "a", 2, size, &last).is_some());
        assert!(image.peek_decoded(1, "a").is_none());
        assert!(image.push(1, "c", 0, size, &data).is_some());
        assert!(!image.pending(2, Instant::now()));
        assert!(image.push(2, "c", 1, size, &data).is_none());
        assert!(image.push(2, "d", 0, size, &data).is_some());
        assert!(!image.pending(2, Instant::now() + IDLE));
    }
}
