import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_pdf/src/image/ccitt.dart';
import 'package:flutter_test/flutter_test.dart';

// Coded by libtiff: 149 by 40 pixels of ellipses and dots.
const String _group4 =
    'k6PIgiiIktUpEVaEJREZq6CLolC+XQ0mEJEgp3C+RoM4/JCCDKEQNfEIMTNDLr0xj6dlOsha'
    'lC9MSdRaycNgxzZEuRQrQRxI4lpFQgyhtpsQlIxNBki4UQwjqGwhFOiDCBlFOTVCSkKIxHJI'
    'GJCg0oIht6leQyuK4IgyoEXQM2ClQvkDxYtO04ZBTjUGjMbIZWFVDXNakCAwAQAQ';
const String _group3 =
    'ABkXABOuQItlwAdlqKQAUiVrYEhwAZFwAauUAA6p0ULZMAHVOnWzQAHRWhQLuFqADorQ0Gfe'
    'oAOitEKoFCEBoTAB0VpIGWnSyAC6QrRMM3ZwAdFaVg07oADqnRMGkLSgAFChOlYNa2gwAasm'
    'DWcNhUACWg12RckIIACCA0xiWJAAggNL6hIQ2ACChm3iWJAAjEkDL8i5CgAKkCjUNgRVgA6I'
    'VDOIRSqwATVEoXYwAGRcAGRcAEkDG6wAQoNLdgAlobeq8MrlwAJWDKgNrAASoDewUhwASkDw'
    'VQASkDwVQASkDxYDSABKgPLAawASsD34NQAJaCnAfwaRwAQoFeY6BlYACqhr1qgEBg==';
const String _pixels =
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAgQAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAAA'
    'AAAAAAAAEAAABAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAMAAAAAAAAAAAAAA'
    'AAAAAAAAAAEgAAAAACAAAAAAAAAAAAAAAAABJAAAAAAAAAAAAAAAAAAAAAAAAhAAAAAB/8AA'
    'AAAAAAAABAAAAAIQAAAAH//8AAAAAAAAAAAAAAACEACAAH///wAQAAAAIAAAAAAAAhAAAAH/'
    '///AAAgAAAAAAAAAIAIQAAAD////4AAAAAAAAAAAAAACEAAAB/////AAAAAAAAAAAAAAASAA'
    'AAf////wAAAAAAAIAAAAABEgAAAP////+AAAAAAAAAEAAAAAwAAAD/////gB///wAAAAAAAA'
    'AAAAAA/////4fgAAD8AEAAAAAAAAAAAH////8YAAAAAwAAAAAAAAAAAAB/////MAAACACAAA'
    'AAAAAAAAAAP////hgAAAADAAAAAAAAAQAAAB////wH4AAA/AAAAAAAAAAAAAAH///wAB///w'
    'AAAQAAAAAgAAAAAf//wAACAAAAAAEAAAgAAAAAAAAf/AAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAB//wAAAAAAAAAAAAAAAAAAAAAf//'
    '//+AAAAAAAAAAAAAAAAAAA///////gACA////wIAAAAAAAA////////gA///////AAAAAAAA'
    'f////////D////////AAAAAAAP/////////////////4AAAAAAD/////////////////+AAA'
    'AAAA////////////H/////gAAAAAAH///////////g/////4AAAAAAA///////////wH////'
    '+AAAAAAAD////////j/8B/////AAAAAAAAH///////wD+AP///8AAAAAAAAAD//////gAAgD'
    '//8AAA==';

void main() {
  for (final (name, k, data) in [('4', -1, _group4), ('3', 0, _group3)]) {
    test('decodes Group $name', () {
      final pixels = base64.decode(_pixels);
      for (final isBlackOne in [true, false]) {
        final out = decodeCcitt(
          base64.decode(data),
          k: k,
          columns: 149,
          rows: 40,
          isBlackOne: isBlackOne,
          isByteAligned: false,
        );
        expect(out, [
          for (final byte in pixels)
            switch (isBlackOne) {
              true => byte,
              false => byte ^ 255,
            },
        ]);
      }
    });
  }

  test('survives damage', () {
    for (final (k, data) in [(-1, _group4), (0, _group3), (4, _group3)]) {
      final bytes = base64.decode(data);
      for (var i = 0; i < bytes.length * 8; i++) {
        final broken = [...bytes];
        broken[i >> 3] ^= 1 << (i & 7);
        final out = decodeCcitt(
          Uint8List.fromList(broken),
          k: k,
          columns: 149,
          rows: 40,
          isBlackOne: false,
          isByteAligned: false,
        );
        expect(out.length, 19 * 40);
      }
    }
  });

  test('leaves the rows after damage white', () {
    final out = decodeCcitt(
      base64.decode(_group4).sublist(0, 40),
      k: -1,
      columns: 149,
      rows: 40,
      isBlackOne: false,
      isByteAligned: false,
    );
    expect(out.length, 19 * 40);
    expect(out.sublist(19 * 39), everyElement(255));
  });
}
