import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'maya_subtitles.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MayaAI {
  static const base = 'https://www.mayajaal.online/ai-api';
  static Future<String> token() async {
    final value = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (value == null) throw Exception('Sign in required');
    return value;
  }
  static Map<String,dynamic> decode(http.Response r) {
    if (r.statusCode == 401 || r.statusCode == 403) throw const FormatException('Sign in again to use translation.');
    if (r.statusCode == 429) throw const FormatException('Translation limit reached. Try again later.');
    if (r.statusCode != 200) throw const FormatException('Translation service unavailable. Try again.');
    if (r.bodyBytes.length > 24 * 1024 * 1024) throw const FormatException('Translation response is too large.');
    final data = jsonDecode(utf8.decode(r.bodyBytes));
    if (data is! Map<String,dynamic>) throw const FormatException('Invalid translation response.');
    return data;
  }
  static Future<Map<String,dynamic>> text(String text,String source,String target) async => decode(await http.post(Uri.parse('$base/translate/text'),headers:{'Authorization':'Bearer ${await token()}','Content-Type':'application/json'},body:jsonEncode({'text':text,'source':source,'target':target})).timeout(const Duration(seconds:190)));
  static Future<Map<String,dynamic>> audio(File file,String target) async {
    if(await file.length()>10*1024*1024) throw Exception('Maximum file size is 10 MB');
    final client=http.Client();
    try {
      final req=http.MultipartRequest('POST',Uri.parse('$base/translate/audio'));
      req.headers['Authorization']='Bearer ${await token()}';
      req.fields['target']=target;
      req.files.add(await http.MultipartFile.fromPath('audio',file.path));
      return decode(await client.send(req).then(http.Response.fromStream).timeout(const Duration(seconds:190)));
    } finally {client.close();}
  }
  static Future<void> open(BuildContext context) => Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const MayaAIStudio()));
}
class MayaAIStudio extends StatefulWidget {
  const MayaAIStudio({super.key});
  @override State<MayaAIStudio> createState()=>_MayaAIStudioState();
}
class _MayaAIStudioState extends State<MayaAIStudio> {
  final input=TextEditingController();
  String target='hi', result='', original='', error='';
  bool busy=false;
  VideoPlayerController? player;
  File? output;
  @override void initState(){super.initState();load();}
  Future<void> load() async {final p=await SharedPreferences.getInstance();if(mounted&&!busy)setState(()=>target=p.getString('maya_ai_target')=='en'?'en':'hi');}
  @override void dispose(){input.dispose();player?.dispose();final f=output;if(f!=null)f.delete().catchError((Object e)=>f);super.dispose();}
  Future<void> changeTarget(String next) async {
    if(busy || next==target)return;
    await player?.pause();
    if(!mounted)return;
    setState((){target=next;result='';original='';error='';});
    final previous=player;player=null;await previous?.dispose();
    final old=output;output=null;if(old!=null){try{await old.delete();}catch(_){}}
    final prefs=await SharedPreferences.getInstance();await prefs.setString('maya_ai_target',next);
  }
  Future<void> run(bool audio) async {
    if(busy)return;
    final owner=FirebaseAuth.instance.currentUser?.uid;
    if(owner==null){setState(()=>error='Sign in required');return;}
    setState((){busy=true;error='';result='';original='';});
    try {
      await player?.dispose();player=null;
      if(output!=null){await output!.delete();output=null;}
      Map<String,dynamic> data;
      if(audio){final picked=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['wav','mp3','m4a','aac','ogg','mp4']);final path=picked?.files.single.path;if(path==null)return;data=await MayaAI.audio(File(path),target);}
      else {if(input.text.trim().isEmpty)throw Exception('Enter text first');data=await MayaAI.text(input.text.trim(),target=='hi'?'en':'hi',target);}
      if(!mounted||FirebaseAuth.instance.currentUser?.uid!=owner)return;
      final encoded=data['audio_base64'];
      if(encoded is String && encoded.isNotEmpty){final dir=await getTemporaryDirectory();if(!mounted)return;final f=File('${dir.path}/maya_ai_${DateTime.now().microsecondsSinceEpoch}.wav');await f.writeAsBytes(base64Decode(encoded));if(!mounted){await f.delete();return;}output=f;final p=VideoPlayerController.file(f);player=p;await p.initialize();}
      if(mounted&&FirebaseAuth.instance.currentUser?.uid==owner)setState((){result='${data['translated'] ?? data['translation'] ?? ''}';original='${data['original'] ?? ''}';});
    }on FormatException catch(e){if(mounted)setState(()=>error=e.message);}
    catch(_){if(mounted)setState(()=>error='Translation failed. Check your connection and try again.');}finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(backgroundColor:const Color(0xff080e0b),appBar:AppBar(title:const Text('MayaJaal AI • Trial')),body:ListView(padding:const EdgeInsets.all(20),children:[
    const Text('Translate without borders',style:TextStyle(fontSize:28,fontWeight:FontWeight.bold,color:Colors.white)),const SizedBox(height:8),const Text('Hindi ↔ English • Text and short local audio clips. Not live dubbing.',style:TextStyle(color:Colors.white70)),const SizedBox(height:20),
    DropdownButton<String>(value:target,items:const [DropdownMenuItem(value:'hi',child:Text('Hindi / हिंदी')),DropdownMenuItem(value:'en',child:Text('English'))],onChanged:busy?null:(v){if(v!=null)changeTarget(v);}),
    OutlinedButton.icon(onPressed:busy?null:()=>changeTarget(target=='hi'?'en':'hi'),icon:const Icon(Icons.swap_horiz),label:const Text('Swap languages')),
    TextField(controller:input,maxLength:1000,enabled:!busy,maxLines:4,decoration:const InputDecoration(labelText:'Text in the other language',border:OutlineInputBorder())),
    FilledButton.icon(onPressed:busy?null:()=>run(false),icon:const Icon(Icons.translate),label:const Text('Translate text')),
    OutlinedButton.icon(onPressed:busy?null:()=>run(true),icon:const Icon(Icons.audio_file),label:const Text('Translate local audio / video clip')),
    OutlinedButton.icon(onPressed:busy?null:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const MayaSubtitleStudio())),icon:const Icon(Icons.subtitles),label:const Text('Translate SRT subtitles')),
    const Text('Selected media is sent to the MayaJaal server for processing. Only select media you have permission to translate.',style:TextStyle(color:Colors.white70)),
    if(busy)const LinearProgressIndicator(),if(error.isNotEmpty)Text(error,style:const TextStyle(color:Colors.orangeAccent)),if(original.isNotEmpty)Text(original),if(result.isNotEmpty)SelectableText(result,style:const TextStyle(fontSize:20,color:Color(0xff00e676))),
    if(result.isNotEmpty) Wrap(spacing:8,children:[
      OutlinedButton.icon(onPressed:busy?null:()async{await Clipboard.setData(ClipboardData(text:result));if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Translation copied')));},icon:const Icon(Icons.copy),label:const Text('Copy translation')),
      OutlinedButton.icon(onPressed:busy||result.length>1000?null:()async{final translated=result;await changeTarget(target=='hi'?'en':'hi');if(mounted)input.text=translated;},icon:const Icon(Icons.repeat),label:const Text('Translate back')),
    ]),
    if(result.isNotEmpty && player?.value.isInitialized==true)FilledButton.icon(onPressed:busy?null:()async{final p=player;if(p==null)return;await p.seekTo(Duration.zero);await p.play();},icon:const Icon(Icons.play_arrow),label:const Text('Play translated voice')),
  ]));
}


class MayaSubtitleStudio extends StatefulWidget {
  const MayaSubtitleStudio({super.key});
  @override State<MayaSubtitleStudio> createState()=>_MayaSubtitleStudioState();
}
class _MayaSubtitleStudioState extends State<MayaSubtitleStudio> {
  String target='hi', output='', error='';
  bool busy=false, cancelled=false;
  int done=0, total=0;

  Future<void> translate() async {
    if(busy)return;
    setState((){busy=true;cancelled=false;output='';error='';done=0;total=0;});
    try {
      final picked=await FilePicker.platform.pickFiles(
        type:FileType.custom,allowedExtensions:['srt']);
      final path=picked?.files.single.path;
      if(path==null || !mounted || cancelled)return;
      final file=File(path);
      if(await file.length()>MayaSubtitles.maxBytes) {
        throw const FormatException('Subtitle file exceeds 64 KB.');
      }
      final cues=MayaSubtitles.parse(await file.readAsString());
      if(!mounted || cancelled)return;
      final approved=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
        title:const Text('Translate subtitles?'),
        content:Text('Send '+cues.length.toString()+' subtitle cues to the MayaJaal translation server. Only submit material you may translate.'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Translate')),
        ],
      ));
      if(approved!=true || !mounted || cancelled)return;
      final uid=FirebaseAuth.instance.currentUser?.uid;
      if(uid==null)throw StateError('Sign in required.');
      setState(()=>total=cues.length);
      final translations=<String>[];
      for(final cue in cues) {
        if(!mounted || cancelled)return;
        if(FirebaseAuth.instance.currentUser?.uid!=uid)throw StateError('Account changed.');
        final data=await MayaAI.text(cue.text,target=='hi'?'en':'hi',target);
        if(!mounted || cancelled)return;
        if(FirebaseAuth.instance.currentUser?.uid!=uid)throw StateError('Account changed.');
        final value=data['translated']??data['translation'];
        if(value is! String || value.trim().isEmpty)throw StateError('Subtitle translation unavailable.');
        translations.add(value);
        setState(()=>done=translations.length);
      }
      if(mounted&&!cancelled)setState(()=>output=MayaSubtitles.render(cues,translations));
    } catch (_) {
      if(mounted&&!cancelled)setState(()=>error='Could not translate this SRT clip. Check its format, sign-in and network.');
    } finally {
      if(mounted)setState(()=>busy=false);
    }
  }

  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('AI Subtitle Studio')),
    body:ListView(padding:const EdgeInsets.all(20),children:[
      const Text('Translate a short UTF-8 SRT clip between English and Hindi. Up to 30 cues; original timestamps are preserved. Not live subtitles.'),
      DropdownButton<String>(value:target,items:const [
        DropdownMenuItem(value:'hi',child:Text('English → Hindi')),
        DropdownMenuItem(value:'en',child:Text('Hindi → English')),
      ],onChanged:busy?null:(v){if(v!=null)setState(()=>target=v);}),
      FilledButton.icon(onPressed:busy?null:translate,icon:const Icon(Icons.file_open),label:const Text('Choose SRT file')),
      if(busy)...[
        LinearProgressIndicator(value:total>0?done/total:null),
        Text('$done / $total cues'),
        TextButton(onPressed:cancelled?null:()=>setState(()=>cancelled=true),child:const Text('Stop after current request')),
      ],
      if(error.isNotEmpty)Text(error,style:const TextStyle(color:Colors.orangeAccent)),
      if(output.isNotEmpty)...[
        OutlinedButton.icon(onPressed:() async {
          await Clipboard.setData(ClipboardData(text:output));
          if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Translated SRT copied')));
        },icon:const Icon(Icons.copy),label:const Text('Copy translated SRT')),
        SelectableText(output),
      ],
    ]),
  );
}
