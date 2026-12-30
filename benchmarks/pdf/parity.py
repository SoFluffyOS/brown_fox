#!/usr/bin/env python3
"""Compares how the PDF engines draw pages with how Chrome does.

  benchmarks/pdf/parity.py              downloads, draws, writes the parity part of RESULTS.md
  benchmarks/pdf/parity.py --keep       only counts again what is drawn already
  benchmarks/pdf/parity.py --worst 20   also lists the pages of ours that differ most

There is no official test for how a PDF has to look. So this draws the first
page of about 1,450 public test files with PDFium, the engine of Chrome, and
with both engines, and counts the pages that differ.

It runs on a Mac, not on the phone: the drawing code is the same there. It
needs Flutter, Rust, and the Python packages numpy, pillow and pypdfium2, and
downloads about 400 MB. A run takes about five minutes.
"""
import argparse
import collections
import datetime
import hashlib
import json
import logging
import multiprocessing
import os
import pathlib
import re
import shutil
import subprocess
import sys
import threading

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import documents  # noqa: E402

BUILD = HERE / "build/parity"
RESULTS = HERE / "results/parity"
PACKAGE = HERE.parent.parent / "packages/fluffy_pdf"
# The fonts of the system, which files without their own ask for. Tests of
# Flutter don't find them by themselves. The last three are for Asian text.
SYSTEM = "/System/Library/Fonts"
FONTS = {
    **{family: [f"{SYSTEM}/Supplemental/{family}{style}.ttf"
                for style in ("", " Bold", " Italic", " Bold Italic")]
       for family in ("Arial", "Times New Roman", "Courier New")},
    **{family: [f"{SYSTEM}/ヒラギノ明朝 ProN.ttc"]
       for family in ("serif", "monospace", "sans-serif")},
}
WIDTH = 1600
# Pages are compared at this width, where other smoothing of edges is gone.
SMALL = 400
ENGINES = {"fluffy_pdf": "fluffy_pdf", "rust": "flutter_pdfview, Rust engine"}

SETS = {
    "pdf.js": {
        "about": "The test files of pdf.js, Firefox's viewer. "
                 "We fixed our bugs with them, and the Rust engine's library tests with files of theirs too.",
        "sources": {
            "pdfjs": ("https://github.com/mozilla/pdf.js.git",
                      "bfede9ba0d865d3cabd4e5778938c4864e224865", "test/pdfs"),
        },
    },
    "others": {
        "about": "Files of six other projects: Poppler, pdfminer.six, pdfplumber, pypdf, and two of the PDF "
                 "Association. When we first drew them, at half the size, 15 of our pages differed and 10 of the "
                 "Rust engine's; we have fixed bugs with them since.",
        "sources": {
            "differences": ("https://github.com/pdf-association/pdf-differences.git",
                            "907fe96e52b73e491489eee545c47b119bf9989b", "."),
            "miner": ("https://github.com/pdfminer/pdfminer.six.git",
                      "0bd92531dde2a51931503ddfacf26d8c529c0b63", "."),
            "pdf20": ("https://github.com/pdf-association/pdf20examples.git",
                      "c20f2c17bfcc4baab7cfe62e70fae64caf14d5fa", "."),
            "plumber": ("https://github.com/jsvine/pdfplumber.git",
                        "af4c1b149d736e876197c345a6b0378d17b3d189", "."),
            "poppler": ("https://gitlab.freedesktop.org/poppler/test.git",
                        "c2f210564295974b40778af469614b4be43bef7b", "."),
            "sample": ("https://github.com/py-pdf/sample-files.git",
                       "ef81aaf7595f8662f063375a9cd5cb6671ffb295", "."),
        },
    },
}


def fetch(folder, repository, commit):
    if (folder / ".git").exists():
        return
    folder.mkdir(parents=True)
    for command in (
        ["init", "--quiet"],
        ["fetch", "--quiet", "--depth", "1", repository, commit],
        ["checkout", "--quiet", "FETCH_HEAD"],
    ):
        subprocess.run(["git", *command], cwd=folder, check=True)


def collect():
    """Puts every file once into a folder; returns the names in each set."""
    files = BUILD / "files"
    shutil.rmtree(files, ignore_errors=True)
    files.mkdir(parents=True)
    names = {}
    seen = set()
    for key, about in SETS.items():
        names[key] = []
        for source, (repository, commit, inside) in about["sources"].items():
            folder = BUILD / "sources" / source
            print(f"Fetching {source}", flush=True)
            fetch(folder, repository, commit)
            for file in sorted((folder / inside).rglob("*")):
                if file.suffix.lower() != ".pdf" or file.is_symlink() or not file.is_file():
                    continue
                content = file.read_bytes()
                digest = hashlib.sha1(content).hexdigest()
                if digest in seen:
                    continue
                seen.add(digest)
                name = re.sub(r"[^\w.-]", "_", f"{source}_{file.stem}")
                if (files / f"{name}.pdf").exists():
                    name += f"_{digest[:6]}"
                (files / f"{name}.pdf").write_bytes(content)
                names[key].append(name)
    return names


class Drawing:
    """Has several processes draw files, and starts them again after a file
    that crashes or never ends."""

    def __init__(self, engine, names, processes):
        self.engine = engine
        self.names = names
        self.processes = processes
        self.out = BUILD / engine
        self.said = {}
        shutil.rmtree(self.out, ignore_errors=True)
        self.out.mkdir(parents=True)

    def run(self):
        print(f"Drawing with {self.engine}", flush=True)
        threads = [threading.Thread(target=self._work, args=(number,))
                   for number in range(self.processes)]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join()

    def finish(self):
        """Gives files that took too long another chance, with the machine to
        themselves."""
        self.names = [name for name in self.names if self.said[name] == "STOPPED"]
        self.processes = 1
        self._work(0)
        (self.out / "said.json").write_text(json.dumps(self.said))

    def _work(self, number):
        waiting = self.names[number::self.processes]
        files = self.out / f"{number}.list"
        log = self.out / f"{number}.log"
        while waiting:
            files.write_text("\n".join(str(BUILD / "files" / f"{name}.pdf") for name in waiting))
            log.write_text("")
            self._draw(files, log)
            begun = 0
            for line in log.read_text().splitlines():
                word, _, rest = line.partition(" ")
                name = rest.split(" ")[0]
                if word == "START":
                    begun += 1
                    self.said[name] = "STOPPED"
                elif word in ("OK", "FAIL"):
                    self.said[name] = word
            if begun == 0:
                sys.exit(f"{self.engine} doesn't start; see {log}")
            waiting = waiting[begun:]

    def _draw(self, files, log):
        if self.engine == "fluffy_pdf":
            # Ends by itself when a file takes too long.
            subprocess.run(
                ["flutter", "test", "--no-pub", "--enable-impeller", "tool/corpus_test.dart"],
                cwd=PACKAGE, capture_output=True, env={
                    **os.environ, "LIST": str(files), "OUT": str(self.out), "LOG": str(log),
                    "WIDTH": str(WIDTH), "FONTS": json.dumps(FONTS)})
            return
        process = subprocess.Popen(
            [str(BUILD / "engine/target/release/examples/draw_pages"),
             str(files), str(self.out), str(log), str(WIDTH)],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        size = -1
        while True:
            try:
                process.wait(12)
                return
            except subprocess.TimeoutExpired:
                if log.stat().st_size == size:
                    process.kill()
                    process.wait()
                    return
                size = log.stat().st_size


def build_rust():
    """Builds the Rust engine as its repository has it, with a small program
    that draws files."""
    source = documents.fetch(HERE / "build/flutter_pdfview") / "packages/flutter_pdfview_rust/rust"
    folder = BUILD / "engine"
    shutil.copytree(source, folder, dirs_exist_ok=True)
    (folder / "examples").mkdir(exist_ok=True)
    shutil.copyfile(HERE / "parity/draw_pages.rs", folder / "examples/draw_pages.rs")
    # The engine uses this one already. It is only needed for the drawings.
    with open(folder / "Cargo.toml", "a") as settings:
        settings.write('\n[dev-dependencies]\npng = "0.18"\n')
    print("Building the Rust engine", flush=True)
    subprocess.run(["cargo", "build", "--quiet", "--release", "--example", "draw_pages"],
                   cwd=folder, check=True)


def draw_reference(name):
    """Draws a page at the same scale as the engines do. PDFium's usual way
    stretches it to whole pixels, which moves the lines of small text."""
    import ctypes

    import pypdfium2
    import pypdfium2.raw as raw

    # It warns about forms that only Adobe's viewer shows.
    logging.getLogger("pypdfium2").setLevel(logging.ERROR)
    try:
        document = pypdfium2.PdfDocument(BUILD / "files" / f"{name}.pdf")
        if document.get_formtype():
            document.init_forms()
        page = document[0]
        scale = WIDTH / page.get_width()
        height = max(1, round(page.get_height() * scale))
        image = pypdfium2.PdfBitmap.new_native(WIDTH, height, raw.FPDFBitmap_BGRx)
        image.fill_rect((255, 255, 255, 255), 0, 0, WIDTH, height)
        raw.FPDF_RenderPageBitmapWithMatrix(
            image, page, ctypes.byref(raw.FS_MATRIX(scale, 0, 0, scale, 0, 0)),
            ctypes.byref(raw.FS_RECTF(0, 0, WIDTH, height)), raw.FPDF_ANNOT)
        if page.formenv:
            raw.FPDF_FFLDraw(page.formenv, image, page, 0, 0, WIDTH, height, 0, raw.FPDF_ANNOT)
        image.to_pil().convert("RGB").save(BUILD / "pdfium" / f"{name}.png")
    except Exception:  # Whatever is wrong with the file, there is no reference.
        return


def draw_references(names):
    print("Drawing with PDFium", flush=True)
    shutil.rmtree(BUILD / "pdfium", ignore_errors=True)
    (BUILD / "pdfium").mkdir(parents=True)
    with multiprocessing.Pool(3, maxtasksperchild=40) as pool:
        waiting = [pool.apply_async(draw_reference, (name,)) for name in names]
        for result in waiting:
            try:
                result.get(timeout=25)
            except multiprocessing.TimeoutError:
                continue
        pool.terminate()


def load(engine, name):
    from PIL import Image

    Image.MAX_IMAGE_PIXELS = None
    return Image.open(BUILD / engine / f"{name}.png").convert("RGB")


def compare(name):
    """For each engine: the percentage of the page that is clearly another
    color, the mean difference, and whether a page with content is blank."""
    import numpy as np
    from PIL import Image, ImageChops

    try:
        wanted = load("pdfium", name)
    except OSError:
        return name, None

    def shrunk(image):
        # Sizes may differ by the last row, which must not move the others.
        page = Image.new("RGB", (WIDTH, wanted.height + wanted.height % 2), "white")
        page.paste(image)
        return page.reduce(WIDTH // SMALL)

    small = shrunk(wanted)
    found = {}
    for engine in ENGINES:
        try:
            image = load(engine, name)
        except OSError:
            continue
        difference = np.asarray(ImageChops.difference(shrunk(image), small)).max(axis=2)
        is_blank = image.convert("L").getextrema()[0] > 250 and wanted.convert("L").getextrema()[0] < 200
        found[engine] = (float((difference > 48).mean() * 100), float(difference.mean()), is_blank)
    return name, found


def count(names):
    """What the page shows, for each set, and the pages of ours that differ."""
    said = {engine: json.loads((BUILD / engine / "said.json").read_text()) for engine in ENGINES}
    sets = {}
    ours = []
    with multiprocessing.Pool(8) as pool:
        for key, members in names.items():
            pages = 0
            engines = {engine: collections.Counter(differ=0, missing=0, blank=0, closer=0)
                       for engine in ENGINES}
            for name, found in pool.imap_unordered(compare, members, 8):
                if found is None:
                    continue
                pages += 1
                found = {engine: values for engine, values in found.items()
                         if said[engine].get(name) == "OK"}
                for engine, tally in engines.items():
                    if engine not in found:
                        tally["missing"] += 1
                        continue
                    differing, _, is_blank = found[engine]
                    tally["differ"] += differing > 5
                    tally["blank"] += is_blank
                if len(found) == 2:
                    gap = found["rust"][1] - found["fluffy_pdf"][1]
                    engines["fluffy_pdf"]["closer"] += gap > 0.2
                    engines["rust"]["closer"] += gap < -0.2
                ours.append((found.get("fluffy_pdf", (100.0,))[0], name))
            sets[key] = {"files": len(members), "pages": pages,
                         "engines": {engine: dict(tally) for engine, tally in engines.items()}}
    return sets, sorted(ours, reverse=True)


ROWS = {
    "differ": "Pages that clearly differ",
    "missing": "Pages not drawn at all",
    "blank": "Pages wrongly blank",
    "closer": "Pages closer to PDFium than the other engine's",
}


def section():
    """The parity part of RESULTS.md, from the last results."""
    saved = sorted(RESULTS.glob("*.json"))
    if not saved:
        return ""
    results = json.loads(saved[-1].read_text())
    lines = [
        "## Parity",
        "",
        f"Run on {results['date']}, on a Mac. How many pages look different from what PDFium "
        f"{results['pdfium']}, the engine of Chrome, draws. PDF has no official test for how a page "
        "has to look, and PDFium has bugs too, so this shows how alike the engines are, not which is "
        "right. Only the first page of each file is drawn, 1600 pixels wide. A page differs clearly if more than 5% of "
        "it has another color. The Rust engine is built from the commit in `documents.py`. Less is "
        "better, except in the last row.",
        "",
        "We don't aim for zero. We looked at every page of ours that still differs, and as far as we "
        "can tell each has one of these reasons: PDFium leaves something out or draws it against the "
        "specification, it rounds the size of patterns to whole pixels, or the file has no font of "
        "its own and the two pick different ones.",
    ]
    for key, counts in results["sets"].items():
        lines += [
            "",
            f"**{key}: {counts['pages']} pages.** {SETS[key]['about']}",
            "",
            "| | " + " | ".join(ENGINES.values()) + " |",
            "|---|" + "---:|" * len(ENGINES),
        ]
        for row, label in ROWS.items():
            values = [counts["engines"][engine][row] for engine in ENGINES]
            best = max(values) if row == "closer" else min(values)
            shown = [f"**{value}**" if value == best else str(value) for value in values]
            lines.append(f"| {label} | " + " | ".join(shown) + " |")
    return "\n".join(lines) + "\n\n"


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--keep", action="store_true", help="count again what is drawn already")
    parser.add_argument("--worst", type=int, default=0, metavar="PAGES")
    options = parser.parse_args()
    listed = BUILD / "names.json"
    if options.keep:
        names = json.loads(listed.read_text())
    else:
        names = collect()
        listed.write_text(json.dumps(names))
        everything = [name for members in names.values() for name in members]
        build_rust()
        # At the same time: they use a few cores each.
        drawings = [Drawing("fluffy_pdf", everything, 5), Drawing("rust", everything, 3)]
        threads = [threading.Thread(target=drawing.run) for drawing in drawings]
        for thread in threads:
            thread.start()
        draw_references(everything)
        for thread in threads:
            thread.join()
        for drawing in drawings:
            drawing.finish()
    import pypdfium2

    sets, ours = count(names)
    results = {
        "date": datetime.date.today().isoformat(),
        "pdfium": str(pypdfium2.PDFIUM_INFO).split("@")[0],
        "sets": sets,
    }
    RESULTS.mkdir(parents=True, exist_ok=True)
    (RESULTS / f"{results['date']}.json").write_text(json.dumps(results, indent=2) + "\n")
    print(section())
    for differing, name in ours[:options.worst]:
        print(f"{differing:5.1f}% {name}")
    subprocess.run([sys.executable, str(HERE / "run.py"), "--page"], check=True)


if __name__ == "__main__":
    main()
