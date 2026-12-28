//! Import, export, print and slideshow: what must hold when things go wrong, and that previews tell the truth.

use std::path::{Path, PathBuf};
use std::sync::Arc;

use serde_json::{Value, json};

use super::tests::{card, ids, library_of, paths, run};
use super::{Core, Part, slide_motion};

fn text(p: &Path) -> String {
    p.to_string_lossy().into_owned()
}

fn files(dir: &Path) -> Vec<PathBuf> {
    let mut all = Vec::new();
    for entry in std::fs::read_dir(dir).into_iter().flatten().map(Result::unwrap) {
        if entry.file_type().unwrap().is_dir() { all.extend(files(&entry.path())) } else { all.push(entry.path()) }
    }
    all
}

/// A drive of `megabytes`, gone again when dropped.
#[cfg(target_os = "macos")]
struct SmallDrive {
    at: PathBuf,
}

#[cfg(target_os = "macos")]
impl SmallDrive {
    fn new(dir: &Path, megabytes: u32) -> Self {
        let (image, at) = (dir.join("small.dmg"), dir.join("small"));
        std::fs::create_dir(&at).unwrap();
        hdiutil(&["create", "-quiet", "-size", &format!("{megabytes}m"), "-fs", "HFS+", "-volname", "LightCraftTest", &text(&image)]);
        hdiutil(&["attach", "-quiet", "-nobrowse", "-mountpoint", &text(&at), &text(&image)]);
        Self { at }
    }
}

#[cfg(target_os = "macos")]
impl Drop for SmallDrive {
    fn drop(&mut self) {
        let _ = std::process::Command::new("hdiutil").args(["detach", "-quiet", "-force"]).arg(&self.at).status();
    }
}

#[cfg(target_os = "macos")]
fn hdiutil(args: &[&str]) {
    let out = std::process::Command::new("hdiutil").args(args).output().unwrap();
    assert!(out.status.success(), "hdiutil {args:?}: {}", String::from_utf8_lossy(&out.stderr));
}

#[cfg(target_os = "macos")]
#[test]
fn a_full_disk_stops_an_import_with_a_reason_and_whole_photos_only() {
    let dir = tempfile::tempdir().unwrap();
    let shots = card(&dir.path().join("card"), 60);
    let size = std::fs::metadata(&shots[0]).unwrap().len();
    let drive = SmallDrive::new(dir.path(), 12);
    assert!(size * 60 > 12 << 20, "the card must not fit");

    // (the photos go to the small drive, removed from the card once they are safe)
    let core = Core::open(text(&drive.at.join("Library"))).unwrap();
    let summary = core.import_photos(json!({"paths": [dir.path().join("card")], "mode": "move"}).to_string(), None).unwrap();
    assert!(!summary.imported.is_empty() && summary.imported.len() < 60, "{summary:?}");
    let reasons: String = summary.failed.iter().map(|f| f.reason.clone()).chain(summary.stopped.clone()).collect();
    assert!(reasons.to_lowercase().contains("space"), "the reason is told: {summary:?}");
    assert_eq!(core.grid().len(), summary.imported.len());
    for photo in paths(&core) {
        // (the photos differ in the digits at their end)
        let bytes = std::fs::metadata(&photo).unwrap().len();
        assert!((size..size + 2).contains(&bytes), "{photo:?} is not whole: {bytes}");
    }
    // no photo is lost: each is on the card or in the library
    let left = shots.iter().filter(|p| p.exists()).count();
    assert!(left + core.grid().len() >= 60, "{left} left on the card, {} in the library", core.grid().len());

    let out = drive.at.join("out");
    let made = core.export_photos(ids(&core), json!({"format": "tiff"}).to_string(), {
        let _ = std::fs::create_dir(&out);
        text(&out)
    });
    let written = made.map(|s| (s.files, s.failed.len())).unwrap_or_default();
    assert_eq!(files(&out).len(), written.0.len(), "no part of a file is left: {:?}", files(&out));
    drop(core);
}

#[test]
fn an_original_without_a_proven_second_copy_stays_on_the_card_and_is_reported_apart() {
    let dir = tempfile::tempdir().unwrap();
    let shots = card(&dir.path().join("card"), 3);
    let backup = dir.path().join("backup");
    std::fs::create_dir(&backup).unwrap();
    let core = Core::open(text(&dir.path().join("Library"))).unwrap();
    let import = |paths: Value| {
        let options = json!({"paths": paths, "mode": "move", "organize": "flat", "backup": backup});
        core.import_photos(options.to_string(), None).unwrap()
    };

    let good = import(json!([shots[0]]));
    assert_eq!((good.imported.len(), good.backed_up, good.no_backup.len(), good.kept.len()), (1, 1, 0, 0), "{good:?}");
    assert!(!shots[0].exists());
    let copies = files(&backup);
    assert_eq!(std::fs::read(&copies[0]).unwrap(), std::fs::read(&paths(&core)[0]).unwrap());

    // the second drive goes: a file is where its folder was
    std::fs::remove_dir_all(&backup).unwrap();
    std::fs::write(&backup, b"in the way").unwrap();
    match core.import_photos(json!({"paths": [shots[1], shots[2]], "mode": "move", "organize": "flat", "backup": backup}).to_string(), None) {
        Ok(bad) => {
            assert_eq!((bad.backed_up, bad.no_backup.len()), (0, bad.imported.len()), "{bad:?}");
            assert_eq!(bad.kept.len(), bad.imported.len(), "{bad:?}");
        }
        Err(why) => assert!(!why.to_string().is_empty()),
    }
    assert!(shots[1].exists() && shots[2].exists(), "nothing is removed without its second copy");
}

/// The part of a picture that differs between two PNG files.
fn difference(a: &[u8], b: &[u8]) -> Part {
    let (a, b) = (image::load_from_memory(a).unwrap().to_rgb8(), image::load_from_memory(b).unwrap().to_rgb8());
    assert_eq!(a.dimensions(), b.dimensions());
    let (w, h) = a.dimensions();
    let (mut x0, mut y0, mut x1, mut y1) = (w, h, 0, 0);
    for (x, y, p) in a.enumerate_pixels() {
        if p != b.get_pixel(x, y) {
            (x0, y0, x1, y1) = (x0.min(x), y0.min(y), x1.max(x + 1), y1.max(y + 1));
        }
    }
    let part = |v: u32, of: u32| f64::from(v) / f64::from(of);
    Part { x: part(x0, w), y: part(y0, h), width: part(x1 - x0, w), height: part(y1 - y0, h) }
}

#[test]
fn the_preview_shows_the_watermark_where_the_file_has_it() {
    let dir = tempfile::tempdir().unwrap();
    let core = library_of(dir.path(), 1);
    run(&core, "photo.setMeta", json!({"ids": ids(&core), "creator": "A. Person"}));
    let export = |options: &Value| {
        let out = core.export_photos(ids(&core), options.to_string(), text(dir.path())).unwrap();
        std::fs::read(&out.files[0]).unwrap()
    };
    for (anchor, rotation) in [("bottomRight", 0), ("topLeft", 90), ("center", 0)] {
        let plain = json!({"format": "png"});
        let mark = json!({"text": "© {creator}", "photoTags": true, "anchor": anchor, "rotation": rotation, "insetX": 0.1, "insetY": 0.04, "size": 0.08, "opacity": 1});
        let marked = json!({"format": "png", "watermark": mark});
        let in_file = difference(&export(&plain), &export(&marked));
        let sample = core.export_sample(ids(&core), marked.to_string()).unwrap();
        let told = sample.watermark.unwrap();
        let in_sample = difference(&core.export_sample(ids(&core), plain.to_string()).unwrap().file, &sample.file);
        for (what, part) in [("told", told), ("in the preview", in_sample)] {
            for (a, b) in [(part.x, in_file.x), (part.y, in_file.y), (part.width, in_file.width), (part.height, in_file.height)] {
                assert!((a - b).abs() < 0.01, "{anchor}, {what}: {part:?}, in the file {in_file:?}");
            }
        }
    }
    assert!(core.export_sample(ids(&core), "{}".into()).unwrap().watermark.is_none());
}

#[test]
fn a_contact_sheet_is_the_one_the_engine_makes() {
    let dir = tempfile::tempdir().unwrap();
    let core = Core::demo();
    let photos: Vec<_> = ids(&core).into_iter().take(7).collect();
    let (ours, theirs) = (dir.path().join("ours.pdf"), dir.path().join("theirs.pdf"));
    let options = json!({"paper": "letter", "landscape": true, "columns": 3, "rows": 2, "captions": true});
    core.contact_sheet_pdf(photos.clone(), options.to_string(), text(&ours)).unwrap();
    let mut all = options;
    (all["ids"], all["path"]) = (json!(photos), json!(theirs));
    run(&core, "export.contactSheet", all);
    assert!(std::fs::read(ours).unwrap() == std::fs::read(theirs).unwrap());
}

#[test]
fn slides_follow_the_layout_a_template_and_the_title_screens() {
    let dir = tempfile::tempdir().unwrap();
    let core: Arc<Core> = Core::demo();
    core.lock().slide_templates_dir = Some(dir.path().join("templates"));
    let photo = ids(&core)[0];
    let slide = |template: Option<String>| core.slide(photo, 640, 400, template).unwrap();
    let before = slide(None);
    let area = |p: Part| p.width * p.height;
    assert!(area(before.moving) > 0.3);

    run(&core, "slideshow.layout", json!({"margins": 0.3, "backdropColor": "#204060"}));
    let small = slide(None);
    assert!(area(small.moving) < area(before.moving) && small.pixels.rgba[..3] == [0x20, 0x40, 0x60]);
    let mine = run(&core, "slideshow.templates.save", json!({"name": "Mine"}))["id"].as_str().unwrap().to_owned();
    run(&core, "slideshow.overlays", json!({"addText": {}}));
    assert_eq!(area(slide(None).moving), 1.0, "text over the photo moves with it");
    assert_eq!(slide(Some(mine)).pixels.rgba, small.pixels.rgba, "a template shows without being applied");
    assert!(core.slide(photo, 640, 400, Some("user:none".into())).is_err());

    run(&core, "slideshow.titles", json!({"intro": {"enabled": true, "content": "text", "text": "Hello", "color": "#102030"}}));
    let title = core.slide_title(false, 320, 200);
    assert_eq!((title.width, title.height, &title.rgba[..3]), (320, 200, &[0x10, 0x20, 0x30][..]));
    assert_ne!(core.slide_title(true, 320, 200).rgba, title.rgba);

    let way = slide_motion(photo, 1.0);
    for part in [way.start, way.end] {
        assert!(part.x >= 0.0 && part.y >= 0.0 && part.x + part.width <= 1.0001 && part.y + part.height <= 1.0001, "{part:?}");
    }
    assert!((way.start.width - way.end.width).abs() > 0.01);
}
