package com.mayajaal.online;

import android.app.Activity;
import android.content.Context;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.view.View;
import android.view.ViewGroup;
import android.content.pm.ApplicationInfo;
import androidx.webkit.ScriptHandler;
import androidx.webkit.JavaScriptReplyProxy;
import androidx.webkit.WebViewCompat;
import androidx.webkit.WebViewFeature;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.StandardMessageCodec;
import io.flutter.plugin.platform.PlatformView;
import io.flutter.plugin.platform.PlatformViewFactory;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.ExecutorService;
import org.json.JSONTokener;
import org.json.JSONObject;

/** Observe public media during source preparation, then hand it to
 * the existing player. No response rewriting, ad suppression, cookie export,
 * authentication bypass or DRM extraction is performed. */
public final class MayaCinemaResolver {
    private final Activity activity;
    private final BinaryMessenger messenger;
    private final ArrayList<Slot> slots = new ArrayList<>();
    private final MethodChannel service;
    private final Map<String,MayaCinemaTransport.Download> downloads=new java.util.concurrent.ConcurrentHashMap<>();
    private final ExecutorService io=Executors.newFixedThreadPool(3);
    private int nextSession=1000000;
    private boolean closed;
    public MayaCinemaResolver(Activity activity, BinaryMessenger messenger) {
        this.activity=activity; this.messenger=messenger;
        service=new MethodChannel(messenger,"mayajaal/cinema");
        service.setMethodCallHandler((call,result)->{
            Map<?,?> args=call.arguments instanceof Map ? (Map<?,?>)call.arguments : new HashMap<>();
            if(call.method.equals("open") || call.method.equals("readDocument")) {
                String group=string(args.get("documentGroup"));
                if(call.method.equals("readDocument"))for(Slot existing:new ArrayList<>(slots))
                    if(existing.documentMode && existing.documentGroup.equals(group))existing.dispose();
                Slot slot=new Slot(activity,nextSession++,args);slots.add(slot);
                FrameLayout.LayoutParams layout=new FrameLayout.LayoutParams(640,360);
                slot.root.setTranslationX(-660);slot.root.setAlpha(0.001f);
                slot.root.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
                slot.root.setDescendantFocusability(ViewGroup.FOCUS_BLOCK_DESCENDANTS);
                activity.addContentView(slot.root,layout);
                if(call.method.equals("readDocument")){slot.documentReply=result;slot.start();}
                else result.success(slot.id);
            } else if(call.method.equals("close")) {
                int id=((Number)args.get("id")).intValue();
                for(Slot slot:new ArrayList<>(slots))if(slot.id==id)slot.dispose();
                result.success(null);
            } else if(call.method.equals("forget")) {
                MayaCinemaTransport.forget(string(args.get("context")));result.success(null);
            } else if(call.method.equals("cancelDownload")) {
                MayaCinemaTransport.Download transfer=downloads.get(string(args.get("job")));
                if(transfer!=null)transfer.cancel();
                result.success(null);
            } else if(call.method.equals("probe") || call.method.equals("download") || call.method.equals("text")) {
                String job=string(args.get("job"));
                MayaCinemaTransport.Download transfer=call.method.equals("download")?new MayaCinemaTransport.Download():null;
                if(transfer!=null)downloads.put(job,transfer);
                io.execute(()->{
                    try {
                        Object reply;
                        if(call.method.equals("probe")) reply=MayaCinemaTransport.probe(string(args.get("context")),string(args.get("url")));
                        else if(call.method.equals("text")) reply=MayaCinemaTransport.text(string(args.get("context")),string(args.get("url")));
                        else {
                            MethodChannel progress=new MethodChannel(messenger,"mayajaal/cinema_transfer/"+string(args.get("job")));
                            reply=MayaCinemaTransport.download(activity,string(args.get("context")),string(args.get("url")),string(args.get("destination")),transfer,
                                value->activity.runOnUiThread(()->progress.invokeMethod("progress",value)));
                        }
                        activity.runOnUiThread(()->result.success(reply));
                    } catch(Exception error) {
                        activity.runOnUiThread(()->result.error("MEDIA_SOURCE",error.getMessage(),null));
                    } finally {
                        if(transfer!=null)downloads.remove(job,transfer);
                    }
                });
            } else result.notImplemented();
        });
    }
    public PlatformViewFactory factory() {
        return new PlatformViewFactory(StandardMessageCodec.INSTANCE) {
            @Override public PlatformView create(Context context, int id, Object arguments) {
                Map<?,?> args=arguments instanceof Map ? (Map<?,?>)arguments : new HashMap<>();
                Slot slot=new Slot(context,id,args);slots.add(slot);return slot;
            }
        };
    }
    public void pause() { for(Slot slot:new ArrayList<>(slots))slot.pause(); }
    public void resume() { if(!closed)for(Slot slot:new ArrayList<>(slots))slot.resume(); }
    public void destroy() { closed=true; for(Slot slot:new ArrayList<>(slots))slot.dispose(); slots.clear();service.setMethodCallHandler(null);io.shutdownNow(); }
    private static String string(Object value) { return value==null?"":String.valueOf(value); }
    private static boolean publicHttps(Uri uri) {
        if(uri==null || !"https".equals(uri.getScheme()) || uri.getUserInfo()!=null ||
            (uri.getPort()!=-1 && uri.getPort()!=443))return false;
        String host=uri.getHost();
        if(host==null)return false;
        host=host.toLowerCase(Locale.ROOT);
        return host.length()<=253 && host.contains(".") && !host.contains(":") &&
            !host.matches("[0-9.]+") && !host.endsWith(".local") &&
            !host.endsWith(".localhost") && !host.endsWith(".internal");
    }
    private static String origin(Uri uri) { return "https://"+uri.getHost().toLowerCase(Locale.ROOT); }

    private final class Slot implements PlatformView {
        final FrameLayout root;
        final WebView web;
        final MethodChannel channel;
        final Uri source;
        final int id;
        final String contextId=UUID.randomUUID().toString();
        final boolean documentMode;
        final boolean titleDocument;
        final String documentGroup;
        final double minimumDuration;
        final Map<?,?> debugDocuments;
        MethodChannel.Result documentReply;
        long documentDeadline;
        final String prepare, observer, catalogScript;
        final Set<String> origins = new HashSet<>();
        final Set<String> observedOrigins=Collections.synchronizedSet(new HashSet<>());
        final LinkedHashMap<String,Map<String,String>> requests=new LinkedHashMap<>();
        ScriptHandler script;
        JavaScriptReplyProxy mediaReply;
        volatile boolean disposed, stopped=true;
        boolean sent, supported, resumePending;
        int preparationTick;
        Slot(Context context,int id,Map<?,?> args) {
            root=new FrameLayout(context);root.setBackgroundColor(Color.BLACK);
            this.id=id;documentMode=Boolean.TRUE.equals(args.get("documentMode"));titleDocument=Boolean.TRUE.equals(args.get("titlePage"));
            documentGroup=string(args.get("documentGroup"));
            Object min=args.get("minimumDuration");minimumDuration=min instanceof Number?Math.max(.25,((Number)min).doubleValue()):120;
            debugDocuments=(activity.getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE)!=0 && args.get("debugDocuments") instanceof Map
                ?(Map<?,?>)args.get("debugDocuments"):null;
            source=Uri.parse(string(args.get("source")));
            prepare=string(args.get("prepareScript"));observer=string(args.get("observerScript"));catalogScript=string(args.get("catalogScript"));
            if(publicHttps(source))origins.add(origin(source));
            Object advertised=args.get("serverOrigins");
            if(advertised instanceof List)for(Object value:(List<?>)advertised){
                if(origins.size()>101)break;
                Uri candidate=Uri.parse(string(value));
                if(publicHttps(candidate))origins.add(origin(candidate));
            }
            web=new WebView(context);
            // These offscreen slots only discover sources. BetterPlayer owns audio.
            boolean canMute=WebViewFeature.isFeatureSupported(WebViewFeature.MUTE_AUDIO);
            if(canMute) WebViewCompat.setAudioMuted(web,true);
            web.setBackgroundColor(Color.BLACK);
            root.addView(web,new FrameLayout.LayoutParams(-1,-1));
            channel=new MethodChannel(messenger,"mayajaal/cinema_source/"+id);
            WebSettings settings=web.getSettings();
            settings.setJavaScriptEnabled(true);
            // Match the on-device WebView used for interactive Cinegram verification.
            if (!"cinegram.tv".equalsIgnoreCase(source.getHost())) {
                settings.setUserAgentString("Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36");
            }
            settings.setDomStorageEnabled(true);
            settings.setMediaPlaybackRequiresUserGesture(documentMode || !canMute);
            android.webkit.CookieManager.getInstance().setAcceptThirdPartyCookies(web,true);
            settings.setAllowFileAccess(false);
            settings.setAllowContentAccess(false);
            settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
            settings.setJavaScriptCanOpenWindowsAutomatically(false);
            settings.setSupportMultipleWindows(true);
            if(Build.VERSION.SDK_INT>=26)settings.setSafeBrowsingEnabled(true);
            web.setWebChromeClient(new WebChromeClient());
            web.setWebViewClient(new WebViewClient(){
                @Override public boolean shouldOverrideUrlLoading(WebView view,WebResourceRequest request){
                    Uri uri=request.getUrl();
                    if(!publicHttps(uri))return true;
                    return request.isForMainFrame() && !origin(uri).equals(origin(source)) && (providerPage==null || !origin(uri).equals(origin(providerPage)));
                }
                @Override public WebResourceResponse shouldInterceptRequest(WebView view,WebResourceRequest request){
                    // Observe only. The WebView performs the original request and renders it normally.
                    if(!stopped && !disposed && publicHttps(request.getUrl()) && "GET".equals(request.getMethod())){
                        observedOrigins.add(origin(request.getUrl()));
                        synchronized(requests){
                            requests.put(request.getUrl().toString(),new HashMap<>(request.getRequestHeaders()));
                            while(requests.size()>2048)requests.remove(requests.keySet().iterator().next());
                        }
                    }
                    if(debugDocuments!=null && debugDocuments.get(request.getUrl().toString()) instanceof String)
                        return new WebResourceResponse("text/html","UTF-8",new java.io.ByteArrayInputStream(
                            string(debugDocuments.get(request.getUrl().toString())).getBytes(java.nio.charset.StandardCharsets.UTF_8)));
                    return null;
                }
                @Override public void onPageFinished(WebView view,String url){
                    if(disposed || stopped)return;
                    Uri page=Uri.parse(url);
                    if(publicHttps(page) && origin(page).equals(origin(source))){
                        preparationTick=0;
                        // DOM reads already poll from start; embedded players and poster
                        // requests can keep onPageFinished pending indefinitely.
                        if(!documentMode)preparePlayer();
                        channel.invokeMethod("ready",null);
                    }
                }
                @Override public void onReceivedError(WebView view,WebResourceRequest request,WebResourceError error){
                    if(request.isForMainFrame() && !disposed && !stopped)channel.invokeMethod("error","network");
                }
                @Override public void onReceivedHttpError(WebView view,WebResourceRequest request,WebResourceResponse response){
                    if(request.isForMainFrame() && response.getStatusCode()>=400 && !disposed && !stopped)
                        channel.invokeMethod("error","network");
                }
            });
            supported=WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER) &&
                WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT);
            if(supported && !origins.isEmpty() && !documentMode){
                Set<String> frameRules=Collections.singleton("*");
                WebViewCompat.addWebMessageListener(web,"MayaCinemaMedia",frameRules,(view,message,sourceOrigin,mainFrame,reply)->{
                    if(disposed || stopped || sent || !publicHttps(sourceOrigin))return;
                    String raw=message.getData();
                    if(raw==null || raw.length()>16384)return;
                    try{
                        JSONObject data=new JSONObject(raw);
                        if ("cinegram.tv".equalsIgnoreCase(source.getHost()) &&
                                "cinegramVerification".equals(data.optString("type"))) {
                            channel.invokeMethod("cinegramVerification", null);
                            return;
                        }
                        if("diagnostic".equals(data.optString("type"))){
                            if((activity.getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE)!=0)
                                channel.invokeMethod("diagnostic",data.toString());
                            return;
                        }
                        if("sourceError".equals(data.optString("type"))){
                            Uri frame=Uri.parse(data.optString("frame"));
                            Set<String> playerHosts=new HashSet<>(java.util.Arrays.asList("vidcore.io","vidfast.vc","vidy.st","player-4aq.pages.dev"));
                            if(publicHttps(frame) && origin(frame).equals(origin(sourceOrigin)) && playerHosts.contains(frame.getHost()) &&
                                (origins.contains(origin(frame)) || observedOrigins.contains(origin(frame))))
                                {if(!openAdvertisedProvider(frame,mainFrame,data.optString("reason")))channel.invokeMethod("sourceFailed",null);}
                            return;
                        }
                        if("protected".equals(data.optString("type"))){channel.invokeMethod("error","protected");return;}
                        if(!"media".equals(data.optString("type")) || data.optBoolean("drm",true))return;
                        Uri uri=Uri.parse(data.optString("url")),frame=Uri.parse(data.optString("frame"));
                        double duration=data.optDouble("duration",0);
                        if(!publicHttps(uri) || !publicHttps(frame) || !origin(frame).equals(origin(sourceOrigin)) ||
                            !Double.isFinite(duration) || duration<minimumDuration || duration>86400 ||
                            data.optString("url").length()>8192)return;
                        Map<String,String> captured;
                        Map<String,Map<String,String>> observed;
                        synchronized(requests){
                            if(!origins.contains(origin(frame)) && !observedOrigins.contains(origin(frame)))return;
                            captured=requests.get(uri.toString());observed=new HashMap<>(requests);
                        }
                        if(captured==null){reply.postMessage(uri.toString());return;}
                        Map<String,String> headers=new HashMap<>();
                        headers.put("User-Agent",settings.getUserAgentString());
                        headers.put("Referer",frame.buildUpon().fragment(null).build().toString());
                        for(Map.Entry<String,String> entry:captured.entrySet()){
                            String name=entry.getKey().toLowerCase(Locale.ROOT),value=entry.getValue();
                            if(value==null || value.length()>2048 || value.contains("\r") || value.contains("\n"))continue;
                            if(name.equals("user-agent"))headers.put("User-Agent",value);
                            if(name.equals("referer") || name.equals("origin")){
                                Uri ref=Uri.parse(value);
                                if(publicHttps(ref))
                                    headers.put(name.equals("referer")?"Referer":"Origin",name.equals("referer")
                                        ?ref.buildUpon().fragment(null).build().toString():origin(ref));
                            }
                        }
                        Map<String,Object> output=new HashMap<>();
                        MayaCinemaTransport.remember(contextId,settings.getUserAgentString(),frame,observed,captured);
                        headers.put(MayaCinemaTransport.HEADER,contextId);
                        output.put("context",contextId);
                        output.put("url",uri.toString());output.put("headers",headers);
                        output.put("duration",duration);output.put("format",data.optString("format"));output.put("drm",false);
                        org.json.JSONArray labels=data.optJSONArray("audioLabels");
                        if(labels!=null){
                            java.util.List<String> audio=new java.util.ArrayList<>();
                            for(int i=0;i<Math.min(labels.length(),32);i++){
                                Object item=labels.opt(i);
                                if(!(item instanceof String))continue;
                                String label=((String)item).trim();
                                if(!label.isEmpty() && label.length()<=64 && !audio.contains(label))audio.add(label);
                            }
                            output.put("audioLabels",audio);
                            String active=data.optString("activeAudio","");
                            if(audio.contains(active))output.put("activeAudio",active);
                        }
                        sent=true;mediaReply=reply;channel.invokeMethod("media",output);
                    }catch(Exception ignored){}
                });
                script=WebViewCompat.addDocumentStartJavaScript(web,observer,frameRules);
            }
            channel.setMethodCallHandler((call,result)->{
                switch(call.method){
                    case "start":start();result.success(null);break;
                    case "stop":resumePending=false;stop();result.success(null);break;
                    case "rejectMedia":
                        sent=false;
                        // Reply to the same frame that supplied the rejected candidate.
                        if(mediaReply!=null)mediaReply.postMessage(string(call.arguments));
                        result.success(null);break;
                    default:result.notImplemented();
                }
            });
        }
        Uri providerPage;
        boolean openAdvertisedProvider(Uri frame,boolean mainFrame,String reason){
            if(documentMode || mainFrame || providerPage!=null || !"unsupported_frame".equals(reason) || !publicHttps(frame))return false;
            if(!java.util.Arrays.asList("vidfast.vc","vidy.st","vidcore.io").contains(frame.getHost()))return false;
            List<String> rootPath=source.getPathSegments(),playerPath=frame.getPathSegments();
            int offset;
            if("7reels.cc".equals(source.getHost()))offset=0;
            else if("nightflix.st".equals(source.getHost()))offset=!rootPath.isEmpty()&&"watch".equals(rootPath.get(0))?1:0;
            else return false;
            if(rootPath.size()<offset+2 || playerPath.size()<2 ||
                !rootPath.get(offset).equals(playerPath.get(0)) || !rootPath.get(offset+1).matches("[0-9]+") ||
                !rootPath.get(offset+1).equals(playerPath.get(1)))return false;
            if("tv".equals(playerPath.get(0))){
                String season=source.getQueryParameter("season"),episode=source.getQueryParameter("episode");
                if(season==null)season=source.getQueryParameter("s");if(episode==null)episode=source.getQueryParameter("e");
                if(season==null)season="1";if(episode==null)episode="1";
                if(playerPath.size()!=4 || !season.equals(playerPath.get(2)) || !episode.equals(playerPath.get(3)))return false;
            }else if(!"movie".equals(playerPath.get(0)) || playerPath.size()!=2)return false;
            synchronized(requests){if(!requests.containsKey(frame.toString()))return false;}
            // Normal navigation to the exact player already advertised and
            // requested by the page. No sandbox/security settings are changed.
            providerPage=frame;channel.invokeMethod("status","Opening the advertised video player…");
            Map<String,String> headers=new HashMap<>();headers.put("Referer",source.toString());
            web.loadUrl(frame.toString(),headers);return true;
        }
        void readDocument(){
            if(disposed || stopped || documentReply==null)return;
            if(!prepare.isEmpty())web.evaluateJavascript(prepare,null);
            String selector=titleDocument?"main h1,h1.entry-title,h1.font-display,h1.font-bebas,.data h1,.videodetails h1":"a[href*=\\\"/movie/\\\"] img,a[href*=\\\"/tv/\\\"] img,a[href*=\\\"/watch/\\\"] img";
            String js="(()=>{if(((location.hostname==='nightflix.st' && location.pathname.startsWith('/watch/tv/')) || (location.hostname==='7reels.cc' && location.pathname.startsWith('/tv/'))) && document.documentElement.getAttribute('data-maya-episode-ready')!=='1')return '';const ready=document.querySelector('"+selector+"');"+
                "if(!ready || document.querySelector('.cf-turnstile,.g-recaptcha,.h-captcha,input[name=cf-turnstile-response]') || /just a moment|attention required.*cloudflare/i.test(document.title) || /sorry,? you have been blocked/i.test(document.body?.innerText||''))return '';const copy=document.documentElement.cloneNode(true);copy.querySelectorAll('script,style,noscript,nav,header,footer').forEach(e=>e.remove());return copy.outerHTML.slice(0,1800000);})()";
            if(!titleDocument && !catalogScript.isEmpty())js=catalogScript;
            web.evaluateJavascript(js,value->{
                if(disposed || documentReply==null)return;
                try {
                    Object decoded=new JSONTokener(value).nextValue();
                    if(decoded instanceof String && ((String)decoded).length()>100){
                        MethodChannel.Result reply=documentReply;documentReply=null;reply.success(decoded);dispose();return;
                    }
                }catch(Exception ignored){}
                if(System.currentTimeMillis()>documentDeadline){
                    MethodChannel.Result reply=documentReply;documentReply=null;reply.error("CATALOG_TIMEOUT","This library did not return readable titles.",null);dispose();
                }else web.postDelayed(this::readDocument,250);
            });
        }
        void preparePlayer(){
            if(disposed || stopped || sent || preparationTick++>=30)return;
            web.evaluateJavascript(prepare,null);
            web.postDelayed(this::preparePlayer,400);
        }
        void start(){
            if(disposed || closed)return;
            if(!supported && !documentMode){channel.invokeMethod("error","webview");return;}
            Set<String> sources=new HashSet<>(java.util.Arrays.asList("m1.multimovies.courses","m1.multimovies.bar","cinegram.tv","cinemalux.motorcycles","cinemalux.courses","9xflix.review","nightflix.st","net11.cc","ghostflix.st","ghostflix.uk","7reels.cc"));
            if(!publicHttps(source) || !sources.contains(source.getHost()) ||
                !documentMode && !source.getPath().matches("/(movie|movies|series|tv|tvshows|episodes|watch|show|shows|m)/.+") ||
                source.getPath().contains("..")){
                channel.invokeMethod("error","source");return;
            }
            stopped=false;sent=false;mediaReply=null;
            documentDeadline=System.currentTimeMillis()+(catalogScript.isEmpty()?10000:20000);
            synchronized(requests){requests.clear();}
            web.onResume();web.loadUrl(source.toString());
            if(documentMode)web.postDelayed(this::readDocument,250);
            if(documentMode)web.postDelayed(()->{
                if(documentReply!=null){MethodChannel.Result reply=documentReply;documentReply=null;reply.error("CATALOG_TIMEOUT","This library did not return readable titles.",null);dispose();}
            },catalogScript.isEmpty()?10500:20500);
        }
        void stop(){
            if(disposed)return;
            stopped=true;mediaReply=null;web.stopLoading();web.loadUrl("about:blank");web.onPause();
            synchronized(requests){requests.clear();}
        }
        void pause(){resumePending=!stopped;stop();}
        void resume(){if(resumePending){resumePending=false;start();}}
        @Override public View getView(){return root;}
        @Override public void dispose(){
            if(disposed)return;
            stop();disposed=true;resumePending=false;slots.remove(this);
            channel.setMethodCallHandler(null);
            if(script!=null){script.remove();script=null;}
            if(supported && !documentMode)WebViewCompat.removeWebMessageListener(web,"MayaCinemaMedia");
            root.removeAllViews();web.destroy();
            if(root.getParent() instanceof ViewGroup)((ViewGroup)root.getParent()).removeView(root);
            if(documentReply!=null){documentReply.error("CATALOG_CLOSED","Library request closed.",null);documentReply=null;}
        }
    }
}
