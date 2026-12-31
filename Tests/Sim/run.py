#!/usr/bin/env python3
"""Run PersoLootRoll in wow-ui-sim, a simulator for the WoW UI. The game is not needed.

    python Tests/Sim/run.py                       Run the tests
    python Tests/Sim/run.py --screenshot rolls    Render Tests/Sim/screenshots/rolls.lua to Tests/Sim/out/rolls.png

Uses Docker, or the simulator itself when started inside its image, as in CI.
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

# Version 0.1.44, simulates game version 12.1.5
IMAGE = "ghcr.io/osso/wow-ui-sim:0.1.44@sha256:35cffab5087d3b4e73ba225d26dddbc248e32cf306c8d3e06517b295c5345795"
NAME = "PersoLootRoll"
SIMULATOR = Path("/app/wow-sim")
TIMEOUT = 300
# Otherwise the simulator skips addons whose TOC only lists a newer game version than its own
LOAD_NEWER = "WOW_SIM_LOAD_OUT_OF_DATE_ADDONS"

TESTS = Path(__file__).resolve().parent
REPO = TESTS.parents[1]
OUT = TESTS / "out"

ANSI = re.compile(r"\x1b\[[0-9;]*m")
LUA_ERROR = re.compile(r"^(\[ERROR\] )?(Lua error|Lua Error)( suppressed|:)|^\[exec-lua\]")
TEST_RESULT = re.compile(r"\s*[✓✗] ")
SUMMARY = re.compile(r"^(\d+) tests, (\d+) passed, (\d+) failed")


def copy_addon(target: Path) -> Path:
    """Copy the addon and put this folder where the simulator looks for tests, in place of the WoWUnit tests."""
    target /= NAME
    shutil.copytree(REPO, target, ignore=lambda path, _: [".git", ".release", "Tests"] if Path(path) == REPO else [])
    (target / "tests").mkdir()
    for path in TESTS.glob("*.lua"):
        shutil.copy(path, target / "tests")
    return target


def find_game() -> Path | None:
    """The World of Warcraft folder, for the game's textures."""
    candidates = [Path(os.environ["WOW_ROOT"])] if "WOW_ROOT" in os.environ else []
    candidates += list(REPO.parents)[3:4]
    return next((path for path in candidates if (path / "Data" / "data").is_dir()), None)


def command_native(addons: dict[str, Path], work: Path, args: list[str]) -> tuple[list[str], dict[str, str]]:
    root = work / "addons"
    root.mkdir()
    for name, path in addons.items():
        (root / name).symlink_to(path, target_is_directory=True)
    command = [str(SIMULATOR), "--addons-path", str(root), *args]
    return command, {**os.environ, "WOW_SIM_CASC": "0", LOAD_NEWER: "1"}


def command_docker(addons: dict[str, Path], work: Path, args: list[str], textures: bool) -> tuple[list[str], None]:
    mounts = [(path, f"/addons/{name}", True) for name, path in addons.items()]
    mounts.append((work, "/work", False))
    environment = "WOW_SIM_CASC=0"
    if textures:
        game = find_game()
        if game:
            mounts += [(game / name, f"/wow/{name}", True) for name in ("Data", ".build.info", ".product.db")]
            environment = "WOW_INSTALL_PATH=/wow"
        else:
            print("No game installation found, the game's own textures will be missing. Set WOW_ROOT to its folder.")
    command = ["docker", "run", "--rm", "--network", "none", "-e", environment, "-e", f"{LOAD_NEWER}=1"]
    for source, target, readonly in mounts:
        command += ["--mount", f"type=bind,source={source},target={target}" + (",readonly" if readonly else "")]
    return [*command, IMAGE, "--addons-path", "/addons", *args], None


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--screenshot", metavar="NAME", help="render a scene from Tests/Sim/screenshots")
    options = parser.parse_args()

    OUT.mkdir(exist_ok=True)
    native = SIMULATOR.exists()
    with tempfile.TemporaryDirectory() as directory, tempfile.TemporaryDirectory() as copy:
        work = Path(directory)
        inside = work if native else Path("/work")
        addons = {NAME: copy_addon(Path(copy))}

        if options.screenshot:
            scene = TESTS / "screenshots" / f"{options.screenshot}.lua"
            if not scene.is_file():
                print(f"Not found: {scene}")
                return 2
            script = (TESTS / "common.lua").read_text("utf-8") + "\n" + scene.read_text("utf-8")
            (work / "scene.lua").write_text(script, "utf-8")
            args = ["--exec-lua", f"@{(inside / 'scene.lua').as_posix()}", "screenshot", "--png",
                    "-o", (inside / "screenshot.png").as_posix(), "--width", "1600", "--height", "1000"]
        else:
            args = ["run-tests", NAME]

        if native:
            command, env = command_native(addons, work, args)
        else:
            command, env = command_docker(addons, work, args, textures=bool(options.screenshot))

        try:
            result = subprocess.run(command, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=TIMEOUT)
        except FileNotFoundError:
            print("Docker is not installed.")
            return 2
        except subprocess.TimeoutExpired:
            print(f"The simulator did not finish within {TIMEOUT} seconds.")
            return 1

        lines = ANSI.sub("", result.stdout.decode("utf-8", "replace")).splitlines()
        log = OUT / f"{options.screenshot or 'tests'}.log"
        log.write_text("\n".join(lines), "utf-8")
        if options.screenshot and (work / "screenshot.png").is_file():
            shutil.copyfile(work / "screenshot.png", OUT / f"{options.screenshot}.png")
            print(f"Saved {OUT / (options.screenshot + '.png')}")
            if any(line.startswith("CASC") and re.search("not found|not available|failed", line) for line in lines):
                print("The game's own textures are missing in the image. This happens while the game is being updated.")
        elif options.screenshot:
            result.returncode = result.returncode or 1

    errors = [line for line in lines if LUA_ERROR.match(line)]
    summary = next((match for match in map(SUMMARY.match, lines) if match), None)
    # A result line and the reason below it, which ends at a blank line or at the next log message
    reason = False
    for line in lines:
        reason = bool(TEST_RESULT.match(line)) or reason and line.strip() != "" and not LUA_ERROR.match(line)
        if reason and not options.screenshot:
            print(line)
    for error in dict.fromkeys(errors):
        print(error)
    if summary:
        print(summary.group(0))

    # The simulator also reports success when Lua errors happened outside of an assertion or no test ran.
    no_tests = not options.screenshot and (not summary or int(summary.group(1)) == 0)
    failed = result.returncode != 0 or bool(errors) or no_tests
    if failed:
        print(f"FAILED, {len(errors)} Lua errors, see {log}")
        if result.returncode and not errors and not summary:
            print("\n".join(lines[-15:]))
    else:
        print("OK")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
