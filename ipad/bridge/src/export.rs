//! Exporting without holding the engine: photos render, encode and are written on the caller's thread.

use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};

use lightcraft_engine::activity::Cancel;
use lightcraft_engine::catalog::PhotoId;
use lightcraft_engine::export::{Destination, Disk, ExportOptions, prepare_batch, run_batch, write_file_durable};
use lightcraft_engine::guard;
use serde_json::Value;

use crate::{Core, CoreError};

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct ExportFailure {
    pub photo: Option<u64>,
    pub name: String,
    pub reason: String,
}

/// What an export did. Every file in `files` is complete, whatever stopped the rest.
#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct ExportSummary {
    pub files: Vec<String>,
    pub bytes: u64,
    /// Left out because a file of that name was there, as asked.
    pub skipped: u64,
    pub failed: Vec<ExportFailure>,
    pub cancelled: bool,
}

#[uniffi::export]
impl Core {
    /// Export photos `ids` into `folder`. `params` are those of the `app.export` command (JSON), without the target.
    /// A file appears under its name only when it is complete. Returns when the last one is written, so give it a
    /// thread of its own; everything else goes on meanwhile. Cancel it through its task.
    pub fn export_photos(&self, ids: Vec<u64>, params: String, folder: String) -> Result<ExportSummary, CoreError> {
        let params: Value = serde_json::from_str(&params).map_err(|e| CoreError::Command(format!("bad export settings: {e}")))?;
        let options = ExportOptions::from_params(&params).map_err(|e| CoreError::Command(e.to_string()))?;
        if !std::path::Path::new(&folder).is_dir() {
            return Err(CoreError::Command(format!("The folder to export to is not there: {folder}")));
        }
        let ids: Vec<_> = ids.into_iter().map(PhotoId).collect();
        let cancel = Arc::new(AtomicBool::new(false));
        let (items, task) = {
            let mut s = self.lock();
            let items = prepare_batch(&mut s, &ids, &options).map_err(CoreError::Command)?;
            (items, s.activity.start("export", "Exporting", Cancel::Flag(cancel.clone())))
        };
        let total = items.len() as u64;
        let to = Destination { dir: folder, exact: None };
        let progress = &mut |done: usize, name: &str| {
            task.progress(done as u64, total);
            task.detail(name);
            !cancel.load(Ordering::Relaxed)
        };
        let results = guard::catch("the export", || {
            run_batch(items, &options, &to, &mut |path, bytes| write_file_durable(path, bytes), Disk::native(), false, progress)
        })
        .and_then(|r| r)
        .map_err(CoreError::Command)?;

        let mut summary = ExportSummary { cancelled: cancel.load(Ordering::Relaxed), ..Default::default() };
        for r in &results {
            if let Some(error) = r["error"].as_str() {
                let name = r["file"].as_str().unwrap_or_default().to_owned();
                summary.failed.push(ExportFailure { photo: r["photo"].as_u64(), name, reason: error.to_owned() });
            } else if let Some(path) = r["path"].as_str() {
                summary.files.push(path.to_owned());
                summary.bytes += r["bytes"].as_u64().unwrap_or_default();
            } else {
                summary.skipped += 1;
            }
        }
        Ok(summary)
    }
}
