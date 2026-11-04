#!/usr/bin/env python3 -I
"""Compares the element boxes of a page in Chrome and in the engine.

    geometry_compare.py NAME CHROME_JSON ENGINE_JSON VIEW_HEIGHT SHOW

Both files are tool/geometry/collect.js answers. An element of Chrome's
counts as off when the engine has no element of its key or any edge of its
border box lies more than a pixel from Chrome's; sized off when its width or
height does. Prints a GEOMETRY line per page (every element, and those whose
Chrome box starts inside the first view of VIEW_HEIGHT), then the first SHOW
elements whose size is off and the first SHOW only moved, in document order,
which is where a cause usually shows first.
"""
import json
import sys

name, chrome_path, engine_path, view, show = sys.argv[1:6]
view = float(view)
show = int(show)
chrome = json.load(open(chrome_path, encoding='utf-8'))
engine = json.load(open(engine_path, encoding='utf-8'))
engine_boxes = {}
for key, *box in engine['elements']:
    engine_boxes.setdefault(key, box)

total = off = sized = missing = 0
view_total = view_off = view_sized = 0
first_sized = []
first_moved = []
seen = set()
for key, *box in chrome['elements']:
    if key in seen:
        continue
    seen.add(key)
    in_view = box[1] < view
    total += 1
    view_total += in_view
    theirs = engine_boxes.get(key)
    if theirs is None:
        missing += 1
        off += 1
        view_off += in_view
        if len(first_sized) < show:
            first_sized.append((key, box, None))
        continue
    is_sized = abs(box[2] - theirs[2]) > 1 or abs(box[3] - theirs[3]) > 1
    is_off = is_sized or abs(box[0] - theirs[0]) > 1 or abs(box[1] - theirs[1]) > 1
    off += is_off
    sized += is_sized
    view_off += is_off and in_view
    view_sized += is_sized and in_view
    if is_sized and len(first_sized) < show:
        first_sized.append((key, box, theirs))
    elif is_off and not is_sized and len(first_moved) < show:
        first_moved.append((key, box, theirs))


def percent(part, whole):
    return 100 * part / whole if whole else 0.0


print(f'GEOMETRY {name} elements={total} off={percent(off, total):.1f}% '
      f'sized={percent(sized, total):.1f}% missing={missing} '
      f'view={view_total} view_off={percent(view_off, view_total):.1f}% '
      f'view_sized={percent(view_sized, view_total):.1f}% '
      f'height={chrome["height"]}/{engine["height"]}')


def label(box):
    if box is None:
        return 'none'
    return f'{box[0]:g},{box[1]:g} {box[2]:g}x{box[3]:g}'


for key, box, theirs in first_sized:
    print(f'  SIZED {key}\n    chrome {label(box)}  engine {label(theirs)}')
for key, box, theirs in first_moved:
    print(f'  MOVED {key}\n    chrome {label(box)}  engine {label(theirs)}')
