//! A single explicitly requested physical rectangle on the currently streamed
//! display. Never enumerate or capture a different display as a fallback.
use crate::platform::windows::{BitmapDC, DC};
use base::message_proto::DisplayInfo;
use image::{codecs::png::PngEncoder, ColorType, ImageEncoder};
use std::mem;
use winapi::{
    shared::windef::{HBITMAP, POINT},
    um::{
        wingdi::{
            BitBlt, CreateCompatibleBitmap, DeleteObject, GetDIBits, BITMAPINFO, BITMAPINFOHEADER,
            BI_RGB, DIB_RGB_COLORS, SRCCOPY,
        },
        winuser::{GetMonitorInfoW, MonitorFromPoint, MONITORINFOEXW, MONITOR_DEFAULTTONULL},
    },
};

pub(crate) struct Crop {
    pub x: i32,
    pub y: i32,
    pub w: u32,
    pub h: u32,
}

struct Bitmap(HBITMAP);

impl Drop for Bitmap {
    fn drop(&mut self) {
        if unsafe { DeleteObject(self.0.cast()) } == 0 {
            hbb_common::log::trace!("Ruang bitmap cleanup failed");
        }
    }
}

impl Crop {
    pub(crate) fn bounded(&self) -> bool {
        (1..=8192).contains(&self.w)
            && (1..=8192).contains(&self.h)
            && self.w * self.h <= 16 * 1024 * 1024
    }

    fn fits(&self, display: &DisplayInfo) -> bool {
        self.bounded()
            && display.online
            && !display.name.is_empty()
            && self.x >= display.x
            && self.y >= display.y
            && i64::from(self.x) + i64::from(self.w)
                <= i64::from(display.x) + i64::from(display.width)
            && i64::from(self.y) + i64::from(self.h)
                <= i64::from(display.y) + i64::from(display.height)
    }

    fn same_monitor(&self, display: &DisplayInfo) -> bool {
        unsafe {
            let monitor = MonitorFromPoint(
                POINT {
                    x: self.x,
                    y: self.y,
                },
                MONITOR_DEFAULTTONULL,
            );
            let mut info: MONITORINFOEXW = mem::zeroed();
            info.cbSize = mem::size_of_val(&info) as u32;
            if monitor.is_null()
                || GetMonitorInfoW(monitor, (&mut info as *mut MONITORINFOEXW).cast()) == 0
            {
                return false;
            }
            let r = info.rcMonitor;
            info.szDevice
                .iter()
                .copied()
                .take_while(|c| *c != 0)
                .eq(display.name.encode_utf16())
                && (r.left, r.top) == (display.x, display.y)
                && r.right.checked_sub(r.left) == Some(display.width)
                && r.bottom.checked_sub(r.top) == Some(display.height)
        }
    }

    fn pixels(&self, display: &DisplayInfo, current: &impl Fn() -> bool) -> Option<Vec<u8>> {
        let (w, h) = (self.w as i32, self.h as i32);
        let dc = DC::new().ok()?;
        unsafe {
            let handle = CreateCompatibleBitmap(dc.0, w, h);
            if handle.is_null() {
                return None;
            }
            let bitmap = Bitmap(handle);
            let selected = BitmapDC::new(dc.0, bitmap.0).ok()?;
            if !current()
                || !self.same_monitor(display)
                || BitBlt(selected.dc(), 0, 0, w, h, dc.0, self.x, self.y, SRCCOPY) == 0
            {
                return None;
            }
            // GetDIBits requires the bitmap to be deselected.
            drop(selected);
            if !current() || !self.same_monitor(display) {
                return None;
            }
            let mut info: BITMAPINFO = mem::zeroed();
            info.bmiHeader.biSize = mem::size_of::<BITMAPINFOHEADER>() as u32;
            info.bmiHeader.biWidth = w;
            info.bmiHeader.biHeight = -h;
            info.bmiHeader.biPlanes = 1;
            info.bmiHeader.biBitCount = 32;
            info.bmiHeader.biCompression = BI_RGB;
            let mut data = vec![0u8; (self.w * self.h * 4) as usize];
            if GetDIBits(
                dc.0,
                bitmap.0,
                0,
                self.h,
                data.as_mut_ptr().cast(),
                &mut info,
                DIB_RGB_COLORS,
            ) != h
            {
                return None;
            }
            Some(data)
        }
    }

    pub(crate) fn capture(
        &self,
        display: &DisplayInfo,
        current: &impl Fn() -> bool,
    ) -> Option<Vec<u8>> {
        if !self.fits(display) || !current() {
            return None;
        }
        let mut data = super::physical(|| Ok(self.pixels(display, current))).ok()??;
        for pixel in data.chunks_exact_mut(4) {
            pixel.swap(0, 2);
            pixel[3] = 255;
        }
        let mut bytes = Vec::new();
        PngEncoder::new(&mut bytes)
            .write_image(&data, self.w, self.h, ColorType::Rgba8)
            .ok()?;
        current().then_some(bytes)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ruang_snip_bounds_cannot_escape_the_selected_monitor() {
        let display = DisplayInfo {
            name: "display".into(),
            x: -1024,
            y: 12,
            width: 1024,
            height: 768,
            online: true,
            ..Default::default()
        };
        let mut crop = Crop {
            x: -1024,
            y: 12,
            w: 1024,
            h: 768,
        };
        assert!(crop.fits(&display));
        crop.x += 1;
        assert!(!crop.fits(&display));
        crop.x = i32::MAX;
        assert!(!crop.fits(&display));
        crop.x = -122;
        crop.w = 50;
        crop.h = 0;
        assert!(!crop.fits(&display));
        crop.h = 8192;
        crop.w = 8192;
        assert!(!crop.bounded());
    }
}
