//! Print pages, contact sheets and slides without holding the engine while they render.

use std::path::Path;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};

use lightcraft_engine::activity::{Cancel, TaskGuard};
use lightcraft_engine::catalog::PhotoId;
use lightcraft_engine::export::write_file;
use lightcraft_engine::{contact_sheet, guard, import, print, rename};
use serde_json::{Value, json};

use crate::{Core, CoreError, Pixels};

/// Enough to judge a page on screen.
const PREVIEW_PPI: f32 = 96.0;

/// Run `work` with a progress function that feeds `task` and says whether to go on.
fn steps<T>(
    task: &TaskGuard,
    total: usize,
    cancel: &AtomicBool,
    work: impl FnOnce(&mut dyn FnMut(usize, &str) -> bool) -> Result<T, String>,
) -> Result<T, CoreError> {
    guard::catch("the pages", || {
        work(&mut |done, name| {
            task.progress(done as u64, total as u64);
            task.detail(name);
            !cancel.load(Ordering::Relaxed)
        })
    })
    .and_then(|r| r)
    .map_err(CoreError::Command)
}

/// What `template` (the tokens of `photo.renameTokens`) makes of a photo: of a file called `name` and taken at
/// `captured` (`YYYY-MM-DDThh:mm:ss`), else of the engine's sample photo. Without the extension.
#[uniffi::export]
pub fn name_example(template: String, name: Option<String>, captured: Option<String>, number: u32) -> String {
    let mut photo = rename::sample_photo();
    if let Some(name) = name {
        photo.file_name = name;
        photo.captured = captured;
    }
    let extension = Path::new(&photo.file_name).extension().map(|e| format!(".{}", e.to_string_lossy()));
    let name = import::file_name(&template, &photo, number as usize, "");
    extension.and_then(|e| name.strip_suffix(e.as_str())).unwrap_or(&name).to_owned()
}

#[uniffi::export]
impl Core {
    /// Write photos `ids`, laid out by the engine's print settings (`print.set`), as a PDF at `path`. `preview`: only
    /// the first page, coarse. Give it a thread of its own; cancel it through its task.
    pub fn print_pdf(&self, ids: Vec<u64>, path: String, preview: bool) -> Result<(), CoreError> {
        let cancel = Arc::new(AtomicBool::new(false));
        let (work, settings, task) = {
            let mut s = self.lock();
            s.check_write_target(&path).map_err(CoreError::Command)?;
            let mut settings = s.print.clone();
            let mut ids: Vec<_> = ids.into_iter().map(PhotoId).collect();
            if preview {
                settings.job.ppi = PREVIEW_PPI;
                ids.truncate(settings.layout.cells_per_page());
            }
            let work = print::compose::prepare(&mut s, &settings, &ids).map_err(CoreError::Command)?;
            let label = if preview { "Print preview" } else { "Preparing pages" };
            (work, settings, s.activity.start("print", label, Cancel::Flag(cancel.clone())))
        };
        let total = work.len();
        let pages = steps(&task, total, &cancel, |progress| work.run(progress))?;
        let bytes = print::output::write(&pages, &settings.job, "LightCraft").map_err(CoreError::Command)?;
        write_file(&path, &bytes).map_err(CoreError::Command)
    }

    /// Write a contact sheet with file names as a PDF at `path`. `params` are those of `export.contactSheet` (JSON)
    /// without photos and path. Give it a thread of its own; cancel it through its task.
    pub fn contact_sheet_pdf(&self, ids: Vec<u64>, params: String, path: String) -> Result<(), CoreError> {
        let mut params: Value = serde_json::from_str(&params).map_err(|e| CoreError::Command(format!("bad contact sheet settings: {e}")))?;
        params["ids"] = json!(ids);
        let cancel = Arc::new(AtomicBool::new(false));
        let (work, task) = {
            let mut s = self.lock();
            s.check_write_target(&path).map_err(CoreError::Command)?;
            let work = contact_sheet::prepare(&mut s, &params).map_err(CoreError::Command)?;
            (work, s.activity.start("print", "Contact sheet", Cancel::Flag(cancel.clone())))
        };
        let total = work.len();
        let document = steps(&task, total, &cancel, |progress| work.run(progress))?;
        write_file(&path, &document.bytes).map_err(CoreError::Command)
    }

    /// Photo `id` as a slide of `width` by `height` pixels, with the library's slideshow layout and overlays.
    pub fn slide(&self, id: u64, width: u32, height: u32) -> Result<Pixels, CoreError> {
        let job = {
            let mut s = self.lock();
            let layout = s.slide_layout.clone();
            s.slide_job_with(&layout, PhotoId(id), width as usize, height as usize, None, false).ok_or(CoreError::NoPhoto(id))?
        };
        let result = job.run();
        self.lock().accept(&result);
        let image = result.rendered.map_err(CoreError::Render)?.image;
        Ok(Pixels { width: image.width as u32, height: image.height as u32, rgba: image.data.into_flattened() })
    }
}
