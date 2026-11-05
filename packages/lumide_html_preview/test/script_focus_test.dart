import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

/// Focus a page's scripts give while it loads, before a view shows it, is
/// where the view finds it, as `select()` of a field leaves it focused.
void main() {
  PreviewSession open(String html) {
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: '/tmp/script_focus/index.html',
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    )..reload(html);
    preview.document.pump(400, 300);
    return preview;
  }

  bool focused(PreviewSession preview, String id) {
    final node = preview.document.byId(id);
    return preview.document.arena.stateFlags[node] & StateFlags.focus != 0;
  }

  test('a field focused while the page loads is focused once shown', () {
    final preview = open(
      '<input id="a"><input id="b">'
      '<script>document.getElementById("b").focus();'
      'window.seen = document.activeElement.id</script>',
    );
    final interaction = InteractionController(preview.document);
    preview.attachInteraction(interaction);
    expect(focused(preview, 'b'), isTrue);
    expect(interaction.focused, preview.document.byId('b'));
    expect(preview.runtime?.vm.globalObject.lookup('seen'), 'b');
    preview.dispose();
  });

  test('select() focuses the field it selects', () {
    final preview = open(
      '<input id="a" value="some text">'
      '<script>document.getElementById("a").select()</script>',
    );
    preview.attachInteraction(InteractionController(preview.document));
    expect(focused(preview, 'a'), isTrue);
    final selection = preview.document.arena.controls.selectionOf(
      preview.document.byId('a'),
    );
    expect((selection?.start, selection?.end), (0, 9));
    preview.dispose();
  });
}
