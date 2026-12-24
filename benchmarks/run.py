#!/usr/bin/env python3
"""Runs a benchmark suite and writes its results page.

  benchmarks/run.py markdown              builds, runs three rounds, writes RESULTS.md
  benchmarks/run.py markdown --rounds 1   a quick look, which is not written
  benchmarks/run.py markdown --parts memory-chat memory-stream
                                          measures these again, keeping the other numbers
  benchmarks/run.py markdown --page       writes RESULTS.md again from the last results

Close what else is busy first. A run holds the machine's bench lock, so no
test suite of this repository runs beside it.
"""
import argparse
import datetime
import fcntl
import json
import os
import pathlib
import platform
import re
import shutil
import statistics
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
DOCUMENTS = HERE.parent / "packages/fluffy_markdown/test"
FULL_ROUNDS = 3
# As good as the best: closer than two runs of the same package may be.
TIE = 1.05


def output(*command, cwd=None):
    return subprocess.run(
        command, cwd=cwd, check=True, capture_output=True, text=True
    ).stdout


def hold_bench_lock():
    """Takes the lock tool/bench_lock.sh keeps; returns what holds it."""
    folder = pathlib.Path(os.environ.get("XDG_RUNTIME_DIR", "/tmp"))
    held = []
    for name in ("brownfox-bench.gate", "brownfox-bench.lock"):
        file = open(folder / name, "a")
        try:
            fcntl.flock(file, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print("Waiting for other benchmarks and tests to finish")
            fcntl.flock(file, fcntl.LOCK_EX)
        held.append(file)
    return held


def build(suite):
    """Builds the release app of [suite]; returns its executable."""
    system = {"Darwin": "macos", "Linux": "linux"}.get(platform.system())
    if system is None:
        sys.exit("Benchmarks run on macOS and Linux.")
    if not (suite / system).exists():
        # The platform folder is generated, never committed.
        output("flutter", "create", f"--platforms={system}", "--no-pub", ".", cwd=suite)
        shutil.rmtree(suite / "test", ignore_errors=True)
    if system == "macos":
        for file in (suite / "macos/Runner").glob("*.entitlements"):
            # The app reads documents and writes pictures outside its sandbox.
            text = file.read_text()
            file.write_text(re.sub(
                r"(app-sandbox</key>\s*)<true/>", r"\1<false/>", text))
    subprocess.run(["flutter", "build", system, "--release"], cwd=suite, check=True)
    name = re.search(r"^name: (\S+)", (suite / "pubspec.yaml").read_text(), re.M)[1]
    if system == "macos":
        return suite / f"build/macos/Build/Products/Release/{name}.app/Contents/MacOS/{name}"
    return next((suite / "build/linux").glob(f"*/release/bundle/{name}"))


def measure(app, contestant, part, pictures):
    """Runs one part for one contestant; returns the messages it wrote."""
    environment = os.environ | {
        "BENCH_CONTESTANT": contestant,
        "BENCH_PART": part,
        "BENCH_DOCUMENTS": str(DOCUMENTS),
        "BENCH_PICTURES": str(pictures),
    }
    command = [str(app)]
    if platform.system() == "Linux":
        command.insert(0, str(HERE.parent / "tool/mem_cap.sh"))
    run = subprocess.run(
        command, env=environment, capture_output=True, text=True, timeout=600)
    messages = [json.loads(line[6:]) for line in run.stdout.splitlines()
                if line.startswith("BENCH ")]
    if not messages or not messages[-1].get("done"):
        sys.exit(f"{contestant} didn't finish {part}:\n{run.stdout}{run.stderr}")
    return messages[:-1]


def machine():
    if platform.system() == "Darwin":
        chip = output("sysctl", "-n", "machdep.cpu.brand_string").strip()
        return f"{chip}, macOS {platform.mac_ver()[0]}"
    info = pathlib.Path("/proc/cpuinfo").read_text()
    chip = re.search(r"model name\s*: (.+)", info)
    return f"{chip[1] if chip else platform.machine()}, Linux {platform.release()}"


def versions(suite):
    lock = (suite / "pubspec.lock").read_text()
    return dict(re.findall(r"^  (\w+):\n(?:    .*\n)*?    version: \"([^\"]+)\"", lock, re.M))


def run(suite, config, rounds, parts):
    ids = sorted(file.stem for file in (suite / "lib/contestants").glob("*.dart")
                 if file.stem != "contestants")
    ids.sort(key=lambda contestant: contestant != "fluffy")
    pictures = suite / "build/pictures"
    app = build(suite)
    shutil.rmtree(pictures, ignore_errors=True)
    pictures.mkdir(parents=True)
    lock = hold_bench_lock()
    known = versions(suite)
    contestants = {}
    values = {}
    # A quick look takes one round of everything; a full run may give a part
    # more rounds than the others.
    wanted = {part: 1 if part in config.get("once", []) else
              config.get("rounds", {}).get(part, rounds) if rounds >= FULL_ROUNDS else rounds
              for part in parts}
    for turn in range(max(wanted.values())):
        # Another contestant goes first each round, so none always runs on a
        # cooler or a warmer machine.
        order = ids[turn % len(ids):] + ids[:turn % len(ids)]
        for part in parts:
            if turn >= wanted[part]:
                continue
            for contestant in order:
                print(f"Round {turn + 1}/{wanted[part]}: {part}, {contestant}", flush=True)
                for message in measure(app, contestant, part, pictures):
                    if "label" in message:
                        message["packages"] = {
                            name: known[name] for name in message["packages"]}
                        contestants[contestant] = message
                        continue
                    rows = values.setdefault(message["table"], {})
                    rows.setdefault(message["row"], {}).setdefault(
                        contestant, []).append(message["value"])
    del lock
    print(f"Check that they drew the same documents: {pictures}")
    return {
        "date": datetime.date.today().isoformat(),
        "machine": machine(),
        "flutter": json.loads(output("flutter", "--version", "--machine"))["frameworkVersion"],
        "rounds": rounds,
        "contestants": {contestant: contestants[contestant] for contestant in ids},
        "values": values,
    }


def merge(before, now):
    """The results [before] with the rows measured [now] in their place."""
    for part in ("machine", "flutter", "contestants"):
        if before[part] != now[part]:
            sys.exit(f"The {part} changed since {before['date']}: run the whole suite.")
    for table, rows in now["values"].items():
        before["values"].setdefault(table, {}).update(rows)
    return before


def shown(value):
    if value >= 10:
        return f"{value:.0f}"
    return f"{value:.2g}" if value < 1 else f"{value:.1f}"


def page(config, results):
    contestants = results["contestants"]
    lines = [
        f"# {config['title']} benchmarks",
        "",
        f"<!-- Written by benchmarks/run.py from results/{results['date']}.json. -->",
        "",
        f"Run on {results['date']}: {results['machine']}, Flutter {results['flutter']}, "
        f"release build. Each number is the middle one of {results['rounds']} rounds. "
        "Bold is the best, and anything within 5% of it.",
        "",
        "| | Versions | |",
        "|---|---|---|",
    ]
    for contestant in contestants.values():
        used = ", ".join(f"{name} {version}" for name, version in contestant["packages"].items())
        lines.append(f"| **{contestant['label']}** | {used} | {contestant['note']} |")
    for table in config["tables"]:
        if table["id"] not in results["values"]:
            continue
        lines += [
            "", f"## {table['title']}", "", table["about"], "",
            "| | " + " | ".join(c["label"] for c in contestants.values()) + " |",
            "|---|" + "---:|" * len(contestants),
        ]
        for row, by_contestant in results["values"][table["id"]].items():
            middle = {c: statistics.median(by_contestant[c])
                      for c in contestants if c in by_contestant}
            cells = []
            for contestant in contestants:
                value = middle.get(contestant)
                if value is None:
                    cells.append("–")
                    continue
                if table.get("score"):
                    best = value == max(middle.values())
                    text = f"{value:.0f} / {table['totals'][row]}"
                else:
                    best = value <= min(middle.values()) * TIE
                    text = shown(value)
                cells.append(f"**{text}**" if best else text)
            lines.append(f"| {row} | " + " | ".join(cells) + " |")
        if "note" in table:
            lines += ["", table["note"]]
    lines += ["", "[How this is measured, and how to ask for another package](../README.md)", ""]
    return "\n".join(lines)


def main():
    suites = sorted(file.parent.name for file in HERE.glob("*/suite.json"))
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("suite", choices=suites)
    parser.add_argument("--rounds", type=int, default=FULL_ROUNDS)
    parser.add_argument("--parts", nargs="+", metavar="PART", help="only these parts of the suite")
    parser.add_argument("--page", action="store_true", help="only write the page again")
    options = parser.parse_args()
    suite = HERE / options.suite
    config = json.loads((suite / "suite.json").read_text())
    folder = suite / "results"

    saved = sorted(folder.glob("*.json"))
    if (options.page or options.parts) and not saved:
        sys.exit(f"No results in {folder} yet.")
    for part in options.parts or []:
        if part not in config["parts"]:
            sys.exit(f"No part {part}: {', '.join(config['parts'])}")

    if options.page:
        results = json.loads(saved[-1].read_text())
    else:
        results = run(suite, config, options.rounds, options.parts or config["parts"])
        if options.rounds < FULL_ROUNDS:
            print(page(config, results))
            return
        if options.parts:
            results = merge(json.loads(saved[-1].read_text()), results)
        folder.mkdir(exist_ok=True)
        (folder / f"{results['date']}.json").write_text(json.dumps(results, indent=2) + "\n")
    (suite / "RESULTS.md").write_text(page(config, results))
    print(f"Wrote {suite / 'RESULTS.md'}")


if __name__ == "__main__":
    main()
