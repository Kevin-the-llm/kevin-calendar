import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import 'dates.dart';
import 'event_colours.dart';
import 'focus_ring.dart';
import 'look.dart';
import 'task_mark.dart';

/// Called with the entry and where it is on the screen.
typedef OpenEntry = void Function(CalendarEntry entry, Rect place);

/// Where the widget of [context] is on the screen.
Rect placeOf(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// The filled, rounded box of an event that every view shares. The view gives
/// the words inside.
class EventBlock extends StatelessWidget {
  const EventBlock({
    super.key,
    required this.entry,
    required this.timeWords,
    required this.onOpen,
    required this.child,
    this.isDimmed = false,
    this.isFilled = true,
    this.radius = 8,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
  });

  final CalendarEntry entry;
  final TimeWords timeWords;
  final OpenEntry onOpen;
  final Widget child;

  /// Drawn paler, for an event that is over.
  final bool isDimmed;

  /// False leaves the page's own colour behind the words.
  final bool isFilled;
  final double radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final colours = eventColours(context, entry.colour);
    // Paler blocks and tentative ones have the page's text colour.
    final isPale = isFilled && (isDimmed || entry.instance.status == 'tentative');
    final paleFill = Color.alphaBlend(colours.fill.withValues(alpha: 0.18), palette.card);
    var fill = isPale ? paleFill : colours.fill;
    if (!isFilled) fill = Colors.transparent;
    final hasPageInk = isPale || !isFilled;
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
    return Semantics(
      button: true,
      label: _spokenWords(),
      excludeSemantics: true,
      onTap: () => _open(context),
      child: FocusRing(
        radius: radius,
        child: Opacity(
          // Paler until home has it.
          opacity: entry.instance.isWaiting ? 0.6 : 1,
          child: Material(
            color: fill,
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _open(context),
              child: Container(
                decoration: isPale
                    ? BoxDecoration(
                        border: Border(left: BorderSide(color: colours.fill, width: 3)),
                      )
                    : null,
                padding: padding,
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: hasPageInk ? palette.ink : colours.text),
                  child: _buildMarked(isFilled && !isPale ? colours.text : colours.fill),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The words, after a sign for a task or a birthday.
  Widget _buildMarked(Color markColour) {
    final Widget mark;
    if (entry.isTask) {
      mark = TaskMark(size: 10, colour: markColour);
    } else if (entry.instance.isBirthday) {
      mark = Icon(Icons.cake_outlined, size: 14, color: markColour);
    } else {
      return child;
    }
    return Row(
      children: [
        mark,
        const SizedBox(width: 5),
        Expanded(child: child),
      ],
    );
  }

  String _spokenWords() {
    final when = timeWords.entryDayAndTime(entry);
    final words = '${entry.title}, $when, ${entry.calendar.name}';
    return entry.instance.seriesId == null ? words : '$words, repeats';
  }

  void _open(BuildContext context) => onOpen(entry, placeOf(context));
}
