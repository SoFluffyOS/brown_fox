import 'package:fluffy_pdf/fluffy_pdf.dart';
// Its replacement needs a later version of Flutter than this package does.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

void main() => runApp(const ExampleApp());

/// Shows a trail guide to read, search, fill in and draw on.
class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'fluffy_pdf',
    theme: ThemeData(colorSchemeSeed: const Color(0xFFE0692E)),
    home: const Reader(PdfSourceRef.asset('assets/trail_guide.pdf')),
  );
}

class Reader extends StatefulWidget {
  const Reader(this.source, {super.key});

  final PdfSourceRef source;

  @override
  State<Reader> createState() => _ReaderState();
}

class _ReaderState extends State<Reader> {
  final PdfViewController _controller = PdfViewController();
  bool _isDark = false;
  bool _isSearching = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    _controller.clearSearch();
    setState(() => _isSearching = !_isSearching);
  }

  /// Opens the document as it would be in a file, with all changes.
  Future<void> _openCopy() async {
    final bytes = await _controller.document?.save();
    if (bytes == null || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => Reader(PdfSourceRef.bytes(bytes)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: switch (_isSearching) {
        true => TextField(
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Search'),
          onSubmitted: _controller.search,
        ),
        false => const Text('Trail guide'),
      },
      actions: [
        if (_isSearching)
          IconButton(
            tooltip: 'Next match',
            onPressed: _controller.nextMatch,
            icon: const Icon(Icons.keyboard_arrow_down),
          ),
        IconButton(
          tooltip: 'Search',
          onPressed: _toggleSearch,
          icon: Icon(switch (_isSearching) {
            true => Icons.close,
            false => Icons.search,
          }),
        ),
        IconButton(
          tooltip: 'Dark pages',
          onPressed: () => setState(() => _isDark = !_isDark),
          icon: const Icon(Icons.contrast),
        ),
        IconButton(
          tooltip: 'Open a copy with the changes',
          onPressed: _openCopy,
          icon: const Icon(Icons.file_copy_outlined),
        ),
      ],
    ),
    body: PdfView(
      widget.source,
      controller: _controller,
      isDark: _isDark,
      editing: const PdfEditing(),
      onLink: (uri) => debugPrint('Open $uri'),
      loadingBuilder: (_, share) =>
          Center(child: CircularProgressIndicator(value: share)),
      errorBuilder: (_, error) => Center(child: Text('$error')),
    ),
    bottomNavigationBar: BottomAppBar(child: Tools(_controller)),
  );
}

/// What a finger does on the pages: scroll, draw, or put a note there.
class Tools extends StatelessWidget {
  const Tools(this.controller, {super.key});

  final PdfViewController controller;

  static const List<(PdfAnnotationKind?, IconData, String)> _tools = [
    (null, Icons.pan_tool_alt_outlined, 'Read'),
    (PdfAnnotationKind.highlight, Icons.border_color, 'Highlight'),
    (PdfAnnotationKind.ink, Icons.gesture, 'Draw'),
    (PdfAnnotationKind.arrow, Icons.arrow_outward, 'Arrow'),
    (PdfAnnotationKind.note, Icons.sticky_note_2_outlined, 'Note'),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        for (final (kind, icon, name) in _tools)
          IconButton(
            tooltip: name,
            isSelected: controller.markMode == kind,
            onPressed: () => controller.markMode = kind,
            icon: Icon(icon),
          ),
        IconButton(
          tooltip: 'Undo',
          onPressed: () => controller.document?.undo(),
          icon: const Icon(Icons.undo),
        ),
      ],
    ),
  );
}
