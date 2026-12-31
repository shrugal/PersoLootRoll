#!/usr/bin/env python3
"""Run PersoLootRoll in wow-ui-sim, a simulator for the WoW UI. The game is not needed.

    python Tests/run.py                       Run all tests
    python Tests/run.py item roll             Run the tests in Tests/item.lua and Tests/roll.lua
    python Tests/run.py --build               Test the finished build in .release instead of the working copy
    python Tests/run.py --screenshot rolls    Render Tests/screenshots/rolls.lua to Tests/out/rolls.png

Uses Docker, or the simulator itself when started inside its image, as in CI.
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

# Version 0.1.44, simulates game version 12.1.5
IMAGE = "ghcr.io/osso/wow-ui-sim:0.1.44@sha256:35cffab5087d3b4e73ba225d26dddbc248e32cf306c8d3e06517b295c5345795"
NAME = "PersoLootRoll"
SIMULATOR = Path("/app/wow-sim")
TIMEOUT = 300
# Simulators that run at the same time, each needs about 1 GB of memory
JOBS = min(3, os.cpu_count() or 1)
# Otherwise the simulator skips addons whose TOC only lists a newer game version than its own
LOAD_NEWER = "WOW_SIM_LOAD_OUT_OF_DATE_ADDONS"

TESTS = Path(__file__).resolve().parent
REPO = TESTS.parent
BUILD = REPO / ".release" / NAME
COMMON = TESTS / "common.lua"
OUT = TESTS / "out"

ANSI = re.compile(r"\x1b\[[0-9;]*m")
LUA_ERROR = re.compile(r"^(\[ERROR\] )?(Lua error|Lua Error)( suppressed|:)|^\[exec-lua\]")
TEST_RESULT = re.compile(r"\s*[✓✗] ")
SUMMARY = re.compile(r"^(\d+) tests, (\d+) passed, (\d+) failed")


def copy_addon(source: Path, target: Path, tests: list[Path]) -> Path:
    """Copy the addon and put the tests where the simulator looks for them."""
    target /= NAME
    shutil.copytree(source, target, ignore=lambda path, _: [".git", ".release", "Tests"] if Path(path) == REPO else [])
    (target / "tests").mkdir()
    # The files run in alphabetical order
    shutil.copy(COMMON, target / "tests" / "00-common.lua")
    for path in tests:
        shutil.copy(path, target / "tests")
    return target


def find_game() -> Path | None:
    """The World of Warcraft folder, for the game's textures."""
    candidates = [Path(os.environ["WOW_ROOT"])] if "WOW_ROOT" in os.environ else []
    candidates += list(REPO.parents)[3:4]
    return next((path for path in candidates if (path / "Data" / "data").is_dir()), None)


def container_name(work: Path) -> str:
    return f"plr-sim-{work.name}"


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
    command = ["docker", "run", "--rm", "--name", container_name(work), "--network", "none", "-e", environment, "-e", f"{LOAD_NEWER}=1"]
    for source, target, readonly in mounts:
        command += ["--mount", f"type=bind,source={source},target={target}" + (",readonly" if readonly else "")]
    return [*command, IMAGE, "--addons-path", "/addons", *args], None


def run_parallel(tests: list[Path], args: list[str]) -> int:
    """Split the test files into groups of similar size and run each group in its own simulator."""
    groups: list[list[Path]] = [[] for _ in range(JOBS)]
    for path in sorted(tests, key=lambda path: path.stat().st_size, reverse=True):
        min(groups, key=lambda group: sum(p.stat().st_size for p in group)).append(path)

    def run(group: list[Path]) -> subprocess.CompletedProcess:
        command = [sys.executable, __file__, *args, *sorted(path.stem for path in group)]
        return subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env={**os.environ, "PYTHONIOENCODING": "utf-8"})

    failed, counts = False, [0, 0, 0]
    with ThreadPoolExecutor(JOBS) as executor:
        for result in executor.map(run, filter(None, groups)):
            output = result.stdout.decode("utf-8", "replace")
            print(output)
            failed = failed or result.returncode != 0
            numbers = re.search(r"^(\d+) tests, (\d+) passed, (\d+) failed", output, re.M)
            counts = [a + int(b) for a, b in zip(counts, numbers.groups())] if numbers else counts
    print("Total: {} tests, {} passed, {} failed".format(*counts))
    print("FAILED" if failed else "OK")
    return int(failed)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--screenshot", metavar="NAME", help="render a scene from Tests/screenshots")
    parser.add_argument("--build", action="store_true", help="use the finished build in .release")
    parser.add_argument("tests", nargs="*", metavar="TEST", help="only run these test files")
    options = parser.parse_args()

    source = BUILD if options.build else REPO
    if not source.is_dir():
        print(f"Not found: {source}")
        return 2

    tests = [TESTS / f"{name}.lua" for name in options.tests] or [path for path in TESTS.glob("*.lua") if path != COMMON]
    missing = [str(path) for path in tests if not path.is_file()]
    if missing:
        print("Not found: " + ", ".join(missing))
        return 2

    if not options.tests and not options.screenshot and JOBS > 1:
        return run_parallel(tests, ["--build"] if options.build else [])

    OUT.mkdir(exist_ok=True)
    native = SIMULATOR.exists()
    with tempfile.TemporaryDirectory() as directory, tempfile.TemporaryDirectory() as copy:
        work = Path(directory)
        inside = work if native else Path("/work")
        addons = {NAME: copy_addon(source, Path(copy), tests)}

        if options.screenshot:
            scene = TESTS / "screenshots" / f"{options.screenshot}.lua"
            if not scene.is_file():
                print(f"Not found: {scene}")
                return 2
            script = COMMON.read_text("utf-8") + "\n" + scene.read_text("utf-8")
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
            if not native:
                subprocess.run(["docker", "kill", container_name(work)], capture_output=True)
            print(f"The simulator did not finish within {TIMEOUT} seconds.")
            return 1

        lines = ANSI.sub("", result.stdout.decode("utf-8", "replace")).splitlines()
        log = OUT / f"{options.screenshot or '-'.join(options.tests) or 'tests'}.log"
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
