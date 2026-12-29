# Draft: an issue for storytold/lightcraft

Not posted. The owner of this fork reads it, changes it and decides. Before posting: check that no issue or RFC on an iPad
app was opened meanwhile, and that the numbers below still hold.

---

**Title:** A native iPad app on the LightCraft engine: port in this repository, listed community port, or neither?

There is a native iPadOS app built on LightCraft's engine, in a fork: https://github.com/XRTce/lightcraft (folder `ipad/`,
branch `ipad`). I would like to know what you want to happen with it before it goes further.

**What it is.** SwiftUI and UIKit on top of `lightcraft-engine`, connected with UniFFI. No web view, no second renderer:
decoding, develop, masks, merge and export are the engine's own code, and a test compares an export with the desktop's
byte for byte. What the app adds is what iPadOS needs: import from cards, cameras and Photos, Apple Pencil, Files, a menu
bar with the desktop's shortcuts, several windows.

**What it is not.** It has not been in any store, and it has not been tested much on real iPads. Most checks run in
the simulator.

**Where it departs from your rules.** Rule 11 says apps should be Rust only. This one is Swift above the bridge. I do not
see a way to get system pickers, Pencil and VoiceOver on iPadOS without that, but it is your rule and your call.
Most of the code was written with AI agents; I say so because you may have a view on that too.

**Changes to your code.** None so far. The bridge calls the public API of the engine. If something is needed there later,
it comes as one pull request per change under your contribution rules.

**The question.** Which of these do you prefer?

1. It lives in this repository, like the other apps, and follows your releases.
2. It stays in its own repository and you list it as a community port.
3. It stays separate and unlisted.

For 2 and 3: may it be called "LightCraft for iPad", with the lynx icon from `assets/app-icon`? It does not use the
ArtCraft marks and says in its settings that it is based on LightCraft by the ArtCraft team and not supported by them.
Without your consent it gets another name and icon before any store release.
