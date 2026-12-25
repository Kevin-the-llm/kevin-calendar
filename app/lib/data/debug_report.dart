/// A log to send home, with what the person says about it.
class NewDebugReport {
  const NewDebugReport({
    required this.isAfterCrash,
    required this.appVersion,
    required this.platform,
    required this.note,
    required this.lines,
  });

  final bool isAfterCrash;
  final String appVersion;

  /// Like "android 15", or "web".
  final String platform;

  /// What the person says happened. Can be empty.
  final String note;
  final List<String> lines;

  Map<String, Object?> toJson() => {
    'reason': isAfterCrash ? 'crash' : 'manual',
    'app_version': appVersion,
    'platform': platform,
    'note': note,
    'lines': lines,
  };
}

/// What home made of a [NewDebugReport].
class DebugReport {
  const DebugReport({required this.id, required this.analysis});

  factory DebugReport.fromJson(Map<String, Object?> json) =>
      DebugReport(id: json['id'] as String, analysis: json['analysis'] as String?);

  final String id;

  /// What Kevin thinks went wrong. Null when he could not say.
  final String? analysis;
}
