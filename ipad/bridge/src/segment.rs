//! Masks from a selection the iPad made itself (Apple's Vision framework), kept the way the engine keeps those of its
//! own model: with the photo, so every LightCraft renders them alike and needs no model for it.

use lightcraft_engine::catalog::PhotoId;
use lightcraft_engine::develop::{DevelopSettings, SegMask};
use lightcraft_engine::memory;
use lightcraft_engine::segment::SUBJECT_PROMPT;
use serde_json::json;

use crate::{Core, CoreError, Pixels};

/// Finer than what Vision finds, half the most the engine takes.
const SIDE: usize = 512;

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FoundKind {
    Subject,
    /// Everything but the subject.
    Background,
    People,
}

/// How much of each pixel is selected, 0 to 255, row by row from the top left corner of [`Core::mask_source`]'s picture.
#[derive(Debug, Clone, uniffi::Record)]
pub struct Coverage {
    pub width: u32,
    pub height: u32,
    pub values: Vec<u8>,
}

/// Average the coverage over the cells of a square grid, as the engine's logits.
fn logits(c: &Coverage) -> Vec<f32> {
    let (w, h) = (c.width as usize, c.height as usize);
    let cells = |i: usize, size: usize| {
        let from = (i * size / SIDE).min(size - 1);
        from..((i + 1) * size).div_ceil(SIDE).clamp(from + 1, size)
    };
    let mut out = Vec::with_capacity(SIDE * SIDE);
    for y in 0..SIDE {
        for x in 0..SIDE {
            let (mut sum, mut count) = (0u32, 0u32);
            for row in cells(y, h) {
                for v in c.values.get(row * w..(row + 1) * w).into_iter().flatten().skip(cells(x, w).start).take(cells(x, w).len()) {
                    sum += u32::from(*v);
                    count += 1;
                }
            }
            let part = (sum as f32 / (count.max(1) as f32 * 255.0)).clamp(1e-6, 1.0 - 1e-6);
            out.push((part / (1.0 - part)).ln());
        }
    }
    out
}

#[uniffi::export]
impl Core {
    /// The picture to look for a selection in: the photo with its tones, but without crop, masks and lens corrections, so a
    /// mask found in it stays on its content when those change.
    pub fn mask_source(&self, photo: u64, long_edge: u32) -> Result<Pixels, CoreError> {
        let id = PhotoId(photo);
        let edge = long_edge as usize;
        let job = {
            let mut s = self.lock();
            let develop = &s.catalog.photo(id).ok_or(CoreError::NoPhoto(photo))?.develop;
            let mut look = DevelopSettings { masks: Vec::new(), crop: Default::default(), geometry: Default::default(), ..(**develop).clone() };
            look.optics.lens_profile = false;
            look.optics.distortion = 0.0;
            s.preview_job(id, edge, edge, false, &look).ok_or(CoreError::NoPhoto(photo))?
        };
        self.finish(memory::in_background(|| job.run()))
    }

    /// Add a mask over what was found in the selected photo. One undo step.
    pub fn add_found_mask(&self, photo: u64, kind: FoundKind, name: String, found: Coverage) -> Result<(), CoreError> {
        if found.width == 0 || found.height == 0 || found.values.len() != found.width as usize * found.height as usize {
            return Err(CoreError::Command("The selection has the wrong size.".into()));
        }
        // (half selected: what the engine takes for the edge)
        if !found.values.iter().any(|v| *v > 127) {
            return Err(CoreError::Command("Nothing was found in this photo.".into()));
        }
        let seg = SegMask::from_logits(SIDE, &logits(&found));
        let text = if kind == FoundKind::People { "person" } else { SUBJECT_PROMPT };
        self.change(|s| {
            // (the person can have gone on to another photo while Vision was looking)
            if s.active() != Some(PhotoId(photo)) {
                return (Err(CoreError::Command("Another photo is open now, so no mask was added.".into())), None);
            }
            let added = s.execute("mask.add", &json!({"kind": "prompt", "text": text, "seg": seg, "name": name}));
            let done = added.and_then(|_| if kind == FoundKind::Background { s.execute("mask.invert", &json!({})) } else { Ok(json!(null)) });
            if done.is_ok() && kind == FoundKind::Background {
                s.merge_undo(2, "Add Mask");
            }
            (done.map(|_| ()).map_err(|e| CoreError::Command(e.to_string())), None)
        })
    }
}
