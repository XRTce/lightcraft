use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

use lightcraft_engine::activity::Cancel;
use serde_json::{Value, json};

use super::{ChangeListener, Changes, Core, CoreError, Pace};

fn run(core: &Core, command: &str, params: Value) -> Value {
    serde_json::from_str(&core.execute(command.into(), params.to_string()).unwrap()).unwrap()
}

#[test]
fn an_edit_changes_the_render_and_undo_restores_it() {
    let core = Core::demo();
    let id = core.grid()[0].id;
    let before = core.loupe(id, 256, 256, false).unwrap();
    assert_eq!(before.rgba.len(), (before.width * before.height * 4) as usize);

    run(&core, "library.select", json!({"ids": [id]}));
    run(&core, "develop.set", json!({"control": "light.exposure", "value": 2.0}));
    let brighter = core.loupe(id, 256, 256, false).unwrap();
    let sum = |p: &super::Pixels| p.rgba.iter().map(|b| u64::from(*b)).sum::<u64>();
    assert!(sum(&brighter) > sum(&before), "+2 EV must brighten the render");

    run(&core, "edit.undo", Value::Null);
    assert_eq!(core.loupe(id, 256, 256, false).unwrap().rgba, before.rgba);
}

#[test]
fn an_imported_photo_is_there_after_reopening_the_library() {
    let dir = tempfile::tempdir().unwrap();
    let library = dir.path().join("Library").to_string_lossy().into_owned();
    let photo = concat!(env!("CARGO_MANIFEST_DIR"), "/../../docs/images/ba-tetons.jpg");
    {
        let core = Core::open(library.clone()).unwrap();
        assert!(core.grid().is_empty());
        run(&core, "library.import", json!({"paths": [photo], "mode": "copy"}));
        assert_eq!(core.grid().len(), 1);
    }
    let core = Core::open(library).unwrap();
    let photos = core.grid();
    assert_eq!(photos.len(), 1);
    let thumb = core.thumbnail(photos[0].id, 256).unwrap();
    assert!(thumb.width > 0 && thumb.height > 0);
}

#[test]
fn bad_calls_are_errors_not_crashes() {
    let core = Core::demo();
    assert!(matches!(core.execute("nope".into(), String::new()), Err(CoreError::Command(_))));
    assert!(matches!(core.execute("develop.set".into(), "{".into()), Err(CoreError::Command(_))));
    assert!(matches!(core.thumbnail(u64::MAX, 128), Err(CoreError::NoPhoto(_))));
    assert!(matches!(Core::open("relative".into()), Err(CoreError::Library(_))));
}

#[derive(Default)]
struct Recorder {
    changes: Mutex<Vec<Changes>>,
    activity: AtomicBool,
}

impl Recorder {
    fn on(core: &Core) -> Arc<Self> {
        let recorder = Arc::new(Self::default());
        core.listen(recorder.clone());
        recorder
    }

    /// Everything reported since the last call, as one change.
    fn take(&self) -> Changes {
        self.changes.lock().unwrap().drain(..).fold(Changes::default(), |all, c| Changes {
            grid: all.grid || c.grid,
            photos: [all.photos, c.photos].concat(),
            all_photos: all.all_photos || c.all_photos,
            selection: all.selection || c.selection,
            develop: all.develop || c.develop,
            history: all.history || c.history,
            renders: all.renders || c.renders,
        })
    }
}

impl ChangeListener for Recorder {
    fn changed(&self, changes: Changes) {
        self.changes.lock().unwrap().push(changes);
    }
    fn activity_changed(&self) {
        self.activity.store(true, Ordering::Relaxed);
    }
}

#[test]
fn commands_report_what_they_changed_and_only_that() {
    let core = Core::demo();
    let ids: Vec<u64> = core.grid().iter().map(|p| p.id).collect();
    run(&core, "library.select", json!({"ids": [ids[0]]}));
    let seen = Recorder::on(&core);

    run(&core, "library.select", json!({"ids": [ids[1]]}));
    let c = seen.take();
    assert!(c.selection && c.develop && !c.grid && !c.history && c.photos.is_empty(), "{c:?}");

    core.set_control("light.exposure".into(), 1.0).unwrap();
    let c = seen.take();
    assert!(c.develop && c.history && !c.selection, "{c:?}");
    assert_eq!(c.photos, [ids[1]]);

    run(&core, "library.info", Value::Null);
    assert_eq!(seen.take(), Changes::default(), "reading changes nothing");

    run(&core, "photo.delete", json!({"ids": [ids[1]]}));
    let c = seen.take();
    assert!(c.grid && c.photos.contains(&ids[1]), "{c:?}");
}

#[test]
fn a_drag_is_seen_while_it_goes_on_and_is_one_undo_step() {
    let core = Core::demo();
    run(&core, "library.select", json!({"ids": [core.grid()[0].id]}));
    let before = core.history().undo;
    let seen = Recorder::on(&core);
    run(&core, "develop.beginInteraction", json!({}));
    for v in [0.5, 1.0, 1.5] {
        core.set_control("light.exposure".into(), v).unwrap();
        assert!(seen.take().develop, "the loupe must follow the drag at {v}");
    }
    run(&core, "develop.endInteraction", json!({}));
    assert!(seen.take().history);
    assert!(core.history().undo.is_some());
    run(&core, "edit.undo", Value::Null);
    assert_eq!(core.history().undo, before);
}

#[test]
fn a_long_job_is_listed_and_can_be_cancelled() {
    let core = Core::demo();
    let seen = Recorder::on(&core);
    let job = core.lock().activity.start("export", "Exporting", Cancel::Yes);
    job.progress(3, 25);
    assert!(seen.activity.load(Ordering::Relaxed));
    assert!(core.tick(Pace::Normal).unwrap(), "a running job keeps the heartbeat quick");
    let tasks = core.tasks();
    let task = tasks.iter().find(|t| t.kind == "export").unwrap();
    assert_eq!((task.done, task.total, task.cancelling), (3, 25, false));

    assert!(core.cancel_task(task.id));
    assert!(job.is_cancelled());
    let id = task.id;
    drop(job);
    assert!(!core.cancel_task(id));
}

#[test]
fn develop_controls_match_the_photo_and_set_what_they_show() {
    let core = Core::demo();
    assert!(core.set_control("no.such".into(), 1.0).is_err());
    let mut relative = 0;
    for id in core.grid().iter().map(|p| p.id) {
        run(&core, "library.select", json!({"ids": [id]}));
        let panel = core.develop().unwrap();
        assert_eq!(panel.photo, id);
        for c in &panel.controls {
            assert!(c.min < c.max && (c.min..=c.max).contains(&c.value), "{c:?}");
            assert!((super::develop::slider_value(&c.id, super::develop::slider_position(&c.id, c.value)) - c.value).abs() <= c.step, "{c:?}");
        }
        relative += usize::from(panel.controls.iter().any(|c| c.id == super::develop::RELATIVE_TEMP));
    }
    assert!(relative > 0, "the demo library has rendered photos");
    let id = super::develop::RELATIVE_TEMP;
    if core.develop().unwrap().controls.iter().any(|c| c.id == id) {
        core.set_control(id.into(), 40.0).unwrap();
        let temp = core.develop().unwrap().controls.into_iter().find(|c| c.id == id).unwrap();
        assert!((temp.value - 40.0).abs() < 0.5, "{temp:?}");
    }
}

const PHOTO: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/../../docs/images/ba-tetons.jpg");

/// A documents folder with a library of two photos: one copied into it, one lying beside it.
fn documents(at: &std::path::Path) -> Arc<Core> {
    std::fs::create_dir_all(at.join("Card")).unwrap();
    let beside = at.join("Card/beside.png");
    std::fs::copy(concat!(env!("CARGO_MANIFEST_DIR"), "/../../assets/app-icon/lightcraft-1024.png"), &beside).unwrap();
    let core = Core::open(at.join("Library").to_string_lossy().into_owned()).unwrap();
    run(&core, "library.import", json!({"paths": [PHOTO], "mode": "copy"}));
    run(&core, "library.import", json!({"paths": [beside], "mode": "add"}));
    assert_eq!(core.grid().len(), 2);
    core
}

fn paths(core: &Core) -> Vec<std::path::PathBuf> {
    let s = core.lock();
    let path = |p: &lightcraft_engine::catalog::Photo| match &p.source {
        lightcraft_engine::catalog::Source::File { path } => path.into(),
        other => panic!("{other:?}"),
    };
    s.catalog.photos().map(|p| path(p)).collect()
}

#[test]
fn a_library_whose_container_moved_finds_its_photos() {
    let dir = tempfile::tempdir().unwrap();
    let (old, new) = (dir.path().join("old"), dir.path().join("new"));
    drop(documents(&old));
    std::fs::rename(&old, &new).unwrap();

    for opening in ["first", "second"] {
        let core = Core::open(new.join("Library").to_string_lossy().into_owned()).unwrap();
        for p in paths(&core) {
            assert!(p.starts_with(&new) && p.exists(), "{opening} opening: {p:?}");
        }
        for p in core.grid() {
            core.loupe(p.id, 128, 128, false).unwrap();
        }
        assert!(core.history().undo.is_none(), "the move is not the person's to undo");
    }
}

#[test]
fn an_app_killed_in_the_background_keeps_an_edit_even_mid_drag() {
    let dir = tempfile::tempdir().unwrap();
    let core = documents(&dir.path().join("app"));
    let id = core.grid()[0].id;
    run(&core, "library.select", json!({"ids": [id]}));
    run(&core, "develop.beginInteraction", json!({}));
    core.set_control("light.exposure".into(), 1.25).unwrap();
    core.save_all().unwrap();

    // what is on disk now, while the library is still open, is all a killed app leaves
    let left = dir.path().join("left");
    copy_all(&dir.path().join("app"), &left);
    let after = Core::open(left.join("Library").to_string_lossy().into_owned()).unwrap();
    assert!(paths(&after).iter().all(|p| p.starts_with(&left)), "a copy must not point into the original");
    run(&after, "library.select", json!({"ids": [id]}));
    let exposure = after.develop().unwrap().controls.into_iter().find(|c| c.id == "light.exposure").unwrap();
    assert!((exposure.value - 1.25).abs() < 1e-9, "{exposure:?}");
}

fn copy_all(from: &std::path::Path, to: &std::path::Path) {
    std::fs::create_dir_all(to).unwrap();
    for entry in std::fs::read_dir(from).unwrap().map(Result::unwrap) {
        let target = to.join(entry.file_name());
        if entry.file_type().unwrap().is_dir() {
            copy_all(&entry.path(), &target);
        } else {
            std::fs::copy(entry.path(), target).unwrap();
        }
    }
}

#[test]
fn a_library_that_cannot_open_says_why_and_can_be_set_aside() {
    let dir = tempfile::tempdir().unwrap();
    let library = dir.path().join("app/Library").to_string_lossy().into_owned();
    let open = documents(&dir.path().join("app"));
    assert!(matches!(Core::open(library.clone()), Err(CoreError::LibraryInUse(_))));
    drop(open);

    let aside = super::set_library_aside(library.clone()).unwrap();
    assert!(Core::open(library).unwrap().grid().is_empty());
    assert_eq!(Core::open(aside).unwrap().grid().len(), 2, "nothing was deleted");
}

#[test]
fn freeing_memory_keeps_the_library_usable() {
    let core = Core::demo();
    let id = core.grid()[0].id;
    let before = core.loupe(id, 128, 128, false).unwrap();
    let budget = lightcraft_engine::memory::budget();
    core.free_memory();
    assert_eq!(lightcraft_engine::memory::budget(), budget);
    assert_eq!(core.loupe(id, 128, 128, false).unwrap().rgba, before.rgba);
}
