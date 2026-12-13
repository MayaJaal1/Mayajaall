part of 'main.dart';

final mayaResumeObserver=MayaResumeObserver(()=>MayaJaalAccount.cachedUid??'guest');

mixin MayaResumeRoute<T extends StatefulWidget> on State<T> {
  Map<String,dynamic> get resumePlace;
  late final String _resumeOwner=MayaJaalAccount.cachedUid??'guest';
  void rememberPlace(){if(_resumeOwner!=(MayaJaalAccount.cachedUid??'guest'))return;final route=ModalRoute.of(context);if(route!=null)mayaResumeObserver.track(route,resumePlace);}
  @override void didChangeDependencies(){super.didChangeDependencies();rememberPlace();}
}

Widget? mayaResumeScreen(Map<String,dynamic> place){
  final type=place['type'];
  if(type=='catalog')return MayaCatalogScreen(initialKind:MayaCatalogKind.values.firstWhere((k)=>k.name==place['kind'],orElse:()=>MayaCatalogKind.all),initialQuery:'${place['query']??''}',initialProvider:'${place['provider']??''}');
  final source=Uri.tryParse('${place['source']??''}');if(source==null)return null;
  final supported=mayaVideoPostSource(source)||MayaCatalogSource.isWatchUri(source)||_isSocialLink(source.toString())||_isMayaVideoLink(source)||TeraBoxResolver.isTeraBoxLink(source.toString());
  if(!supported)return null;
  final savedReferral = place['catalogReferral'];
  final referral = mayaVideoPostSource(source) && savedReferral is String &&
      RegExp(r'^[a-f0-9]{36}$').hasMatch(savedReferral) ? savedReferral : null;
  if (mayaChannelPostLink(source)) {
    return MayaChannelPostEntry(source: source, shared: referral != null, catalogReferral: referral);
  }
  if(type=='title'&&MayaCatalogSource.isWatchUri(source))return MayaCatalogDetailScreen(source:source,
    initialTitle:MayaCatalogTitle(uri:source,title:'${place['title']??'Cinema'}',poster:'${place['poster']??''}'));
  if(type=='player'&&(MayaCatalogSource.isWatchUri(source)||_isSocialLink(source.toString())))return NativeVideoPlayerScreen(
    videoUrl:'',title:'${place['title']??'Video'}',uploader:'${place['uploader']??''}',sourcePageUrl:source.toString(),videoId:'${place['videoId']??''}',
    thumbnailUrl:'${place['poster']??''}',preferredAudio:place['audio'] is String?place['audio'] as String:null,
    restorePaused:true,catalogReferral:referral);
  return StreamPreviewScreen(targetUrl:source.toString(),initialTitle:'${place['title']??''}',initialThumbnail:'${place['poster']??''}',
    preferredAudio:place['audio'] is String?place['audio'] as String:null,catalogReferral:referral);
}
