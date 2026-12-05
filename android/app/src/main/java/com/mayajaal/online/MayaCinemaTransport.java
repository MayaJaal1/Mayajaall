package com.mayajaal.online;

import android.app.Activity;
import android.net.Uri;
import android.webkit.CookieManager;
import com.google.android.exoplayer2.ext.okhttp.OkHttpDataSource;
import com.google.android.exoplayer2.upstream.DataSource;
import io.flutter.plugin.common.MethodChannel;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.TimeUnit;
import okhttp3.Cookie;
import okhttp3.CookieJar;
import okhttp3.HttpUrl;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.Response;

/** Preserve the normal public player's HTTP session inside Android. Cookies and
 * the private context marker never cross into Dart or leave in HTTP headers. */
public final class MayaCinemaTransport {
    public static final String HEADER = "X-Maya-Media-Context";
    private static final LinkedHashMap<String,Context> contexts = new LinkedHashMap<>();
    private MayaCinemaTransport() {}
    static boolean publicHttps(Uri uri) {
        if(uri==null || !"https".equals(uri.getScheme()) || uri.getUserInfo()!=null ||
            (uri.getPort()!=-1 && uri.getPort()!=443)) return false;
        String h=uri.getHost();
        return h!=null && h.length()<=253 && h.contains(".") && !h.contains(":") &&
            !h.matches("[0-9.]+") && !h.endsWith(".local") && !h.endsWith(".localhost") && !h.endsWith(".internal");
    }
    static synchronized void remember(String id, String userAgent, Uri frame,
            Map<String,Map<String,String>> observed, Map<String,String> selected) {
        Map<String,String> headers=clean(selected);
        headers.put("User-Agent",userAgent);
        headers.putIfAbsent("Referer",frame.buildUpon().fragment(null).build().toString());
        headers.putIfAbsent("Origin","https://"+frame.getHost());
        contexts.put(id,new Context(headers,observed));
        while(contexts.size()>12) contexts.remove(contexts.keySet().iterator().next());
    }
    static synchronized void forget(String id) { contexts.remove(id); }
    private static synchronized Context context(String id) {
        Context c=contexts.get(id);
        if(c==null) throw new IllegalStateException("Video session expired; reopen the video.");
        return c;
    }
    private static Map<String,String> clean(Map<String,String> input) {
        Map<String,String> out=new HashMap<>();
        for(Map.Entry<String,String> e:input.entrySet()) {
            String key=e.getKey().toLowerCase(Locale.ROOT), value=e.getValue();
            if(value==null || value.length()>8192 || value.contains("\r") || value.contains("\n"))continue;
            if(key.equals("referer") || key.equals("origin")) {
                if(publicHttps(Uri.parse(value))) out.put(key.equals("referer")?"Referer":"Origin",value);
            } else if(key.equals("user-agent")) out.put("User-Agent",value);
        }
        return out;
    }
    private static final class Context {
        final Map<String,String> headers;
        final Map<String,Map<String,String>> requests=new HashMap<>();
        final Set<String> cookieHosts=Collections.synchronizedSet(new HashSet<>());
        final OkHttpClient client;
        Context(Map<String,String> h, Map<String,Map<String,String>> seen) {
            headers=h;
            for(Map.Entry<String,Map<String,String>> e:seen.entrySet()) {
                Uri uri=Uri.parse(e.getKey());
                if(publicHttps(uri)) {requests.put(e.getKey(),clean(e.getValue()));cookieHosts.add(uri.getHost());}
            }
            client=new OkHttpClient.Builder().connectTimeout(8,TimeUnit.SECONDS).readTimeout(30,TimeUnit.SECONDS)
                .followSslRedirects(false).cookieJar(new CookieJar() {
                    public List<Cookie> loadForRequest(HttpUrl url) {
                        if(!url.isHttps() || !cookieHosts.contains(url.host()))return Collections.emptyList();
                        String raw=CookieManager.getInstance().getCookie(url.toString());
                        if(raw==null)return Collections.emptyList();
                        List<Cookie> cookies=new ArrayList<>();
                        for(String pair:raw.split(";")) {
                            Cookie cookie=Cookie.parse(url,pair.trim()+"; Path=/; Secure");
                            if(cookie!=null)cookies.add(cookie);
                        }
                        return cookies;
                    }
                    public void saveFromResponse(HttpUrl url,List<Cookie> cookies) {
                        if(!url.isHttps() || !publicHttps(Uri.parse(url.toString())))return;
                        cookieHosts.add(url.host());
                        for(Cookie cookie:cookies)CookieManager.getInstance().setCookie(url.toString(),cookie.toString());
                    }
                }).addNetworkInterceptor(chain->{
                    Request original=chain.request();
                    if(!publicHttps(Uri.parse(original.url().toString())))throw new java.io.IOException("Unsupported video address");
                    Request.Builder request=original.newBuilder().removeHeader(HEADER).removeHeader("Authorization");
                    Map<String,String> actual=requests.get(original.url().toString());
                    for(Map.Entry<String,String> e:(actual==null?headers:actual).entrySet())request.header(e.getKey(),e.getValue());
                    request.header("Accept-Encoding","identity");
                    return chain.proceed(request.build());
                }).build();
        }
    }
    public static DataSource.Factory dataSource(String id,String userAgent,Map<String,String> supplied) {
        Context c=context(id);
        Map<String,String> headers=new HashMap<>(supplied);
        headers.remove(HEADER);headers.remove("Cookie");headers.remove("cookie");headers.remove("Authorization");
        return new OkHttpDataSource.Factory(c.client).setDefaultRequestProperties(headers);
    }
    static String format(byte[] bytes,int size,Uri uri) {
        String text=new String(bytes,0,size,StandardCharsets.UTF_8).replace("\ufeff","").trim();
        if(text.startsWith("#EXTM3U") && text.contains("#EXT"))return "hls";
        if(size>=12 && bytes[4]=='f' && bytes[5]=='t' && bytes[6]=='y' && bytes[7]=='p')return "mp4";
        if(size>=4 && (bytes[0]&255)==0x1a && (bytes[1]&255)==0x45 && (bytes[2]&255)==0xdf && (bytes[3]&255)==0xa3)
            return text.contains("matroska") || uri.getPath().toLowerCase(Locale.ROOT).endsWith(".mkv") ? "mkv" : "webm";
        return "";
    }
    static Map<String,Object> probe(String id,String address) throws Exception {
        if(!publicHttps(Uri.parse(address)))throw new java.io.IOException("Unsupported video address");
        Context c=context(id);
        okhttp3.Call call=c.client.newCall(new Request.Builder().url(address).header("Range","bytes=0-4095").build());
        call.timeout().timeout(10,TimeUnit.SECONDS);
        try(Response response=call.execute()) {
            if(!response.isSuccessful() || response.body()==null)throw new java.io.IOException("Video source HTTP "+response.code());
            byte[] bytes=new byte[4096];int count=0;
            try(InputStream stream=response.body().byteStream()) {while(count<bytes.length){int n=stream.read(bytes,count,bytes.length-count);if(n<0)break;count+=n;}}
            String format=format(bytes,count,Uri.parse(response.request().url().toString()));
            if(format.isEmpty())throw new java.io.IOException("The source returned a page instead of video.");
            Map<String,Object> result=new HashMap<>();
            result.put("url",response.request().url().toString());result.put("format",format);
            if (!format.equals("hls")) {
                long fileSize = response.code() == 200 ? response.body().contentLength() : 0;
                String range = response.header("Content-Range", "");
                if (response.code() == 206 && range.matches("bytes [0-9]+-[0-9]+/[0-9]+")) {
                    try {
                        fileSize = Long.parseLong(range.substring(range.lastIndexOf('/') + 1));
                    } catch (NumberFormatException ignored) {
                        fileSize = 0;
                    }
                }
                if (fileSize > 0) result.put("fileSizeBytes", fileSize);
            }
            Map<String,String> safe=new HashMap<>(c.headers);safe.put(HEADER,id);result.put("headers",safe);
            return result;
        }
    }
    static String text(String id,String address) throws Exception {
        if(!publicHttps(Uri.parse(address)))throw new java.io.IOException("Unsupported media metadata address");
        Context c=context(id);
        okhttp3.Call call=c.client.newCall(new Request.Builder().url(address).build());
        call.timeout().timeout(10,TimeUnit.SECONDS);
        try(Response response=call.execute()) {
            if(!response.isSuccessful() || response.body()==null)throw new java.io.IOException("Media metadata HTTP "+response.code());
            java.io.ByteArrayOutputStream bytes=new java.io.ByteArrayOutputStream();
            try(InputStream input=response.body().byteStream()) {
                byte[] block=new byte[8192];int n;
                while((n=input.read(block))!=-1) {if(bytes.size()+n>1024*1024)throw new java.io.IOException("Media metadata is too large");bytes.write(block,0,n);}
            }
            String body=new String(bytes.toByteArray(),StandardCharsets.UTF_8);
            String beginning=body.replace("\ufeff","").trim();
            if(beginning.startsWith("#EXTM3U") || beginning.startsWith("WEBVTT") || beginning.startsWith("<?xml") ||
                beginning.matches("(?s)^\\d+\\s+\\d{2}:\\d{2}:.*"))return body;
            throw new java.io.IOException("The source did not return a playlist or subtitles.");
        }
    }
    static final class Download {
        private boolean cancelled;
        private okhttp3.Call call;

        synchronized void attach(okhttp3.Call call) {
            this.call = call;
            if (cancelled) call.cancel();
        }

        synchronized void cancel() {
            cancelled = true;
            if (call != null) call.cancel();
        }
    }

    static Map<String,Object> download(Activity activity,String id,String address,String destination,Download transfer,
            java.util.function.DoubleConsumer progress) throws Exception {
        if(!publicHttps(Uri.parse(address)))throw new java.io.IOException("Unsupported file address");
        File target=new File(destination).getCanonicalFile();
        String root=new File(activity.getApplicationInfo().dataDir).getCanonicalPath()+File.separator;
        if(!target.getPath().startsWith(root) || !target.getName().endsWith(".part"))throw new java.io.IOException("Invalid download destination");
        Context c=context(id);
        okhttp3.Call call=c.client.newCall(new Request.Builder().url(address).build());
        transfer.attach(call);
        try(Response response=call.execute()) {
            if(response.code()!=200 || response.body()==null)throw new java.io.IOException("File source HTTP "+response.code());
            long total=response.body().contentLength(),received=0;
            byte[] prefix=new byte[4096],buffer=new byte[65536];int prefixSize=0;
            try(InputStream input=response.body().byteStream();FileOutputStream output=new FileOutputStream(target)) {
                int n;long last=0;
                while((n=input.read(buffer))!=-1) {
                    int copy=Math.min(n,prefix.length-prefixSize);
                    if(copy>0){System.arraycopy(buffer,0,prefix,prefixSize,copy);prefixSize+=copy;}
                    output.write(buffer,0,n);received+=n;
                    long now=System.currentTimeMillis();if(total>0 && now-last>300){progress.accept((double)received/total);last=now;}
                }
            }
            String format=format(prefix,prefixSize,Uri.parse(address));
            if(received==0 || total>=0 && received!=total || format.isEmpty() || format.equals("hls"))throw new java.io.IOException("The download is not a complete video file.");
            Map<String,Object> result=new HashMap<>();result.put("size",received);result.put("format",format);
            result.put("mime",format.equals("mkv")?"video/x-matroska":format.equals("webm")?"video/webm":"video/mp4");return result;
        } catch(Exception e) {target.delete();throw e;}
    }
}
