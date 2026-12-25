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

/// Starts the walk at the highest thing in [days] that is on the screen. Does
/// nothing when something has the focus already, like a menu.
void walkInto(FocusNode days, Size screen) {
  if (FocusManager.instance.primaryFocus is! FocusScopeNode) return;
  FocusNode? highest;
  for (final place in days.traversalDescendants) {
    if (!(Offset.zero & screen).contains(place.rect.center)) continue;
    if (highest == null || place.rect.top < highest.rect.top) highest = place;
  }
  // Later, or this same press would already go on to the next one.
  if (highest != null) scheduleMicrotask(highest.requestFocus);
}
