"""Developer tool for Hardcore Challenge Tracker.

    python tools/dev.py setup            create tools/.venv with the Lua 5.1 runtime (lupa)
    python tools/dev.py check            syntax-check every file the .toc loads
    python tools/dev.py test [filter]    run the test suite against the mocked WoW API
    python tools/dev.py link             link this folder into the game's AddOns folder
    python tools/dev.py log [-n N]       show the in-game debug log and caught errors
    python tools/dev.py db               summarize the saved contest data
    python tools/dev.py package          build dist/HardcoreChallengeTracker-<version>.zip

The game folder defaults to the WoW Forever install; set WOW_DIR to use another client folder,
e.g. "C:\\Program Files (x86)\\World of Warcraft\\_classic_era_".
"""
from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
import time
import zipfile
from pathlib import Path
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parent.parent
ADDON = "HardcoreChallengeTracker"
TOC = ROOT / f"{ADDON}.toc"
VENV = ROOT / "tools" / ".venv"
DEFAULT_WOW_DIR = Path(r"C:\Program Files (x86)\World of Warcraft\_forever_")


def wow_dir() -> Path:
    return Path(os.environ.get("WOW_DIR", DEFAULT_WOW_DIR))


# ---------------------------------------------------------------------------------------------
# Lua runtime
# ---------------------------------------------------------------------------------------------

def lua_runtime():
    try:
        import lupa.lua51 as lua51  # WoW runs Lua 5.1
    except ImportError:
        venv_python = VENV / ("Scripts/python.exe" if os.name == "nt" else "bin/python")
        if venv_python.exists() and Path(sys.executable).resolve() != venv_python.resolve():
            # Re-run this command (dev.py, or a tool that imports it) with the project's virtualenv.
            sys.exit(subprocess.call([str(venv_python), sys.argv[0], *sys.argv[1:]]))
        sys.exit("lupa is not installed. Run: python tools/dev.py setup")
    return lua51.LuaRuntime(unpack_returned_tuples=True, encoding="utf-8")


def cmd_setup(_args) -> int:
    if not VENV.exists():
        subprocess.check_call([sys.executable, "-m", "venv", str(VENV)])
    venv_python = VENV / ("Scripts/python.exe" if os.name == "nt" else "bin/python")
    subprocess.check_call([str(venv_python), "-m", "pip", "install", "--quiet", "--upgrade", "lupa"])
    print(f"Ready: {venv_python}")
    return 0


# ---------------------------------------------------------------------------------------------
# .toc / .xml parsing
# ---------------------------------------------------------------------------------------------

def toc_metadata() -> dict[str, str]:
    meta = {}
    for line in TOC.read_text(encoding="utf-8").splitlines():
        m = re.match(r"^##\s*([\w-]+)\s*:\s*(.*)$", line)
        if m:
            meta[m.group(1)] = m.group(2).strip()
    return meta


def _xml_files(xml_path: Path) -> list[Path]:
    """Lua files an .xml loads, in order, following <Include> recursively."""
    files: list[Path] = []
    tree = ElementTree.parse(xml_path)
    for element in tree.iter():
        tag = element.tag.split("}")[-1]
        target = element.get("file")
        if tag not in ("Script", "Include") or not target:
            continue
        path = (xml_path.parent / target.replace("\\", "/")).resolve()
        files.extend(_xml_files(path) if tag == "Include" else [path])
    return files


def addon_files() -> list[Path]:
    """Every Lua file the client loads, in load order."""
    files: list[Path] = []
    for line in TOC.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        path = (ROOT / line.replace("\\", "/")).resolve()
        if not path.exists():
            sys.exit(f"{TOC.name} lists a missing file: {line}")
        files.extend(_xml_files(path) if path.suffix == ".xml" else [path])
    return files


def rel(path: Path) -> str:
    return path.resolve().relative_to(ROOT).as_posix()


# ---------------------------------------------------------------------------------------------
# check / test
# ---------------------------------------------------------------------------------------------

def cmd_check(_args) -> int:
    lua = lua_runtime()
    compile_ = lua.eval("function(src, name) local f, err = loadstring(src, name) return err end")
    files = addon_files() + sorted((ROOT / "tests").rglob("*.lua"))
    errors = [err for f in files if (err := compile_(f.read_text(encoding="utf-8"), "@" + rel(f)))]
    for err in errors:
        print(err)
    print(f"{len(files)} files checked, {len(errors)} with syntax errors.")
    return 1 if errors else 0


def cmd_test(args) -> int:
    if cmd_check(args):
        return 1
    lua = lua_runtime()
    g = lua.globals()

    def lua_list(paths):
        return lua.table_from([lua.table_from({"path": rel(p), "source": p.read_text(encoding="utf-8")}) for p in paths])

    g.ADDON_NAME = ADDON
    g.ADDON_FILES = lua_list(addon_files())
    g.SPEC_FILES = lua_list(sorted((ROOT / "tests" / "spec").glob("*_spec.lua")))
    g.MOCK_SOURCE = (ROOT / "tests" / "mock" / "world.lua").read_text(encoding="utf-8")
    g.FILTER = args.filter or ""
    g.SEED = args.seed
    run = lua.execute((ROOT / "tests" / "run.lua").read_text(encoding="utf-8"))

    for failure in run.failures.values():
        print(f"\nFAIL  {failure.name}\n{failure.err}")
    print(f"\n{run.passed} passed, {run.failed} failed")
    return 1 if run.failed else 0


# ---------------------------------------------------------------------------------------------
# In-game workflow
# ---------------------------------------------------------------------------------------------

def cmd_link(_args) -> int:
    addons = wow_dir() / "Interface" / "AddOns"
    if not addons.exists():
        sys.exit(f"No AddOns folder at {addons}. Set WOW_DIR to the game client folder.")
    link = addons / ADDON
    if link.exists() or link.is_symlink():
        if link.resolve() == ROOT:
            print(f"Already linked: {link} -> {ROOT}")
            return 0
        sys.exit(f"{link} already exists and is not a link to this repo; move it away first.")
    if os.name == "nt":
        # A directory junction needs no admin rights or Developer Mode.
        subprocess.check_call(["cmd", "/c", "mklink", "/J", str(link), str(ROOT)])
    else:
        link.symlink_to(ROOT, target_is_directory=True)
    print(f"Linked {link} -> {ROOT}\nRestart the game once so it discovers the addon; after that /reload picks up changes.")
    return 0


def saved_variables_files() -> list[Path]:
    accounts = wow_dir() / "WTF" / "Account"
    files = list(accounts.glob(f"*/SavedVariables/{ADDON}.lua"))
    return sorted(files, key=lambda p: p.stat().st_mtime, reverse=True)


def load_saved_variables():
    files = saved_variables_files()
    if not files:
        sys.exit("No saved data yet. Log in with the addon enabled, then /reload or log out to write it.")
    path = files[0]
    lua = lua_runtime()
    lua.execute(path.read_text(encoding="utf-8"))
    return lua, lua.globals(), path


def cmd_log(args) -> int:
    lua, g, path = load_saved_variables()
    log = g[f"{ADDON}Log"]
    if log is None:
        sys.exit(f"{path} has no log yet.")
    entries = list(log.entries.values()) if log.entries else []
    for line in entries[-args.n:]:
        print(line)
    errors = list(log.errors.values()) if log.errors else []
    if errors:
        print(f"\n===== {len(errors)} captured error(s) =====")
        for e in errors[-10:]:
            print(f"\n[{e.time}] x{e.count} {e.message}\n{e.stack or ''}".rstrip())
    print(f"\n(from {path}, written {time.ctime(path.stat().st_mtime)})")
    return 0


def cmd_db(_args) -> int:
    lua, g, path = load_saved_variables()
    db = g[f"{ADDON}DB"]
    data = db and db["global"]
    if not data:
        sys.exit(f"{path} has no contest data yet.")
    print(f"contest {data.contestId}  schema {data.schema}")
    users = data.users or {}
    print(f"\n{len(users)} users")
    for tag, user in users.items():
        print(f"  {tag:<24} team {user.team}  rev {user.rev}")
    chars = data.characters or {}
    print(f"\n{len(chars)} characters")
    for guid, c in chars.items():
        completions = len(c.completions) if c.completions else 0
        counters = ", ".join(f"{k}={v}" for k, v in (c.counters or {}).items())
        dead = " DEAD" if c.isDead else ""
        print(f"  {c.name:<24} lvl {c.level:<3}{dead:<5} owner {c.owner:<22} {completions} completions  {counters}  rev {c.rev}")
    return 0


def cmd_package(_args) -> int:
    version = toc_metadata().get("Version", "dev")
    out = ROOT / "dist" / f"{ADDON}-{version}.zip"
    out.parent.mkdir(exist_ok=True)
    files = {TOC.resolve(), (ROOT / "embeds.xml").resolve(), (ROOT / "LICENSE").resolve()}
    files.update(addon_files())
    files.update(p.resolve() for p in (ROOT / "Libs").rglob("*") if p.suffix in (".xml", ".txt"))
    files.update(p.resolve() for p in (ROOT / "Media").rglob("*.tga"))  # tools/make_art.py
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for f in sorted(files):
            z.write(f, f"{ADDON}/{rel(f)}")
    print(f"Wrote {out} ({len(files)} files). Players unzip it into Interface\\AddOns.")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("setup").set_defaults(fn=cmd_setup)
    sub.add_parser("check").set_defaults(fn=cmd_check)
    test = sub.add_parser("test")
    test.add_argument("filter", nargs="?", help="only run tests whose name contains this")
    test.add_argument("--seed", type=int, default=1, help="random seed (vary it to shake out timing assumptions)")
    test.set_defaults(fn=cmd_test)
    sub.add_parser("link").set_defaults(fn=cmd_link)
    log = sub.add_parser("log")
    log.add_argument("-n", type=int, default=80, help="number of lines (default 80)")
    log.set_defaults(fn=cmd_log)
    sub.add_parser("db").set_defaults(fn=cmd_db)
    sub.add_parser("package").set_defaults(fn=cmd_package)
    args = parser.parse_args()
    return args.fn(args)


if __name__ == "__main__":
    sys.exit(main())
