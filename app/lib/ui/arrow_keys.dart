import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Lets the arrow keys walk over the events and days in [child]. A browser would
/// only scroll with them.
class ArrowKeys extends StatelessWidget {
  const ArrowKeys({super.key, required this.focusNode, required this.child});

  /// Holds everything there is to walk over.
  final FocusNode focusNode;
  final Widget child;

  @override
  Widget build(BuildContext context) => Shortcuts(
    shortcuts: const {
      SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(TraversalDirection.up),
      SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(
        TraversalDirection.down,
      ),
      SingleActivator(LogicalKeyboardKey.arrowLeft): DirectionalFocusIntent(
        TraversalDirection.left,
      ),
      SingleActivator(LogicalKeyboardKey.arrowRight): DirectionalFocusIntent(
        TraversalDirection.right,
      ),
    },
    child: Focus(
      focusNode: focusNode,
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      child: child,
    ),
  );
}

/// Starts the walk at the highest thing in [days] that can be seen. Does nothing
/// when something has the focus already, like a menu.
void walkInto(FocusNode days) {
  if (FocusManager.instance.primaryFocus is! FocusScopeNode) return;
  FocusNode? highest;
  for (final place in days.traversalDescendants) {
    if (!_canBeSeen(place, days)) continue;
    if (highest == null || place.rect.top < highest.rect.top) highest = place;
  }
  // Later, or this same press would already go on to the next one.
  if (highest != null) scheduleMicrotask(highest.requestFocus);
}

/// Whether the middle of [place] is in [days], and not scrolled away there.
bool _canBeSeen(FocusNode place, FocusNode days) {
  final middle = place.rect.center;
  if (!days.rect.contains(middle)) return false;
  final scrollable = Scrollable.maybeOf(place.context!);
  if (scrollable == null) return true;
  final box = scrollable.context.findRenderObject()! as RenderBox;
  final shownPart = box.localToGlobal(Offset.zero) & box.size;
  return shownPart.contains(middle);
}
