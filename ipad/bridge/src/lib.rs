//! LightCraft's engine for the iPad app, as a UniFFI object Swift can call.
//!
//! Keep this crate thin. An action goes through [`Core::execute`] with an engine command id; add a typed
//! method only for hot paths (renders, grid rows) and for what JSON cannot carry (pixels, callbacks).
//! Every call blocks: Swift calls it off the main actor.

use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use lightcraft_engine::catalog::PhotoId;
use lightcraft_engine::{Session, memory};
use serde_json::Value;

uniffi::setup_scaffolding!();

#[derive(Debug, thiserror::Error, uniffi::Error)]
#[uniffi(flat_error)]
pub enum CoreError {
    #[error("{0}")]
    Library(String),
    #[error("{0}")]
    Command(String),
    #[error("{0}")]
    Render(String),
    #[error("no photo {0}")]
    NoPhoto(u64),
}

/// 8-bit sRGB pixels, `width * height * 4` bytes of RGBA.
#[derive(Debug, Clone, uniffi::Record)]
pub struct Pixels {
    pub width: u32,
    pub height: u32,
    pub rgba: Vec<u8>,
}

/// What a grid cell needs, without a JSON round trip per photo.
#[derive(Debug, Clone, uniffi::Record)]
pub struct GridPhoto {
    pub id: u64,
    pub name: String,
    pub width: u32,
    pub height: u32,
}

/// One open library and everything done to it. One per process: the library folder is locked while open.
#[derive(uniffi::Object)]
pub struct Core {
    session: Mutex<Session>,
}

impl Core {
    fn lock(&self) -> MutexGuard<'_, Session> {
        self.session.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

#[uniffi::export]
impl Core {
    /// The generated demo library, in memory: nothing is saved. For previews and UI tests.
    #[uniffi::constructor]
    pub fn demo() -> Arc<Self> {
        Arc::new(Self { session: Mutex::new(Session::with_demo().with_fs().with_system_clock()) })
    }

    /// Open the library in the folder `dir` (absolute), creating it if needed.
    #[uniffi::constructor]
    pub fn open(dir: String) -> Result<Arc<Self>, CoreError> {
        if !std::path::Path::new(&dir).is_absolute() {
            return Err(CoreError::Library(format!("the library folder must be an absolute path, not `{dir}`")));
        }
        let mut session = Session::new().with_fs().with_system_clock();
        session.open_library(&dir, false).map_err(|e| CoreError::Library(e.to_string()))?;
        Ok(Arc::new(Self { session: Mutex::new(session) }))
    }

    /// Run an engine command (the ids and parameters of `docs/control-protocol.md`). `params` is a JSON
    /// object, or empty for none; the result is JSON.
    pub fn execute(&self, command: String, params: String) -> Result<String, CoreError> {
        let params = if params.is_empty() {
            Value::Null
        } else {
            serde_json::from_str(&params).map_err(|e| CoreError::Command(format!("{command}: bad JSON parameters: {e}")))?
        };
        self.lock().execute(&command, &params).map(|v| v.to_string()).map_err(|e| CoreError::Command(e.to_string()))
    }

    /// The photos of the current view (source, filter, sort), in order.
    pub fn grid(&self) -> Vec<GridPhoto> {
        let mut s = self.lock();
        let (_, ids) = s.visible_shared();
        ids.iter()
            .filter_map(|id| s.catalog.photo(*id))
            .map(|p| GridPhoto { id: p.id.0, name: p.file_name.clone(), width: p.width, height: p.height })
            .collect()
    }

    /// A photo's thumbnail with its current edits, from the thumbnail cache when it has one.
    pub fn thumbnail(&self, id: u64, long_edge: u32) -> Result<Pixels, CoreError> {
        let job = self.lock().thumb_job(PhotoId(id), long_edge as usize).ok_or(CoreError::NoPhoto(id))?;
        // not under the lock: commands go on while this decodes
        self.finish(memory::in_background(|| job.run()))
    }

    /// The editor's view of a photo, fitting `max_width` x `max_height`. `draft`: faster, for slider drags.
    pub fn loupe(&self, id: u64, max_width: u32, max_height: u32, draft: bool) -> Result<Pixels, CoreError> {
        let job = self.lock().loupe_job(PhotoId(id), max_width.max(1) as usize, max_height.max(1) as usize, true).ok_or(CoreError::NoPhoto(id))?;
        let job = if draft { job.draft() } else { job };
        self.finish(job.run())
    }
}

impl Core {
    /// Keep what the render decoded, and hand its pixels over.
    fn finish(&self, result: lightcraft_engine::media::RenderResult) -> Result<Pixels, CoreError> {
        self.lock().accept(&result);
        let image = result.rendered.map_err(CoreError::Render)?.image;
        Ok(Pixels { width: image.width as u32, height: image.height as u32, rgba: image.data.into_flattened() })
    }
}

#[cfg(test)]
mod tests;
