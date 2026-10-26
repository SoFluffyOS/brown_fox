import 'package:fluffy_core/fluffy_core.dart';

/// The referrer policy [element], a link or a form, asks for itself:
/// `no-referrer` for `rel=noreferrer`, else its `referrerpolicy` attribute,
/// else `null` for the page's own.
String? referrerPolicyOf(DocumentArena arena, int element) {
  if (element == DocumentArena.noNode) return null;
  final rel = arena.attribute(element, arena.atoms.intern('rel')) ?? '';
  final tokens = rel.toLowerCase().split(RegExp(r'\s+'));
  if (tokens.contains('noreferrer')) return 'no-referrer';
  final policy = arena
      .attribute(element, arena.atoms.intern('referrerpolicy'))
      ?.trim()
      .toLowerCase();
  if (policy == null || policy.isEmpty) return null;
  return policy;
}
