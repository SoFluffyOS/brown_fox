import 'dart:convert';
import 'dart:io';

var _kept = 0;

/// Uses [value], so the compiler can't leave out the work that made it.
void keep(int value) => _kept ^= value;

/// Hands `run.py` one number: [value] of the row [row] in table [table].
void record(String table, String row, num value) =>
    _write({'table': table, 'row': row, 'value': value});

/// Tells `run.py` how to present this contestant: its [label], the
/// [packages] whose versions matter, and a [note] on how it is set up.
void introduce({
  required String label,
  required List<String> packages,
  String note = '',
}) => _write({'label': label, 'packages': packages, 'note': note});

/// Ends the process as finished, not crashed.
Never finish() {
  _write({'done': true, 'kept': _kept});
  exit(0);
}

void _write(Map<String, Object> message) =>
    stdout.writeln('BENCH ${jsonEncode(message)}');
