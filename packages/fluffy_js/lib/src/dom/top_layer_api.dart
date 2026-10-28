import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/dom/command_api.dart';
import 'package:fluffy_js/src/dom/dialog_api.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/popover_api.dart';
import 'package:fluffy_js/src/dom/toggle_events.dart';

/// Dialogs and popovers: what a page can do with the top layer, and what a
/// host's input asks of it.
final class TopLayerApi implements TopLayerHost {
  TopLayerApi(this.ctx, EventTargets targets, void Function(JsEvent, int) fire)
    : events = ToggleEvents(ctx, targets, fire) {
    popovers = PopoverApi(ctx, events);
    dialogs = DialogApi(ctx, events, targets, fire, popovers);
    commands = CommandApi(ctx, targets, fire, popovers, dialogs);
  }

  final DomContext ctx;
  final ToggleEvents events;
  late final PopoverApi popovers;
  late final DialogApi dialogs;
  late final CommandApi commands;

  DocumentArena get arena => ctx.arena;

  void install() {
    popovers.install();
    dialogs.install();
    commands.install();
    ctx.activateInvoker = activateInvoker;
  }

  @override
  bool get hasTopLayer => arena.topLayer.isNotEmpty;

  @override
  bool activateInvoker(int node) => popovers.activateInvoker(node);

  @override
  bool closeRequest() {
    final layer = arena.topLayer;
    for (var index = layer.length - 1; index >= 0; index--) {
      final node = layer.nodeAt(index);
      final taken = switch (layer.kindAt(index)) {
        TopLayerKind.modal => dialogs.closeRequest(node),
        _ => popovers.closeRequest(node),
      };
      if (taken) return true;
    }
    return false;
  }

  @override
  void pointerPressed(
    int target, {
    required bool primary,
    required double x,
    required double y,
  }) {
    dialogs.noteActivation();
    if (!primary) return;
    popovers.pointerDown(target);
    dialogs.pointerDown(target, x, y);
  }

  @override
  void pointerReleased(
    int target, {
    required bool primary,
    required double x,
    required double y,
  }) {
    dialogs.noteActivation();
    if (!primary) return;
    popovers.pointerUp(target);
    dialogs.pointerUp(target, x, y);
  }

  /// A key went down that is not Escape, so the page acted.
  void keyPressed() => dialogs.noteActivation();

  /// An attribute of [node] changed.
  void attributeChanged(int node, int name) {
    popovers.attributeChanged(node, name);
    dialogs.attributeChanged(node, name);
  }
}
