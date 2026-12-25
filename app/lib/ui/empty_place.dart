// An empty place in a view, where a new event can go.
import 'package:material_ui/material_ui.dart';

/// Called with the start of a new event, and where it goes on the screen. It has
/// the length from the settings when [end] is null.
typedef CreateAt = Future<void> Function(
  DateTime start,
  Rect place, {
  required bool allDay,
  DateTime? end,
});

/// An empty part of a view. A tap or a long press there creates an event. It is
/// hidden from screen readers, which have the create button.
class EmptyPlace extends StatelessWidget {
  const EmptyPlace({super.key, required this.createsOnTap, required this.onPressed});

  final bool createsOnTap;

  /// Called with the position inside, and where this is on the screen.
  final void Function(Offset position, Rect place) onPressed;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onTapUp: createsOnTap ? (details) => _press(context, details.localPosition) : null,
    onLongPressStart: createsOnTap ? null : (details) => _press(context, details.localPosition),
  );

  void _press(BuildContext context, Offset position) {
    final box = context.findRenderObject()! as RenderBox;
    onPressed(position, box.localToGlobal(Offset.zero) & box.size);
  }
}
