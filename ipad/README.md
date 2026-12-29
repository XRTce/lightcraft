# LightCraft for iPad

A native iPadOS app on LightCraft's Rust engine: SwiftUI, UIKit and Metal on top, no web view. It keeps the engine's
raw decoding, HDR merge, masking and export, and adds what a browser cannot do: reading SD cards and cameras, writing to
Files, drives and Photos, Apple Pencil, background work, and HDR display.

**Status: works in the simulator, little tested on real iPads.** Import from cards, cameras, Files and Photos; albums, search,
rating and culling; the engine's sliders, masks, crop, retouching and presets; merge, export, print and backup.
What only a device can show is listed as open `[device]` boxes in the tasks.

| Read | For |
|---|---|
| [PLAN.md](PLAN.md) | Goal, architecture, decisions, risks, milestones |
| [DESIGN.md](DESIGN.md) | How the screens are built and what they share |
| [AGENTS.md](AGENTS.md) | How agents pick up, do and hand over work |
| `scripts/board.py` | Live progress: done, in flight, ready to start |
| [tasks/](tasks/) | One file per work package |

## Build

On a Mac with [Homebrew](https://brew.sh) and Xcode 26.4 or newer, one script installs what is missing and builds:

```sh
git clone -b ipad --filter=blob:none https://github.com/XRTce/lightcraft && cd lightcraft
ipad/scripts/mac.sh test      # all tests in the iPad simulator, then the screenshots
ipad/scripts/mac.sh open      # opens Xcode, ready to run on your own iPad
ipad/scripts/mac.sh ipa       # the unsigned .ipa for SideStore or iloader
```

The first build compiles the whole engine; later ones only what changed. To test a task that is still in progress:
`git fetch && git switch ipad-task/<ID>`, then the same commands.

On Linux only the bridge builds: `cd ipad/bridge && cargo test`. CI compiles and tests the app.

To run on your own iPad, connect it, use `mac.sh open`, pick your team under Signing & Capabilities, and press Run. A free
Apple ID works; its builds expire after 7 days.

## Install on an iPad without a developer account

Add this source once in SideStore (or AltStore), and new releases show up as updates:

    https://github.com/XRTce/lightcraft/releases/latest/download/source.json

It works from the first release on. To try a build that is not released, run the *iPad release* workflow by hand, download
the `LightCraftPad-unsigned` artifact and open the `.ipa` in SideStore or iloader.

## Release

Push a tag: `git tag ipad-v0.2.0 && git push origin ipad-v0.2.0`. The workflow builds the unsigned `.ipa` and publishes it as
a GitHub release with its SideStore source. Releases are public, so an agent asks the owner before pushing a tag.
