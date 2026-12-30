#!/usr/bin/env python3
"""Writes lib/src/graphics/cmyk_data.dart: what colors printed inks have.

    python3 tool/make_cmyk_data.py

Needs numpy and pypdfium2. It has PDFium draw a page with every mix of nine
strengths of each ink, and notes the colors.
"""
import base64
import itertools
import textwrap
from pathlib import Path

import numpy as np
import pypdfium2 as pdfium

STEPS = [0, 32, 64, 96, 128, 160, 192, 224, 255]
SIDE = 81
OUT = Path(__file__).resolve().parents[1] / 'lib/src/graphics/cmyk_data.dart'


def pdf(content):
    size = SIDE * 4
    bodies = [
        b'<< /Type /Catalog /Pages 2 0 R >>',
        b'<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
        b'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %d %d] '
        b'/Contents 4 0 R /Resources << >> >>' % (size, size),
        b'<< /Length %d >>\nstream\n' % len(content) + content + b'\nendstream',
    ]
    out = b'%PDF-1.4\n'
    offsets = []
    for number, body in enumerate(bodies, 1):
        offsets.append(len(out))
        out += b'%d 0 obj\n' % number + body + b'\nendobj\n'
    table = len(out)
    out += b'xref\n0 5\n0000000000 65535 f \n'
    out += b''.join(b'%010d 00000 n \n' % offset for offset in offsets)
    return out + (b'trailer << /Size 5 /Root 1 0 R >>\n'
                  b'startxref\n%d\n%%%%EOF' % table)


squares = []
for number, inks in enumerate(itertools.product(STEPS, repeat=4)):
    color = ' '.join(f'{ink / 255:.5f}' for ink in inks)
    row, column = divmod(number, SIDE)
    squares.append(f'{color} k {column * 4} {(SIDE - 1 - row) * 4} 4 4 re f')
page = pdfium.PdfDocument(pdf('\n'.join(squares).encode()))[0]
colors = np.asarray(page.render(scale=1).to_pil().convert('RGB'))[2::4, 2::4]
assert colors.shape == (SIDE, SIDE, 3)

text = base64.b64encode(colors.tobytes()).decode()
lines = '\n'.join(f"    '{line}'" for line in textwrap.wrap(text, 74))
OUT.write_text(f"""// Written by tool/make_cmyk_data.py.

/// Red, green and blue for each mix of nine strengths of cyan, magenta, yellow
/// and black, from none to all. Black changes first.
const String cmykColors =
{lines};
""")
