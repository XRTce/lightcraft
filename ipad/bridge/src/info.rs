//! The metadata of one or many photos at once, for a panel that must tell equal values from mixed ones.

use std::collections::BTreeMap;

use lightcraft_engine::catalog::{CopyrightStatus, Photo, PhotoId, Source};

use crate::Core;

/// One piece of metadata over all photos asked for.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct InfoField {
    /// For text the parameter of the `photo.setMeta` command.
    pub id: String,
    /// Empty when no photo has it; the first photo's when `mixed`.
    pub value: String,
    pub mixed: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct InfoKeyword {
    /// `a|b` is `b` inside `a`.
    pub path: String,
    /// How many of the photos have it.
    pub photos: u32,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct PhotoInfo {
    /// Photos found.
    pub count: u32,
    /// What `photo.setMeta` can change.
    pub texts: Vec<InfoField>,
    /// What the camera recorded: `file`, `format`, `size`, `bytes`, `camera`, `lens`, `focalLength`, `aperture`,
    /// `shutter`, `iso`, `bias`.
    pub facts: Vec<InfoField>,
    pub keywords: Vec<InfoKeyword>,
    /// `YYYY-MM-DDThh:mm:ss`, local time of the camera.
    pub captured: InfoField,
    /// Latitude and longitude of the photos that have them, at most 200.
    pub places: Vec<Place>,
    /// Photos with a position.
    pub placed: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct Place {
    pub latitude: f64,
    pub longitude: f64,
}

type Read = fn(&Photo) -> String;

const TEXTS: &[(&str, Read)] = &[
    ("title", |p| p.meta.title.clone()),
    ("caption", |p| p.meta.caption.clone()),
    ("altText", |p| p.meta.alt_text.clone()),
    ("extendedDescription", |p| p.meta.extended_description.clone()),
    ("creator", |p| p.meta.creator.clone()),
    ("copyright", |p| p.meta.copyright.clone()),
    ("copyrightStatus", |p| {
        match p.meta.copyright_status {
            CopyrightStatus::Unknown => "unknown",
            CopyrightStatus::Copyrighted => "copyrighted",
            CopyrightStatus::PublicDomain => "publicDomain",
        }
        .into()
    }),
    ("usageTerms", |p| p.meta.usage_terms.clone()),
    ("copyrightUrl", |p| p.meta.copyright_url.clone()),
    ("location", |p| p.meta.location.clone()),
    ("city", |p| p.meta.city.clone()),
    ("state", |p| p.meta.state.clone()),
    ("country", |p| p.meta.country.clone()),
    ("filmStock", |p| p.meta.film_stock.clone()),
    ("filmCamera", |p| p.meta.film_camera.clone()),
    ("filmLens", |p| p.meta.film_lens.clone()),
];

fn number(value: Option<f32>, text: impl Fn(f32) -> String) -> String {
    value.map(text).unwrap_or_default()
}

const FACTS: &[(&str, Read)] = &[
    ("file", |p| p.file_name.clone()),
    ("format", |p| p.format.clone()),
    ("size", |p| if p.width > 0 { format!("{} × {}", p.width, p.height) } else { String::new() }),
    ("bytes", |p| if p.file_size > 0 { p.file_size.to_string() } else { String::new() }),
    ("camera", |p| p.meta.camera.clone()),
    ("lens", |p| p.meta.lens.clone()),
    ("focalLength", |p| number(p.meta.focal_mm, |v| format!("{v:.0} mm"))),
    ("aperture", |p| number(p.meta.aperture, |v| format!("ƒ/{}", (v * 10.0).round() / 10.0))),
    ("shutter", |p| p.meta.shutter.clone()),
    ("iso", |p| p.meta.iso.map(|v| format!("ISO {v}")).unwrap_or_default()),
    ("bias", |p| number(p.meta.exposure_bias.filter(|v| *v != 0.0), |v| format!("{v:+.1} EV"))),
];

fn over(photos: &[&Photo], id: &str, read: impl Fn(&Photo) -> String) -> InfoField {
    let mut values = photos.iter().map(|p| read(p));
    let value = values.next().unwrap_or_default();
    InfoField { id: id.into(), mixed: values.any(|v| v != value), value }
}

#[uniffi::export]
impl Core {
    /// Where a video's file is, for the system to play it; `None` for photos.
    pub fn video_file(&self, photo: u64) -> Option<String> {
        let s = self.lock();
        let p = s.catalog.photo(PhotoId(photo)).filter(|p| p.is_video())?;
        if let Source::File { path } = &p.source { Some(path.clone()) } else { None }
    }

    pub fn photo_info(&self, ids: Vec<u64>) -> PhotoInfo {
        let s = self.lock();
        let photos: Vec<&Photo> = ids.iter().filter_map(|id| s.catalog.photo(PhotoId(*id))).map(|p| &**p).collect();
        let mut keywords = BTreeMap::<&str, u32>::new();
        for keyword in photos.iter().flat_map(|p| &p.meta.keywords) {
            *keywords.entry(keyword).or_default() += 1;
        }
        let gps = || photos.iter().filter_map(|p| p.meta.gps);
        PhotoInfo {
            count: photos.len() as u32,
            texts: TEXTS.iter().map(|(id, read)| over(&photos, id, read)).collect(),
            facts: FACTS.iter().map(|(id, read)| over(&photos, id, read)).collect(),
            keywords: keywords.into_iter().map(|(path, photos)| InfoKeyword { path: path.into(), photos }).collect(),
            captured: over(&photos, "captured", |p| p.captured.clone().unwrap_or_default()),
            places: gps().take(200).map(|(latitude, longitude)| Place { latitude, longitude }).collect(),
            placed: gps().count() as u32,
        }
    }
}
