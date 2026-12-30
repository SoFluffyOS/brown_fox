"""Makes the documents of the PDF benchmark.

They come from flutter_pdfview's own repository, so that we don't pick files
that suit us: its example guide, and pages its benchmark scripts make. Those
scripts need macOS's fonts, ffmpeg, and the Python packages fonttools and
pillow.
"""
import pathlib
import subprocess
import sys

REPOSITORY = "https://github.com/endigo/flutter_pdfview.git"
COMMIT = "7a7b1769c8d8031d7281b9b40548e4cbaae2d1a8"
GUIDE = "packages/flutter_pdfview/example/assets/demo.pdf"
NAMES = {
    "guide": "Guide, 36 pages",
    "text": "Text, 1000 pages",
    "vector": "Detailed drawings",
    "scan": "Scan, 300 dpi",
}


def fetch(folder):
    """The repository at [COMMIT], in [folder]."""
    if not (folder / ".git").exists():
        folder.mkdir(parents=True)
        for command in (
            ["init", "--quiet"],
            ["fetch", "--quiet", "--depth", "1", REPOSITORY, COMMIT],
            ["checkout", "--quiet", "FETCH_HEAD"],
        ):
            subprocess.run(["git", *command], cwd=folder, check=True)
    return folder


def make(source, out):
    """Writes the documents to [out]; keeps those already there."""
    out.mkdir(parents=True, exist_ok=True)
    if all((out / f"{name}.pdf").exists() for name in NAMES):
        return
    (out / "guide.pdf").write_bytes((source / GUIDE).read_bytes())
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(source / "scripts/bench"))
    import make_pages
    import make_scans

    text = make_scans.Document()
    fonts = (b"/F%d %s" % (number, make_pages.embed(text, font))
             for number, font in enumerate(make_pages.FONTS))
    text.font += b" " + b" ".join(fonts)
    for seed in range(1000):
        text.page(make_pages.prose(seed), {})
    text.write(out / "text.pdf")

    vector = make_scans.Document()
    for seed in range(6):
        vector.page(make_pages.drawing(seed), {})
    vector.write(out / "vector.pdf")

    scan = make_scans.Document()
    for seed in range(1, 7):
        photo = make_scans.jpeg(
            make_scans.sheet(seed)[0], make_scans.WIDTH, make_scans.HEIGHT)
        scan.page(make_scans.DRAW, {b"Scan": make_scans.raster(photo)})
    scan.write(out / "scan.pdf")


if __name__ == "__main__":
    build = pathlib.Path(__file__).resolve().parent / "build"
    make(fetch(build / "flutter_pdfview"), build / "documents")
