#!/usr/bin/env python3
"""Runs the PDF benchmark on an Android phone and writes its results page.

  benchmarks/pdf/run.py                     builds, runs three rounds, writes RESULTS.md
  benchmarks/pdf/run.py --rounds 1          a quick look, which is not written
  benchmarks/pdf/run.py --only fluffy_pdf flutter_pdfview_rust
  benchmarks/pdf/run.py --parts time        one of time, memory and size
  benchmarks/pdf/run.py --page              writes RESULTS.md again from the last results

Connect one arm64 phone with USB debugging, charge it, let it cool, and keep
your hands off it. Each viewer gets an app of its own, which is removed at
the end.
"""
import argparse
import datetime
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import time

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import run as suites  # noqa: E402

import documents  # noqa: E402
import parity  # noqa: E402

BUILD = HERE / "build"
FULL_ROUNDS = 3
OPENS = 4
PARTS = ("size", "time", "memory")


def package(contestant):
    return f"dev.fluffy.bench.{contestant}.pdf_bench"


def adb(*command):
    run = subprocess.run(["adb", *command], capture_output=True, text=True)
    if run.returncode != 0:
        sys.exit(f"adb {' '.join(command)}:\n{run.stdout}{run.stderr}")
    return run.stdout


def choose_phone():
    """Keeps to one device, also if another one is connected later."""
    if "ANDROID_SERIAL" in os.environ:
        return
    lines = [line.split() for line in adb("devices").splitlines()[1:]]
    phones = [line[0] for line in lines
              if line[1:] == ["device"] and not line[0].startswith("emulator-")]
    if len(phones) != 1:
        sys.exit(f"Connect one phone, or name one in ANDROID_SERIAL. Found: {phones}")
    os.environ["ANDROID_SERIAL"] = phones[0]


def build(contestant, config):
    """Makes the app of one contestant; returns its APK and its versions."""
    folder = BUILD / "apps" / contestant
    if not (folder / "android").exists():
        folder.mkdir(parents=True, exist_ok=True)
        suites.output(
            "flutter", "create", "--platforms=android", "--no-pub", "--project-name=pdf_bench",
            f"--org=dev.fluffy.bench.{contestant}", ".", cwd=folder)
        shutil.rmtree(folder / "test", ignore_errors=True)
    shutil.rmtree(folder / "lib", ignore_errors=True)
    shutil.copytree(HERE / "lib", folder / "lib")
    shutil.rmtree(folder / "assets", ignore_errors=True)
    shutil.copytree(BUILD / "documents", folder / "assets")

    # Only its own packages, or it would carry the code of the others.
    file = "empty" if contestant == "empty" else contestant
    keep = {"chosen", file}
    if contestant == "flutter_pdfview_rust":
        keep.add("flutter_pdfview")
    for other in (folder / "lib/contestants").glob("*.dart"):
        if other.stem not in keep:
            other.unlink()
    (folder / "lib/contestants/chosen.dart").write_text(
        f"import 'package:pdf_bench/contestants/{file}.dart';\n"
        "import 'package:pdf_bench/pdf_contestant.dart';\n\n"
        f"const PdfContestant chosen = {config['class']}();\n")
    pubspec = (HERE / "pubspec.yaml").read_text()
    found = dict(re.findall(r"^  (\w+):((?: \S+)?\n(?:    .*\n)*)", pubspec, re.M))
    pubspec = pubspec.split("dependencies:\n")[0] + "dependencies:\n" + "".join(
        f"  {name}:{found[name]}" for name in ["flutter", *config["packages"]])
    pubspec = pubspec.replace("../../packages", str(HERE.parent.parent / "packages"))
    pubspec += "flutter:\n  uses-material-design: true\n  assets:\n    - assets/\n"
    (folder / "pubspec.yaml").write_text(pubspec)
    # Release builds don't take the route from whoever starts them.
    activity = next((folder / "android/app/src/main/kotlin").rglob("MainActivity.kt"))
    activity.write_text(
        f"package {package(contestant)}\n\n"
        "import io.flutter.embedding.android.FlutterActivity\n\n"
        "class MainActivity : FlutterActivity() {\n"
        "    override fun getInitialRoute(): String? = intent.getStringExtra(\"route\")\n"
        "}\n")
    if contestant == "flutter_pdfview":
        # What its default engine, androidx.pdf, asks for.
        gradle = folder / "android/app/build.gradle.kts"
        text = gradle.read_text()
        if "compileSdkExtension" not in text:
            text = re.sub(r"(\n +)(compileSdk = .+)", r"\1\2\1compileSdkExtension = 19", text)
            gradle.write_text(re.sub(r"minSdk = .+", "minSdk = 28", text))
    # This step fails now and then without a reason.
    if subprocess.run(["flutter", "pub", "get"], cwd=folder, capture_output=True).returncode != 0:
        suites.output("flutter", "pub", "get", cwd=folder)
    subprocess.run(
        ["flutter", "build", "apk", "--release", "--target-platform", "android-arm64"],
        cwd=folder, check=True, stdout=subprocess.DEVNULL)
    apk = BUILD / f"{contestant}.apk"
    shutil.copyfile(folder / "build/app/outputs/flutter-apk/app-release.apk", apk)
    known = suites.versions(folder)
    return apk, {name: known[name] for name in config["packages"]}


def start(contestant, route):
    adb("shell", "am", "force-stop", package(contestant))
    adb("logcat", "-c")
    time.sleep(1)
    adb("shell", "am", "start", "-n", f"{package(contestant)}/.MainActivity",
        "--es", "route", route)


def messages(contestant, done, seconds=150):
    """What the app says until it is [done]."""
    log = ""
    end = time.time() + seconds
    while time.time() < end:
        time.sleep(0.5)
        log = adb("logcat", "-d", "-s", "flutter:I", "AndroidRuntime:E", "DEBUG:F")
        said = [json.loads(line.split("BENCH ", 1)[1])
                for line in log.splitlines() if "BENCH " in line]
        if {"done": done} in said:
            return said
        if "FATAL" in log or any("error" in message for message in said):
            break
    sys.exit(f"{contestant} didn't finish {done}:\n{log}")


def memory(contestant):
    report = adb("shell", "dumpsys", "meminfo", package(contestant))
    return int(re.search(r"TOTAL PSS:\s+(\d+)", report)[1]) / 1024


def picture(name):
    folder = BUILD / "pictures"
    folder.mkdir(parents=True, exist_ok=True)
    screen = subprocess.run(["adb", "exec-out", "screencap", "-p"], capture_output=True)
    (folder / f"{name}.png").write_bytes(screen.stdout)


def measure(contestants, rounds, parts, values):
    def add(table, row, contestant, value):
        values.setdefault(table, {}).setdefault(row, {}).setdefault(
            contestant, []).append(value)

    ids = list(contestants)
    timed = [name for name in ids if contestants[name]["isTimed"]]
    for turn in range(rounds):
        # The documents and the contestants both change places, so none is
        # always on a cooler or a warmer phone.
        names = list(documents.NAMES)
        if turn % 2 == 1:
            names.reverse()
        for name in names:
            row = documents.NAMES[name]
            for part, taking in (("time", timed), ("memory", ids)):
                if part not in parts:
                    continue
                shift = turn % len(taking)
                for contestant in taking[shift:] + taking[:shift]:
                    print(f"Round {turn + 1}/{rounds}: {part}, {row}, {contestant}", flush=True)
                    if part == "time":
                        start(contestant, f"/time/{name}/{OPENS}")
                        for message in messages(contestant, "time")[:-1]:
                            for table in ("open", "jump", "zoom"):
                                if message[table] is None:
                                    print(f"  no {table}: nothing but paper where it is measured")
                                    continue
                                add(table, row, contestant, message[table])
                        continue
                    start(contestant, f"/memory/{name}")
                    for moment in ("opened", "browsed"):
                        messages(contestant, moment)
                        add(moment, row, contestant, memory(contestant))
                    if turn == 0:
                        picture(f"{name}-{contestant}")
                    adb("shell", "am", "force-stop", package(contestant))


def page(config, results):
    text = suites.page(config, results).replace("benchmarks/run.py", "benchmarks/pdf/run.py")
    text = text.replace(
        f"Each number is the middle one of {results['rounds']} rounds.",
        f"Times are the middle one of {results['rounds'] * OPENS} samples, memory of "
        f"{results['rounds']}.")
    return text.replace("[How this is measured", parity.section() + "[How this is measured")


def beyond_empty(values):
    """Takes the app itself out of [values], and with it the empty page."""
    for table in ("opened", "browsed", "size"):
        for row in values.get(table, {}).values():
            empty = suites.statistics.median(row.pop("empty"))
            for contestant, numbers in row.items():
                row[contestant] = [number - empty for number in numbers]


def main():
    config = json.loads((HERE / "contestants.json").read_text())
    known = config["contestants"]
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--rounds", type=int, default=FULL_ROUNDS)
    parser.add_argument("--only", nargs="+", choices=known, metavar="CONTESTANT")
    parser.add_argument("--parts", nargs="+", choices=PARTS, default=PARTS)
    parser.add_argument("--page", action="store_true", help="only write the page again")
    options = parser.parse_args()
    folder = HERE / "results"
    if options.page:
        saved = sorted(folder.glob("*.json"))
        if not saved:
            sys.exit(f"No results in {folder} yet.")
        (HERE / "RESULTS.md").write_text(
            page(config, json.loads(saved[-1].read_text())))
        return

    choose_phone()
    wanted = [name for name in options.only or known if name != "empty"] + ["empty"]
    contestants = {name: known[name] for name in wanted}
    documents.make(documents.fetch(BUILD / "flutter_pdfview"), BUILD / "documents")
    values = {}
    shown = {}
    apks = {}
    for name, about in contestants.items():
        print(f"Building {name}", flush=True)
        apks[name], versions = build(name, about)
        shown[name] = {**about, "packages": versions}
        if "size" in options.parts:
            values.setdefault("size", {}).setdefault("arm64 APK", {})[name] = [
                apks[name].stat().st_size / 1e6]
    phone = " ".join(adb("shell", "getprop", key).strip()
                     for key in ("ro.product.manufacturer", "ro.product.model"))
    phone += f", Android {adb('shell', 'getprop', 'ro.build.version.release').strip()}"
    if set(options.parts) != {"size"}:
        lock = suites.hold_bench_lock()
        try:
            for name, apk in apks.items():
                adb("install", "-r", str(apk))
                start(name, "/prepare")
                messages(name, "prepare")
            measure(contestants, options.rounds, options.parts, values)
        finally:
            for name in apks:
                subprocess.run(["adb", "uninstall", package(name)], capture_output=True)
        del lock
        print(f"Check that they drew the same documents: {BUILD / 'pictures'}")
    beyond_empty(values)
    shown.pop("empty")
    results = {
        "date": datetime.date.today().isoformat(),
        "machine": phone,
        "flutter": json.loads(
            suites.output("flutter", "--version", "--machine"))["frameworkVersion"],
        "rounds": options.rounds,
        "contestants": shown,
        "values": values,
    }
    is_full = options.rounds >= FULL_ROUNDS and not options.only and set(options.parts) == set(PARTS)
    if not is_full:
        print(page(config, results))
        return
    folder.mkdir(exist_ok=True)
    (folder / f"{results['date']}.json").write_text(json.dumps(results, indent=2) + "\n")
    (HERE / "RESULTS.md").write_text(page(config, results))
    print(f"Wrote {HERE / 'RESULTS.md'}")


if __name__ == "__main__":
    main()
