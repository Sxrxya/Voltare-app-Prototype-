import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers/voltare_providers.dart';
import '../services/admin_service.dart';
import '../services/file_saver.dart';

/// Downloads the accounts matching the current filters. The server writes the
/// file and records who exported it.
class UserExport extends ConsumerStatefulWidget {
  const UserExport({
    required this.role,
    this.query = '',
    this.status,
    super.key,
  });

  final String role;
  final String query;
  final String? status;

  @override
  ConsumerState<UserExport> createState() => _UserExportState();
}

class _UserExportState extends ConsumerState<UserExport> {
  bool _busy = false;

  Future<void> _export() async {
    setState(() => _busy = true);
    String? message;
    try {
      final bytes = await ref.read(adminServiceProvider).exportUsers(
            role: widget.role,
            query: widget.query,
            status: widget.status,
          );
      final day = DateTime.now().toIso8601String().substring(0, 10);
      final saved =
          await saveBytes('voltare-${widget.role}-accounts-$day.csv', bytes);
      if (saved) message = 'Export saved. It opens in Excel or Google Sheets.';
    } catch (error) {
      message = adminApiError(error);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
        onPressed: _busy ? null : _export,
        icon: _busy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.download_rounded, size: 18),
        label: const Text('Export accounts'),
      );
}
