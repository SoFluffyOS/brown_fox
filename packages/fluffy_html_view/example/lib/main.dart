import 'package:fluffy_html_view/fluffy_html_view.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:flutter/widgets.dart';

const _css = '''
h1 { color: #c2561a; margin: 0 0 8px }
.cards { display: grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap: 12px }
.card { padding: 14px; border-radius: 12px; background: #fbeee2 }
.card b { display: block; font-size: 24px }
''';

const _html = '''
<h1>Weekly report</h1>
<p>Styled by a real style sheet: <a href="/grid">grid</a>, flexbox, tables.</p>
<div class="cards">
  <div class="card"><b>1,284</b>visits</div>
  <div class="card"><b>312</b>downloads</div>
  <div class="card"><b>4.9</b>rating</div>
</div>
<p>And a Flutter widget in the page:</p>
<tap-counter data-label="Taps"></tap-counter>
''';

const _markdown = '''
## Markdown too

| Feature | Shown |
|---|---|
| Tables | yes |
| Task lists | yes |

- [x] Parse it
- [ ] Ship it
''';

void main() => runApp(const ExampleApp());

/// An HTML page with a widget in it, over a Markdown document.
class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  static HtmlSlot? _slotFor(HtmlSlotElement element) => switch (element.tag) {
    'tap-counter' => HtmlSlot.block(
      TapCounter(label: element.attribute('data-label') ?? ''),
    ),
    _ => null,
  };

  @override
  Widget build(BuildContext context) => WidgetsApp(
    color: const Color(0xFFC2561A),
    textStyle: const TextStyle(fontSize: 16, color: Color(0xFF2A1A12)),
    builder: (context, _) => ColoredBox(
      color: const Color(0xFFFFFFFF),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 24,
            children: [
              FluffyHtml(
                _html,
                css: _css,
                baseUrl: Uri.parse('https://example.com'),
                onTapLink: (url) => debugPrint('Tapped $url'),
                slotBuilder: _slotFor,
              ),
              const FluffyHtml(
                _markdown,
                css: markdownCss,
                format: MarkdownFormat(),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A button that counts its taps.
class TapCounter extends StatefulWidget {
  const TapCounter({required this.label, super.key});

  final String label;

  @override
  State<TapCounter> createState() => _TapCounterState();
}

class _TapCounterState extends State<TapCounter> {
  var _count = 0;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: GestureDetector(
      onTap: () => setState(() => _count++),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFFC2561A),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Text(
            '${widget.label}: $_count',
            style: const TextStyle(color: Color(0xFFFFFFFF)),
          ),
        ),
      ),
    ),
  );
}
