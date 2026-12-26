import 'dart:convert';
import 'dart:typed_data';
import 'package:csv/csv.dart';
import 'package:dio/dio.dart';
import 'package:excel/excel.dart' as x;
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../widgets/voltare_shell_scaffold.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import 'notifications_sheet.dart';

List<String> rosterEmails(Uint8List bytes,bool excel){
 if(bytes.length>2000000)throw const FormatException();
 final rows=excel?x.Excel.decodeBytes(bytes).tables.values.first.rows.map((r)=>r.map((v)=>v?.value?.toString()??'').toList()).toList():
 const CsvToListConverter(eol:'\n',shouldParseNumbers:false).convert(utf8.decode(bytes).replaceAll('\r\n','\n'));
 final index=rows.first.indexWhere((v)=>v.toString().trim().toLowerCase()=='email');
 if(index<0)throw const FormatException();
 final emails=rows.skip(1).where((r)=>r.length>index).map((r)=>r[index].toString().trim().toLowerCase()).where((e)=>e.isNotEmpty).toSet();
 if(emails.isEmpty||emails.length>200||emails.any((e)=>!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(e)))throw const FormatException();
 return emails.toList();
}

class LiveCollegePortal extends ConsumerStatefulWidget{
 const LiveCollegePortal({required this.user,required this.jobs,super.key});
 final AuthUser user;
 final List<JobRecord> jobs;
 @override ConsumerState<LiveCollegePortal> createState()=>_CollegeState();
}
class _CollegeState extends ConsumerState<LiveCollegePortal>{
 int tab=0;
 String filter='All',query='';
 bool busy=false;
 late Future<Map> dashboard;
 @override void initState(){super.initState();dashboard=load();}
 Future<Map> load()async{
  try{return (await ref.read(dioClientProvider).raw.get<Map>('/api/college/dashboard')).data!;}
  on DioException catch(error){
   // Approval may have been withdrawn while the portal was open; the shell then shows the decision.
   if(error.response?.statusCode==403){try{await ref.read(authProvider.notifier).refreshUserSession();}catch(_){}}
   rethrow;
  }
 }
 Future<void> refresh()async{
   setState((){dashboard=load();});
   try{await Future.wait([dashboard,ref.read(voltareDataProvider.notifier).refreshAll()]);}catch(_){message('Could not refresh all data.');}
 }
 void message(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
 Future<void> upload()async{
  setState(()=>busy=true);
  try{
    final file=(await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['csv','xlsx'],withData:true))?.files.single;
    if(file==null||!mounted)return;
    final emails=rosterEmails(file.bytes!,file.extension?.toLowerCase()=='xlsx');
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text('Submit ${emails.length} students for approval?'),
      content:SingleChildScrollView(child:Text(emails.join('\n'))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Submit roster'))]));
    if(ok!=true||!mounted)return;
    await ref.read(dioClientProvider).raw.post('/api/college/roster',data:{'emails':emails});
    message('Roster sent for admin review.');
    await refresh();
  }catch(_){message('Check the Email column and retry. Use CSV or XLSX with up to 200 addresses and 2 MB.');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 void select(int i)=>setState(()=>tab=i);
 Widget heading(String value)=>Padding(padding:const EdgeInsets.symmetric(vertical:14),child:Text(value,style:Theme.of(context).textTheme.titleLarge));
 Widget stat(String name,int n,int target)=>Card(child:InkWell(onTap:()=>select(target),child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('$n',style:Theme.of(context).textTheme.headlineMedium),Text(name)]))));
 Widget job(JobRecord item)=>Card(child:ListTile(leading:const Icon(Icons.work_outline),title:Text(item.jobTitle),subtitle:Text([item.companyName,item.location,if(!item.canApply)'Applications unavailable'].where((v)=>v.isNotEmpty).join(' · ')),trailing:const Icon(Icons.chevron_right),onTap:()=>context.push('/jobs/${Uri.encodeComponent(item.wixRecordId)}')));
 @override Widget build(BuildContext context){
  final user=widget.user;
  final jobs=widget.jobs.where((j)=>j.isOpen).toList();
  return VoltareShellScaffold(portalTitle:'College Placement Portal',userName:user.collegeName??user.fullName,userSubtitle:user.email,
   currentIndex:tab,onSelectIndex:select,pageTitles:const ['Home','Students','Jobs','Analytics','Profile'],
   navItems:const [
    VoltareNavItem(label:'Home',icon:Icons.home_outlined,selectedIcon:Icons.home_rounded),
    VoltareNavItem(label:'Students',icon:Icons.groups_outlined,selectedIcon:Icons.groups_rounded),
    VoltareNavItem(label:'Jobs',icon:Icons.work_outline,selectedIcon:Icons.work),
    VoltareNavItem(label:'Analytics',icon:Icons.bar_chart_outlined,selectedIcon:Icons.bar_chart_rounded),
    VoltareNavItem(label:'Profile',icon:Icons.person_outline,selectedIcon:Icons.person)],
   body:FutureBuilder<Map>(future:dashboard,builder:(context,snap){
    final students=(snap.data?['students'] as List? ?? []).whereType<Map>();
    final averages=snap.data?['averages'] as List? ?? [];
    final shown=students.where((s)=>(filter=='All'||s['statuses'].contains(filter))&&'${s["name"]} ${s["id"]}'.toLowerCase().contains(query)).toList();
    final reports=students.fold<int>(0,(n,s)=>n+(s['applications'] as int));
    int count(String stage)=>students.where((s)=>s['statuses'].contains(stage)).length;
    return RefreshIndicator(onRefresh:refresh,child:ListView(key:ValueKey(tab),physics:const AlwaysScrollableScrollPhysics(),padding:const EdgeInsets.fromLTRB(18,12,18,36),children:[
     Row(children:[Expanded(child:Text(user.collegeName??user.fullName,style:Theme.of(context).textTheme.titleMedium)),IconButton(tooltip:'Notifications',onPressed:()=>showNotificationsSheet(context,ref),icon:const Icon(Icons.notifications_outlined)),IconButton(tooltip:'Refresh',onPressed:refresh,icon:const Icon(Icons.refresh))]),
     if(tab==2||tab==0&&snap.hasError)...[heading('Current openings'),if(jobs.isEmpty)const Text('No openings available.'),...jobs.map(job)]
     else if(tab==4)...[heading('Placement officer'),SelectableText(user.fullName),SelectableText(user.email),const ListTile(leading:Icon(Icons.verified_outlined),title:Text('Approved college')),OutlinedButton(onPressed:()=>ref.read(authProvider.notifier).signOut(),child:const Text('Sign out'))],
     if(tab!=2&&tab!=4)
     if(snap.hasError)TextButton(onPressed:refresh,child:const Text('Could not load student data. Retry'))
     else if(!snap.hasData)const LinearProgressIndicator()
     else if(tab==0)...[
       heading('Placement overview'),
       Row(children:[Expanded(child:stat('Students',students.length,1)),Expanded(child:stat('Applications',reports,3))]),
       Row(children:[Expanded(child:stat('Placed',count('Placed'),3)),Expanded(child:stat('Openings',jobs.length,2))]),
       heading('Latest openings'),...jobs.take(4).map(job),TextButton(onPressed:()=>select(2),child:const Text('See all jobs'))
     ]else if(tab==1)...[
       heading('Student directory'),
       OutlinedButton.icon(onPressed:busy?null:upload,icon:const Icon(Icons.upload_file),label:const Text('Submit CSV or Excel roster')),
       const Text('Include an Email column. Membership requires admin approval.'),
       for(final invite in snap.data?['invites']??[])ListTile(title:Text(invite['email']),subtitle:Text(invite['status']),trailing:invite['status']=='Invited'?TextButton(onPressed:()async{
         final uri=Uri(scheme:'mailto',path:invite['email'],query:'subject=VOLTARE%20invitation&body=${Uri.encodeComponent('Please sign up in the VOLTARE app and verify this email for placement support at ${user.collegeName}.')}');
         if(!await launchUrl(uri))message('No email app available.');
       },child:const Text('Draft invite')):null),
       TextField(decoration:const InputDecoration(labelText:'Find by name or ID',prefixIcon:Icon(Icons.search)),onChanged:(s)=>setState(()=>query=s.toLowerCase().trim())),
       Wrap(spacing:6,children:[for(final s in ['All','Submitted','Shortlisted','Placed'])ChoiceChip(label:Text(s),selected:filter==s,onSelected:(_)=>setState(()=>filter=s))]),
       if(shown.isEmpty)Text(students.isEmpty?'No students assigned yet.':'No students match these filters.'),
       for(final s in shown)Card(child:ListTile(title:Text(s['name']??'Student'),subtitle:Text([s['id']??'ID pending',if(s['unavailable']==true)'Refresh needed',...s['statuses']].join(' · ')),trailing:Text('${s["applications"]} jobs')))
     ]else ...[
       heading('Recruitment performance'),Text('${students.length} students · $reports applications'),
       for(final stage in ['Submitted','Shortlisted','Placed'])ListTile(title:Text(stage),trailing:Text('${count(stage)} students')),
       heading('Skills to develop'),const Text('Lowest averages first · released VCI reports only'),
       if(averages.isEmpty)const Text('No released scores yet.'),
       for(final a in averages)ListTile(title:Text(a['skill']),subtitle:LinearProgressIndicator(value:a['mean']/(a['skill']=='Aggregate'?100:10)),trailing:Text('${a["mean"]}  ·  n=${a["count"]}'))
     ]
    ]));
   }));
 }
}
