import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'calendar_view.dart';
import 'look.dart';

/// The bar along the top of a wide screen.
class WideTopBar extends StatelessWidget {
  const WideTopBar({
    super.key,
    required this.title,
    required this.view,
    required this.onMenu,
    required this.onToday,
    required this.onStep,
    required this.onView,
    required this.onSettings,
  });

  /// The months that are shown.
  final String title;
  final CalendarView view;
  final VoidCallback onMenu;
  final VoidCallback onToday;

  /// Goes this many periods forward, or back when negative.
  final ValueChanged<int> onStep;
  final ValueChanged<CalendarView> onView;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final period = view.label.toLowerCase();
    return _Bar(
      padding: 20,
      children: [
        IconButton(tooltip: 'Menu', icon: const Icon(Icons.menu), onPressed: onMenu),
        const SizedBox(width: 12),
        const SizedBox(
          width: 172,
          child: Text(appTitle, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(width: 12),
        OutlinePill(onPressed: onToday, child: const Text('Today')),
        const SizedBox(width: 12),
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
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
        ),
        _ViewPicker(view: view, onView: onView),
        const SizedBox(width: 12),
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
    required this.onMenu,
    required this.onToday,
  });

  /// The month that is shown.
  final String title;
  final DateTime today;
  final VoidCallback onMenu;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    final ink = context.palette.ink;
    return _Bar(
      padding: 8,
      children: [
        IconButton(tooltip: 'Menu', icon: const Icon(Icons.menu), onPressed: onMenu),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
        ),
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
        side: BorderSide(color: palette.edge),
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        textStyle: const TextStyle(
          fontFamily: calendarFont,
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ),
      child: child,
    );
  }
}

class _ViewPicker extends StatelessWidget {
  const _ViewPicker({required this.view, required this.onView});

  final CalendarView view;
  final ValueChanged<CalendarView> onView;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final choice in CalendarView.values)
        MenuItemButton(
          onPressed: () => onView(choice),
          trailingIcon: choice == view ? const Icon(Icons.check, size: 18) : null,
          child: Text(choice.label),
        ),
    ],
    builder: (context, menu, _) => OutlinePill(
      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      child: Row(
        spacing: 8,
        children: [Text(view.label), const Icon(Icons.keyboard_arrow_down, size: 18)],
      ),
    ),
  );
}
