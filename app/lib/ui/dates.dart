// Dates and times in words.

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// Like "December".
String monthName(DateTime day) => _monthNames[day.month - 1];

/// Like "December 2026".
String monthAndYear(DateTime day) => '${monthName(day)} ${day.year}';
