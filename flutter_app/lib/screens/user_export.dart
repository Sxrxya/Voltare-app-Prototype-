import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:excel/excel.dart' as x;
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models/admin_models.dart';

/// Exports the currently filtered admin account list as CSV or XLSX.
class UserExport extends StatelessWidget {
  const UserExport(this.results, {super.key});
  final Future<List<AdminManagedUser>> results;

  // Spreadsheet apps execute cells starting with these characters as formulas.
  static String _safe(String value) =>
      RegExp(r'^\s*[=+@\-]').hasMatch(value) ? "'$value" : value;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
        tooltip: 'Export accounts',
        itemBuilder: (_) => [
          for (final ext in ['csv', 'xlsx'])
            PopupMenuItem(value: ext, child: Text(ext.toUpperCase())),
        ],
        onSelected: (ext) async {
          try {
            final users = await results;
            final rows = [
              ['Candidate ID', 'Name', 'Email', 'Role', 'College', 'Status'],
              for (final u in users)
                [u.candidateUniqueId, u.fullName, u.email, u.role, u.collegeName, u.status]
                    .map(_safe)
                    .toList(),
            ];
            List<int> bytes;
            if (ext == 'xlsx') {
              final book = x.Excel.createExcel();
              final sheet = book[book.getDefaultSheet()!];
              for (final row in rows) {
                sheet.appendRow(row.map(x.TextCellValue.new).toList());
              }
              bytes = book.encode()!;
            } else {
              bytes = utf8.encode(const ListToCsvConverter().convert(rows));
            }
            if (!context.mounted) return;
            await FilePicker.platform.saveFile(
                fileName: 'voltare-accounts.$ext', bytes: Uint8List.fromList(bytes));
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Could not export these accounts.')));
            }
          }
        },
        child: const Padding(
            padding: EdgeInsets.all(12), child: Text('Export filtered accounts')),
      );
}
