#!/usr/bin/env python3
"""Writes lib/src/text/bidi/bidi_class_data.dart from the Unicode Character
Database: the bidirectional class of every character that is not L, as
ICU reads it, unassigned code points taking the class their block
defaults to.

  tool/unicode_bidi.py UCD_DIR
UCD_DIR holds extracted/DerivedBidiClass.txt, or DerivedBidiClass.txt, of
one Unicode version.
"""
import os
import sys

CLASSES = ('L R AL EN ES ET AN CS NSM BN B S WS ON LRE LRO RLE RLO PDF LRI '
           'RLI FSI PDI').split()


def main(ucd):
    path = os.path.join(ucd, 'extracted', 'DerivedBidiClass.txt')
    if not os.path.exists(path):
        path = os.path.join(ucd, 'DerivedBidiClass.txt')
    classes = {}
    version = ''
    for line in open(path, encoding='utf-8'):
        if line.startswith('# DerivedBidiClass-'):
            version = line[len('# DerivedBidiClass-'):].split('.txt')[0]
        line = line.split('#')[0].strip()
        if not line:
            continue
        span, name = (part.strip() for part in line.split(';'))
        if '..' in span:
            low, high = (int(part, 16) for part in span.split('..'))
        else:
            low = high = int(span, 16)
        for code in range(low, high + 1):
            classes[code] = CLASSES.index(name)
    ranges = []
    for code in range(0x110000):
        value = classes.get(code, 0)
        if value == 0:
            continue
        if ranges and ranges[-1][1] == code - 1 and ranges[-1][2] == value:
            ranges[-1][1] = code
            continue
        ranges.append([code, code, value])
    out = os.path.join(os.path.dirname(__file__), '..', 'lib', 'src', 'text',
                       'bidi', 'bidi_class_data.dart')
    with open(out, 'w', encoding='utf-8') as dart:
        dart.write('// Written by tool/unicode_bidi.py from the Unicode '
                   'Character\n// Database %s; do not edit.\n\n' % version)
        dart.write('/// The characters whose bidirectional class is not L, '
                   'three numbers\n/// each: the first and last code point '
                   'and the class, numbered as\n/// [BidiClass] numbers '
                   'them.\nconst List<int> bidiClassRanges = [\n')
        for low, high, value in ranges:
            dart.write('  %d, %d, %d,\n' % (low, high, value))
        dart.write('];\n')


if __name__ == '__main__':
    main(sys.argv[1])
