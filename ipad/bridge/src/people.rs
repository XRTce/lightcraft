//! The people of the library: the names given to faces.

use lightcraft_engine::catalog::PhotoId;
use lightcraft_engine::memory;
use lightcraft_geom::Rect;

use crate::{Core, CoreError, Part, Pixels};

#[derive(Debug, Clone, uniffi::Record)]
pub struct Person {
    pub name: String,
    /// Photos they are in.
    pub photos: u32,
    /// The photo with their largest face, and where in it that is.
    pub photo: u64,
    pub face: Part,
}

#[uniffi::export]
impl Core {
    pub fn people(&self) -> Vec<Person> {
        let s = self.lock();
        let people = s.catalog.people().into_iter();
        people
            .map(|p| {
                let face = s.face_view(p.photo, p.face);
                Person {
                    name: p.name,
                    photos: p.count as u32,
                    photo: p.photo.0,
                    face: Part { x: face.x0, y: face.y0, width: face.x1 - face.x0, height: face.y1 - face.y0 },
                }
            })
            .collect()
    }

    /// A square picture around a face, at least `edge` pixels wide. `face`: the `view` box the face commands give, from the
    /// top left corner of the upright photo.
    pub fn face_picture(&self, photo: u64, face: Part, edge: u32) -> Result<Pixels, CoreError> {
        let rect = Rect { x0: face.x, y0: face.y, x1: face.x + face.width, y1: face.y + face.height };
        let job = self.lock().face_job(PhotoId(photo), rect, edge as usize).ok_or(CoreError::NoPhoto(photo))?;
        self.finish(memory::in_background(|| job.run()))
    }
}
