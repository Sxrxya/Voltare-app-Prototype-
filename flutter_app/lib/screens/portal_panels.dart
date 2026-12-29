import 'dart:async';
import 'vci_actions.dart';
import '../services/vci_pdf.dart' show vciDate;
import 'package:url_launcher/url_launcher.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/voltare_providers.dart';
import '../services/admin_service.dart';
import '../widgets/admin_dialogs.dart';
import '../widgets/admin_search_field.dart';

class PortalPanel extends ConsumerStatefulWidget {
  const PortalPanel(this.path, {super.key, this.manage = false, this.college});
  final String path;
  final bool manage;
  final String? college;
  @override
  ConsumerState<PortalPanel> createState() => _PortalState();
}

class _PortalState extends ConsumerState<PortalPanel> {
  String filter = 'All';
  final search = TextEditingController();
  late Future<Map> result;
  bool busy = false;
  Timer? poll;
  @override
  void initState() {
    super.initState();
    result = load();
    startPolling();
  }

  void startPolling() {
    poll?.cancel();
    if (widget.path == 'admin/reviews') {
      // New candidate requests appear without a manual refresh.
      poll = Timer.periodic(const Duration(seconds: 30), (_) async {
        if (!mounted || busy) return;
        try {
          final data = await load();
          if (mounted) setState(() { result = Future.value(data); });
        } catch (_) {/* The visible list stays; Refresh reports errors. */}
      });
    }
  }

  @override
  void dispose() {
    poll?.cancel();
    search.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(PortalPanel oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.path!=widget.path || oldWidget.manage!=widget.manage){
      search.clear();
      result=load();
      startPolling();
    }
  }

  Future<Map> load() async =>
      (await ref.read(dioClientProvider).raw.get<Map>('/api/${widget.path}'))
          .data!;
  Future<void> change(String method, String path, Map data) async {
    setState(() => busy = true);
    try {
      final api = ref.read(dioClientProvider).raw;
      if (method == 'POST') {
        await api.post(path, data: data);
      } else if (method == 'PUT') {
        await api.put(path, data: data);
      } else {
        await api.delete(path);
      }
      if (mounted) {
        setState(() {
          result = load();
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(adminApiError(error))));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> assign() async {
    final person = await pickPerson(context, ref.read(adminServiceProvider),
        title: 'Assign a student', role: 'candidate');
    if (person == null || !mounted) return;
    await change('PUT',
        '/api/admin/students/${Uri.encodeComponent(person.id)}/college',
        {'collegeId': widget.college});
  }

  Future<void> removeStudent(Map student) async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text('Remove ${student['name'] ?? 'this student'}?'),
                content: const Text(
                    'The college no longer sees this student. The student\u2019s account and applications are not changed.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Remove from college')),
                ]));
    if (yes != true || !mounted) return;
    await change('PUT',
        '/api/admin/students/${Uri.encodeComponent('${student['uid']}')}/college',
        {'collegeId': null, 'from': widget.college});
  }

  @override
  Widget build(BuildContext context) {
    final blog = widget.path == 'blogs',
        review = widget.path == 'admin/reviews';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
            child: Text(
                blog
                    ? 'Career reads'
                    : review
                        ? 'VCI review requests'
                        : 'Student performance',
                style: Theme.of(context).textTheme.titleLarge)),
        IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() { result = load(); }))
      ]),
      if (blog && widget.manage)
        FutureBuilder<Map>(
            future: result,
            builder: (context, snapshot) {
              final feed = snapshot.data?['substack'] as Map?;
              if (feed == null) return const SizedBox.shrink();
              return AdminNote(
                  feed['available'] == true
                      ? 'Connected to voltare.substack.com. New Substack posts appear in the app by themselves, usually within ten minutes. Write and edit articles in Substack.'
                      : 'Substack cannot be reached right now. The app keeps showing the articles below and tries again by itself.',
                  warning: feed['available'] != true);
            }),
      if (review || (blog && widget.manage))
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: AdminSearchField(
                controller: search,
                hint: blog ? 'Search articles' : 'Search name, email, candidate ID or status',
                onSearch: () => setState(() {}),
                onChanged: () => setState(() {}))),
      if (widget.college != null && adminCan(ref, 'colleges', 'edit') && adminCan(ref, 'candidates'))
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: FilledButton.icon(
                onPressed: busy ? null : assign,
                icon: const Icon(Icons.person_add_alt_1_outlined),
                label: const Text('Assign a student'))),
      FutureBuilder<Map>(
          future: result,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Text('Unable to load. Tap refresh to retry.');
            }
            if (snapshot.connectionState != ConnectionState.done && !(review && snapshot.hasData)) {
              return const LinearProgressIndicator();
            }
            final data = snapshot.data!;
            bool matches(dynamic item) => matchesSearch(search, blog
                ? [item['title'], item['body']]
                : [item['name'], item['email'], item['candidateId'], item['status']]);
            final items = (data['items'] as List? ?? []).where(matches).toList();
            final closed = (data['closed'] as List? ?? []).where(matches).toList();
            final searching = search.text.trim().isNotEmpty;
            if (blog) {
              return SizedBox(
                  height: 170,
                  child: items.isEmpty
                      ? Text(searching ? 'No matching articles.' : 'No articles yet.')
                      : ListView(scrollDirection: Axis.horizontal, children: [
                          for (final item in items)
                            SizedBox(
                                width: 275,
                                child: Card(
                                    child: ListTile(
                                        title: Text(item['title'],
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis),
                                        subtitle: Text(item['body'],
                                            maxLines: 3,
                                            overflow: TextOverflow.ellipsis),
                                        trailing: widget.manage && item["external"]!=true && adminCan(ref, 'career_reads', 'delete')
                                            ? IconButton(
                                                tooltip: 'Remove from the app',
                                                icon: const Icon(
                                                    Icons.delete_outline),
                                                onPressed: busy
                                                    ? null
                                                    : () => change(
                                                        'DELETE',
                                                        '/api/admin/blogs/${item["id"]}',
                                                        {}))
                                            : null,
                                        onTap:item['url']!=null?()=>launchUrl(Uri.parse(item['url']),mode:LaunchMode.externalApplication):() => showDialog(
                                            context: context,
                                            builder: (_) => AlertDialog(
                                                scrollable: true,
                                                title: Text(item['title']),
                                                content: Text(item['body']))))))
                        ]));
            }
            if (review) {
              return Column(children: [
                if (items.isEmpty) Text(searching ? 'No matching requests' : 'No requests waiting'),
                for(final type in ['Initial','Reassessment'])
                  if(items.any((row)=>row['type']==type)) ...[
                    ListTile(title:Text(type=='Initial'?'First assessments':'Reassessments')),
                    for(final item in items.where((row)=>row['type']==type))
                      Card(child:ListTile(title:Text((item['name']??'')==''?item['email']??item['uid']:item['name']),
                        subtitle:Text('${item['email']??''}\n${item['candidateId']??"ID pending"}\nRequested ${vciDate(item['requestedAt']?.toString())} · ${item['status']=='Publishing'?'Release incomplete':item['status']}${item['draft']!=null&&item['status']!='Publishing'?' · Draft saved':''}'),
                        isThreeLine:true,
                        trailing:!adminCan(ref,'vci','edit')?null:const Icon(Icons.chevron_right),onTap:!adminCan(ref,'vci','edit')?null:()async{
                          final saved=await editVci(context,ref.read(dioClientProvider).raw,item,data['scoreFields']);
                          if(saved&&mounted)setState(() { result = load(); });
                        }))
                  ],
                if(closed.isNotEmpty)ExpansionTile(title:const Text('Completed and rejected'),children:[
                  for(final item in closed)ListTile(title:Text((item['name']??'')==''?item['email']??item['uid']:item['name']),
                    subtitle:Text('${item['email']??''}\n${item['candidateId']??''}\nRequested ${vciDate(item['requestedAt']?.toString())}${item['completedAt']!=null?' · Released ${vciDate(item['completedAt'].toString())}':''}'),
                    isThreeLine:true,trailing:Text(item['status']))])
              ]);
            }
            final students = data['students'] as List;
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      '${students.length} students · ${students.fold<int>(0, (sum, s) => sum + (s["applications"] as int))} applications'),
                  if ((data['averages'] as List).isNotEmpty)
                    const Text('Released VCI averages · lowest first'),
                  for (final a in data['averages'])
                    ListTile(
                        dense: true,
                        title: Text(a['skill']),
                        subtitle: LinearProgressIndicator(
                            value: a['mean'] /
                                (a['skill'] == 'Aggregate' ? 100 : 10)),
                        trailing: Text('${a["mean"]}  (n=${a["count"]})')),
                  Wrap(spacing: 6, children: [
                    for (final key in [
                      'All',
                      'Submitted',
                      'Shortlisted',
                      'Placed'
                    ])
                      ChoiceChip(
                          label: Text(key),
                          selected: filter == key,
                          onSelected: (_) => setState(() => filter = key))
                  ]),
                  if(students.isEmpty)const Text('No students assigned to this college yet.'),
                  for (final student in students)
                    if (filter == 'All' || student['statuses'].contains(filter))
                      ListTile(
                          title: Text(student['name'] ?? 'Student'),
                          subtitle: Text([student['id'], ...student['statuses']]
                              .whereType<String>()
                              .join(' · ')),
                          trailing: student['uid'] == null || !adminCan(ref, 'colleges', 'edit')
                              ? null
                              : IconButton(
                                  tooltip: 'Remove from college',
                                  icon: const Icon(Icons.person_remove_outlined),
                                  onPressed: busy
                                      ? null
                                      : () => removeStudent(student))),
                ]);
          })
    ]);
  }
}
