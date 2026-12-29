# Draft: the pull request to storytold/lightcraft

Not posted. The owner of this fork reads it, changes it and decides. Before posting:

- Merge upstream's `main` into `ipad` and run the checks again (351 commits behind on 29 December 2026).
- Look again at the open pull requests on the same subject: storytold/lightcraft#2950 and storytold/lightcraft#818.
- Bring the numbers below up to date, and put screenshots in the description, not in the repository.
- Fill in what was tried on a real iPad.

---

**Title:** Native iPad app in SwiftUI on the LightCraft engine (`ipad/`)

LightCraft runs as a native iPad app: import from a card, cull, develop, merge brackets, export, all on the iPad.

Part of #74 and #707.

Hi, you may know me from the Panasonic RW2 / Leica RWL raw support (#215). I wanted to travel with only an iPad, so I built
this on your engine. **I would like your decision on where it belongs before anyone reviews the code**, because it departs
from one of your rules and you have two other iPad pull requests open.

**What it is.** SwiftUI and UIKit over `lightcraft-engine`, connected with UniFFI. No web view and no second renderer: decoding,
develop, masks, merges and export are the engine's own code, called through its commands. A test compares an export with
the desktop's byte for byte, for a raw and a JPEG. What the app adds is what iPadOS needs: cards, cameras, Files and the Photos
library as sources, Apple Pencil, the menu bar with the desktop's shortcuts, several windows, Shortcuts, AirPrint, VoiceOver.
English and German.

**What changed, and how wide.** Everything is in `ipad/`: the app (about 31 000 lines of Swift), the bridge (about 7 000 lines of
Rust, a Cargo workspace of its own) and tests. Outside of it there are three workflows (`ipad*.yml`) and one line in
`AGENTS.md`. Nothing in `crates/` or `apps/` changes, so the other apps are not affected.

**How it differs from #2950 and #818.** Both put the desktop's egui interface on the iPad and keep most code in Rust. This one
has an interface of its own in the system's controls. That gives text input, menus, Pencil, VoiceOver and multitasking
as iPadOS does them; the price is a second interface to maintain. I do not want to push theirs aside. If you
prefer one of them, parts of this may still be of use there, for example masks from Apple Vision or the camera import.

**Where it departs from your rules.**

- Rule 11 says apps should be Rust only. Above the bridge this one is Swift. I see no other way to the system's controls, but
  it is your rule and your call, and I understand it may take an RFC.
- It is far more than one issue per pull request. If you want it here, I will split it: bridge first, then the shell, library,
  editor, import and export.
- Most of the code was written with AI agents, under my direction.
- UniFFI is MPL-2.0. It is used unmodified.

**The question.** Which do you prefer?

1. It lives in this repository, like the other apps, and follows your releases.
2. It stays in its own repository and you list it as a community port.
3. It stays separate and unlisted.

For 2 and 3: may it be called "LightCraft for iPad", with the lynx icon from `assets/app-icon`? It says in its settings that it is
based on LightCraft by the ArtCraft team and not supported by them. Without your consent it gets another name and icon before
any release in a store.

**Not there yet.** AI masks use Apple's subject recognition, not SAM 3, so there is no "describe it" mask. HDR edits render on the
CPU. No Live Photo pairing, no printer profiles from files, no photo on a second screen.

**Test.** 86 tests of the bridge and 266 of the app (180 unit, the rest through the interface, with screenshots). They check, among others:
a card pulled during import, a full disk, two windows on one library, and an export equal to the desktop's.

**Verification.** Ran: the bridge's tests, `cargo fmt` and `clippy` on a Mac; the app's tests in four iPad simulators (mini, 11, 13
inch and the standard iPad). Did not run: `cargo xtask ci`, as no shared code changed. Little tested on real iPads: speed and heat
over a long session, SD cards and cameras, Pencil pressure, 45 MP merges within an iPad's memory.

**Accessibility.** Controls have names and values, sliders also take arrow keys, and text follows Dynamic Type. Nobody has gone
through the app with VoiceOver from import to export yet. Five tests run
Xcode's accessibility audit over the main screens, and **they fail**: they report text sizes and contrast, many of them on the
system's own navigation bars and segmented controls. 43 texts we measured in screenshots of the editor have 4.5:1 or more; the
others are not settled.
