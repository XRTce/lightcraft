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

    run(&core, "library.list", Value::Null);
    assert_eq!(seen.take(), Changes::default(), "reading changes nothing");

    run(&core, "library.trash", json!({"ids": [ids[1]]}));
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
