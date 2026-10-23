"""Puts chrome.png and fluffy.png side by side with a difference strip and
prints how many pixels differ."""
import sys
from PIL import Image, ImageChops

dir_ = sys.argv[1]
chrome = Image.open(f"{dir_}/chrome.png").convert("RGB")
fluffy = Image.open(f"{dir_}/fluffy.png").convert("RGB")
width = min(chrome.width, fluffy.width)
height = min(chrome.height, fluffy.height)
a = chrome.crop((0, 0, width, height))
b = fluffy.crop((0, 0, width, height))
diff = ImageChops.difference(a, b).convert("L").point(lambda v: 255 if v > 48 else 0)
changed = sum(1 for v in diff.tobytes() if v)
total = width * height
print(f"DIFF {changed}/{total} pixels ({100 * changed / total:.1f}%) "
      f"chrome={chrome.size} fluffy={fluffy.size}")
heat = Image.merge("RGB", (diff, diff.point(lambda v: 0), diff.point(lambda v: 0)))
sheet = Image.new("RGB", (width * 3 + 20, height), (128, 128, 128))
sheet.paste(a, (0, 0))
sheet.paste(b, (width + 10, 0))
sheet.paste(heat, (width * 2 + 20, 0))
sheet.save(f"{dir_}/side.png")
