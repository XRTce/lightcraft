# Plan

## Goal

A photographer travels with only an iPad: puts the card in, culls, develops, merges brackets, delivers. LightCraft does
all of it natively and feels like Apple built it. Two bars, both required:

1. **Breadth:** everything the desktop app can do on a tablet, tracked in [`docs/parity-checklist.md`](../docs/parity-checklist.md).
2. **Quality:** as good as the leading commercial photo editor for iPad in speed, gestures and polish.

Order of value: import and export, HDR merge, then editing depth, then platform integration. The first three are what the
browser version lacks.

## Reference set-up

An iPad Air with an M-series chip: 60 Hz, SDR display, Apple Pencil. No paid Apple Developer account: builds are unsigned
`.ipa` files installed with SideStore. So nothing may depend on entitlements a free Apple ID cannot sign, and HDR
*merge* matters early while HDR *display* comes last.

## What we know (checked 2026-12-28, upstream 9bf53fd0a, version 0.24.0)

- The engine (`crates/engine` and all below) passes `cargo check --target aarch64-apple-ios` **without a source change**.
  That proves types and dependencies, not linking or behaviour on a device.
- Everything is a command: `Session::execute(id, json)`. CLI, MCP, desktop and web use the same registry.
- Render jobs detach from the session, so sliders do not wait for renders. `RenderJob::on_screen` can leave the result as a
  texture when the engine shares the window's wgpu device (`gpu::offer_window_device`).
- `mask.brushStroke` already takes `pressure` per point, and `continue` for a stroke still being painted.
- `merge.hdr`, `merge.panorama` and `merge.hdrPanorama` exist. A merge holds about 0.86 GB per 67 MP frame, too much for iPads.
- The catalog stores absolute paths. iPadOS can change the app container's path on update, so F02 must land before anyone
  keeps photos in the app.
- LightCraft for Android ([bearcraft-studios/lightcraft-android](https://github.com/bearcraft-studios/lightcraft-android),
  same MIT/Apache licence) proves the design: native UI, UniFFI, this engine. Its `apps/lightcraft-android/src/lib.rs` is
  written against engine 0.20 and is the first place to look for a typed method (view geometry, crop frame, windowed zoom).
  Keep its attribution when you copy.
- Gaps in the engine itself: HDR render is CPU only, no video beyond cataloguing, no people-part or landscape masks, no
  super resolution. See `docs/gaps.md`.

## Architecture

```text
SwiftUI scenes, UIKit where it is faster (grid), CAMetalLayer (loupe), Pencil, ImageCaptureCore, PhotoKit
        │  App/Sources/<Feature>/
Engine.swift       queues: commands (serial), loupe, thumbnails; async API for the UI
        │  generated Swift (UniFFI)
ipad/bridge        Core: execute(id, json), renders, grid rows; no behaviour of its own
        │  path dependency
crates/engine …    upstream, unmodified
```

- `ipad/bridge` is **its own Cargo workspace** with a lock file seeded from upstream's.
- `App/project.yml` generates the Xcode project, so parallel agents never conflict in a `.pbxproj`.
- The library is a folder in the app's Documents, visible in Files. The engine owns its format.

## Decisions

| # | Decision | Why |
|---|---|---|
| 1 | SwiftUI/UIKit, not the egui interface | egui gives no native text, menus, Pencil, accessibility or multitasking behaviour. The cost is a new UI; the engine carries the rest |
| 2 | UniFFI, not a hand-written C interface | Safe, generated, proven on Android. MPL-2.0, used unmodified, which upstream's licence standard allows |
| 3 | iPadOS 26 minimum | One design language, system menu bar and continued background tasks, no back-porting. Runs on A12 iPads and later |
| 4 | Fork branch `ipad` is the product; `main` mirrors upstream | Upstream's rules ask for Rust-only apps, so a Swift app may not be merged there. R04 asks. Engine fixes go upstream either way |
| 5 | Everything of ours is under `ipad/` | Upstream lands dozens of merges a day. This keeps merging trivial and lets the app move to a repository of its own |
| 6 | No Swift dependencies | Apple's frameworks cover the need |
| 7 | HEIC through the engine's `heif` feature for now | It works from file paths. R03 decides on Apple's decoder before any store release, because of HEVC patents |
| 8 | One XCUITest smoke path with screenshots per feature | Agents without a Mac can still see the result |

## Risks

| Risk | Handling |
|---|---|
| Memory: iPadOS kills apps, it does not swap | Budgets in F06, `increased-memory-limit` entitlement, half-float and tiled merge in M01 |
| GPU work is refused in the background | X01: continued-processing task with GPU where the device supports it, else the CPU path |
| No agent has an iPad | `[device]` checks for the owner, collected per milestone |
| Free signing drops an entitlement or extension | Each such feature degrades, never breaks the app; checked per task on the reference iPad |
| Upstream moves fast | Merge once per milestone; the bridge tests catch API changes |
| Bridge copies every frame until F04 | Accepted for the skeleton only; F04 comes before the editor tasks |

## Milestones

| | Outcome | Tasks | Exit test on a real iPad |
|---|---|---|---|
| M0 | Solid ground | F01–F06 | Slider drag stays at display refresh rate on a 45 MP raw; edits survive an app update and a kill |
| M1 | Replaces the web version | I01–I05, L01–L05, X01, X02, M01 | 500 raws from an SD card, culled, bracket merged, 50 exported to an SSD, nothing lost |
| M2 | Full editor | E01–E12 | A real job edited start to finish without missing the desktop |
| M3 | At home on iPadOS | N01–N07, L06, L07, X03 | Pencil, keyboard, windows, Shortcuts and VoiceOver all pass their checks |
| M4 | Shippable | R01–R04, H01 | Release build used for two weeks without data loss or crash |

**Run it in waves.** F01 alone. Then F02–F06 in parallel. After that M1 and M2 can run side by side with 4 to 6 agents;
more only adds macOS runner queueing (GitHub allows 5 at a time on a free plan). `scripts/board.py` always shows the ready set.
