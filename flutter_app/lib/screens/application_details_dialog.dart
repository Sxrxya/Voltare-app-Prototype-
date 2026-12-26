import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

import '../services/admin_service.dart';
import '../widgets/voltare_ui.dart';

/// Everything Teable holds for one application, read when the dialog opens.
Future<void> showApplicationDetails(
  BuildContext context,
  Dio api,
  Map<String, dynamic> row, {
  VoidCallback? onDownloadResume,
}) {
  final id = Uri.encodeComponent('${row['applicationId']}');
  final details = api.get<Map<String, dynamic>>('/api/admin/applications/$id');
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('${row['candidateName']} · ${row['jobTitleSnapshot']}'),
      scrollable: true,
      content: SizedBox(
        width: 640,
        child: FutureBuilder(
          future: details,
          builder: (context, snapshot) {
            if (snapshot.hasError) return Text(adminApiError(snapshot.error!));
            if (!snapshot.hasData) return const LinearProgressIndicator();
            final sections =
                (snapshot.data!.data?['sections'] as List? ?? []).cast<Map>();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _line('Candidate sees', '${row['applicationStatus'] ?? ''}'),
                for (final section in sections) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 18, bottom: 4),
                    child: Text('${section['title']}',
                        style: Theme.of(context).textTheme.titleMedium),
                  ),
                  const Divider(height: 1),
                  for (final field in (section['fields'] as List).cast<Map>())
                    _line('${field['label']}', '${field['value']}'),
                ],
              ],
            );
          },
        ),
      ),
      actions: [
        if (onDownloadResume != null)
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              onDownloadResume();
            },
            child: const Text('Download resume'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

final _timestamp = RegExp(r'^\d{4}-\d{2}-\d{2}T');

Widget _line(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      // A dialog measures its content first, which LayoutBuilder cannot do.
      child: Builder(builder: (context) {
        final name =
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600));
        final text = SelectableText(value.isEmpty
            ? 'Not set'
            : _timestamp.hasMatch(value)
                ? formatShortDate(value)
                : value);
        return MediaQuery.sizeOf(context).width < 560
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [name, text],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 210, child: name),
                  const SizedBox(width: 12),
                  Expanded(child: text),
                ],
              );
      }),
    );
