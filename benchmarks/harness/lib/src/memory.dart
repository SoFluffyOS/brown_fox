import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

/// The memory this whole process holds, in bytes: Dart's heap and the
/// engine's, where laid-out text lives. On macOS it is what Activity Monitor
/// shows.
int processMemory() {
  if (Platform.isMacOS) return _footprint();
  final rollup = File('/proc/self/smaps_rollup').readAsStringSync();
  final kilobytes = RegExp(
    r'^Pss:\s+(\d+)',
    multiLine: true,
  ).firstMatch(rollup)?.group(1);
  if (kilobytes == null) throw StateError('No Pss in smaps_rollup.');
  return int.parse(kilobytes) * 1024;
}

/// Makes Dart collect what nothing uses any more, a little each call, by
/// filling its old generation with lists that are dropped at once.
void churn() {
  for (var list = 0; list < 16; list++) {
    _dropped = Uint8List(1 << 20);
  }
  _dropped = Uint8List(0);
}

// Kept in a field so the compiler can't leave the lists out.
// ignore: unused_element
Uint8List _dropped = Uint8List(0);

/// `rusage_info_v2` of `<sys/resource.h>`: `ri_phys_footprint` follows a
/// 16-byte id and seven 8-byte counters.
const int _flavor = 2;
const int _footprintOffset = 16 + 7 * 8;
const int _bufferSize = 512;

final DynamicLibrary _process = DynamicLibrary.process();

final Pointer<Uint8> _buffer = _process
    .lookupFunction<
      Pointer<Uint8> Function(Size),
      Pointer<Uint8> Function(int)
    >('malloc')(_bufferSize);

final int Function(int, int, Pointer<Uint8>) _usage = _process
    .lookupFunction<
      Int32 Function(Int32, Int32, Pointer<Uint8>),
      int Function(int, int, Pointer<Uint8>)
    >('proc_pid_rusage');

int _footprint() {
  if (_usage(pid, _flavor, _buffer) != 0) {
    throw StateError('proc_pid_rusage failed.');
  }
  return (_buffer + _footprintOffset).cast<Uint64>().value;
}
