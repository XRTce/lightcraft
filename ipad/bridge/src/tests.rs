use super::{Core, CoreError};
use serde_json::{Value, json};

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
