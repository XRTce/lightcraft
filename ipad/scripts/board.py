#!/usr/bin/env python3
"""Progress of the iPad work, read from ipad/tasks/*.md and the claim branches on origin.

    board.py            the board
    board.py --check    validate the task files (CI)
"""

import re
import subprocess
import sys
from pathlib import Path

TASKS = Path(__file__).resolve().parent.parent / "tasks"
MILESTONES = ["M0", "M1", "M2", "M3", "M4"]


def load():
    tasks, errors = {}, []
    for path in sorted(TASKS.glob("*.md")):
        text = path.read_text(encoding="utf-8")
        head = re.match(r"---\n(.*?)\n---\n", text, re.S)
        if not head:
            errors.append(f"{path.name}: no front matter")
            continue
        t = dict(re.findall(r"^(\w+): *(.*)$", head[1], re.M))
        t["deps"] = t.get("deps", "").split()
        t["open_device"] = len(re.findall(r"^- \[ \] \[device\]", text, re.M))
        t["open"] = len(re.findall(r"^- \[ \] (?!\[device\])", text, re.M))
        tasks[path.stem] = t
        if t.get("status") not in ("todo", "done", "blocked"):
            errors.append(f"{path.name}: status must be todo, done or blocked")
        if t.get("milestone") not in MILESTONES:
            errors.append(f"{path.name}: milestone must be one of {', '.join(MILESTONES)}")
        if t.get("size") not in ("S", "M", "L"):
            errors.append(f"{path.name}: size must be S, M or L")
        if t.get("status") == "done" and t["open"]:
            errors.append(f"{path.name}: done with {t['open']} unticked boxes")
        if "## Handover" not in text:
            errors.append(f"{path.name}: no Handover section")
    for name, t in tasks.items():
        errors += [f"{name}: unknown dependency {d}" for d in t["deps"] if d not in tasks]
    done = set()
    while grew := {n for n, t in tasks.items() if n not in done and set(t["deps"]) <= done}:
        done |= grew
    if not errors and done != set(tasks):
        errors.append("dependency cycle: " + ", ".join(sorted(set(tasks) - done)))
    return tasks, errors


def claims():
    r = subprocess.run(["git", "ls-remote", "--heads", "origin", "ipad-task/*"], capture_output=True, text=True, cwd=TASKS)
    if r.returncode:
        print("warning: origin not reachable, claims unknown\n", file=sys.stderr)
    return {line.rsplit("/", 1)[1] for line in r.stdout.splitlines()}


def main():
    tasks, errors = load()
    if errors:
        sys.exit("\n".join(errors))
    if "--check" in sys.argv:
        return print(f"{len(tasks)} tasks ok")
    done = {n for n, t in tasks.items() if t["status"] == "done"}
    taken = claims() - done
    groups = {"Ready": [], "In flight": [], "Blocked": [], "Waiting": []}
    for name, t in sorted(tasks.items(), key=lambda x: (x[1]["milestone"], x[0])):
        missing = [d for d in t["deps"] if d not in done]
        row = f"  {t['milestone']} {name}  {t['size']}  {t['title']}"
        if name in done:
            continue
        if t["status"] == "blocked":
            groups["Blocked"].append(row)
        elif name in taken:
            groups["In flight"].append(row)
        elif missing:
            groups["Waiting"].append(f"{row}  (needs {' '.join(missing)})")
        else:
            groups["Ready"].append(row)
    for m in MILESTONES:
        of = [n for n, t in tasks.items() if t["milestone"] == m]
        device = sum(tasks[n]["open_device"] for n in of if n in done)
        print(f"{m}  {len(done & set(of))}/{len(of)} done" + (f", {device} device checks open" if device else ""))
    for title, rows in groups.items():
        if rows:
            print(f"\n{title}\n" + "\n".join(rows))


main()
