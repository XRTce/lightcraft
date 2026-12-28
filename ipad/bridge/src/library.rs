//! Keeping the library whole through what iPadOS does to an app: a new container path after an update,
//! suspension, low memory, and a catalog that cannot be opened.

use std::path::{Path, PathBuf};

use lightcraft_engine::catalog::{Op, PhotoId, Source};
use lightcraft_engine::cmd::crop_aspects::CropAspects;
use lightcraft_engine::{EngineError, Selection, Session, memory};
use serde_json::Value;

use crate::CoreError;

/// Holds the library's own path as of its last opening. In the library folder, so it travels with it.
pub(crate) const LAST_PATH: &str = "last-path.txt";

/// A library brought back from a backup, whole and checked, about to take the place of the one that was open.
pub(crate) const RESTORED: &str = "restored";

/// `LightCraft Library (restored)`, beside `LightCraft Library`.
pub(crate) fn beside(dir: &Path, what: &str) -> PathBuf {
    PathBuf::from(format!("{} ({what})", dir.to_string_lossy().trim_end_matches('/')))
}

pub(crate) fn open(dir: &str) -> Result<Session, CoreError> {
    if !Path::new(dir).is_absolute() {
        return Err(CoreError::Library(format!("the library folder must be an absolute path, not `{dir}`")));
    }
    let restored = beside(Path::new(dir), RESTORED);
    if !Path::new(dir).exists() && restored.exists() {
        // the app was killed after a restore put the old library aside
        std::fs::rename(&restored, dir).map_err(|e| CoreError::Library(format!("can't rename {}: {e}", restored.display())))?;
    }
    let mut s = Session::new().with_fs().with_system_clock().with_default_face_models().with_default_slide_templates();
    s.open_library(dir, false).map_err(failed)?;
    if let Some(now) = s.library.as_ref().map(|l| l.dir.clone()) {
        follow_move(&mut s, &now).map_err(failed)?;
        // (a list that does not read is no reason to keep the library shut)
        if let Some(kept) = std::fs::read(now.join(ASPECTS)).ok().and_then(|b| serde_json::from_slice::<CropAspects>(&b).ok()) {
            s.crop_aspects = kept.sanitized();
        }
    }
    Ok(s)
}

/// The crop tool's own ratios: the engine leaves keeping them to the app.
const ASPECTS: &str = "crop-aspects.json";

pub(crate) fn save_aspects(s: &Session) -> Result<(), EngineError> {
    let Some(library) = &s.library else { return Ok(()) };
    let (file, new) = (library.dir.join(ASPECTS), library.dir.join(format!("{ASPECTS}.new")));
    let text = serde_json::to_vec(&s.crop_aspects).map_err(|e| EngineError::Other(e.to_string()))?;
    std::fs::write(&new, text)
        .and_then(|()| std::fs::rename(&new, &file))
        .map_err(|e| EngineError::Other(format!("can't write {}: {e}", file.display())))
}

/// Run a command. One that names its photos works on those, also while no photo is selected: many of the engine's commands
/// refuse to start without a selection, whatever photos they were given.
pub(crate) fn execute(s: &mut Session, command: &str, params: &Value) -> Result<Value, EngineError> {
    let named: Vec<PhotoId> = params["ids"].as_array().into_iter().flatten().filter_map(Value::as_u64).map(PhotoId).collect();
    if named.is_empty() || s.selection != Selection::default() || command == "library.select" {
        return s.execute(command, params);
    }
    let lent = Selection { active: named.first().copied(), ids: named };
    s.selection = lent.clone();
    let result = s.execute(command, params);
    // (a command that chose photos itself keeps its choice)
    if s.selection == lent {
        s.selection = Selection::default();
    }
    result
}

fn failed(e: EngineError) -> CoreError {
    match e {
        EngineError::LibraryInUse(why) => CoreError::LibraryInUse(why),
        e => CoreError::Library(e.to_string()),
    }
}

/// The catalog holds absolute paths, and iPadOS gives the app's container a new path when it likes. Point the
/// photos that moved along with the library at where they are now: those in it (its folder can have a new name, too), and
/// those beside it in Documents.
fn follow_move(s: &mut Session, now: &Path) -> Result<(), EngineError> {
    let record = now.join(LAST_PATH);
    let before = match std::fs::read_to_string(&record) {
        Ok(path) => PathBuf::from(path),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => now.to_path_buf(),
        Err(e) => return Err(EngineError::Other(format!("can't read {}: {e}", record.display()))),
    };
    if before != now
        && let (Some(from), Some(to)) = (before.parent(), now.parent())
    {
        relink(s, &[(&before, now), (from, to)])?;
    }
    if before != now || !record.exists() {
        // written last: a crash before this only repeats the step
        let new = now.join(format!("{LAST_PATH}.new"));
        std::fs::write(&new, now.to_string_lossy().as_bytes())
            .and_then(|()| std::fs::rename(&new, &record))
            .map_err(|e| EngineError::Other(format!("can't write {}: {e}", record.display())))?;
    }
    Ok(())
}

/// `moves`: folders and where they are now; the first that holds a photo counts.
fn relink(s: &mut Session, moves: &[(&Path, &Path)]) -> Result<(), EngineError> {
    let mut ops: Vec<Op> = s
        .catalog
        .photos()
        .filter_map(|p| {
            let Source::File { path } = &p.source else { return None };
            let old = Path::new(path);
            let new = moves.iter().find_map(|(from, to)| Some(to.join(old.strip_prefix(from).ok()?)))?;
            // (still at the old path only: it did not move along)
            (new != old && (new.exists() || !old.exists())).then(|| Op::Relink {
                id: p.id,
                file_name: p.file_name.clone(),
                source: Source::File { path: new.to_string_lossy().into_owned() },
                format: None,
                kind: None,
            })
        })
        .collect();
    for (from, to) in moves {
        ops.extend(s.catalog.folder_records_located(&from.to_string_lossy(), &to.to_string_lossy()));
    }
    if ops.is_empty() {
        return Ok(());
    }
    s.commit("Follow Library", Op::Batch { ops })?;
    // nothing the person did, so nothing to undo
    s.undo.clear();
    s.persist()?;
    s.flush_log()
}

/// Everything on disk, for an app that may never run again.
pub(crate) fn save_all(s: &mut Session) -> Result<(), CoreError> {
    let saved = s.end_interaction().and_then(|()| s.persist()).and_then(|()| s.flush_log());
    s.save_view();
    saved.map_err(|e| CoreError::Library(e.to_string()))?;
    match s.unsaved() {
        Some((_, why)) => Err(CoreError::Library(format!("Some changes are not saved yet: {why}"))),
        None => Ok(()),
    }
}

/// Drop what can be made again.
pub(crate) fn free_memory(s: &mut Session) {
    let budget = memory::budget();
    s.set_memory_budget(0); // the engine's minimum
    s.set_memory_budget(budget);
    memory::release();
}

/// Rename the library folder `dir`, which cannot be opened, so that a new one can take its place. Nothing is
/// deleted. Returns the new path.
#[uniffi::export]
pub fn set_library_aside(dir: String) -> Result<String, CoreError> {
    let failed = |e: std::io::Error| CoreError::Library(format!("can't rename {dir}: {e}"));
    let free = (1..1000).map(|n| format!("{} (set aside {n})", dir.trim_end_matches('/'))).find(|p| !Path::new(p).exists());
    let aside = free.ok_or_else(|| failed(std::io::ErrorKind::AlreadyExists.into()))?;
    std::fs::rename(&dir, &aside).map_err(failed)?;
    Ok(aside)
}
