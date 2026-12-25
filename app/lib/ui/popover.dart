import 'package:material_ui/material_ui.dart';

import 'look.dart';

const _popoverWidth = 380.0;
const _distance = 8.0;

/// Shows a card next to [place], a rectangle on the screen. A click beside it
/// or Escape closes it.
Future<T?> showPopover<T>(BuildContext context, Rect place, WidgetBuilder builder) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 120),
    transitionBuilder: (context, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
    pageBuilder: (context, _, _) => CustomSingleChildLayout(
      delegate: _NextTo(place),
      child: Material(
        color: context.palette.card,
        elevation: 6,
        shadowColor: Colors.black45,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: context.palette.edge),
        ),
        clipBehavior: Clip.antiAlias,
        child: builder(context),
      ),
    ),
  );
}

/// Puts the card right of the place, or left of it when there is no room.
class _NextTo extends SingleChildLayoutDelegate {
  const _NextTo(this.place);

  final Rect place;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => BoxConstraints(
    minWidth: _popoverWidth,
    maxWidth: _popoverWidth,
    maxHeight: constraints.maxHeight - 2 * _distance,
  );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    var left = place.right + _distance;
    if (left + childSize.width > size.width) left = place.left - _distance - childSize.width;
    return Offset(
      _keepOnScreen(left, childSize.width, size.width),
      _keepOnScreen(place.top, childSize.height, size.height),
    );
  }

  double _keepOnScreen(double start, double length, double screenLength) {
    final latestStart = screenLength - length - _distance;
    if (start > latestStart) start = latestStart;
    return start < _distance ? _distance : start;
  }

  @override
  bool shouldRelayout(_NextTo oldDelegate) => oldDelegate.place != place;
}
