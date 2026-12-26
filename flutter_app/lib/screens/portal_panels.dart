import 'dart:async';
import 'vci_actions.dart';
import '../services/vci_pdf.dart' show vciDate;
import 'package:url_launcher/url_launcher.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/voltare_providers.dart';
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
  final title = TextEditingController(), body = TextEditingController(), search = TextEditingController();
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
    title.dispose();
    body.dispose();
    search.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(PortalPanel oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.path!=widget.path || oldWidget.manage!=widget.manage){
      title.clear();
      body.clear();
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
          title.clear();
          body.clear();
          result = load();
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Update failed. Check the details and retry.')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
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
      if (blog && widget.manage) ...[
        TextField(
            controller: title,
            decoration: const InputDecoration(labelText: 'Title')),
        const SizedBox(height: 12),
        TextField(
            controller: body,
            maxLines: 5,
            decoration: const InputDecoration(labelText: 'Article', alignLabelWithHint: true)),
        const SizedBox(height: 12),
        FilledButton(
            onPressed: busy
                ? null
                : () => change('POST', '/api/admin/blogs',
                    {'title': title.text, 'body': body.text}),
            child: const Text('Publish')),
      ],
      if (review || (blog && widget.manage))
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: AdminSearchField(
                controller: search,
                hint: blog ? 'Search articles' : 'Search name, email, candidate ID or status',
                onSearch: () => setState(() {}),
                onChanged: () => setState(() {}))),
      if (widget.college != null) ...[
        TextField(
            controller: title,
            decoration: const InputDecoration(
                labelText: 'Verified candidate Firebase UID')),
        FilledButton(
            onPressed: busy
                ? null
                : () => change(
                    'PUT',
                    '/api/admin/students/${Uri.encodeComponent(title.text.trim())}/college',
                    {'collegeId': widget.college}),
            child: const Text('Assign student')),
        TextButton(
            onPressed: busy
                ? null
                : () => change(
                    'PUT',
                    '/api/admin/students/${Uri.encodeComponent(title.text.trim())}/college',
                    {'collegeId': null, 'from': widget.college}),
            child: const Text('Remove from college')),
      ],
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
                                        trailing: widget.manage && item["external"]!=true
                                            ? IconButton(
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
                        trailing:const Icon(Icons.chevron_right),onTap:()async{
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
                          subtitle: Text(student['statuses'].join(' · '))),
                ]);
          })
    ]);
  }
}
