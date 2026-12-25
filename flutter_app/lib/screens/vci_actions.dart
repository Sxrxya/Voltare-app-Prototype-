import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;
import '../services/admin_service.dart';

class VciRequestButton extends StatefulWidget {
  const VciRequestButton(this.api,this.reload,{super.key,required this.initial});
  final Dio api;
  final VoidCallback reload;
  final bool initial;
  @override
  State<VciRequestButton> createState()=>_ButtonState();
}

class _ButtonState extends State<VciRequestButton>{
  bool busy=false;
  @override
  Widget build(BuildContext context)=>FilledButton.icon(
    icon:const Icon(Icons.rate_review_outlined),
    label:Text(busy?'Sending…':widget.initial?'Request VCI assessment':'Request VCI review'),
    onPressed:busy?null:()async{
      setState(()=>busy=true);
      try{
        await widget.api.post('/api/vci/review');
        if(mounted)widget.reload();
      }catch(_){
        if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Unable to send request. Refresh your profile and try again.')));
      }finally{if(mounted)setState(()=>busy=false);}
    });
}

Future<void> downloadVci(BuildContext context, String id,Map report,Map? feedback,String? date)async{
  try{
    final pdf=pw.Document();
    pdf.addPage(pw.MultiPage(build:(_)=>[
      pw.Header(level:0,text:'VOLTARE | Competency Index'),
      pw.Text(id),pw.Text(date?.split('T').first??''),
      pw.SizedBox(height:16),
      for(final entry in (report['scores'] as Map).entries)
        pw.Paragraph(text:'${entry.key}   ${entry.value} / 10'),
      pw.Header(level:1,text:'Final score: ${report['final']??'-'} / 100'),
      for(final entry in (feedback??{}).entries)pw.Paragraph(text:'${entry.key}: ${entry.value}')
    ]));
    await FilePicker.platform.saveFile(fileName:'VOLTARE-VCI.pdf',bytes:await pdf.save());
  }catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Unable to save PDF.')));}
}

Future<bool> editVci(BuildContext context,Dio api, Map request,List fields)async{
  const assessment='Assessment Score (Max 40)';
  const extras=['Data Warnings','remarks','strengths','improvements'];
  final controls={for(final key in [...fields,assessment,...extras])key.toString():TextEditingController()};
  String error='';
  bool busy=false;
  final path='/api/admin/reviews/${Uri.encodeComponent(request['uid'])}';
  final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(ctx)=>StatefulBuilder(builder:(ctx,update){
    final scores={for(final key in fields)key:double.tryParse(controls[key]!.text)};
    final test=double.tryParse(controls[assessment]!.text);
    double? total(Iterable keys)=>keys.every((k)=>scores[k]!=null)?keys.fold<double>(0,(sum,k)=>sum+scores[k]!):null;
    final core=total(fields.take(5)),technical=total(fields.skip(5));
    final valid=scores.values.every((v)=>v!=null&&v>=0&&v<=10)&&test!=null&&test>=0&&test<=40;
    Future<void> submit(String status)async{
      update((){busy=true;error='';});
      try{
        final data={'requestedAt':request['requestedAt']};
        if(status=='Completed'){
          await api.post('$path/complete',data:{...data,'scores':scores.map((k,v)=>MapEntry(k.toString(),v)),
            'assessment':test,'warnings':controls['Data Warnings']!.text,
            'feedback':{for(final k in extras.skip(1))k:controls[k]!.text}});
        }else{await api.patch(path,data:{...data,'status':status});}
        if(ctx.mounted)Navigator.pop(ctx,true);
      }catch(e){if(ctx.mounted)update((){busy=false;error=adminApiError(e);});}
    }
    return AlertDialog(scrollable:true,title:Text('${request['type']} assessment'),content:SizedBox(width:570,child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        SelectableText('Unique ID · ${request['candidateId']}'),
        Text(request['email']??''),Text('Report Status · ${request['status']}'),
        if(request['type']=='Initial')TextButton(onPressed:busy?null:()async{
          update(()=>busy=true);
          try{
            final info=(await api.get<Map>('/api/admin/candidates/${Uri.encodeComponent(request['uid'])}/vci')).data!;
            if(!ctx.mounted)return;
            if(info['report']==null){update((){busy=false;error='No single matching report. Verify the candidate ID before creating one.';});return;}
            final ok=await showDialog<bool>(context:ctx,builder:(modal)=>AlertDialog(title:const Text('Release existing VCI?'),scrollable:true,
              content:Text((info['report'] as Map).entries.where((e)=>e.value!=null).map((e)=>'${e.key} · ${e.value}').join('\n')),
              actions:[TextButton(onPressed:()=>Navigator.pop(modal),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(modal,true),child:const Text('Release existing report'))]));
            if(ok!=true){if(ctx.mounted)update(()=>busy=false);return;}
            await api.patch('/api/admin/candidates/${Uri.encodeComponent(request['uid'])}/vci',data:{'released':true,'requestedAt':request['requestedAt']});
            if(ctx.mounted)Navigator.pop(ctx,true);
          }catch(e){if(ctx.mounted)update((){busy=false;error=adminApiError(e);});}
        },child:const Text('Preview existing report')),
        TextButton.icon(icon:const Icon(Icons.upload_file),label:const Text('Import Teable JSON'),onPressed:busy?null:()async{
          try{
            final files=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['json'],withData:true);
            if(files==null||!ctx.mounted)return;
            final row=jsonDecode(utf8.decode(files.files.single.bytes!)) as Map;
            if(row['Unique ID']!=request['candidateId'])throw const FormatException();
            update((){for(final e in controls.entries){e.value.text=(row[e.key]??'').toString();}error='';});
          }catch(_){if(ctx.mounted)update(()=>error='Use a JSON object with this exact Unique ID and the Teable field names.');}
        }),
        Wrap(spacing:12,runSpacing:10,children:[for(final e in controls.entries) SizedBox(width:extras.contains(e.key)?540:250,child:TextField(
          controller:e.value,enabled:!busy,maxLength:extras.contains(e.key)?1500:null,
          onChanged:(_)=>update((){}),decoration:InputDecoration(labelText:fields.contains(e.key)?'${e.key} / 10':e.key)))]),
        if(valid)Text('Overall Score  ${(core!+technical!).toStringAsFixed(2)} / 100   ·   Final Score  ${(test+(core+technical)*.6).toStringAsFixed(2)} / 100\nSaved to Teable with Report Status: Generated'),
        if(error.isNotEmpty)Text(error,style:TextStyle(color:Theme.of(ctx).colorScheme.error)),
      ])),actions:[
        TextButton(onPressed:busy?null:()=>Navigator.pop(ctx),child:const Text('Close')),
        for(final status in ['Approved','Scheduled','Rejected'])TextButton(onPressed:busy||request['status']=='Publishing'?null:()=>submit(status),child:Text(status)),
        FilledButton(onPressed:busy||!valid?null:()=>submit('Completed'),child:Text(busy?'Saving…':'Save and release')),
      ]);
  }));
  return saved==true;
}
