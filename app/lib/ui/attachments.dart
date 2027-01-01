// The files at an event: adding and taking away in the editor, and saving one
// from the details.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_api.dart';
import '../data/calendar_file.dart';
import '../data/models.dart';
import '../platform/file_picker.dart';
import 'editor_rows.dart';
import 'look.dart';
import 'widgets.dart';

/// The service takes no more than this.
const _mostAttachments = 20;

/// Like "48 KB" or "2.4 MB".
String fileSizeWords(int bytes) {
  const kilobyte = 1024, megabyte = 1024 * 1024;
  if (bytes >= megabyte) return '${(bytes / megabyte).toStringAsFixed(1)} MB';
  if (bytes >= kilobyte) return '${(bytes / kilobyte).round()} KB';
  return bytes == 1 ? '1 byte' : '$bytes bytes';
}

/// The rows of the editor for the files of an event.
class AttachmentRows extends StatefulWidget {
  const AttachmentRows({
    super.key,
    required this.api,
    required this.attachments,
    required this.onChanged,
  });

  final CalendarApi api;
  final List<Attachment> attachments;
  final ValueChanged<List<Attachment>> onChanged;

  @override
  State<AttachmentRows> createState() => _AttachmentRowsState();
}

class _AttachmentRowsState extends State<AttachmentRows> {
  bool _isUploading = false;

  /// The file goes home right away. The event gets it when it is saved.
  Future<void> _add() async {
    final CalendarFile? file;
    try {
      file = await filePicker.chooseAny();
    } on FileNotReadable {
      if (mounted) showMessage(context, "This file can't be read, or it is larger than 10 MB.");
      return;
    }
    if (file == null || !mounted) return;
    final chosenFile = file;
    setState(() => _isUploading = true);
    final attachment = await callHome(context, () => widget.api.uploadFile(chosenFile));
    if (!mounted) return;
    setState(() => _isUploading = false);
    if (attachment != null) widget.onChanged([...widget.attachments, attachment]);
  }

  void _remove(Attachment attachment) =>
      widget.onChanged([...widget.attachments]..remove(attachment));

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, attachment) in widget.attachments.indexed)
        EditorRow(
          icon: index == 0 ? Icons.attach_file : null,
          trailing: IconButton(
            tooltip: 'Remove ${attachment.name}',
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => _remove(attachment),
          ),
          child: Text(attachment.name, overflow: TextOverflow.ellipsis),
        ),
      if (widget.attachments.length < _mostAttachments)
        EditorRow(
          icon: widget.attachments.isEmpty ? Icons.attach_file : null,
          onTap: _isUploading ? null : _add,
          child: Text(
            _isUploading ? 'Adding the file…' : 'Add a file',
            style: TextStyle(color: context.palette.soft),
          ),
        ),
    ],
  );
}
