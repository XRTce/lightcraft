# Changes to the shared engine

Commits on `ipad` that touch `crates/`, each meant to go to storytold/lightcraft as its own pull request. Opening one
there needs the repository owner's go-ahead.

**None (29 December 2026).** The app uses the engine as it is, through `ipad/bridge`, which is its own Cargo workspace. Check:

    git log --oneline --no-merges upstream-main..ipad -- crates

A commit that does touch it gets a row here:

| Commit | What and why | Upstream PR |
|---|---|---|

The draft of the pull request that offers the app itself is in [UPSTREAM-DRAFT.md](UPSTREAM-DRAFT.md). It has not been posted.
