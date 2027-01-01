import 'package:material_ui/material_ui.dart';

import 'look.dart';

/// A question above the days of the calendar, with No and [yes].
class BannerQuestion extends StatelessWidget {
  const BannerQuestion({
    super.key,
    required this.words,
    required this.yes,
    required this.onYes,
    required this.onNo,
  });

  final String words, yes;
  final VoidCallback onYes, onNo;

  @override
  Widget build(BuildContext context) {
    final ink = context.palette.tintInk;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: context.palette.tint,
        border: Border(bottom: BorderSide(color: context.palette.edge)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      // The buttons go below the words where there is no room beside them.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Text(
            words,
            style: TextStyle(color: ink, fontWeight: FontWeight.w700),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(onPressed: onNo, child: const Text('No')),
              TextButton(onPressed: onYes, child: Text(yes)),
            ],
          ),
        ],
      ),
    );
  }
}
