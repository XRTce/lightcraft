//! The Edit panel's half of the bridge, against a library on disk and the demo library.

use std::time::{Duration, Instant};

use lightcraft_engine::catalog::{Op, PhotoId};
use serde_json::{Value, json};

use super::tests::run;
use super::{Core, Pace};

fn editing() -> (std::sync::Arc<Core>, u64) {
    let core = Core::demo();
    let id = core.grid()[0].id;
    run(&core, "library.select", json!({"ids": [id]}));
    (core, id)
}

/// With the built-in method, which needs no model: a photo that would take a while is let go of at once.
#[test]
fn cancelling_denoise_stops_it_within_moments() {
    let dir = tempfile::tempdir().unwrap();
    let file = dir.path().join("night.dng");
    std::fs::write(&file, &lightcraft_merge::synth::bracket_dngs(4000, 3000, &[0.0]).unwrap()[0]).unwrap();
    let core = Core::open(dir.path().join("Library").to_string_lossy().into_owned()).unwrap();
    core.import_photos(json!({"paths": [file]}).to_string(), None).unwrap();
    let id = core.grid()[0].id;
    run(&core, "library.select", json!({"ids": [id]}));
    let state = || run(&core, "denoise.status", json!({"id": id}));
    run(&core, "denoise.toggle", json!({"id": id, "enabled": true}));
    run(&core, "denoise.queue", json!({"ids": [id], "retry": true}));
    let end = Instant::now() + Duration::from_secs(60);
    while !state()["running"].is_object() {
        assert!(Instant::now() < end, "never started: {}", state());
        core.tick(Pace::Normal).unwrap();
        std::thread::sleep(Duration::from_millis(5));
    }
    // (as the panel's Cancel does)
    run(&core, "denoise.toggle", json!({"id": id, "enabled": false}));
    run(&core, "denoise.cancel", json!({"id": id}));
    let asked = Instant::now();
    while core.tick(Pace::Normal).unwrap() {
        assert!(asked.elapsed() < Duration::from_secs(5), "still busy: {} {:?}", state(), core.tasks());
        std::thread::sleep(Duration::from_millis(5));
    }
    println!("denoise stopped after {:?}", asked.elapsed());
    assert_ne!(state()["photo"]["state"], "ready");
}

#[test]
fn the_focus_area_follows_the_crop() {
    let (core, id) = editing();
    assert!(core.focus_area(id).is_none());
    {
        let mut s = core.lock();
        let mut meta = s.catalog.photo(PhotoId(id)).unwrap().meta.clone();
        meta.focus = Some(serde_json::from_value(json!({"rect": {"x0": 0.7, "y0": 0.4, "x1": 0.8, "y1": 0.6}})).unwrap());
        s.catalog.apply(Op::SetMeta { id: PhotoId(id), meta: Box::new(meta) }).unwrap();
    }
    let area = core.focus_area(id).unwrap();
    assert!((area.x - 0.7).abs() < 1e-6 && (area.width - 0.1).abs() < 1e-6, "{area:?}");
    run(&core, "crop.set", json!({"rect": [0.5, 0.0, 1.0, 1.0]}));
    let area = core.focus_area(id).unwrap();
    assert!((area.x - 0.4).abs() < 1e-6 && (area.width - 0.2).abs() < 1e-6, "{area:?}");
    run(&core, "crop.set", json!({"rect": [0.0, 0.0, 0.5, 1.0]}));
    assert!(core.focus_area(id).is_none(), "cropped away");
}

#[test]
fn auto_sync_edits_the_other_selected_photos_until_it_is_off() {
    let (core, id) = editing();
    let other = core.grid()[1].id;
    run(&core, "library.select", json!({"ids": [id, other], "active": id}));
    let contrast = |id: u64| {
        run(&core, "library.select", json!({"ids": [id]}));
        let value = run(&core, "develop.get", Value::Null)["light"]["contrast"].as_f64().unwrap();
        run(&core, "library.select", json!({"ids": [id, other], "active": id}));
        value
    };
    assert!(!core.develop().unwrap().auto_sync);
    run(&core, "develop.autoSync", json!({"on": true}));
    assert!(core.develop().unwrap().auto_sync);
    core.set_control("light.contrast".into(), 30.0).unwrap();
    assert_eq!(contrast(other), 30.0);
    run(&core, "library.select", json!({"ids": [id, other], "active": id}));
    run(&core, "develop.autoSync", json!({"on": false}));
    core.set_control("light.contrast".into(), 50.0).unwrap();
    assert_eq!(contrast(other), 30.0);
}

#[test]
fn preset_groups_stay_while_empty_and_can_be_favorites() {
    let core = Core::demo();
    run(&core, "preset.createGroup", json!({"name": "Weddings"}));
    run(&core, "preset.favoriteGroup", json!({"name": "Weddings", "favorite": true}));
    let groups = core.preset_groups();
    assert_eq!((groups.created, groups.favorites), (vec!["Weddings".to_owned()], vec!["Weddings".to_owned()]));
}
