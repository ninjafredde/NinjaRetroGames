"""⟳ Sync, from the command line: bring a game up to date with what it takes from the studios (C:\\dev\\SYNC_CONTRACT.md).
The same as the NinjaGameStudio dock's Sync button, for scripts and headless machines. Python stdlib only.

    python tools/ninja_sync.py              fetch what's new or changed, remove what the game no longer takes
    python tools/ninja_sync.py --dry        say what it would do
    python tools/ninja_sync.py --project path/to/game
    python tools/ninja_sync.py --replace    also take the studio's file where one the sync didn't make is in the way

The game names itself in ninja.json ({"game": "cratered-2", "ngs": "http://100.90.61.49:8400"}); NinjaGameStudio
keeps the list of what it takes (its Games page). ninja.lock.json records every file this put in the game and its
version, so only changed files are fetched and only files it put there are ever removed. A file in the way that it
didn't put there is left alone and reported (unless --replace), or adopted when its bytes are the studio's already.
Works for any game, not only Godot (a C64 game's title slot: art/title.kla). Commit both files and what was fetched; open Godot to import.
Served by NinjaGameStudio at /api/godot/ninja_sync.py.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

VERSION = 1


def get(url: str, timeout: float = 300) -> bytes:
    try:
        with urllib.request.urlopen(url, timeout=timeout) as r:
            return r.read()
    except urllib.error.HTTPError as e:
        try:
            why = json.loads(e.read() or b"{}").get("detail") or e.reason
        except ValueError:
            why = e.reason
        raise SystemExit(f"{url}: {why}") from None
    except urllib.error.URLError as e:
        raise SystemExit(f"Nothing answers at {url} ({e.reason})") from None


def inside(root: Path, rel: str) -> Path:
    p = (root / rel).resolve()
    if root not in p.parents or rel.startswith(("addons/", ".")) or "/." in rel:
        raise SystemExit(f"refusing a path outside the game's own folders: {rel}")
    return p


def main() -> None:
    for stream in (sys.stdout, sys.stderr):  # studio words have ★ and ⟳ in them; a Windows console can't always show them
        stream.reconfigure(errors="replace")
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--project", default=str(Path(__file__).resolve().parent.parent), help="the game's folder (default: this tool's ../)")
    ap.add_argument("--dry", action="store_true", help="only say what it would do")
    ap.add_argument("--replace", action="store_true", help="overwrite files in the way that the sync didn't make (commit first)")
    a = ap.parse_args()
    root = Path(a.project).resolve()
    cfg_file, lock_file = root / "ninja.json", root / "ninja.lock.json"
    if not cfg_file.exists():
        raise SystemExit(f"No ninja.json in {root}: write {{\"game\": \"<id from NinjaGameStudio's Games page>\", \"ngs\": \"http://100.90.61.49:8400\"}}")
    cfg = json.loads(cfg_file.read_text(encoding="utf-8"))
    ngs = cfg.get("ngs", "http://100.90.61.49:8400").rstrip("/")
    want = json.loads(get(f"{ngs}/api/games/{cfg['game']}/sync"))
    lock = json.loads(lock_file.read_text(encoding="utf-8")) if lock_file.exists() else {"files": {}}
    had: dict[str, dict] = lock.get("files", {})

    now: dict[str, dict] = {}
    fetch, same, blocked, failed = [], 0, [], []
    for it in want["items"]:
        tag = f"{it['from']}:{it['kind']}:{it['id']}"
        if it.get("error"):  # the studio can't give it now: keep what the game has of it
            failed.append(f"{tag}: {it['error']}")
            now.update({p: f for p, f in had.items() if f.get("item") == tag})
            continue
        for f in it["files"]:
            p = inside(root, f["path"])
            entry = {"version": f["version"], "item": tag}
            old = had.get(f["path"])
            if old and old["version"] == f["version"] and p.exists():
                same += 1
            elif p.exists() and not old and hashlib.sha1(p.read_bytes()).hexdigest()[:12] == f["version"]:
                same += 1  # the studio's bytes already: adopted
            elif p.exists() and not old and not a.replace:
                blocked.append(f["path"])  # someone else's file: never overwritten (unless --replace)
                continue
            else:
                fetch.append((f, p))
            now[f["path"]] = entry
    gone = sorted(set(had) - set(now))

    for f, p in fetch:
        print(f"  + {f['path']}")
        if not a.dry:
            p.parent.mkdir(parents=True, exist_ok=True)
            data = get(f["url"] if f["url"].startswith("http") else ngs + f["url"])
            tmp = p.with_name(p.name + ".part")
            tmp.write_bytes(data)
            tmp.replace(p)
    for rel in gone:
        print(f"  - {rel}")
        if not a.dry:
            p = inside(root, rel)
            for q in (p, p.with_name(p.name + ".import"), p.with_name(p.name + ".uid")):
                q.unlink(missing_ok=True)
            d = p.parent
            while d != root and d.exists() and not any(d.iterdir()):
                d.rmdir()
                d = d.parent
    for b in blocked:
        print(f"  ! {b}: a file the sync didn't make is there; move it away (or --replace) to take the studio's")
    for x in failed:
        print(f"  ? {x} (kept what the game had)")
    print(f"{want['title']}: {len(fetch)} fetched, {same} unchanged, {len(gone)} removed"
          + (f", {len(blocked)} in the way" if blocked else "") + (f", {len(failed)} not available" if failed else "")
          + (" (dry run)" if a.dry else ""))
    if not a.dry:
        lock_file.write_text(json.dumps({"version": VERSION, "game": cfg["game"], "synced": time.strftime("%Y-%m-%d %H:%M:%S"),
                                         "files": dict(sorted(now.items()))}, indent=1), encoding="utf-8")
        if fetch and (root / "project.godot").exists():
            print("Open the Godot editor (or godot --headless --import) so it imports the new files.")


if __name__ == "__main__":
    main()
