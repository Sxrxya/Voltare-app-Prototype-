import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/config/app_config.dart';
import '../core/theme/voltare_theme.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';

Future<JobRecord?> showJobEditorSheet(
  BuildContext context,
  WidgetRef ref, {
  JobRecord? existing,
}) {
  return showModalBottomSheet<JobRecord>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => _JobEditorBody(existing: existing),
  );
}

class _JobEditorBody extends ConsumerStatefulWidget {
  const _JobEditorBody({this.existing});

  final JobRecord? existing;

  @override
  ConsumerState<_JobEditorBody> createState() => _JobEditorBodyState();
}

class _JobEditorBodyState extends ConsumerState<_JobEditorBody> {
  static const _domains = [
    'Engineering',
    'Product',
    'Data & AI',
    'Design',
    'Finance',
    'Operations',
  ];
  static const _jobTypes = ['Full-time', 'Internship', 'Hybrid', 'Remote'];

  late final TextEditingController _titleCtrl;
  late final TextEditingController _companyCtrl;
  late final TextEditingController _locationCtrl;
  late final TextEditingController _compCtrl;
  late final TextEditingController _expCtrl;
  late final TextEditingController _summaryCtrl;
  late final TextEditingController _bulletsCtrl;
  late final TextEditingController _applyUrlCtrl;
  late final TextEditingController _closingDateCtrl;

  late String _domain;
  late String _jobType;
  late bool _isOpen;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _titleCtrl = TextEditingController(text: e?.jobTitle ?? '');
    _companyCtrl = TextEditingController(text: AppConfig.demoMode ? e?.companyName ?? '' : e?.jobId ?? '');
    _locationCtrl = TextEditingController(text: e?.location ?? 'Bengaluru, IN');
    _compCtrl = TextEditingController(text: e?.compensation ?? '₹14–18 LPA');
    _expCtrl = TextEditingController(text: e?.experience ?? '0–2 Years');
    _summaryCtrl = TextEditingController(text: e?.summary ?? '');
    _bulletsCtrl = TextEditingController(
      text: e?.sections.map((s)=>['## ${s.heading}',...s.paragraphs,...s.bullets].join('\n')).join('\n\n')??'',
    );
    _applyUrlCtrl = TextEditingController(
      text: e?.applyLink ?? '',
    );
    _closingDateCtrl = TextEditingController(
      text: e?.closingDate ?? '2027-02-28',
    );

    _domain = e != null && _domains.contains(e.domain) ? e.domain : 'Engineering';
    _jobType = e != null && _jobTypes.contains(e.jobType) ? e.jobType : 'Full-time';
    _isOpen = e?.isOpen ?? true;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _companyCtrl.dispose();
    _locationCtrl.dispose();
    _compCtrl.dispose();
    _expCtrl.dispose();
    _summaryCtrl.dispose();
    _bulletsCtrl.dispose();
    _applyUrlCtrl.dispose();
    _closingDateCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    final company = _companyCtrl.text.trim();
    final summary = _summaryCtrl.text.trim();
    if (title.isEmpty || company.isEmpty || (summary.isEmpty && _bulletsCtrl.text.trim().isEmpty)) {
      setState(() => _error = 'Enter a title, company or job ID, and summary.');
      return;
    }

    final applyUrl = _applyUrlCtrl.text.trim();
    if (applyUrl.isNotEmpty && !AppConfig.isSafeApplyUrl(applyUrl)) {
      setState(
        () => _error =
            'Apply URL must be an HTTPS Fillout or Voltare link (${AppConfig.allowedApplyDomains.join(', ')}).',
      );
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final sections=<JobDescriptionSection>[];
      String heading='Key Responsibilities';
      var lines=<String>[];
      void flush(){
        if(lines.isNotEmpty)sections.add(JobDescriptionSection(heading:heading,bullets:lines));
        lines=<String>[];
      }
      for(final line in _bulletsCtrl.text.split('\n').map((s)=>s.trim()).where((s)=>s.isNotEmpty)){
        if(line.startsWith('## ')){flush();heading=line.substring(3).trim();}
        else{lines.add(line);}
      }
      flush();
      final user = ref.read(authProvider).user;

      if (widget.existing == null) {
        final now = DateTime.now();
        final idSeed = now.millisecondsSinceEpoch;
        final draft = JobRecord(
          wixRecordId: 'wix_$idSeed',
          jobId: AppConfig.demoMode ? 'VLT-${idSeed % 10000}' : company,
          jobTitle: title,
          companyName: company,
          domain: _domain,
          location: _locationCtrl.text.trim(),
          jobType: _jobType,
          compensation: _compCtrl.text.trim(),
          experience: _expCtrl.text.trim(),
          summary: summary,
          sections: sections,
          applyLink: applyUrl,
          isApplyLinkValid: AppConfig.isSafeApplyUrl(applyUrl),
          isOpen: _isOpen,
          closingDate: _closingDateCtrl.text.trim().isEmpty
              ? '2027-02-28'
              : _closingDateCtrl.text.trim(),
          postedAt: now.toIso8601String(),
          source: AppConfig.demoMode ? 'demo_cms' : 'wix_cms',
          createdByUserId: user?.id,
        );
        final created =
            await ref.read(voltareDataProvider.notifier).createJob(draft);
        if (mounted) Navigator.of(context).pop(created);
      } else {
        final updated = widget.existing!.copyWith(
          jobTitle: title,
          companyName: company,
          domain: _domain,
          location: _locationCtrl.text.trim(),
          jobType: _jobType,
          compensation: _compCtrl.text.trim(),
          experience: _expCtrl.text.trim(),
          summary: summary,
          sections: sections,
          applyLink: applyUrl,
          isApplyLinkValid: AppConfig.isSafeApplyUrl(applyUrl),
          isOpen: _isOpen,
          closingDate: _closingDateCtrl.text.trim(),
        );
        final saved =
            await ref.read(voltareDataProvider.notifier).updateJob(updated);
        if (mounted) Navigator.of(context).pop(saved);
      }
    } catch (e) {
      setState(() {
        _saving = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: VoltareColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              widget.existing == null ? 'Publish New Role' : 'Edit Job Posting',
              style: VoltareTheme.brandSerif(fontSize: 26),
            ),
            const SizedBox(height: 4),
            Text(
              'Changes sync directly to the Candidate Jobs feed and backup ledger.',
              style: VoltareTheme.bodySans(
                fontSize: 12.5,
                color: VoltareColors.inkSecondary,
              ),
            ),
            const SizedBox(height: 14),
            if (_error != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: VoltareColors.dangerBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _error!,
                  style: VoltareTheme.bodySans(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: VoltareColors.danger,
                  ),
                ),
              ),
            ],
            TextField(
              controller: _titleCtrl,
              decoration: const InputDecoration(labelText: 'Job Title *'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _companyCtrl,
              readOnly:!AppConfig.demoMode&&widget.existing!=null,
              decoration: const InputDecoration(labelText:AppConfig.demoMode?'Company Name *':'Open Teable Job ID *'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _domain,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Domain'),
                    items: _domains
                        .map(
                          (d) => DropdownMenuItem(
                            value: d,
                            child: Text(d, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => _domain = v ?? _domain),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _jobType,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Job Type'),
                    items: _jobTypes
                        .map(
                          (t) => DropdownMenuItem(
                            value: t,
                            child: Text(t, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => _jobType = v ?? _jobType),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _locationCtrl,
                    decoration: const InputDecoration(labelText: 'Location'),
                  ),
                ),
                if(AppConfig.demoMode)Expanded(
                  child: TextField(
                    controller: _compCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Compensation'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if(AppConfig.demoMode)Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _expCtrl,
                    decoration: const InputDecoration(labelText: 'Experience'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _closingDateCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Closing Date (YYYY-MM-DD)',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _summaryCtrl,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Introduction (optional)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _bulletsCtrl,
              onTapOutside:(_)=>FocusScope.of(context).unfocus(),
              maxLines: 8,
              decoration: const InputDecoration(
                labelText: 'Sections · start each heading with ## ',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _applyUrlCtrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Fillout Apply URL (HTTPS)',
                hintText: 'https://forms.fillout.com/t/...',
              ),
            ),
            const SizedBox(height: 8),
            if(AppConfig.demoMode)SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Open for Candidate Applications',
                style: VoltareTheme.bodySans(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              activeTrackColor: VoltareColors.maroon,
              value: _isOpen,
              onChanged: (v) => setState(() => _isOpen = v),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: Text(
                _saving
                    ? 'Saving...'
                    : widget.existing == null
                        ? 'Create & Publish Job'
                        : 'Save Job Changes',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
