import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/config/app_config.dart';
import '../core/theme/voltare_theme.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';

class NativeApplicationSheet extends ConsumerStatefulWidget {
  const NativeApplicationSheet({super.key, required this.job, required this.user});

  final JobRecord job;
  final AuthUser user;

  @override
  ConsumerState<NativeApplicationSheet> createState() => _NativeApplicationSheetState();
}

class _NativeApplicationSheetState extends ConsumerState<NativeApplicationSheet> {
  final _form = GlobalKey<FormState>();
  final _preferences = List<String?>.filled(3, null);
  late final _name = TextEditingController(text: widget.user.fullName);
  late final _phone = TextEditingController(text: widget.user.phone);
  late final _college = TextEditingController(text: widget.user.collegeName);
  final _registration = TextEditingController();
  final _degree = TextEditingController();
  List<Map<String, dynamic>> _roles = [];
  String? _recommended;
  String? _mapping;
  String? _error;
  String? _submissionId;
  String? _lastPayload;
  bool _loading = true;
  bool _submitting = false;
  bool _accepted = false;
  bool _verificationRequired = false;
  PlatformFile? _resume;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    for (final controller in [_name, _phone, _college, _registration, _degree]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = AppConfig.demoMode
          ? {
              'roles': [
                {'id': widget.job.jobId, 'title': widget.job.jobTitle, 'company': widget.job.companyName}
              ],
              'primary': {'status': 'matched', 'roleId': widget.job.jobId},
            }
          : (await ref.read(dioClientProvider).raw.get<Map<String, dynamic>>(
              '/api/application-roles',
              queryParameters: {'wixRecordId': widget.job.wixRecordId},
            )).data!;
      if (!mounted) return;
      final roles = (data['roles'] as List).whereType<Map<String, dynamic>>().toList();
      final primary = data['primary'] as Map<String, dynamic>;
      setState(() {
        _roles = roles;
        _recommended = primary['roleId'] as String?;
        _mapping = primary['status'] as String?;
        for (var index = 0; index < _preferences.length; index++) {
          if (!roles.any((role) => role['id'] == _preferences[index])) {
            _preferences[index] = null;
          }
        }
        if (_recommended != null) {
          for (var index = 1; index < 3; index++) {
            if (_preferences[index] == _recommended) _preferences[index] = null;
          }
          _preferences[0] = _recommended;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load roles. Tap Refresh to try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickResume() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom, allowedExtensions: const ['pdf'], withData: true,
    );
    if (!mounted || result == null) return;
    final file = result.files.single;
    if (file.bytes == null || file.size == 0 || file.size > 5 * 1024 * 1024) {
      setState(() => _error = 'Choose a PDF resume of 5 MB or less.');
      return;
    }
    setState(() {
      _resume = file;
      _error = null;
    });
  }

  String _newSubmissionId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (!_accepted || (_resume == null && widget.user.resumeId == null)) {
      setState(() => _error = 'Attach a resume and confirm the disclaimer.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final notifier = ref.read(voltareDataProvider.notifier);
      if (AppConfig.demoMode) {
        final file = _resume;
        if (file != null) {
          await ref.read(authProvider.notifier).uploadResume(
            fileName: file.name, mimeType: 'application/pdf', bytes: file.bytes!,
          );
        }
        await notifier.submitApplication(widget.job);
      } else {
        final body = <String, dynamic>{
          'wixRecordId': widget.job.wixRecordId,
          'name': _name.text.trim(), 'registrationNumber': _registration.text.trim(),
          'phone': _phone.text.trim(), 'collegeName': _college.text.trim(),
          'degree': _degree.text.trim(), 'disclaimerAccepted': _accepted,
          'roles': {
            'first': _preferences[0],
            if (_preferences[1] != null) 'second': _preferences[1],
            if (_preferences[2] != null) 'third': _preferences[2],
          },
          'resume': _resume == null
              ? {'savedResumeId': widget.user.resumeId}
              : {'fileName': _resume!.name, 'contentBase64': base64Encode(_resume!.bytes!)},
        };
        final payload = jsonEncode(body);
        if (_lastPayload != payload) {
          _lastPayload = payload;
          _submissionId = _newSubmissionId();
        }
        final response = await ref.read(dioClientProvider).raw.post<Map<String, dynamic>>(
          '/api/applications', data: {...body, 'submissionId': _submissionId},
          options: Options(receiveTimeout: const Duration(minutes: 3)),
        );
        final results = (response.data?['results'] as List? ?? const []).whereType<Map<String, dynamic>>();
        if (results.any((item) => item['status'] == 'submitted')) {
          await notifier.refreshAll();
        }
        if (results.isEmpty || results.any((item) => item['status'] != 'submitted')) {
          if (!mounted) return;
          setState(() {
            _error = results.map((item) {
              final state = switch (item['status']) {
                'submitted' => 'submitted',
                'already_applied' => 'you already applied',
                'ineligible' => 'no longer available',
                'pending_review' => 'awaiting confirmation',
                _ => item['message']?.toString() ?? 'could not submit',
              };
              return 'Role ${item['rank']}: $state';
            }).join('\n');
            if (_error!.isEmpty) _error = 'No applications were confirmed.';
          });
          return;
        }
      }
      if (mounted) Navigator.of(context).pop(true);
    } on DioException catch (error) {
      if (!mounted) return;
      final data = error.response?.data;
      setState(() {
        _verificationRequired = data is Map && data['error'] == 'EMAIL_VERIFICATION_REQUIRED';
        _error = data is Map && data['message'] is String
            ? data['message'] as String
            : 'The submission could not be confirmed. Retry to check the result.';
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'The submission could not be confirmed. Please retry.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _field(String label, TextEditingController controller, {TextInputType? keyboard}) {
    return TextFormField(
      controller: controller, keyboardType: keyboard, enabled: !_submitting,
      decoration: InputDecoration(labelText: label),
      validator: (value) => (value ?? '').trim().isEmpty ? 'Required' : null,
    );
  }

  Widget _picker(int index) {
    final selected = _preferences[index];
    final options = _roles.where((role) {
      final id = role['id'];
      return id == selected || !_preferences.contains(id);
    }).toList();
    return DropdownButtonFormField<String>(
      key: ValueKey((index, selected)),
      initialValue: selected, isExpanded: true,
      decoration: InputDecoration(labelText: 'Preferred Role ${index + 1}${index == 0 ? '' : ' (optional)'}'),
      items: [
        if (index > 0) const DropdownMenuItem<String>(value: '', child: Text('None')),
        for (final role in options)
          DropdownMenuItem(
            value: role['id'] as String,
            child: Text(
              (role['company'] as String).isEmpty ? role['title'] as String : '${role['title']} · ${role['company']}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: _loading || _submitting || (index == 0 && _recommended != null)
          ? null
          : (value) => setState(() => _preferences[index] = value == '' ? null : value),
      validator: index == 0 ? (value) => value == null ? 'Choose an available role' : null : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final resumeName = _resume?.name ?? widget.user.resumeName;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Application Form', style: VoltareTheme.bodySans(fontSize: 20, fontWeight: FontWeight.w800)),
              Text(widget.job.jobTitle),
              _field('Name', _name),
              _field('Registration Number', _registration),
              TextFormField(initialValue: widget.user.email, readOnly: true, decoration: const InputDecoration(labelText: 'Email')),
              _field('Phone Number', _phone, keyboard: TextInputType.phone),
              _field('College Name', _college),
              _field('Degree', _degree),
              Row(children: [
                const Expanded(child: Text('Role preferences')),
                TextButton(onPressed: _loading || _submitting ? null : _refresh, child: const Text('Refresh')),
              ]),
              if (_loading) const LinearProgressIndicator(),
              if (!_loading && _mapping != null && _mapping != 'matched')
                const Text('This Wix listing has no unique open Teable match. Choose the role you intend to apply for.'),
              for (var i = 0; i < 3; i++) ...[
                _picker(i),
                if (i > 0 && _preferences[i] != null)
                  Text('Alternate resume for Role ${i + 1} is unavailable. The main resume will be used.'),
              ],
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _submitting ? null : _pickResume,
                icon: const Icon(Icons.upload_file_rounded),
                label: Text(resumeName == null ? 'Attach PDF resume' : 'Resume: $resumeName'),
              ),
              if (!AppConfig.demoMode)
                const Text('Recruitment uses your current candidate resume across all applications.'),
              CheckboxListTile(
                value: _accepted, contentPadding: EdgeInsets.zero,
                onChanged: _submitting ? null : (value) => setState(() => _accepted = value ?? false),
                title: const Text('I confirm that my information is accurate and agree to its use for recruitment.'),
              ),
              if (_error != null) Text(_error!, style: const TextStyle(color: VoltareColors.danger)),
              if (_verificationRequired)
                TextButton(
                  onPressed: _submitting ? null : () async {
                    final message = await ref.read(authProvider.notifier).sendCandidateVerification();
                    if (mounted) setState(() => _error = message);
                  },
                  child: const Text('Send verification email'),
                ),
              ElevatedButton(
                onPressed: _loading || _submitting || _roles.isEmpty ? null : _submit,
                child: Text(_submitting ? 'Submitting…' : 'Submit Application'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
