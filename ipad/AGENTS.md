# iPad app: rules for agents

The repository's root `AGENTS.md` also applies. This file wins inside `ipad/`. Architecture and decisions are in
[PLAN.md](PLAN.md); do not reopen a decision there without evidence that it fails.

## Start

1. `git fetch origin && ipad/scripts/board.py` shows what is done, claimed and ready.
2. Take the first ready task (they print in priority order), or the one you were given. Read its file in `ipad/tasks/`,
   PLAN.md's Architecture section, and only the code the task names. Do not read the whole engine.
3. Claim it by pushing the branch: `git switch -c ipad-task/<ID> origin/ipad && git push -u origin HEAD`. The push is
   the lock: if the branch exists on `origin`, the task is taken.

Open a draft PR into `ipad` with your first real commit. One task, one branch, one PR.

## Hand over

Work so that another agent can take over after any push:

- Push at least at every working step. Unpushed work is lost work.
- Keep the task file's **Handover** section current in the same commits: what works, what is next, what you tried that
  failed. Replace stale text; it is a state, not a diary. Five lines are usually enough.
- Tick acceptance boxes only for what you saw pass.

To take over: a claimed branch without a push for 24 hours is free. Check it out, read Handover, continue on it. Never
start the task again from zero.

## Finish

Set `status: done` in the task file when every acceptance box is ticked, get the *iPad* workflow green, and mark the PR
ready. Then merge it yourself (squash, into `ipad`): the owner gave a standing go-ahead for that on 2026-12-28, for PRs into
this fork's `ipad` with green checks. Everything else in root rule 4 still needs asking, above all tags and releases.
Only a merge brings work to others, so do it as soon as the PR is green.
If a task cannot go on, set `status: blocked`, write why in Handover, and merge that so the board shows it.
New work you discover is a new task file, not scope for yours.

## Engineering rules

- **Behaviour lives in the engine.** The app calls engine commands through `Engine.execute`. List them with
  `cargo run -p lightcraft-cli -- commands`, and the sliders with `… -- controls`. Do not reimplement in Swift what a
  command already does. Add a typed bridge method only for pixels, callbacks and hot paths.
- **Engine changes go upstream.** Prefer none. If one is needed, put it in its own commit that touches only `crates/`,
  builds without `ipad/`, and is listed in [UPSTREAM.md](UPSTREAM.md). Never put iPad policy in the engine.
- **Never block the main actor.** Every `Core` call blocks; go through `Engine`. Rendering drops stale requests.
- **Never lose a photo.** Copies are verified before a source is touched. Test the failure: card pulled, disk full, app
  killed.
- **Native first.** Use the system control, gesture, picker and menu before drawing one. Every feature works by touch,
  Pencil, keyboard and VoiceOver, in light and dark, in every window size, in portrait and landscape.
- **Clean room.** The bar is the best commercial iPad photo editor, but never copy its code, assets, wording or
  trademarked feature names. Work from public documentation and our own judgement.
- No new dependency without a line in PLAN.md's decisions. Swift dependencies: none so far, keep it that way if you can.
- Strings go through a String Catalog with English as the key.

## Test

| Change | Run |
|---|---|
| `ipad/bridge` | `cargo fmt`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (Linux or Mac) |
| `ipad/App` | On a Mac: `ipad/scripts/generate.sh sim && ipad/scripts/test-app.sh`. Without one: push and let CI do it |
| `crates/` | `cargo xtask ci --quick` as well |

Logic belongs in the bridge or in plain Swift types, where a unit test reaches it. A UI feature gets one UI test through
its main path on the demo library that keeps a screenshot. **Look at that screenshot** (locally in `ipad/build/screenshots`, from
CI with `gh run download <run> -n screenshots`) before you call a screen finished.

What a simulator cannot show (SD cards, cameras, Pencil pressure, EDR, memory limits, real speed) goes into the task as an
unticked `[device]` box with exact steps for a person. Never tick it yourself. It does not stop a merge, but the milestone
is not finished while one is open.

## Save tokens and time

- Batch edits, then run one build. A CI round on macOS is slow, so read your diff before you push.
- Pipe builds to a file and read the errors only.
- Work alone within a task. The parallelism is between tasks, whose `owns` paths do not overlap.
- The size tells how strong a model the task needs: S and M are routine, L wants the strongest available.

## Follow upstream

`git merge` of upstream's `main` into `ipad`, once per milestone and never inside a feature PR:
`git fetch https://github.com/storytold/lightcraft main && git merge FETCH_HEAD && ipad/scripts/sync-lock.sh`.
Nothing outside `ipad/`, the two `ipad*.yml` workflows and one line in the root `AGENTS.md` is ours, so conflicts mean that rule was broken.
