//! Importing without holding the engine: files are read and copied on the caller's thread, and each batch joins
//! the library as soon as it is safe, so photos can be looked at and edited while a card is still being read.

use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex, PoisonError};
use std::time::Duration;

use lightcraft_engine::activity::{Cancel, TaskGuard};
use lightcraft_engine::catalog::MediaKind;
use lightcraft_engine::cmd::library::{import_batch_done, import_params};
use lightcraft_engine::import::{ImportCandidate, ImportCleanup, ImportJob, ListedFolders, ScanInput, ScanProgress};
use lightcraft_engine::import::{batch_size, commit_batch, scan_with};
use lightcraft_engine::{Session, guard, memory};
use serde_json::Value;

use crate::{Core, CoreError, Pixels, videos};

/// How often a running import's progress is brought up to date.
const PROGRESS_EVERY: Duration = Duration::from_millis(200);

/// Why a file of a card is not simply new.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum CandidateState {
    New,
    /// The library has it already, as photo `existing`; `None`: an earlier file of this list has the same content.
    Duplicate {
        existing: Option<u64>,
    },
    Unreadable {
        reason: String,
    },
}

/// A file an import would add.
#[derive(Debug, Clone, uniffi::Record)]
pub struct Candidate {
    pub path: String,
    pub name: String,
    pub format: String,
    pub raw: bool,
    pub video: bool,
    pub width: u32,
    pub height: u32,
    pub bytes: u64,
    /// `YYYY-MM-DDThh:mm:ss`, local time of the camera.
    pub captured: Option<String>,
    pub state: CandidateState,
}

impl From<&ImportCandidate> for Candidate {
    fn from(c: &ImportCandidate) -> Self {
        let state = match (&c.error, &c.duplicate) {
            (Some(reason), _) => CandidateState::Unreadable { reason: reason.clone() },
            (None, Some(_)) => CandidateState::Duplicate { existing: c.existing },
            (None, None) => CandidateState::New,
        };
        Self {
            path: c.path.clone(),
            name: c.name.clone(),
            format: c.format.clone(),
            raw: c.kind == MediaKind::Raw,
            video: c.kind == MediaKind::Video,
            width: c.width,
            height: c.height,
            bytes: c.file_size,
            captured: c.captured.clone(),
            state,
        }
    }
}

/// What a card or folder holds, before anything is imported.
#[derive(uniffi::Object)]
pub struct ImportReview {
    candidates: Vec<ImportCandidate>,
    /// After the photos; they have no picture here (the system reads them).
    videos: Vec<Candidate>,
    listed: Mutex<Option<ListedFolders>>,
    incomplete: bool,
}

#[uniffi::export]
impl ImportReview {
    pub fn candidates(&self) -> Vec<Candidate> {
        self.candidates.iter().map(Into::into).chain(self.videos.iter().cloned()).collect()
    }

    /// Some folders could not be read, or there were too many files: there may be more photos.
    pub fn incomplete(&self) -> bool {
        self.incomplete
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct ImportFailure {
    pub path: String,
    pub reason: String,
}

/// What an import did. Whatever stopped it, the photos in `imported` are safely in the library.
#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct ImportSummary {
    pub imported: Vec<u64>,
    /// Brought back from Recently Deleted instead of imported again.
    pub restored: Vec<u64>,
    /// Files the library had already.
    pub duplicates: u64,
    pub failed: Vec<ImportFailure>,
    /// Second copies that were made and compared with their original.
    pub backed_up: u64,
    /// Imported, but without the second copy that was asked for.
    pub no_backup: Vec<ImportFailure>,
    /// Imported, but the original was not removed from the source as asked: its copies were not all proven good.
    pub kept: Vec<ImportFailure>,
    pub cancelled: bool,
    /// Why the import ended before its last file.
    pub stopped: Option<String>,
}

impl ImportSummary {
    fn add(&mut self, report: &Value) {
        let ids = |key: &str| report[key].as_array().into_iter().flatten().filter_map(Value::as_u64).collect::<Vec<_>>();
        self.imported.extend(ids("imported"));
        self.restored.extend(ids("restored"));
        self.duplicates += report["duplicates"].as_array().map_or(0, |d| d.len() as u64);
        for f in report["failed"].as_array().into_iter().flatten() {
            self.failed.push(failure(&f[0], &f[1]));
        }
        self.backed_up += report["backups"].as_array().map_or(0, |b| b.len() as u64);
        for (key, list) in [("backupFailed", &mut self.no_backup), ("kept", &mut self.kept)] {
            list.extend(report[key].as_array().into_iter().flatten().map(|f| failure(&f["path"], &f["reason"])));
        }
    }
}

fn failure(path: &Value, reason: &Value) -> ImportFailure {
    ImportFailure { path: path.as_str().unwrap_or_default().into(), reason: reason.as_str().unwrap_or_default().into() }
}

/// Run `work` while `progress` (done, total) is passed on to `task`.
pub(crate) fn with_progress<T>(task: &TaskGuard, progress: impl Fn() -> (usize, usize) + Send, work: impl FnOnce() -> T) -> T {
    let (stop, stopped) = std::sync::mpsc::channel::<()>();
    let handle = task.handle();
    std::thread::scope(|threads| {
        threads.spawn(move || {
            loop {
                let (done, total) = progress();
                handle.progress(done as u64, total as u64);
                // (an error other than the time-out: `stop` is gone, the work is over)
                if stopped.recv_timeout(PROGRESS_EVERY) != Err(std::sync::mpsc::RecvTimeoutError::Timeout) {
                    break;
                }
            }
        });
        let result = work();
        drop(stop);
        result
    })
}

#[uniffi::export]
impl Core {
    /// List the photos and videos in `paths` (files and folders) and which of them the library has. Reads every file's
    /// header, so it takes a while on a full card: give it a thread of its own. Cancel it through its task.
    pub fn review_import(&self, paths: Vec<String>) -> Result<Arc<ImportReview>, CoreError> {
        let progress = ScanProgress::default();
        let (input, task) = {
            let mut s = self.lock();
            let (input, _) = ScanInput::new(&mut s, &paths);
            (input, s.activity.start("scan", "Reading photos", Cancel::Flag(progress.cancel.clone())))
        };
        let counts = || (progress.done.load(Ordering::Relaxed), progress.total.load(Ordering::Relaxed));
        let mut found =
            with_progress(&task, counts, || guard::catch("the import review", || scan_with(input, &paths, &progress))).map_err(CoreError::Command)?;
        let known = {
            let mut s = self.lock();
            s.import_probes = std::mem::take(&mut found.probes);
            videos::Known::of(&s)
        };
        let videos = videos::find(&paths, &known, &progress.cancel);
        Ok(Arc::new(ImportReview {
            incomplete: found.truncated || found.unreadable > 0 || found.inaccessible > 0 || progress.cancel.load(Ordering::Relaxed),
            candidates: found.candidates,
            videos,
            listed: Mutex::new(Some(found.listed)),
        }))
    }

    /// The picture of candidate `index` of `review`: a raw's embedded preview, or a small render.
    pub fn candidate_thumbnail(&self, review: &ImportReview, index: u32, long_edge: u32) -> Result<Pixels, CoreError> {
        let candidate = review.candidates.get(index as usize).ok_or(CoreError::NoPhoto(index.into()))?;
        let job = self
            .lock()
            .candidate_thumb_job(candidate, long_edge as usize, index.into())
            .ok_or_else(|| CoreError::Render(candidate.error.clone().unwrap_or_default()))?;
        let image = memory::in_background(|| job.run()).rendered.map_err(CoreError::Render)?.image;
        Ok(Pixels { width: image.width as u32, height: image.height as u32, rgba: image.data.into_flattened() })
    }

    /// Import photos: `params` are those of the `library.import` command. Returns when the last file is done, so
    /// give it a thread of its own; everything else goes on meanwhile. Cancel it through its task. One at a time.
    /// The selection stays. Videos are listed apart, as `videos: [{path, width, height, duration, captured?}]`. `review`: the one the paths were chosen from, which saves reading folders again.
    pub fn import_photos(&self, params: String, review: Option<Arc<ImportReview>>) -> Result<ImportSummary, CoreError> {
        let failed = |e: lightcraft_engine::EngineError| CoreError::Command(e.to_string());
        let params: Value = serde_json::from_str(&params).map_err(|e| CoreError::Command(format!("bad import parameters: {e}")))?;
        let clips: Vec<videos::Video> = match params.get("videos") {
            Some(list) => serde_json::from_value(list.clone()).map_err(|e| CoreError::Command(format!("bad import parameters: {e}")))?,
            None => Vec::new(),
        };
        let cancel = Arc::new(AtomicBool::new(false));

        let (request, mut job, task, first_commit, target) = {
            let mut s = self.lock();
            if s.activity.any_of(&["import"]) {
                return Err(CoreError::Command("Another import is still running.".into()));
            }
            let request = import_params(&s, &params).map_err(failed)?;
            let job = ImportJob::new(&mut s, request.opts.clone()).map_err(failed)?;
            let task = s.activity.start("import", "Importing", Cancel::Flag(cancel.clone()));
            let target = videos::Target::of(&s, &request.opts);
            (request, job, task, s.commits(), target)
        };
        if let Some(listed) = review.and_then(|r| r.listed.lock().unwrap_or_else(PoisonError::into_inner).take()) {
            job = job.with_listed(listed);
        }

        let now = job.now().to_owned();
        let (done, total) = (job.done.clone(), job.total.clone());
        let clips_done = AtomicUsize::new(0);
        let counts = || (done.load(Ordering::Relaxed) + clips_done.load(Ordering::Relaxed), total.load(Ordering::Relaxed) + clips.len());
        let mut summary = ImportSummary::default();
        let mut cleanup = ImportCleanup::default();
        let mut album = request.album;
        let mut commits = 0;
        with_progress(&task, counts, || {
            let files = job.expand(&request.paths);
            for batch in files.chunks(batch_size()) {
                if cancel.load(Ordering::Relaxed) {
                    break;
                }
                let prepared = match guard::catch("the import", || job.prepare_files(batch.to_vec(), &cancel)) {
                    Ok(prepared) => prepared,
                    Err(why) => {
                        summary.stopped = Some(why);
                        break;
                    }
                };
                let committed = self.change(|s| {
                    let before = s.commits();
                    let selection = s.selection.clone();
                    let report = s.execute_fn("library.import", |s| {
                        let report = commit_batch(s, &request.opts, &now, prepared, &mut cleanup)?;
                        import_batch_done(s, report, album, request.album_name.as_deref())
                    });
                    s.selection = selection;
                    commits += s.commits() - before;
                    (report, None)
                });
                match committed {
                    Ok(report) => {
                        // (the first batch creates a new album, the others join it)
                        album = report["album"].as_u64().or(album);
                        summary.add(&report);
                    }
                    Err(e) => {
                        summary.stopped = Some(e.to_string());
                        break;
                    }
                }
            }
            let Some(mut target) = target else { return };
            for (number, clip) in clips.iter().enumerate() {
                if summary.stopped.is_some() || cancel.load(Ordering::Relaxed) {
                    break;
                }
                let copied = videos::copy_in(clip, files.len() + number, &mut target, &request.opts, &cancel, &mut summary);
                let added = copied.map_err(CoreError::Command).and_then(|copied| {
                    let Some(copied) = copied else { return Ok(album) };
                    self.change(|s| {
                        let (before, selection) = (s.commits(), s.selection.clone());
                        let added = copied.add(s, &request.opts, album, request.album_name.as_deref(), &mut summary);
                        s.selection = selection;
                        commits += s.commits() - before;
                        (added.map_err(|e| CoreError::Command(e.to_string())), None)
                    })
                });
                match added {
                    Ok(now) => album = now,
                    Err(e) => summary.stopped = Some(e.to_string()),
                }
                clips_done.fetch_add(1, Ordering::Relaxed);
            }
        });
        summary.cancelled = cancel.load(Ordering::Relaxed);

        task.set_cancellable(false);
        let clean = self.change(|s| {
            one_undo_step(s, first_commit, commits, &summary);
            (cleanup.job(s), None)
        });
        if let Some(clean) = clean {
            summary.kept.extend(clean().into_iter().map(|(path, reason)| ImportFailure { path, reason }));
        }
        Ok(summary)
    }
}

/// Make the import one undo step, unless the person edited in between: those steps must stay theirs, and the
/// batches then stay steps of their own.
fn one_undo_step(s: &mut Session, first_commit: u64, commits: u64, summary: &ImportSummary) {
    let photos = summary.imported.len() + summary.restored.len();
    if commits > 1 && s.commits() - first_commit == commits {
        s.merge_undo(commits as usize, &format!("Add {photos} Photos"));
    }
}
