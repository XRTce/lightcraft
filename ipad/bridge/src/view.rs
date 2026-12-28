//! The editor's picture of a photo, and where on the photo a point of that picture is.

use lightcraft_engine::Session;
use lightcraft_engine::catalog::PhotoId;
use lightcraft_engine::pipeline::{PixelWindow, geometry::Frame};
use lightcraft_geom::Point;

use crate::{Core, CoreError, Pixels};

/// Which picture of a photo to render.
#[derive(Debug, Clone, uniffi::Record)]
pub struct ViewRequest {
    pub photo: u64,
    /// The whole picture fits into this many pixels.
    pub max_width: u32,
    pub max_height: u32,
    /// Faster, for slider drags.
    pub draft: bool,
    /// `false`: the straightened photo with what the crop cuts off, for the crop tool.
    pub cropped: bool,
    /// Without the edits (the crop stays).
    pub before: bool,
    /// Only this part of the picture, for a view zoomed in; `None`: all of it.
    pub part: Option<Part>,
}

/// A part of a picture, 0 to 1 from its top left corner.
#[derive(Debug, Clone, Copy, uniffi::Record)]
pub struct Part {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct View {
    pub pixels: Pixels,
    /// 3 × [`HISTOGRAM_BINS`] heights from 0 to 1: red, green, blue. Empty for a part.
    pub histogram: Vec<f32>,
}

/// 0 to 1 from the top left corner, of the picture on screen or of the photo.
#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct Position {
    pub x: f64,
    pub y: f64,
}

/// Which coordinates the engine wants.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum PhotoSpace {
    /// Spots, white balance, crop.
    Image,
    /// Masks, which stay on the subject when lens corrections move it.
    Mask,
}

pub const HISTOGRAM_BINS: usize = 128;

fn frame(s: &Session, id: PhotoId, cropped: bool, space: PhotoSpace) -> Option<Frame> {
    let p = s.catalog.photo(id)?;
    let d = &p.develop;
    let frame = Frame::with_lens(p.width.max(1) as usize, p.height.max(1) as usize, d, cropped, p.embedded_lens.as_deref());
    Some(match space {
        PhotoSpace::Image => frame,
        PhotoSpace::Mask => frame.for_mask(true).into_owned(),
    })
}

fn heights(channel: &[u32], scale: f32) -> impl Iterator<Item = f32> + '_ {
    let per_bin = channel.len().div_ceil(HISTOGRAM_BINS).max(1);
    // (the ends are clipped pixels, which would flatten everything else)
    channel.chunks(per_bin).map(move |bins| (bins.iter().sum::<u32>() as f32 / scale).min(1.0))
}

#[uniffi::export]
impl Core {
    /// Render a photo for the editor.
    pub fn view(&self, request: ViewRequest) -> Result<View, CoreError> {
        let id = PhotoId(request.photo);
        let missing = || CoreError::NoPhoto(request.photo);
        let (w, h) = (request.max_width.max(1) as usize, request.max_height.max(1) as usize);
        let job = {
            let mut s = self.lock();
            if request.before || request.part.is_some() {
                let (w, h) = frame(&s, id, request.cropped, PhotoSpace::Image).ok_or_else(missing)?.fit(w, h);
                let window = match request.part {
                    None => PixelWindow { x: 0, y: 0, w, h },
                    Some(p) => {
                        let at = |v: f64, size: usize| ((v.clamp(0.0, 1.0) * size as f64) as usize).min(size - 1);
                        let (x, y) = (at(p.x, w), at(p.y, h));
                        let length = |v: f64, size: usize, from: usize| ((v.max(0.0) * size as f64).ceil() as usize).clamp(1, size - from);
                        PixelWindow { x, y, w: length(p.width, w, x), h: length(p.height, h, y) }
                    }
                };
                if request.before { s.region_job_before(id, w, h, window, request.cropped) } else { s.region_job(id, w, h, window, request.cropped) }
            } else {
                s.loupe_job(id, w, h, request.cropped)
            }
            .ok_or_else(missing)?
        };
        let result = if request.draft { job.draft() } else { job }.run();
        self.lock().accept(&result);
        let rendered = result.rendered.map_err(CoreError::Render)?;
        let h = &rendered.histogram;
        let histogram = if request.part.is_some() || h.total == 0 {
            Vec::new()
        } else {
            let peak = [&h.r, &h.g, &h.b].iter().flat_map(|c| c.iter().skip(1).take(c.len().saturating_sub(2))).max().copied().unwrap_or(1).max(1);
            let scale = (peak as f32) * h.r.len().div_ceil(HISTOGRAM_BINS).max(1) as f32;
            heights(&h.r, scale).chain(heights(&h.g, scale)).chain(heights(&h.b, scale)).collect()
        };
        let image = rendered.image;
        Ok(View { pixels: Pixels { width: image.width as u32, height: image.height as u32, rgba: image.data.into_flattened() }, histogram })
    }

    /// Where on photo `photo` the points of its picture are. Points outside the photo come back below 0 or above 1.
    pub fn to_photo(&self, photo: u64, cropped: bool, space: PhotoSpace, points: Vec<Position>) -> Result<Vec<Position>, CoreError> {
        let frame = frame(&self.lock(), PhotoId(photo), cropped, space).ok_or(CoreError::NoPhoto(photo))?;
        let map = frame.out_to_norm(1, 1);
        Ok(points
            .into_iter()
            .map(|p| {
                let on_photo = map.apply(Point::new(p.x, p.y));
                let q = if space == PhotoSpace::Mask { frame.norm_to_mask(on_photo) } else { on_photo };
                Position { x: q.x, y: q.y }
            })
            .collect())
    }

    /// The inverse of [`Core::to_photo`]. `None`: a point a strong lens correction moves out of the picture.
    pub fn from_photo(&self, photo: u64, cropped: bool, space: PhotoSpace, points: Vec<Position>) -> Result<Vec<Option<Position>>, CoreError> {
        let frame = frame(&self.lock(), PhotoId(photo), cropped, space).ok_or(CoreError::NoPhoto(photo))?;
        let map = frame.norm_to_out(1, 1);
        let of_mask = frame.mask_to_out(1, 1);
        Ok(points
            .into_iter()
            .map(|p| {
                let p = Point::new(p.x, p.y);
                let q = if space == PhotoSpace::Mask { of_mask(p)? } else { map.apply(p) };
                Some(Position { x: q.x, y: q.y })
            })
            .collect())
    }
}
