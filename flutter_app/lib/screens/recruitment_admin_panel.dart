import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/admin_models.dart';
import '../providers/voltare_providers.dart';
import '../services/admin_service.dart';
import '../services/file_saver.dart';
import '../widgets/admin_search_field.dart';
import '../widgets/voltare_ui.dart';
import 'application_details_dialog.dart';

/// The pages of the recruitment panel and the module each belongs to.
const recruitmentSections = {
  'Applications': 'applications',
  'Role mappings': 'jobs',
  'VCI': 'vci',
  'Identity reviews': 'candidates',
  'Roster approvals': 'colleges',
};

class RecruitmentAdminPanel extends ConsumerStatefulWidget {
  const RecruitmentAdminPanel({this.initialSection = 'Applications', super.key});

  final String initialSection;

  @override
  ConsumerState<RecruitmentAdminPanel> createState() => _RecruitmentAdminPanelState();
}

class _RecruitmentAdminPanelState extends ConsumerState<RecruitmentAdminPanel> {
  Dio get _api => ref.read(dioClientProvider).raw;
  late Future<Map<String, dynamic>> _future;
  late final _sections = recruitmentSections.keys
      .where((section) => adminCan(ref, recruitmentSections[section]!)).toList();
  late String _section = _sections.contains(widget.initialSection)
      ? widget.initialSection : _sections.firstOrNull ?? widget.initialSection;
  bool get _mayEdit => adminCan(ref, recruitmentSections[_section]!, 'edit');
  int _offset = 0;
  bool _working = false;
  String _uid = '';
  String _person = '';
  final _search = TextEditingController();
  List<AdminManagedUser>? _people;
  Map<String, dynamic>? _vci;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _load() async {
    if (_section == 'VCI') return {};
    if (_section == 'Identity reviews' || _section == 'Roster approvals') {
      final result = await _api.get<Map<String, dynamic>>(
          _section == 'Identity reviews' ? '/api/admin/identity-reviews' : '/api/admin/roster');
      return result.data ?? {};
    }
    final result = await _api.get<Map<String, dynamic>>(
      _section == 'Applications' ? '/api/admin/applications' : '/api/admin/role-mappings',
      queryParameters: _section == 'Applications'
          ? {'offset': _offset, if (_search.text.trim().isNotEmpty) 'query': _search.text.trim()} : null,
    );
    return result.data ?? {};
  }

  void _reload() => setState(() { _future = _load(); });

  void _open(String section) {
    _search.clear();
    _people = null;
    _offset = 0;
    _section = section;
    _future = _load();
  }

  /// Applications are searched in Teable and people in the accounts list; the
  /// other pages are already loaded in full and filter on screen.
  void _runSearch() {
    if (_section == 'Applications') {
      _offset = 0;
      _reload();
    } else if (_section == 'VCI' && _search.text.trim().isNotEmpty) {
      _action(() async {
        final found = await ref.read(adminServiceProvider).loadUsers(role: 'candidate', query: _search.text);
        if (mounted) setState(() => _people = found);
      }, reload: false);
    } else {
      setState(() => _people = null);
    }
  }

  Future<void> _action(Future<void> Function() perform, {bool reload = true}) async {
    if (_working) return;
    setState(() => _working = true);
    try {
      await perform();
      if (mounted && reload) _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(adminApiError(error))),
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _setDecision(Map<String, dynamic> row, Map<String, dynamic> decisions) async {
    const labels = {'screening': 'Screening Decision', 'round1': 'Round 1 Result', 'round2': 'Round 2 Result'};
    final results = row['results'] as Map? ?? {};
    String current(String round) => '${results[round] ?? ''}';
    var round = const {'Round 1': 'round1', 'Round 2': 'round2'}[row['stage']] ?? 'screening';
    var result = current(round);
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, update) => AlertDialog(
        title: const Text('Set selection decision'),
        scrollable: true,
        content: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${row['candidateName']} · ${row['jobTitleSnapshot']}'),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final key in decisions.keys)
              ChoiceChip(label: Text(labels[key] ?? key), selected: round == key,
                onSelected: (_) => update(() { round = key; result = current(key); })),
          ]),
          const Divider(),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final option in ['', ...(decisions[round] as List).cast<String>()])
              ChoiceChip(label: Text(option.isEmpty ? 'Not decided' : option), selected: result == option,
                onSelected: (_) => update(() => result = option)),
          ]),
          const SizedBox(height: 12),
          const Text('This is saved to Teable. The candidate can see it and is notified in the app.'),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: result == current(round) ? null : () => Navigator.pop(ctx, true),
            child: const Text('Save decision')),
        ],
      )),
    );
    if (save != true) return;
    await _api.patch('/api/admin/applications/${Uri.encodeComponent(row['applicationId'] as String)}/decision',
      data: {'round': round, 'result': result.isEmpty ? null : result, 'previous': current(round)});
  }

  Future<void> _downloadResume(Map<String, dynamic> row) async {
    final id = Uri.encodeComponent(row['applicationId'] as String);
    final response = await _api.get<List<int>>('/api/admin/applications/$id/resume',
      options: Options(responseType: ResponseType.bytes));
    final bytes = response.data;
    if (bytes != null) {
      await saveBytes(
        (row['resumeName'] as String?)?.isNotEmpty == true
            ? row['resumeName'] as String : 'resume.pdf',
        Uint8List.fromList(bytes),
      );
    }
  }

  void _showDetails(Map<String, dynamic> row) => showApplicationDetails(context, _api, row,
    onDownloadResume: row['linked'] == true && '${row['resumeName'] ?? ''}'.isNotEmpty
        ? () => _action(() => _downloadResume(row), reload: false) : null);

  Widget _applications(Map<String, dynamic> data) {
    final rows = (data['items'] as List? ?? []).whereType<Map<String, dynamic>>();
    return Column(children: [
      for (final row in rows)
        Card(child: ListTile(
          title: Text('${row['linked'] == true ? row['jobTitleSnapshot'] : 'Link needs review'} · ${row['candidateName']}'),
          subtitle: Text('${row['candidateEmail']}\n${[
            if (row['applicationNumber'] != null) '#${row['applicationNumber']}',
            'Submitted ${formatShortDate('${row['submittedAt'] ?? ''}')}',
            for (final key in ['stage', 'decision']) if ('${row[key] ?? ''}'.isNotEmpty) '${row[key]}',
          ].join(' · ')}\nCandidate sees: ${row['applicationStatus'] ?? '—'}'),
          isThreeLine: true,
          onTap: () => _showDetails(row),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(tooltip: 'View all details', icon: const Icon(Icons.visibility_outlined),
              onPressed: () => _showDetails(row)),
            PopupMenuButton<String>(
            enabled: !_working && row['linked']==true,
            onSelected: (option) => _action(() async {
              final id = Uri.encodeComponent(row['applicationId'] as String);
              if (option == 'Set decision') {
                await _setDecision(row, data['decisions'] as Map<String, dynamic>);
              } else if(option=='Confirm placement'||option=='Withdraw placement'){
                await _api.put('/api/admin/placements/$id',data:{'confirmed':option=='Confirm placement'});
              }else if (option == 'Allow reapplication') {
                await _api.post('/api/admin/applications/$id/reapplication');
              } else if (option == 'Download resume') {
                await _downloadResume(row);
              } else {
                await _api.patch('/api/admin/applications/$id/stage', data: {'stage': option});
              }
            }),
            itemBuilder: (_) => !_mayEdit ? const [
              PopupMenuItem(value: 'Download resume', child: Text('Download current resume')),
            ] : [
              for (final stage in (data['stages'] as List? ?? []).whereType<String>())
                PopupMenuItem(value: stage, child: Text('Move to $stage')),
              if (data['decisions'] is Map)
                const PopupMenuItem(value: 'Set decision', child: Text('Set selection decision')),
              if(row['decision']=='Selected')const PopupMenuItem(value:'Confirm placement',child:Text('Confirm placement')),
              const PopupMenuItem(value:'Withdraw placement',child:Text('Withdraw placement')),
              const PopupMenuItem(value: 'Allow reapplication', child: Text('Allow one reapplication')),
              const PopupMenuItem(value: 'Download resume', child: Text('Download current resume')),
            ],
          )]),
        )),
      if (rows.isEmpty) Text(_search.text.trim().isEmpty ? 'No applications on this page.' : 'No matching applications.'),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        TextButton(onPressed: _offset == 0 ? null : () => setState(() {
          _offset -= 25;
          _future = _load();
        }), child: const Text('Previous')),
        TextButton(onPressed: data['nextOffset'] == null ? null : () => setState(() {
          _offset = data['nextOffset'] as int;
          _future = _load();
        }), child: const Text('Next')),
      ]),
    ]);
  }

  Widget _mappings(Map<String, dynamic> data) {
    final wix = (data['wix'] as List? ?? []).whereType<Map<String, dynamic>>()
        .where((row) => matchesSearch(_search, [row['title'], row['jobId'], row['status']]));
    final roles = (data['roles'] as List? ?? []).whereType<Map<String, dynamic>>()
        .where((role) => matchesSearch(_search, [role['title'], role['company'], role['jobId'], role['status']]));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Wix jobs that need mapping review'),
      for (final row in wix.where((row) => row['status'] != 'matched'))
        ListTile(title: Text('${row['title']}'), subtitle: Text('${row['jobId'] ?? ''} · ${row['status']}')),
      const Divider(),
      const Text('Teable roles'),
      for (final role in roles)
        ListTile(
          title: Text(role['jobId'] == '' ? 'Needs mapping · ${role['title']} · ${role['id']}' : '${role['title']}'),
          subtitle: Text('${role['company']} · ${role['jobId']} · ${role['status']}'),
          trailing: !_mayEdit ? null : TextButton(
            onPressed: _working || role['jobId']=='' ? null : () => _action(() async {
              final status = role['status'] == 'Open' ? 'Closed' : 'Open';
              await _api.patch('/api/admin/roles/${role['id']}/status', data: {'status': status});
            }),
            child: Text(role['status'] == 'Open' ? 'Close applications' : 'Open applications'),
          ),
        ),
    ]);
  }

  // Identity reviews never merge or edit records: they open the VCI lookup for
  // the account so an admin can verify or issue its candidate ID.
  Widget _queue(Map<String, dynamic> data) {
    final identity = _section == 'Identity reviews';
    final items = (data['items'] as List? ?? []).whereType<Map<String, dynamic>>()
        .where((item) => matchesSearch(_search, [for (final key in ['name', 'email', 'candidateId', 'reason', 'details', 'college', 'status']) item[key]]))
        .toList();
    if (items.isEmpty) return Text(_search.text.trim().isEmpty ? 'No pending requests.' : 'No matching requests.');
    return Column(children: [
      for (final item in items)
        Card(child: ListTile(
          title: SelectableText([item['name'], item['email']].where((part) => '${part ?? ''}'.isNotEmpty).join(' · ')),
          subtitle: SelectableText(identity
              ? '${readableStatus('${item['reason'] ?? 'CORRECTION_REQUEST'}'.toLowerCase())}\n${item['details'] ?? ''}'
              : '${item['college']} · ${item['status']}'),
          trailing: identity ? !_sections.contains('VCI') ? null
              : IconButton(
                  tooltip: 'Look up candidate',
                  icon: const Icon(Icons.person_search),
                  onPressed: () => setState(() {
                    _open('VCI');
                    _uid = '${item['uid']}';
                    _person = [item['name'], item['email'], item['candidateId']]
                        .where((part) => '${part ?? ''}'.isNotEmpty).join(' · ');
                    _vci = null;
                  }))
              : !_mayEdit ? null : Wrap(children: [
                  for (final approve in [true, false])
                    TextButton(
                      onPressed: _working ? null : () => _action(() async {
                        final id = Uri.encodeComponent('${item['id']}');
                        final result = await _api.put('/api/admin/roster/$id', data: {'approve': approve});
                        final status = '${result.data['status']}';
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(status == 'Invited'
                              ? 'Invitation approved. Membership is added after the student registers and verifies this email.'
                              : 'Roster entry $status.')));
                        }
                      }),
                      child: Text(approve ? 'Approve' : 'Reject')),
                ]),
        )),
    ]);
  }

  Future<void> _readVci() async {
    final uid = _uid;
    if (uid.isEmpty) return;
    final response = await _api.get<Map<String, dynamic>>('/api/admin/candidates/${Uri.encodeComponent(uid)}/vci');
    if (mounted && _uid == uid) setState(() => _vci = response.data);
  }

  Widget _vciPanel() {
    final report = _vci?['report'] as Map<String, dynamic>?;
    final released = _vci?['released'] == true;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (_people?.isEmpty == true) const Text('No matching candidates.'),
      for (final person in _people ?? const <AdminManagedUser>[])
        ListTile(
          leading: const Icon(Icons.person_outline),
          title: Text(person.fullName.isEmpty ? person.email : person.fullName),
          subtitle: Text([person.email, person.candidateUniqueId].where((part) => part.isNotEmpty).join(' · ')),
          onTap: _working ? null : () => setState(() {
            _uid = person.id;
            _person = [person.fullName, person.email, person.candidateUniqueId]
                .where((part) => part.isNotEmpty).join(' · ');
            _vci = null;
            _people = null;
          }),
        ),
      if (_uid.isEmpty)
        const Padding(padding: EdgeInsets.symmetric(vertical: 12),
          child: Text('Search above and choose a candidate to see their ID and report.'))
      else Card(child: ListTile(leading: const Icon(Icons.person), title: Text(_person.isEmpty ? 'Selected candidate' : _person),
        trailing: IconButton(tooltip: 'Choose someone else', icon: const Icon(Icons.close),
          onPressed: _working ? null : () => setState(() { _uid = ''; _person = ''; _vci = null; })))),
      if (_uid.isNotEmpty && adminCan(ref, 'candidates', 'edit')) OutlinedButton(onPressed:_working?null:()async{
        final id=Uri.encodeComponent(_uid);
        if(id.isEmpty)return;
        final fields=<String,String>{'cycle':''};
        final approved=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
          title:const Text('Verify candidate ID'),scrollable:true,
          content:Column(children:[const Text('Use the person’s real details. Their record in Teable is updated and the ID is built from it.'),for(final key in ['year','type','cycle','degree','department','roll'])
            TextField(decoration:InputDecoration(labelText:const {'year':'Recruitment year','type':'College code','cycle':'Placement cycle','degree':'Degree','department':'Department','roll':'Registration number'}[key],hintText:const {'year':'2026','type':'IND, or the code used in Teable','cycle':'B1 or B2','degree':'B.Tech','department':'CSE'}[key]),onChanged:(value)=>fields[key]=value.trim())]),
          actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Approve identity'))]));
        if(approved==true&&mounted) {
          await _action(()async{
          final result=await _api.put('/api/admin/identity/$id',data:fields);
          if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Candidate ID · ${result.data["candidateId"]}')));
        },reload:false);
        }
      },child:const Text('Verify or issue candidate ID')),
      if (_uid.isNotEmpty) TextButton(onPressed: _working ? null : () => _action(_readVci, reload: false),
        child: const Text('Look up report')),
      if (_vci != null) ...[
        Text(released ? 'Released to candidate' : 'Pending release'),
        if (report == null) const Text('No report could be matched to the candidate.'),
        if (report != null)
          for (final field in report.entries)
            if (field.value != null) Text('${field.key}: ${field.value}'),
        if(report!=null)...[
          for(final note in _vci?['notes']??[])ExpansionTile(title:Text('Internal notes · ${note["role"]}'),children:[
            for(final key in ['remarks','application','feedback'])if(note[key]!=null)SelectableText(note[key].toString())]),
          if(_mayEdit)OutlinedButton(onPressed:_working?null:()async{
            final uid=Uri.encodeComponent(_uid);
            final values=<String,String>{for(final key in ['remarks','strengths','improvements'])key:_vci?['feedback']?[key]??''};
            final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
              scrollable:true,title:const Text('Feedback visible with released VCI'),
              content:Column(children:[for(final key in values.keys)TextFormField(initialValue:values[key],
                onChanged:(text)=>values[key]=text,maxLines:3,maxLength:1500,decoration:InputDecoration(labelText:key))]),
              actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Approve feedback'))]));
            if(confirmed==true&&mounted){await _action(()async{
              await _api.put('/api/admin/candidates/$uid/feedback',data:values);
              await _readVci();
            },reload:false);}
          },child:const Text('Edit candidate feedback')),
        ],
        if(_mayEdit&&released&&report!=null)TextButton(onPressed:_working?null:()async{
          final uid=Uri.encodeComponent(_uid);
          final date=await showDatePicker(context:context,firstDate:DateTime(2000),lastDate:DateTime.now());
          if(date!=null&&mounted) {
            await _action(()async{
            await _api.put('/api/admin/release-date/$uid',data:{'date':date.toUtc().toIso8601String()});
          },reload:false);
          }
        },child:const Text('Set missing release date')),
        if (_mayEdit && (report != null || released))
          OutlinedButton(onPressed: _working ? null : () => _action(() async {
            await _api.patch('/api/admin/candidates/${Uri.encodeComponent(_uid)}/vci',
              data: {'released': !released});
            await _readVci();
          }, reload: false), child: Text(released ? 'Withdraw report' : 'Release report')),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(20), children: [
      Wrap(spacing: 8, children: [
        for (final section in _sections)
          ChoiceChip(label: Text(section), selected: _section == section,
            onSelected: _working ? null : (_) => setState(() {
              _open(section);
            })),
        IconButton(tooltip: 'Refresh', onPressed: _working ? null : _reload,
          icon: const Icon(Icons.refresh)),
      ]),
      Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: AdminSearchField(
        controller: _search,
        hint: switch (_section) {
          'Applications' => 'Search name, email, candidate ID, role, college, phone or #number',
          'VCI' => 'Find a candidate by name or email',
          'Role mappings' => 'Search role, company, job ID or status',
          _ => 'Search these requests',
        },
        onSearch: _working ? () {} : _runSearch,
        onChanged: _section == 'Applications' || _section == 'VCI' ? null : () => setState(() {}),
      )),
      if (_working) const LinearProgressIndicator(),
      if (_section == 'VCI') _vciPanel()
      else FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) return Text(adminApiError(snapshot.error!));
          final data = snapshot.data ?? {};
          if (_section == 'Identity reviews' || _section == 'Roster approvals') return _queue(data);
          return _section == 'Applications' ? _applications(data) : _mappings(data);
        },
      ),
    ]);
  }
}
