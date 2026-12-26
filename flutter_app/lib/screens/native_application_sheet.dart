import 'dart:async';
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
import '../services/dio_client.dart';
import '../widgets/voltare_loading.dart';

class NativeApplicationSheet extends ConsumerStatefulWidget {
  const NativeApplicationSheet(
      {super.key, required this.job, required this.user});

  final JobRecord job;
  final AuthUser user;

  @override
  ConsumerState<NativeApplicationSheet> createState() =>
      _NativeApplicationSheetState();
}

class _NativeApplicationSheetState
    extends ConsumerState<NativeApplicationSheet> {
  final _form = GlobalKey<FormState>();
  final _scroll = ScrollController();
  final _preferences = List<String?>.filled(3, null);
  late final _name = TextEditingController(text: widget.user.fullName);
  late final _phone = TextEditingController(text: widget.user.phone);
  late final _college =
      TextEditingController(text: widget.user.collegeName ?? '');
  final _registration = TextEditingController();
  late final _degree = TextEditingController(text: widget.user.degree ?? '');
  List<Map<String, dynamic>> _roles = [];
  String? _recommended;
  String? _mapping;
  String? _error;
  /// Heads [_error] when a submission, rather than a form check, went wrong.
  String? _failureTitle;
  String? _submissionId;
  String? _lastPayload;
  bool _loading = true;
  /// Stays true after success: the sheet is closing and takes no more input.
  bool _submitting = false;
  bool _submitted = false;
  bool _closed = false;
  bool _accepted = false;
  bool _verificationRequired = false;
  PlatformFile? _resume;
  Map<String, dynamic>? _recordResume;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _phone,
      _college,
      _registration,
      _degree
    ]) {
      controller.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  /// Progress, errors, Retry and success are the last items, often below the fold.
  void _revealOutcome() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(end);
      } else {
        _scroll.animateTo(
          end,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
      _failureTitle = null;
    });
    try {
      final data = AppConfig.demoMode
          ? {
              'roles': [
                {
                  'id': widget.job.jobId,
                  'title': widget.job.jobTitle,
                  'company': widget.job.companyName
                }
              ],
              'primary': {'status': 'matched', 'roleId': widget.job.jobId},
            }
          : (await ref.read(dioClientProvider).raw.get<Map<String, dynamic>>(
                    '/api/application-roles',
                    queryParameters: {'wixRecordId': widget.job.wixRecordId},
                    options: VoltareDioClient.inlineErrors(),
                  ))
              .data!;
      if (!mounted) return;
      final applicant = data['applicant'];
      if (applicant is Map<String, dynamic>) _prefill(applicant);
      final roles =
          (data['roles'] as List).whereType<Map<String, dynamic>>().toList();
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
      if (mounted) {
        setState(
          () => _error = 'Could not load roles. Tap Refresh to try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Website candidates see the details recruitment already holds. Anything the
  /// candidate has typed or saved in their profile is left alone.
  void _prefill(Map<String, dynamic> applicant) {
    void fill(TextEditingController field, String key, {String? replacing}) {
      final known = (applicant[key] ?? '').toString().trim();
      final current = field.text.trim();
      if (known.isNotEmpty &&
          (current.isEmpty || current == replacing?.trim())) {
        field.text = known;
      }
    }

    fill(_name, 'name', replacing: widget.user.fullName);
    fill(_registration, 'registrationNumber');
    fill(_phone, 'phone');
    fill(_college, 'collegeName');
    fill(_degree, 'degree', replacing: widget.user.degree);
    _recordResume = applicant['resume'] as Map<String, dynamic>?;
  }

  bool get _hasResume =>
      _resume != null || widget.user.resumeId != null || _recordResume != null;

  Map<String, dynamic> get _resumePayload {
    if (_resume != null) {
      return {
        'fileName': _resume!.name,
        'contentBase64': base64Encode(_resume!.bytes!)
      };
    }
    if (widget.user.resumeId != null) {
      return {'savedResumeId': widget.user.resumeId};
    }
    return {'recordResumeId': _recordResume!['id']};
  }

  String _roleName(Object? id) {
    for (final role in _roles) {
      if (role['id'] == id) return role['title'].toString();
    }
    return 'Selected role';
  }

  Future<void> _pickResume() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
      withData: true,
    );
    if (!mounted || result == null) return;
    final file = result.files.single;
    if (file.bytes == null || file.size == 0 || file.size > 5 * 1024 * 1024) {
      setState(() {
        _failureTitle = null;
        _error = 'Choose a PDF resume of 5 MB or less.';
      });
      return;
    }
    setState(() {
      _resume = file;
      _error = null;
      _failureTitle = null;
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

  void _closeAfterSuccess() {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(true);
  }

  Future<void> _submit() async {
    if (_submitting || !_form.currentState!.validate()) return;
    if (!_accepted || !_hasResume) {
      setState(() {
        _failureTitle = null;
        _error = 'Attach a resume and confirm the disclaimer.';
      });
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
      _failureTitle = null;
    });
    _revealOutcome();
    const notSubmitted = 'Your application could not be submitted';
    try {
      final notifier = ref.read(voltareDataProvider.notifier);
      if (AppConfig.demoMode) {
        final file = _resume;
        if (file != null) {
          await ref.read(authProvider.notifier).uploadResume(
                fileName: file.name,
                mimeType: 'application/pdf',
                bytes: file.bytes!,
              );
        }
        await notifier.submitApplication(widget.job);
      } else {
        final body = <String, dynamic>{
          'wixRecordId': widget.job.wixRecordId,
          'name': _name.text.trim(),
          'registrationNumber': _registration.text.trim(),
          'phone': _phone.text.trim(),
          'collegeName': _college.text.trim(),
          'degree': _degree.text.trim(),
          'disclaimerAccepted': _accepted,
          'roles': {
            'first': _preferences[0],
            if (_preferences[1] != null) 'second': _preferences[1],
            if (_preferences[2] != null) 'third': _preferences[2],
          },
          'resume': _resumePayload,
        };
        final payload = jsonEncode(body);
        if (_lastPayload != payload) {
          _lastPayload = payload;
          _submissionId = _newSubmissionId();
        }
        final response =
            await ref.read(dioClientProvider).raw.post<Map<String, dynamic>>(
                  '/api/applications',
                  data: {...body, 'submissionId': _submissionId},
                  options: VoltareDioClient.inlineErrors(
                    receiveTimeout: const Duration(minutes: 3),
                  ),
                );
        final results = (response.data?['results'] as List? ?? const [])
            .whereType<Map<String, dynamic>>();
        // Show confirmed rows at once, then reload the full history without
        // holding back the result.
        notifier.addApplications(results
            .where((item) => item['status'] == 'submitted')
            .map((item) => item['application'])
            .whereType<Map<String, dynamic>>()
            .map(ApplicationRecord.fromJson));
        unawaited(notifier.refreshAll());
        if (results.isEmpty ||
            results.any((item) => item['status'] != 'submitted')) {
          if (!mounted) return;
          setState(() {
            _failureTitle = results.any((item) => item['status'] == 'submitted')
                ? 'Some roles were not submitted'
                : results.any((item) => item['status'] == 'pending_review')
                    ? 'Your application is not confirmed yet'
                    : notSubmitted;
            _error = results.map((item) {
              final state = switch (item['status']) {
                'submitted' => 'submitted',
                'already_applied' => 'you have already applied for this role',
                'ineligible' => 'no longer accepting applications',
                'pending_review' =>
                  'not confirmed yet. Wait two minutes, then submit again to check',
                _ => item['message']?.toString() ?? 'could not submit',
              };
              return '${_roleName(item['roleId'])}: $state';
            }).join('\n');
            if (_error!.isEmpty) _error = 'No applications were confirmed.';
          });
          return;
        }
      }
      if (mounted) setState(() => _submitted = true);
    } on DioException catch (error) {
      if (!mounted) return;
      final data = error.response?.data;
      setState(() {
        _failureTitle = notSubmitted;
        _verificationRequired =
            data is Map && data['error'] == 'EMAIL_VERIFICATION_REQUIRED';
        _error = data is Map && data['message'] is String
            ? data['message'] as String
            : error.response?.statusCode == 429
                ? 'Too many requests. Wait a minute, then submit again.'
                : 'The submission could not be confirmed. Submit again to check it. You will not be entered twice.';
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _failureTitle = notSubmitted;
          _error = 'The submission could not be confirmed. Please retry.';
        });
      }
    } finally {
      if (mounted) {
        if (!_submitted) setState(() => _submitting = false);
        _revealOutcome();
      }
    }
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    TextInputType? keyboard,
    IconData? icon,
    String? hint,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboard,
        enabled: !_submitting,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          filled: true,
          fillColor: Colors.white,
          prefixIcon: icon == null
              ? null
              : Icon(icon, size: 18, color: VoltareColors.maroon),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: VoltareColors.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: VoltareColors.border),
          ),
        ),
        validator: (value) => (value ?? '').trim().isEmpty ? 'Required' : null,
      ),
    );
  }

  Widget _sectionCard({
    required String step,
    required String title,
    String? subtitle,
    Widget? trailing,
    required List<Widget> children,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: VoltareColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: VoltareColors.maroon,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  step,
                  style: VoltareTheme.bodySans(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: VoltareTheme.bodySans(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: VoltareColors.ink,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        style: VoltareTheme.bodySans(
                          fontSize: 11.5,
                          color: VoltareColors.inkSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }

  Widget _picker(int index) {
    final selected = _preferences[index];
    final options = _roles.where((role) {
      final id = role['id'];
      return id == selected || !_preferences.contains(id);
    }).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DropdownButtonFormField<String>(
        key: ValueKey((index, selected)),
        initialValue: selected,
        isExpanded: true,
        decoration: InputDecoration(
          labelText:
              'Preferred Role ${index + 1}${index == 0 ? ' *' : ' (optional)'}',
          filled: true,
          fillColor: VoltareColors.cream,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: VoltareColors.border),
          ),
        ),
        items: [
          if (index > 0)
            const DropdownMenuItem<String>(value: '', child: Text('None')),
          for (final role in options)
            DropdownMenuItem(
              value: role['id'] as String,
              child: Text(
                (role['company'] as String).isEmpty
                    ? role['title'] as String
                    : '${role['title']} · ${role['company']}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged:
            _loading || _submitting || (index == 0 && _recommended != null)
                ? null
                : (value) => setState(
                      () => _preferences[index] = value == '' ? null : value,
                    ),
        validator: index == 0
            ? (value) => value == null ? 'Choose an available role' : null
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final resumeName = _resume?.name ??
        widget.user.resumeName ??
        _recordResume?['name']?.toString();
    // Closing mid-request would hide the outcome and invite a second attempt.
    // The sheet's own drag-to-close ignores PopScope, so absorb that too.
    return PopScope(
      canPop: !_submitting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _submitted) _closeAfterSuccess();
      },
      child: GestureDetector(
        onVerticalDragUpdate: _submitting ? (_) {} : null,
        child: Container(
          decoration: const BoxDecoration(
            color: VoltareColors.cream,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: EdgeInsets.fromLTRB(
            18,
            12,
            18,
            24 + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: SingleChildScrollView(
            controller: _scroll,
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: VoltareColors.border,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(16),
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: VoltareColors.maroon,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Voltare Application Form',
                          style: VoltareTheme.brandSerif(
                            fontSize: 22,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${widget.job.jobTitle} · ${widget.job.companyName}',
                          style: VoltareTheme.bodySans(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(alpha: 0.9),
                          ),
                        ),
                      ],
                    ),
                  ),
                  _sectionCard(
                    step: '1',
                    title: 'Candidate Details',
                    subtitle: 'Pre-filled from your Voltare profile',
                    children: [
                      _field('Full Name *', _name,
                          icon: Icons.person_outline_rounded),
                      _field(
                        'College Registration / Roll No. *',
                        _registration,
                        icon: Icons.badge_outlined,
                        hint: 'e.g. 22CS104',
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: TextFormField(
                          initialValue: widget.user.email,
                          readOnly: true,
                          decoration: InputDecoration(
                            labelText: 'Verified Email',
                            filled: true,
                            fillColor: VoltareColors.cream,
                            prefixIcon: const Icon(
                              Icons.mail_outline_rounded,
                              size: 18,
                              color: VoltareColors.maroon,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide:
                                  const BorderSide(color: VoltareColors.border),
                            ),
                          ),
                        ),
                      ),
                      _field(
                        'Phone Number *',
                        _phone,
                        keyboard: TextInputType.phone,
                        icon: Icons.phone_outlined,
                      ),
                      _field(
                        'College Name *',
                        _college,
                        icon: Icons.account_balance_outlined,
                      ),
                      _field(
                        'Degree *',
                        _degree,
                        icon: Icons.school_outlined,
                        hint: 'B.tech / B.E / Bsc / BCA / B.com / B.arch / BA',
                      ),
                    ],
                  ),
                  _sectionCard(
                    step: '2',
                    title: 'Role Preferences',
                    subtitle: 'Synced live from Voltare recruitment roles',
                    trailing: TextButton.icon(
                      onPressed: _loading || _submitting ? null : _refresh,
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Refresh'),
                    ),
                    children: [
                      if (_loading) ...[
                        const LinearProgressIndicator(),
                        const SizedBox(height: 10),
                      ],
                      if (!_loading &&
                          _mapping != null &&
                          _mapping != 'matched')
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(
                            'This opening is unavailable. Refresh to check its status.',
                            style: VoltareTheme.bodySans(
                              fontSize: 12,
                              color: VoltareColors.inkSecondary,
                            ),
                          ),
                        ),
                      for (var i = 0; i < 3; i++) _picker(i),
                    ],
                  ),
                  _sectionCard(
                    step: '3',
                    title: 'Resume & Declaration',
                    subtitle: 'PDF up to 5 MB',
                    children: [
                      OutlinedButton.icon(
                        onPressed: _submitting ? null : _pickResume,
                        icon: const Icon(Icons.upload_file_rounded),
                        label: Text(
                          resumeName == null
                              ? 'Attach PDF Resume *'
                              : 'Resume: $resumeName',
                        ),
                      ),
                      if (!AppConfig.demoMode) ...[
                        const SizedBox(height: 6),
                        Text(
                          widget.user.resumeId == null && _recordResume != null
                              ? 'Uses the resume from your earlier Voltare application unless you attach a new PDF.'
                              : 'Uses your saved Voltare resume unless you attach a new PDF.',
                          style: VoltareTheme.bodySans(
                            fontSize: 11.5,
                            color: VoltareColors.inkSecondary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Material(
                        type: MaterialType.transparency,
                        child: CheckboxListTile(
                          value: _accepted,
                          contentPadding: EdgeInsets.zero,
                          activeColor: VoltareColors.maroon,
                          onChanged: _submitting
                              ? null
                              : (value) =>
                                  setState(() => _accepted = value ?? false),
                          title: Text(
                            'I confirm that my details are accurate and consent to their use for Voltare recruitment.',
                            style: VoltareTheme.bodySans(fontSize: 12.5),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_error != null)
                    Container(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: VoltareColors.maroonSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Semantics(
                        liveRegion: true,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_failureTitle != null) ...[
                              Text(
                                _failureTitle!,
                                style: VoltareTheme.bodySans(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: VoltareColors.danger,
                                ),
                              ),
                              const SizedBox(height: 4),
                            ],
                            Text(
                              _error!,
                              style: VoltareTheme.bodySans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: VoltareColors.danger,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (_verificationRequired)
                    TextButton(
                      onPressed: _submitting
                          ? null
                          : () async {
                              final message = await ref
                                  .read(authProvider.notifier)
                                  .sendCandidateVerification();
                              if (mounted) {
                                setState(() {
                                  _failureTitle = null;
                                  _error = message;
                                });
                              }
                            },
                      child: const Text('Send verification email'),
                    ),
                  if (_submitted)
                    ApplicationSubmissionSuccess(onShown: _closeAfterSuccess)
                  else if (_submitting)
                    const ApplicationSubmissionProgress()
                  else
                    ElevatedButton(
                      onPressed:
                          _loading || _roles.isEmpty || _mapping != 'matched'
                              ? null
                              : _submit,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        _failureTitle == null ? 'Submit Application' : 'Retry',
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
