#!/usr/bin/env python3
"""Writes lib/src/text/script_runs/unicode_script_data.dart from the Unicode
Character Database: the script of every character, its script extensions,
the paired brackets and which of the opening ones are wide, as Chrome's
ScriptRunIterator reads them from ICU. Scripts are numbered as ICU numbers
them (UScriptCode), which orders the scripts of a character's extensions.

  tool/unicode_scripts.py UCD_DIR
UCD_DIR holds Scripts.txt, ScriptExtensions.txt, BidiBrackets.txt,
EastAsianWidth.txt and PropertyValueAliases.txt of one Unicode version.
"""
import os
import sys

ICU = ('COMMON INHERITED ARABIC ARMENIAN BENGALI BOPOMOFO CHEROKEE COPTIC '
       'CYRILLIC DESERET DEVANAGARI ETHIOPIC GEORGIAN GOTHIC GREEK GUJARATI '
       'GURMUKHI HAN HANGUL HEBREW HIRAGANA KANNADA KATAKANA KHMER LAO LATIN '
       'MALAYALAM MONGOLIAN MYANMAR OGHAM OLD_ITALIC ORIYA RUNIC SINHALA '
       'SYRIAC TAMIL TELUGU THAANA THAI TIBETAN CANADIAN_ABORIGINAL YI TAGALOG '
       'HANUNOO BUHID TAGBANWA BRAILLE CYPRIOT LIMBU LINEAR_B OSMANYA SHAVIAN '
       'TAI_LE UGARITIC KATAKANA_OR_HIRAGANA BUGINESE GLAGOLITIC KHAROSHTHI '
       'SYLOTI_NAGRI NEW_TAI_LUE TIFINAGH OLD_PERSIAN BALINESE BATAK '
       'BLISSYMBOLS BRAHMI CHAM CIRTH OLD_CHURCH_SLAVONIC_CYRILLIC '
       'DEMOTIC_EGYPTIAN HIERATIC_EGYPTIAN EGYPTIAN_HIEROGLYPHS KHUTSURI '
       'SIMPLIFIED_HAN TRADITIONAL_HAN PAHAWH_HMONG OLD_HUNGARIAN '
       'HARAPPAN_INDUS JAVANESE KAYAH_LI LATIN_FRAKTUR LATIN_GAELIC LEPCHA '
       'LINEAR_A MANDAIC MAYAN MEROITIC_HIEROGLYPHS NKO ORKHON OLD_PERMIC '
       'PHAGS_PA PHOENICIAN MIAO RONGORONGO SARATI ESTRANGELO_SYRIAC '
       'WESTERN_SYRIAC EASTERN_SYRIAC TENGWAR VAI VISIBLE_SPEECH CUNEIFORM '
       'UNWRITTEN_LANGUAGES UNKNOWN CARIAN JAPANESE LANNA LYCIAN LYDIAN '
       'OL_CHIKI REJANG SAURASHTRA SIGN_WRITING SUNDANESE MOON MEITEI_MAYEK '
       'IMPERIAL_ARAMAIC AVESTAN CHAKMA KOREAN KAITHI MANICHAEAN '
       'INSCRIPTIONAL_PAHLAVI PSALTER_PAHLAVI BOOK_PAHLAVI '
       'INSCRIPTIONAL_PARTHIAN SAMARITAN TAI_VIET MATHEMATICAL_NOTATION '
       'SYMBOLS BAMUM LISU NAKHI_GEBA OLD_SOUTH_ARABIAN BASSA_VAH DUPLOYAN '
       'ELBASAN GRANTHA KPELLE LOMA MENDE MEROITIC_CURSIVE OLD_NORTH_ARABIAN '
       'NABATAEAN PALMYRENE KHUDAWADI WARANG_CITI AFAKA JURCHEN MRO NUSHU '
       'SHARADA SORA_SOMPENG TAKRI TANGUT WOLEAI ANATOLIAN_HIEROGLYPHS KHOJKI '
       'TIRHUTA CAUCASIAN_ALBANIAN MAHAJANI AHOM HATRAN MODI MULTANI '
       'PAU_CIN_HAU SIDDHAM ADLAM BHAIKSUKI MARCHEN NEWA OSAGE '
       'HAN_WITH_BOPOMOFO JAMO SYMBOLS_EMOJI MASARAM_GONDI SOYOMBO '
       'ZANABAZAR_SQUARE DOGRA GUNJALA_GONDI MAKASAR MEDEFAIDRIN '
       'HANIFI_ROHINGYA SOGDIAN OLD_SOGDIAN ELYMAIC NYIAKENG_PUACHUE_HMONG '
       'NANDINAGARI WANCHO CHORASMIAN DIVES_AKURU KHITAN_SMALL_SCRIPT YEZIDI '
       'CYPRO_MINOAN OLD_UYGHUR TANGSA TOTO VITHKUQI KAWI NAG_MUNDARI '
       'ARABIC_NASTALIQ').split()
# Long names in the database that ICU spells otherwise.
ALIASES = {'SIGNWRITING': 'SIGN_WRITING', 'MEETEI_MAYEK': 'MEITEI_MAYEK',
           'TAI_THAM': 'LANNA', 'MENDE_KIKAKUI': 'MENDE', 'OLD_TURKIC': 'ORKHON'}


def ranges(path):
    for line in open(path, encoding='utf-8'):
        line = line.split('#')[0].strip()
        if not line:
            continue
        fields = [part.strip() for part in line.split(';')]
        if '..' in fields[0]:
            low, high = (int(part, 16) for part in fields[0].split('..'))
        else:
            low = high = int(fields[0], 16)
        yield low, high, fields[1:]


def main(ucd):
    short_to_code = {}
    for line in open(os.path.join(ucd, 'PropertyValueAliases.txt'), encoding='utf-8'):
        if not line.startswith('sc '):
            continue
        parts = [part.strip() for part in line.split('#')[0].split(';')]
        short, long_name = parts[1], parts[2].upper()
        name = ALIASES.get(long_name, long_name)
        if name in ICU:
            short_to_code[short] = ICU.index(name)
        else:
            short_to_code[short] = 300 + len(short_to_code)
    short_to_code['Zyyy'] = 0
    short_to_code['Zinh'] = 1
    long_to_short = {}
    for line in open(os.path.join(ucd, 'PropertyValueAliases.txt'), encoding='utf-8'):
        if line.startswith('sc '):
            parts = [part.strip() for part in line.split('#')[0].split(';')]
            long_to_short[parts[2]] = parts[1]
    scripts = []
    for low, high, (name,) in ranges(os.path.join(ucd, 'Scripts.txt')):
        code = short_to_code[long_to_short[name]]
        if code == 0:
            continue
        scripts.append((low, high, code))
    scripts.sort()
    merged = []
    for low, high, code in scripts:
        if merged and merged[-1][2] == code and merged[-1][1] + 1 == low:
            merged[-1] = (merged[-1][0], high, code)
            continue
        merged.append((low, high, code))
    sets = []
    extensions = []
    for low, high, (names,) in ranges(os.path.join(ucd, 'ScriptExtensions.txt')):
        members = sorted(short_to_code[name] for name in names.split())
        if members not in sets:
            sets.append(members)
        extensions.append((low, high, sets.index(members)))
    extensions.sort()
    brackets = []
    for low, _, (pair, kind) in ranges(os.path.join(ucd, 'BidiBrackets.txt')):
        brackets.append((low, int(pair, 16), 1 if kind == 'o' else 2))
    wide = set()
    for low, high, (width,) in ranges(os.path.join(ucd, 'EastAsianWidth.txt')):
        if width in ('W', 'F', 'H'):
            for code_point in range(low, high + 1):
                wide.add(code_point)
    wide_open = [cp for cp, _, kind in brackets if kind == 1 and cp in wide]
    out = os.path.join(os.path.dirname(__file__), '..', 'lib', 'src', 'text',
                       'script_runs', 'unicode_script_data.dart')

    def ints(values):
        return ', '.join(str(value) for value in values)

    with open(out, 'w', encoding='utf-8') as f:
        f.write('// Written by tool/unicode_scripts.py from the Unicode Character\n'
                '// Database; do not edit.\n\n')
        f.write('/// The characters of a script other than Common, three numbers each:\n'
                '/// the first and last code point and the script, as ICU numbers it.\n')
        f.write('const List<int> scriptRanges = [%s];\n\n'
                % ints(v for r in merged for v in r))
        f.write('/// The characters with script extensions, three numbers each: the\n'
                '/// first and last code point and the index of their set in\n'
                '/// [extensionSets].\n')
        f.write('const List<int> extensionRanges = [%s];\n\n'
                % ints(v for r in extensions for v in r))
        f.write('/// The script sets of [extensionRanges], each in ascending order.\n')
        f.write('const List<List<int>> extensionSets = [%s];\n\n'
                % ', '.join('[%s]' % ints(s) for s in sets))
        f.write('/// The paired brackets, three numbers each: the bracket, its pair\n'
                '/// and 1 for an opening one, 2 for a closing one.\n')
        f.write('const List<int> pairedBrackets = [%s];\n\n'
                % ints(v for r in brackets for v in r))
        f.write('/// The opening brackets that are wide, fullwidth or halfwidth.\n')
        f.write('const List<int> wideOpenBrackets = [%s];\n' % ints(wide_open))
    print(len(merged), 'script ranges,', len(extensions), 'extension ranges,',
          len(sets), 'sets,', len(brackets), 'brackets')


if __name__ == '__main__':
    main(sys.argv[1])
