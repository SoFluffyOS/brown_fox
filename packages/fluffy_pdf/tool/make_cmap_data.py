#!/usr/bin/env python3
"""Writes assets/cmaps: the predefined CMaps of Chinese, Japanese and Korean
fonts, one file for each character collection.

    python3 tool/make_cmap_data.py path/to/cmap-resources

The source is https://github.com/adobe-type-tools/cmap-resources. A file is a
zlib stream of numbers, seven bits to a byte, the lowest first:

    count of maps, then for each map:
      length of the name, its bytes
      1 + index of the map it changes, or 0
      1 if it is vertical
      count of code spaces, then for each: bytes, low, high
      count of ranges, then for each:
        gap after the range before, count - 1, and the first identifier as a
        zigzag difference from the one that would come next
"""
import re
import sys
import zlib
from pathlib import Path

SOURCE = Path(sys.argv[1])
OUT = Path(__file__).resolve().parents[1] / 'assets/cmaps'
MAPS = {
    'GB1': ('Adobe-GB1-6', 'UniGB-UTF16 UniGB-UCS2 GB-EUC GBpc-EUC GBK-EUC GBKp-EUC GBK2K'),
    'CNS1': ('Adobe-CNS1-7', 'UniCNS-UTF16 UniCNS-UCS2 B5pc HKscs-B5 ETen-B5 ETenms-B5 CNS-EUC'),
    'Japan1': ('Adobe-Japan1-7', 'UniJIS-UTF16 UniJIS2004-UTF16 UniJIS-UCS2 UniJIS-UCS2-HW 83pv-RKSJ 90ms-RKSJ '
               '90msp-RKSJ 90pv-RKSJ Add-RKSJ EUC Ext-RKSJ RKSJ 78-RKSJ '),
    'Korea1': ('Adobe-Korea1-2', 'UniKS-UTF16 UniKS-UCS2 KSC-EUC KSCms-UHC KSCms-UHC-HW KSCpc-EUC'),
}


def number(out, value):
    while value > 127:
        out.append(value & 127 | 128)
        value >>= 7
    out.append(value)


def parse(path):
    text = re.sub(r'%.*', '', path.read_text())
    base = re.search(r'/(\S+)\s+usecmap', text)
    spaces, ranges = [], []
    for body in re.findall(r'begincodespacerange(.*?)endcodespacerange', text, re.S):
        for low, high in re.findall(r'<(\w+)>\s*<(\w+)>', body):
            spaces.append((len(low) // 2, int(low, 16), int(high, 16)))
    for body in re.findall(r'begincidrange(.*?)endcidrange', text, re.S):
        ranges += [(int(a, 16), int(b, 16), int(c)) for a, b, c in re.findall(r'<(\w+)>\s*<(\w+)>\s*(\d+)', body)]
    for body in re.findall(r'begincidchar(.*?)endcidchar', text, re.S):
        ranges += [(int(a, 16), int(a, 16), int(c)) for a, c in re.findall(r'<(\w+)>\s*(\d+)', body)]
    wmode = re.search(r'/WMode\s+(\d)', text)
    codes = {code: cid + code - low for low, high, cid in ranges for code in range(low, high + 1)}
    return base and base[1], int(wmode[1]) if wmode else 0, spaces, codes


def joined(codes):
    ranges = []
    for code, cid in sorted(codes.items()):
        if ranges and ranges[-1][1] + 1 == code and ranges[-1][2] + code - ranges[-1][0] == cid:
            ranges[-1][1] = code
        else:
            ranges.append([code, code, cid])
    return ranges


def difference(codes, base):
    """What has to be added to [base]; the identifier 0 takes a code away."""
    changed = {code: cid for code, cid in codes.items() if base.get(code) != cid}
    return changed | {code: 0 for code in base if code not in codes}


OUT.mkdir(parents=True, exist_ok=True)
for name, (folder, families) in MAPS.items():
    found, order = {}, []

    def load(cmap):
        if cmap in found or not (SOURCE / folder / 'CMap' / cmap).exists():
            return
        data = parse(SOURCE / folder / 'CMap' / cmap)
        if data[0]:
            load(data[0])
        base, vertical, spaces, codes = data
        if base:
            codes = found[base][2] | codes
            spaces = spaces or found[base][1]
        found[cmap] = vertical, spaces, codes
        order.append(cmap)

    for family in families.split():
        load(family + '-H')
        load(family + '-V')
    if name == 'Japan1':
        load('H')
        load('V')
    out = bytearray()
    number(out, len(order))
    total = 0
    for i, cmap in enumerate(order):
        vertical, spaces, codes = found[cmap]
        # Most maps are close to one before.
        options = [(0, joined(codes))]
        options += [(n + 1, joined(difference(codes, found[other][2]))) for n, other in enumerate(order[:i])]
        base, ranges = min(options, key=lambda option: len(option[1]))
        total += len(ranges)
        number(out, len(cmap))
        out += cmap.encode()
        number(out, base)
        number(out, vertical)
        number(out, len(spaces))
        for space in spaces:
            for value in space:
                number(out, value)
        number(out, len(ranges))
        at = cid = 0
        for low, high, first in ranges:
            number(out, low - at)
            number(out, high - low)
            step = first - cid
            number(out, step * 2 if step >= 0 else -step * 2 - 1)
            at, cid = high + 1, first + high - low + 1
    packer = zlib.compressobj(9, zlib.DEFLATED, 15, 9)
    data = packer.compress(bytes(out)) + packer.flush()
    (OUT / f'{name}.bin').write_bytes(data)
    print(name, len(order), 'maps', total, 'ranges', len(data), 'bytes')
