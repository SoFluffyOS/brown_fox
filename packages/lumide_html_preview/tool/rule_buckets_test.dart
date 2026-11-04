// Prints the rules of a saved page that are matched for every element on its
// own, what matching each costs over the whole page, and what the bench's
// class toggle on the body costs after its markup edits. PROFILE_HTML is the
// page.
import 'dart:io';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

import 'all_extensions.dart';

const _setup =
    'var __s=document.createElement("style");'
    '__s.textContent=".bench-toggle p,.bench-toggle li,.bench-toggle div,'
    '.bench-toggle span{padding-left:1px}.bench-toggle a{color:#c00}";'
    '(document.head||document.documentElement).appendChild(__s);'
    'var __d=document.createElement("div");__d.id="__bench_host";'
    'document.body.appendChild(__d);';

const _edit =
    'var __h=document.getElementById("__bench_host");var __m="";'
    'for(var __i=0;__i<200;__i++)__m+="<p class=\\"b"+(__i%5)+"\\">row "+__i+'
    '" <b>bold</b> <a href=\\"#\\">link</a></p>";__h.innerHTML=__m;';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final html = Platform.environment['PROFILE_HTML'];
  testWidgets('rule buckets', (tester) async {
    if (html == null) {
      markTestSkipped('PROFILE_HTML is not set');
      return;
    }
    await tester.runAsync(() async {
      const width = 1280.0;
      const height = 900.0;
      final session = PreviewSession(
        sources: FileSystemSources(),
        host: RecordingPreviewHost(),
        entryPath: html,
        extensions: allScriptExtensions,
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
      );
      session.reload(File(html).readAsStringSync());
      final document = session.document..pump(width, height);
      final styles = document.styles;
      final atoms = document.arena.atoms;
      session.runtime?.runScript(_setup, name: 'setup');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      document.pump(width, height);
      for (var round = 0; round < 5; round++) {
        session.runtime?.runScript(_edit, name: 'edit');
        document.pump(width, height);
      }
      final rules = styles.profiledRules();
      final volatile = rules.volatile;
      stdout.writeln('BUCKETS ${styles.indexShape()}');
      stdout.writeln(
        'BUCKETS universal volatile=${volatile.universal.length} '
        'stable=${rules.stableUniversal.length}',
      );
      final arena = document.arena;
      final costs = <(double, String)>[];
      for (final entry in volatile.entries) {
        final selector = entry.rule.selector;
        final watch = Stopwatch()..start();
        for (var node = 0; node < arena.length; node++) {
          if (!arena.isElement(node)) continue;
          styles.matcher.matches(selector, node);
        }
        final why = [
          if (entry.rule.scope != null) 'scope',
          if (entry.rule.container.isNotEmpty) 'container',
          if (selector.usesSiblingCombinator) 'sibling',
          if (entry.scope != 0) 'shadow',
        ].join(',');
        final bucket = switch (volatile.universal.contains(entry)) {
          true => 'U',
          false => 'K',
        };
        costs.add((
          watch.elapsedMicroseconds / 1000,
          '$bucket [$why] ${describe(selector, atoms)}',
        ));
      }
      costs.sort((a, b) => b.$1.compareTo(a.$1));
      for (final (ms, text) in costs.take(25)) {
        stdout.writeln('BUCKETS   ${ms.toStringAsFixed(2)}ms $text');
      }
      for (final rule in rules.stableUniversal) {
        stdout.writeln('BUCKETS   S ${describe(rule.selector, atoms)}');
      }
      final samples = <double>[];
      final styleSamples = <double>[];
      for (var round = 0; round < 40; round++) {
        styles.stats.reset();
        final styleBefore = document.styleMicros;
        final watch = Stopwatch()..start();
        session.runtime?.runScript(
          'document.body.classList.toggle("bench-toggle");',
          name: 'toggle',
        );
        document.pump(width, height);
        samples.add(watch.elapsedMicroseconds / 1000);
        styleSamples.add((document.styleMicros - styleBefore) / 1000);
      }
      double median(List<double> values) {
        final warm = List.of(values.skip(20))..sort();
        return warm[warm.length ~/ 2];
      }

      stdout.writeln(
        'BUCKETS toggle=${median(samples).toStringAsFixed(2)}ms '
        'style=${median(styleSamples).toStringAsFixed(2)}ms '
        'candidates=${styles.stats.candidates} '
        'fullMatches=${styles.stats.fullMatches} '
        'matched=${styles.stats.matched}',
      );
      final watch = Stopwatch()..start();
      for (var round = 0; round < 10; round++) {
        styles.resolveAll();
      }
      stdout.writeln(
        'BUCKETS resolveAll='
        '${(watch.elapsedMicroseconds / 10000).toStringAsFixed(2)}ms',
      );
      session.dispose();
    });
  }, timeout: const Timeout(Duration(minutes: 5)));
}

/// A selector written back as CSS, near enough to recognise it.
String describe(ComplexSelector selector, AtomTable atoms) {
  final out = StringBuffer();
  for (var index = 0; index < selector.compounds.length; index++) {
    if (index > 0) {
      out.write(switch (selector.combinators[index - 1]) {
        Combinator.descendant => ' ',
        Combinator.child => ' > ',
        Combinator.adjacent => ' + ',
        Combinator.sibling => ' ~ ',
      });
    }
    out.write(_compound(selector.compounds[index], atoms));
  }
  if (selector.pseudoElement != 0) out.write('::${selector.pseudoElement}');
  return out.toString();
}

String _compound(CompoundSelector compound, AtomTable atoms) {
  final out = StringBuffer();
  if (compound.tag >= 0) out.write(atoms.resolve(compound.tag));
  if (compound.id != 0) out.write('#${atoms.resolve(compound.id)}');
  for (final name in compound.classes) {
    out.write('.${atoms.resolve(name)}');
  }
  for (final attribute in compound.attributes) {
    out.write('[${atoms.resolve(attribute.name)}');
    if (attribute.operator != AttributeOperator.exists) {
      out.write(' ${attribute.operator.name} "${attribute.value}"');
    }
    out.write(']');
  }
  for (final pseudo in compound.pseudos) {
    out.write(':${pseudo.kind.name}');
    if (pseudo.arguments.isNotEmpty) {
      final arguments = [
        for (final argument in pseudo.arguments) describe(argument, atoms),
      ];
      out.write('(${arguments.join(', ')})');
    }
  }
  if (out.isEmpty) return '*';
  return out.toString();
}
