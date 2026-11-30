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
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import org.json.JSONObject;

/** Observe public media during source preparation, then hand it to
 * the existing player. No response rewriting, ad suppression, cookie export,
 * authentication bypass or DRM extraction is performed. */
public final class MayaCinemaResolver {
    private final Activity activity;
    private final BinaryMessenger messenger;
    private final ArrayList<Slot> slots = new ArrayList<>();
    private boolean closed;
    public MayaCinemaResolver(Activity activity, BinaryMessenger messenger) {
        this.activity=activity; this.messenger=messenger;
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
    public void destroy() { closed=true; for(Slot slot:new ArrayList<>(slots))slot.dispose(); slots.clear(); }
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
        final String prepare, observer;
        final Set<String> origins = new HashSet<>();
        final LinkedHashMap<String,Map<String,String>> requests=new LinkedHashMap<>();
        ScriptHandler script;
        JavaScriptReplyProxy mediaReply;
        volatile boolean disposed, stopped=true;
        boolean sent, supported, resumePending;
        int preparationTick;
        Slot(Context context,int id,Map<?,?> args) {
            root=new FrameLayout(context);root.setBackgroundColor(Color.BLACK);
            source=Uri.parse(string(args.get("source")));
            prepare=string(args.get("prepareScript"));observer=string(args.get("observerScript"));
            if(publicHttps(source))origins.add(origin(source));
            Object advertised=args.get("serverOrigins");
            if(advertised instanceof List)for(Object value:(List<?>)advertised){
                if(origins.size()>101)break;
                Uri candidate=Uri.parse(string(value));
                if(publicHttps(candidate))origins.add(origin(candidate));
            }
            web=new WebView(context);
            web.setBackgroundColor(Color.BLACK);
            root.addView(web,new FrameLayout.LayoutParams(-1,-1));
            channel=new MethodChannel(messenger,"mayajaal/cinema_source/"+id);
            WebSettings settings=web.getSettings();
            settings.setJavaScriptEnabled(true);
            settings.setDomStorageEnabled(true);
            settings.setMediaPlaybackRequiresUserGesture(false);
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
                    return request.isForMainFrame() && !origin(uri).equals(origin(source));
                }
                @Override public WebResourceResponse shouldInterceptRequest(WebView view,WebResourceRequest request){
                    // Observe only. The WebView performs the original request and renders it normally.
                    if(!stopped && !disposed && publicHttps(request.getUrl()) && "GET".equals(request.getMethod())){
                        synchronized(requests){
                            requests.put(request.getUrl().toString(),new HashMap<>(request.getRequestHeaders()));
                            while(requests.size()>256)requests.remove(requests.keySet().iterator().next());
                        }
                    }
                    return null;
                }
                @Override public void onPageFinished(WebView view,String url){
                    if(disposed || stopped)return;
                    Uri page=Uri.parse(url);
                    if(publicHttps(page) && origin(page).equals(origin(source))){
                        preparationTick=0;
                        preparePlayer();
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
            if(supported && !origins.isEmpty()){
                WebViewCompat.addWebMessageListener(web,"MayaCinemaMedia",origins,(view,message,sourceOrigin,mainFrame,reply)->{
                    if(disposed || stopped || sent || !publicHttps(sourceOrigin) || !origins.contains(origin(sourceOrigin)))return;
                    String raw=message.getData();
                    if(raw==null || raw.length()>16384)return;
                    try{
                        JSONObject data=new JSONObject(raw);
                        if("protected".equals(data.optString("type"))){channel.invokeMethod("error","protected");return;}
                        if(!"media".equals(data.optString("type")) || data.optBoolean("drm",true))return;
                        Uri uri=Uri.parse(data.optString("url")),frame=Uri.parse(data.optString("frame"));
                        double duration=data.optDouble("duration",0);
                        if(!publicHttps(uri) || !publicHttps(frame) || !origin(frame).equals(origin(sourceOrigin)) ||
                            !Double.isFinite(duration) || duration<120 || duration>86400 ||
                            data.optString("url").length()>8192)return;
                        Map<String,String> captured;
                        synchronized(requests){captured=requests.get(uri.toString());}
                        if(captured==null){reply.postMessage(uri.toString());return;}
                        Map<String,String> headers=new HashMap<>();
                        headers.put("User-Agent",settings.getUserAgentString());
                        headers.put("Referer",frame.buildUpon().clearQuery().fragment(null).build().toString());
                        for(Map.Entry<String,String> entry:captured.entrySet()){
                            String name=entry.getKey().toLowerCase(Locale.ROOT),value=entry.getValue();
                            if(value==null || value.length()>2048 || value.contains("\r") || value.contains("\n"))continue;
                            if(name.equals("user-agent"))headers.put("User-Agent",value);
                            if(name.equals("referer") || name.equals("origin")){
                                Uri ref=Uri.parse(value);
                                if(publicHttps(ref) && origins.contains(origin(ref)))
                                    headers.put(name.equals("referer")?"Referer":"Origin",name.equals("referer")
                                        ?ref.buildUpon().clearQuery().fragment(null).build().toString():origin(ref));
                            }
                        }
                        Map<String,Object> output=new HashMap<>();
                        output.put("url",uri.toString());output.put("headers",headers);
                        output.put("duration",duration);output.put("format",data.optString("format"));output.put("drm",false);
                        sent=true;mediaReply=reply;channel.invokeMethod("media",output);
                    }catch(Exception ignored){}
                });
                script=WebViewCompat.addDocumentStartJavaScript(web,observer,origins);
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
        void preparePlayer(){
            if(disposed || stopped || sent || preparationTick++>=30)return;
            web.evaluateJavascript(prepare,null);
            web.postDelayed(this::preparePlayer,400);
        }
        void start(){
            if(disposed || closed)return;
            if(!supported){channel.invokeMethod("error","webview");return;}
            Set<String> sources=new HashSet<>(java.util.Arrays.asList("m1.multimovies.courses","cinegram.tv","cinemalux.motorcycles","9xflix.review","nightflix.st","net11.cc","ghostflix.st"));
            if(!publicHttps(source) || !sources.contains(source.getHost()) ||
                !source.getPath().matches("/(movie|movies|series|tv|tvshows|episodes|watch|show|shows|m)/.+") ||
                source.getPath().contains("..")){
                channel.invokeMethod("error","source");return;
            }
            stopped=false;sent=false;mediaReply=null;
            synchronized(requests){requests.clear();}
            web.onResume();web.loadUrl(source.toString());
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
            if(supported)WebViewCompat.removeWebMessageListener(web,"MayaCinemaMedia");
            root.removeAllViews();web.destroy();
        }
    }
}
