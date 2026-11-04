// Dart heap per small document, stage by stage, for the chat use.
import 'dart:developer' as developer;
import 'dart:isolate';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vm_service/vm_service.dart' as vm;
import 'package:vm_service/vm_service_io.dart' as vm_io;

const _html =
    '<p>I updated <code>lib/main.dart</code> so the button is disabled '
    'while saving.</p><ul><li>Added a flag</li><li>Cleared it</li></ul>';

Future<(int, Map<String, int>)> _heap() async {
  final uri = (await developer.Service.getInfo()).serverUri;
  if (uri == null) return (0, <String, int>{});
  final service = await vm_io.vmServiceConnectUri(
    uri.replace(scheme: 'ws', path: '${uri.path}ws').toString(),
  );
  final isolate = developer.Service.getIsolateId(Isolate.current) ?? '';
  final profile = await service.getAllocationProfile(isolate, gc: true);
  final usage = await service.getMemoryUsage(isolate);
  await service.dispose();
  return (
    usage.heapUsage ?? 0,
    {
      for (final member in profile.members ?? <vm.ClassHeapStats>[])
        '${member.classRef?.name}': member.bytesCurrent ?? 0,
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('heap of a small document', () async {
    final fonts = FontResolver();
    final atoms = documentAtoms();
    final pool = StylePool();
    final keep = <Object>[];
    FluffyDocument make() => FluffyDocument(
      fonts: fonts,
      styleOnDemand: false,
      capacity: 64,
      atoms: atoms,
      stylePool: pool,
    );
    Future<void> stage(String name, Object Function() build) async {
      for (var i = 0; i < 20; i++) {
        build();
      }
      final (before, classesBefore) = await _heap();
      for (var i = 0; i < 300; i++) {
        keep.add(build());
      }
      final (after, classes) = await _heap();
      // ignore: avoid_print
      print('HEAP $name ${((after - before) / 1024 / 300).toStringAsFixed(1)} KB each');
      final grown = [
        for (final MapEntry(:key, :value) in classes.entries)
          (key, value - (classesBefore[key] ?? 0)),
      ]..sort((a, b) => b.$2.compareTo(a.$2));
      for (final (cls, bytes) in grown.take(6)) {
        // ignore: avoid_print
        print('   $cls ${(bytes / 1024 / 300).toStringAsFixed(1)}');
      }
      keep.clear();
    }

    await stage('style engine', () => StyleEngine(DocumentArena(atoms, capacity: 64), pool: pool));
    await stage('document', make);
    await stage('parsed', () => make()..parse(const StringSourceText(_html)));
    await stage('styled', () => make()..load(const StringSourceText(_html)));
    await stage('laid out', () {
      final document = make()..load(const StringSourceText(_html));
      document.pump(500, 600);
      return document;
    });
  });
}
