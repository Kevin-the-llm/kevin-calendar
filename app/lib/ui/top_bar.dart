import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'calendar_view.dart';
import 'kevin_mark.dart';
import 'look.dart';

/// The app's name gives way to the months on a bar that is narrower than this.
/// Large text makes the same bar narrower.
const _widthForName = 1200.0;

/// The bar along the top of a wide screen.
class WideTopBar extends StatelessWidget {
  const WideTopBar({
    super.key,
    required this.title,
    required this.view,
    required this.customDays,
    required this.period,
    required this.onMenu,
    required this.onToday,
    required this.onStep,
    required this.onView,
    required this.invitations,
    required this.onSearch,
    required this.onPrint,
    required this.onKevin,
    required this.onSettings,
  });

  /// The months that are shown.
  final String title;
  final CalendarView view;

  /// The length of the custom view.
  final int customDays;

  /// How far one step goes, like "week".
  final String period;
  final VoidCallback onMenu;
  final VoidCallback onToday;

  /// Goes this many periods forward, or back when negative.
  final ValueChanged<int> onStep;
  final ValueChanged<CalendarView> onView;

  /// The button for open invitations.
  final Widget invitations;
  final VoidCallback onSearch;
  final VoidCallback onPrint;

  /// Shows or hides the questions to Kevin. Null when Kevin is off.
  final VoidCallback? onKevin;
  final VoidCallback onSettings;

  bool _hasRoomForName(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return MediaQuery.sizeOf(context).width / textScale >= _widthForName;
  }

  @override
  Widget build(BuildContext context) {
    return _Bar(
      padding: 20,
      children: [
        IconButton(tooltip: 'Menu', icon: const Icon(Icons.menu), onPressed: onMenu),
        const SizedBox(width: 12),
        if (_hasRoomForName(context)) ...const [
          SizedBox(
            width: 172,
            child: Text(appTitle, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          ),
          SizedBox(width: 12),
        ],
        OutlinePill(onPressed: onToday, child: const Text('Today')),
        IconButton(
          tooltip: 'Previous $period',
          icon: const Icon(Icons.chevron_left),
          onPressed: () => onStep(-1),
        ),
        IconButton(
          tooltip: 'Next $period',
          icon: const Icon(Icons.chevron_right),
          onPressed: () => onStep(1),
        ),
        Expanded(
          child: Text(
            title,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
        ),
        invitations,
        IconButton(tooltip: 'Search', icon: const Icon(Icons.search), onPressed: onSearch),
        IconButton(tooltip: 'Print', icon: const Icon(Icons.print_outlined), onPressed: onPrint),
        _ViewPicker(view: view, customDays: customDays, onView: onView),
        const SizedBox(width: 12),
        if (onKevin case final onKevin?) ...[
          _KevinPill(onPressed: onKevin),
          const SizedBox(width: 12),
        ],
        IconButton(
          tooltip: 'Settings',
          icon: const Icon(Icons.settings_outlined),
          onPressed: onSettings,
        ),
      ],
    );
  }
}

/// The bar along the top of a phone. The rest is in the drawer.
class PhoneTopBar extends StatelessWidget {
  const PhoneTopBar({
    super.key,
    required this.title,
    required this.today,
    required this.isMonthOpen,
    required this.onMenu,
    required this.onTitle,
    required this.invitations,
    required this.onSearch,
    required this.onKevin,
    required this.onToday,
  });

  /// The month that is shown.
  final String title;
  final DateTime today;

  /// True while the small month is under the bar.
  final bool isMonthOpen;
  final VoidCallback onMenu;

  /// Opens or closes the small month.
  final VoidCallback onTitle;

  /// The button for open invitations.
  final Widget invitations;
  final VoidCallback onSearch;

  /// Opens the questions to Kevin. Null when Kevin is off.
  final VoidCallback? onKevin;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    final ink = context.palette.ink;
    return _Bar(
      padding: 8,
      children: [
        IconButton(tooltip: 'Menu', icon: const Icon(Icons.menu), onPressed: onMenu),
        const SizedBox(width: 4),
        Expanded(
          child: Align(alignment: Alignment.centerLeft, child: _buildTitle(ink)),
        ),
        invitations,
        IconButton(tooltip: 'Search', icon: const Icon(Icons.search), onPressed: onSearch),
        if (onKevin case final onKevin?)
          IconButton(tooltip: 'Ask Kevin', icon: const KevinMark(size: 28), onPressed: onKevin),
        IconButton(
          tooltip: 'Go to today',
          onPressed: onToday,
          icon: Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border.all(color: ink, width: 2),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '${today.day}',
              textScaler: TextScaler.noScaling,
              style: TextStyle(fontSize: 12, height: 1, fontWeight: FontWeight.w800, color: ink),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTitle(Color ink) => Semantics(
    expanded: isMonthOpen,
    child: TextButton(
      onPressed: onTitle,
      style: TextButton.styleFrom(
        foregroundColor: ink,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Flexible(
            child: Text(
              title,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: calendarFont,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Icon(isMonthOpen ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, size: 20),
        ],
      ),
    ),
  );
}

class _Bar extends StatelessWidget {
  const _Bar({required this.padding, required this.children});

  final double padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    height: 64,
    padding: EdgeInsets.symmetric(horizontal: padding),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.palette.edge)),
    ),
    child: IconTheme.merge(
      data: IconThemeData(color: context.palette.ink),
      child: Row(children: children),
    ),
  );
}

/// A white button with a thin edge and round ends.
class OutlinePill extends StatelessWidget {
  const OutlinePill({super.key, required this.onPressed, required this.child});

  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: palette.card,
        foregroundColor: palette.ink,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        textStyle: const TextStyle(
          fontFamily: calendarFont,
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ).copyWith(side: buttonEdge(palette, palette.edge)),
      child: child,
    );
  }
}

class _KevinPill extends StatelessWidget {
  const _KevinPill({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: palette.card,
        foregroundColor: palette.accent,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.fromLTRB(12, 0, 16, 0),
        textStyle: const TextStyle(
          fontFamily: calendarFont,
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ).copyWith(side: buttonEdge(palette, palette.accent)),
      child: const Row(spacing: 8, children: [KevinMark(size: 28), Text('Ask Kevin')]),
    );
  }
}

class _ViewPicker extends StatelessWidget {
  const _ViewPicker({required this.view, required this.customDays, required this.onView});

  final CalendarView view;
  final int customDays;
  final ValueChanged<CalendarView> onView;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final choice in CalendarView.choices(isWide: true))
        MenuItemButton(
          onPressed: () => onView(choice),
          trailingIcon: choice == view ? const Icon(Icons.check, size: 18) : null,
          child: Text(choice.label(customDays)),
        ),
    ],
    builder: (context, menu, _) => OutlinePill(
      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      child: Row(
        spacing: 8,
        children: [Text(view.label(customDays)), const Icon(Icons.keyboard_arrow_down, size: 18)],
      ),
    ),
  );
}
