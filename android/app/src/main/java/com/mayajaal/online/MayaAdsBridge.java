package com.mayajaal.online;

import android.app.Activity;
import android.content.Context;
import android.graphics.Color;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.*;
import com.startapp.sdk.adsbase.StartAppSDK;
import com.startapp.sdk.adsbase.StartAppAd;
import com.startapp.sdk.adsbase.Ad;
import com.startapp.sdk.adsbase.adlisteners.AdEventListener;
import com.startapp.sdk.adsbase.adlisteners.AdDisplayListener;
import com.startapp.sdk.ads.banner.Banner;
import com.startapp.sdk.ads.banner.Mrec;
import com.startapp.sdk.ads.banner.Cover;
import com.startapp.sdk.ads.banner.BannerListener;
import com.startapp.sdk.ads.nativead.StartAppNativeAd;
import com.startapp.sdk.ads.nativead.NativeAdPreferences;
import com.startapp.sdk.ads.nativead.NativeAdDetails;
import com.inmobi.sdk.InMobiSdk;
import com.inmobi.ads.*;
import com.inmobi.ads.listeners.*;
import com.inmobi.media.ads.nativeAd.InMobiNativeViewData;
import com.squareup.picasso.Picasso;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.StandardMessageCodec;
import io.flutter.plugin.platform.PlatformView;
import io.flutter.plugin.platform.PlatformViewFactory;
import org.json.JSONObject;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Map;
import java.util.function.Consumer;

/** Native Android bridge. Requests require a permitted network and privacy configuration. */
public final class MayaAdsBridge {
    private static final String TAG = "MayaAds";
    private static final String ACCOUNT = "a49ee54505e3485b8dec270ba7bb4182";
    private static final long BANNER=10000900525L, INTERSTITIAL=10000900530L, REWARDED=10000900538L, NATIVE=10000900548L;
    private final Activity activity;
    private final BinaryMessenger messenger;
    private final Handler ui = new Handler(Looper.getMainLooper());
    private final ArrayList<Consumer<Boolean>> waiting = new ArrayList<>();
    private final ArrayList<Slot> slots = new ArrayList<>();
    private int slotNetworkSequence=0;
    private boolean allowed, ready, initializing, closed, foreground;
    private boolean startAllowed, inmobiAllowed, startReady, startLoading, startShowing;
    private StartAppAd startFull;
    private StartAppAd transitionVideo;
    private InMobiInterstitial transitionBackup;
    private boolean transitionUsingBackup, transitionStatic, transitionTriedStatic;
    private boolean transitionTriedInMobi=false;
    private String transitionFailure="";
    private MethodChannel.Result transitionLoad, transitionShow;
    private long transitionLoadedAt, lastTransitionRequest;
    private boolean transitionDisplayed;
    private int startEpoch;
    private MethodChannel.Result deliveryProbe;
    private long lastDeliveryProbe;
    private static final String START_APP_ID="210201394";
    private boolean personalizedAllowed;
    private long consentTimestamp;
    private Boolean lastReportedPas;
    private long lastReportedTimestamp;
    private long startFullLoadedAt;
    private StartAppAd activeExitAd;
    private void reportStartConsent(){
        final boolean pas=startAllowed && personalizedAllowed;
        // The saved choice time, not the time a screen or banner is opened.
        if(lastReportedPas!=null && lastReportedPas==pas && lastReportedTimestamp==consentTimestamp)return;
        StartAppSDK.setUserConsent(activity,"pas",consentTimestamp>0?consentTimestamp:System.currentTimeMillis(),pas);
        lastReportedPas=pas;lastReportedTimestamp=consentTimestamp;
    }
    private boolean initStart() {
        if (!startAllowed || closed) return false;
        try {
            if (!startReady) {
                StartAppSDK.setTestAdsEnabled(false);
                StartAppSDK.init(activity, START_APP_ID, false);
                StartAppAd.disableSplash();
                startReady=true;
            }
            reportStartConsent();
            return true;
        } catch (RuntimeException | LinkageError error) { Log.w(TAG,"Start.io init",error); startReady=false; return false; }
    }
    private int initGeneration;
    private InMobiInterstitial interstitial, rewarded;
    private boolean loadingInterstitial, showingInterstitial, showingReward, earned;
    private long lastInterstitial;
    private MethodChannel.Result pendingReward;
    private final MethodChannel channel;
    public MayaAdsBridge(Activity a, BinaryMessenger m) {
        activity=a; messenger=m; foreground=true;
        channel=new MethodChannel(m,"mayajaal/ads");
        channel.setMethodCallHandler((call,result)-> {
            switch(call.method) {
                case "configure":
                    Map<?,?> cfg=call.arguments instanceof Map ? (Map<?,?>)call.arguments : Collections.emptyMap();
                    startAllowed=MayaAdsMode.START && Boolean.TRUE.equals(cfg.get("start"));
                    inmobiAllowed=MayaAdsMode.INMOBI && Boolean.TRUE.equals(cfg.get("inmobi"));
                    personalizedAllowed=startAllowed && Boolean.TRUE.equals(cfg.get("personalized"));
                    Object ts=cfg.get("consentTimestamp");
                    consentTimestamp=ts instanceof Number?((Number)ts).longValue():0;
                    allowed=MayaAdsMode.ENABLED && (startAllowed || inmobiAllowed);
                    if (!allowed) { withdraw(); result.success(false); }
                    else if(initStart()) { result.success(true); if(inmobiAllowed)ensure(ok->{}); }
                    else ensure(result::success);
                    break;
                case "checkStartDelivery": checkStartDelivery(result); break;
                case "startConfiguration": result.success("Package: "+activity.getPackageName()+" | Start.io App ID: "+START_APP_ID+" | Production ads | PAS: "+(startAllowed&&personalizedAllowed?"explicit opt-in":"off")+" | SDK init: "+(startReady?"called successfully":"not ready")); break;
                case "preload":
                    if(allowed) preloadPrimary(); result.success(null); break;
                case "showInterstitial": showPrimary(); result.success(null); break;
                case "reward": rewardPrimary(result); break;
                case "offerwall": showOfferwall(result); break;
                case "prepareTransitionVideo": prepareTransitionVideo(result); break;
                case "showTransitionVideo": showTransitionVideo(result); break;
                default: result.notImplemented();
            }
        });
    }
    private static JSONObject consent(boolean value) {
        JSONObject o=new JSONObject();
        try { o.put("gdpr_consent_available",value); } catch(Exception ignored) {}
        return o;
    }
    private void safe(Runnable work) { try { work.run(); } catch(RuntimeException | LinkageError e) { Log.w(TAG,"Ad operation failed",e); } }
    private boolean visible() { return foreground && !closed && !activity.isFinishing() && !activity.isDestroyed(); }
    private void ensure(Consumer<Boolean> next) {
        if(closed || !allowed || !inmobiAllowed) { next.accept(false); return; }
        if(ready) { safe(()->InMobiSdk.updateGDPRConsent(consent(false))); next.accept(true); return; }
        waiting.add(next);
        if(initializing)return;
        initializing=true; final int epoch=++initGeneration;
        try {
            InMobiSdk.init(activity,ACCOUNT,consent(false),error->ui.post(()->{
                if(epoch!=initGeneration || closed)return;
                if(error!=null)Log.w(TAG,"Initialization: "+error.getMessage());
                finishInit(error==null);
            }));
            ui.postDelayed(()->{if(epoch==initGeneration && initializing){initGeneration++;finishInit(false);}},18000);
        } catch(RuntimeException | LinkageError e) { Log.w(TAG,"Initialization",e); finishInit(false); }
    }
    private void finishInit(boolean ok) {
        initializing=false; ready=ok;
        if(ready && !allowed) safe(()->InMobiSdk.updateGDPRConsent(consent(false)));
        ArrayList<Consumer<Boolean>> callbacks=new ArrayList<>(waiting);waiting.clear();
        for(Consumer<Boolean> cb:callbacks) safe(()->cb.accept(ok && allowed && inmobiAllowed && !closed));
    }
    private void withdraw() {
        if(deliveryProbe!=null)finishDeliveryProbe(deliveryProbe,"Cancelled: ads disabled");
        finishTransitionLoad("ads disabled");
        if(transitionShow==null){transitionVideo=null;transitionBackup=null;transitionUsingBackup=false;}
        startEpoch++; startFull=null;startLoading=false;
        personalizedAllowed=false;
        if(startReady)safe(this::reportStartConsent);
        if(ready)safe(()->InMobiSdk.updateGDPRConsent(consent(false)));
        for(Slot slot:new ArrayList<>(slots))slot.stop();
        if(!showingInterstitial){interstitial=null;loadingInterstitial=false;}
        if(!showingReward)finishReward(false);
    }
    public void resume(){foreground=true;}
    public void pause(){foreground=false;}
    public void destroy(){closed=true;allowed=false;finishTransitionShow("activity closed");withdraw();initGeneration++;finishInit(false);finishReward(false);channel.setMethodCallHandler(null);}
    public void saveTransitionState(android.os.Bundle state){
        if(transitionVideo!=null && transitionShow!=null)safe(()->transitionVideo.onSaveInstanceState(state));
    }
    public void restoreTransitionState(android.os.Bundle state){
        if(transitionVideo!=null && transitionShow!=null)safe(()->transitionVideo.onRestoreInstanceState(state));
    }
    private boolean canTransition(){
        return allowed && ((startAllowed && startReady) || inmobiAllowed) && visible() && activity.hasWindowFocus() && videoFrequencyOk() && !startShowing && !showingInterstitial && !showingReward && pendingReward==null;
    }
    private String transitionReadyStatus(String status){
        return transitionFailure.isEmpty()?status:status+" | "+transitionFailure;
    }
    private void finishTransitionLoad(String status){
        MethodChannel.Result r=transitionLoad; transitionLoad=null;
        if(!status.startsWith("ready") && transitionShow==null){transitionVideo=null;transitionBackup=null;transitionUsingBackup=false;}
        Log.i(TAG,"Video load: "+status);
        if(r!=null){final String report=status.startsWith("ready")?transitionReadyStatus(status):status;safe(()->r.success(report));}
    }
    private void finishTransitionShow(String status){
        MethodChannel.Result r=transitionShow; transitionShow=null;
        if(r==null)return;
        startShowing=false; transitionVideo=null; transitionBackup=null; transitionUsingBackup=false; transitionDisplayed=false;
        Log.i(TAG,"Video display: "+status);
        safe(()->r.success(status));
    }
    private void prepareTransitionVideo(MethodChannel.Result result){
        if(!allowed || (!(startAllowed && startReady) && !inmobiAllowed)){result.success("No permitted network ready");return;}
        if(!visible()){result.success("Activity not focused/visible");return;}
        if(!videoFrequencyOk()){result.success("Video frequency limit (45s)");return;}
        if(startShowing || showingInterstitial || showingReward || pendingReward!=null || transitionLoad!=null || transitionShow!=null){result.success("Another full-screen ad is busy");return;}
        long now=System.currentTimeMillis();
        if(now-transitionLoadedAt<60000){
            if(transitionVideo!=null){result.success(transitionReadyStatus(transitionStatic?"ready: Start.io interstitial":"ready"));return;}
            if(transitionBackup!=null && transitionBackup.isReady()){result.success(transitionReadyStatus("ready: InMobi interstitial"));return;}
        }
        if(now-lastTransitionRequest<30000){result.success("Video request cooldown (30s)");return;}
        lastTransitionRequest=now;transitionFailure="";transitionTriedInMobi=false;transitionTriedStatic=false;transitionStatic=false;transitionLoadedAt=0;transitionLoad=result;transitionVideo=null;transitionBackup=null;transitionUsingBackup=false;
        ui.postDelayed(()->{if(transitionLoad==result)finishTransitionLoad("Video/fallback load timeout (60s)"+(transitionFailure.isEmpty()?"":" | "+transitionFailure));},60000);
        loadTransitionStart(result);
    }
    private void loadTransitionStart(MethodChannel.Result result){
        if(transitionLoad!=result)return;
        transitionUsingBackup=false;transitionBackup=null;
        if(!startAllowed || !startReady){loadTransitionBackup(result,"Start.io unavailable");return;}
        Log.i(TAG,"Start.io VIDEO request sent");
        try {
            final StartAppAd ad=new StartAppAd(activity);transitionVideo=ad;
            ad.loadAd(StartAppAd.AdMode.VIDEO,new AdEventListener(){
                public void onReceiveAd(Ad a){ui.post(()->{
                    if(transitionLoad!=result || transitionVideo!=ad || transitionUsingBackup)return;
                    transitionLoadedAt=System.currentTimeMillis();finishTransitionLoad("ready");
                });}
                public void onFailedToReceiveAd(Ad a){ui.post(()->{
                    if(transitionLoad==result && transitionVideo==ad)loadTransitionBackup(result,"Start.io VIDEO load failed: "+adError(a));
                });}
            });
            ui.postDelayed(()->{if(transitionLoad==result && transitionVideo==ad)loadTransitionBackup(result,"Start.io VIDEO load timeout (30s)");},30000);
        }catch(RuntimeException | LinkageError e){Log.w(TAG,"Video transition load",e);loadTransitionBackup(result,"Start.io VIDEO load error: "+e.getClass().getSimpleName());}
    }
    private void loadTransitionBackup(MethodChannel.Result result,String primary){
        if(transitionLoad!=result || transitionUsingBackup)return;
        if(!transitionTriedStatic && startAllowed && startReady){loadTransitionStatic(result,primary);return;}
        if(!inmobiAllowed){finishTransitionLoad(primary);return;}
        if(transitionTriedInMobi){finishTransitionLoad(primary+"; InMobi already attempted");return;}
        transitionFailure=primary;transitionTriedInMobi=true;transitionUsingBackup=true;transitionVideo=null;
        Log.i(TAG,primary);
        if(!inmobiAllowed || !allowed || !visible()){transitionInMobiFailed(result,primary+"; InMobi unavailable");return;}
        ensure(ok->{
            if(transitionLoad!=result)return;
            if(!ok || !visible() || !allowed || !inmobiAllowed){transitionInMobiFailed(result,primary+"; InMobi SDK unavailable");return;}
            try{
                transitionBackup=new InMobiInterstitial(activity,INTERSTITIAL,new InterstitialAdEventListener(){
                    @Override public void onAdLoadSucceeded(InMobiInterstitial a,AdMetaInfo info){ui.post(()->{
                        if(transitionLoad==result && transitionBackup==a){transitionLoadedAt=System.currentTimeMillis();finishTransitionLoad("ready: InMobi interstitial");}
                    });}
                    @Override public void onAdLoadFailed(InMobiInterstitial a,InMobiAdRequestStatus status){ui.post(()->{
                        if(transitionLoad==result && transitionBackup==a)transitionInMobiFailed(result,primary+"; InMobi: "+status.getMessage());
                    });}
                    @Override public void onAdDisplayFailed(InMobiInterstitial a){ui.post(()->{if(transitionBackup==a && transitionShow!=null)finishTransitionShow("InMobi interstitial display failed");});}
                    @Override public void onAdDismissed(InMobiInterstitial a){ui.post(()->{if(transitionBackup==a && transitionShow!=null){finishTransitionShow("InMobi interstitial closed");}});}
                });
                final InMobiInterstitial requested=transitionBackup;
                transitionBackup.load();
                ui.postDelayed(()->{if(transitionLoad==result && transitionBackup==requested)transitionInMobiFailed(result,primary+"; InMobi load timeout");},12000);
            }catch(RuntimeException | LinkageError e){Log.w(TAG,"InMobi transition load",e);transitionInMobiFailed(result,primary+"; InMobi load error");}
        });
    }
    private void transitionInMobiFailed(MethodChannel.Result result,String reason){
        if(transitionLoad!=result)return;
        finishTransitionLoad(reason);
    }
    // An explicit, rate-limited diagnostic request. Never show the diagnostic creative,
    // count a synthetic impression, toggle test mode or change consent.
    private void checkStartDelivery(MethodChannel.Result result) {
        if(!allowed || !startAllowed || !startReady || !visible()){
            result.success("Start.io unavailable or not permitted");return;
        }
        if(deliveryProbe!=null || transitionLoad!=null || transitionShow!=null ||
            startShowing || showingInterstitial || showingReward || pendingReward!=null){
            result.success("Another ad operation is active");return;
        }
        long now=android.os.SystemClock.elapsedRealtime();
        if(lastDeliveryProbe>0 && now-lastDeliveryProbe<60000L){
            result.success("Wait 60 seconds between delivery checks");return;
        }
        android.net.ConnectivityManager cm=(android.net.ConnectivityManager)activity.getSystemService(android.content.Context.CONNECTIVITY_SERVICE);
        if(cm!=null && cm.getActiveNetwork()==null){
            result.success("Android reports no active network");return;
        }
        lastDeliveryProbe=now;deliveryProbe=result;
        try{
            StartAppAd probe=new StartAppAd(activity);
            probe.loadAd(StartAppAd.AdMode.AUTOMATIC,new AdEventListener(){
                public void onReceiveAd(Ad ad){ui.post(()->finishDeliveryProbe(result,"Start.io returned a real interstitial creative. Diagnostic only; not displayed."));}
                public void onFailedToReceiveAd(Ad ad){ui.post(()->finishDeliveryProbe(result,"Start.io request failed: "+adError(ad)));}
            });
            ui.postDelayed(()->finishDeliveryProbe(result,"Start.io did not respond within 30 seconds"),30000L);
        }catch(RuntimeException | LinkageError ex){finishDeliveryProbe(result,"Start.io request error: "+ex.getClass().getSimpleName());}
    }
    private void finishDeliveryProbe(MethodChannel.Result result,String message){
        if(deliveryProbe!=result)return;
        deliveryProbe=null;
        Log.i(TAG,"Delivery check: "+message);
        result.success(message);
    }
    private String adError(Ad ad){
        if(ad==null)return "no SDK error object";
        try {
            Object detail=ad.getClass().getMethod("getErrorMessage").invoke(ad);
            return detail==null?"SDK did not supply a reason":String.valueOf(detail);
        }catch(Exception | LinkageError e){return "see Start.io SDK logcat";}
    }
    private void loadTransitionStatic(MethodChannel.Result result,String reason){
        if(transitionLoad!=result)return;
        if(transitionTriedStatic || !startAllowed || !startReady || !allowed || !visible()){
            transitionTriedStatic=true;
            loadTransitionBackup(result,reason+"; Start.io AUTOMATIC unavailable");return;
        }
        transitionFailure=reason;transitionTriedStatic=true;transitionStatic=true;transitionUsingBackup=false;transitionBackup=null;
        Log.i(TAG,reason+"; requesting Start.io AUTOMATIC interstitial (display or video)");
        try {
            final StartAppAd ad=new StartAppAd(activity);transitionVideo=ad;
            ad.loadAd(StartAppAd.AdMode.AUTOMATIC,new AdEventListener(){
                public void onReceiveAd(Ad a){ui.post(()->{
                    if(transitionLoad==result && transitionVideo==ad){transitionLoadedAt=System.currentTimeMillis();finishTransitionLoad("ready: Start.io interstitial");}
                });}
                public void onFailedToReceiveAd(Ad a){ui.post(()->{
                    if(transitionLoad==result && transitionVideo==ad)loadTransitionBackup(result,reason+"; Start.io AUTOMATIC: "+adError(a));
                });}
            });
            ui.postDelayed(()->{if(transitionLoad==result && transitionVideo==ad)loadTransitionBackup(result,reason+"; Start.io AUTOMATIC timeout");},10000);
        }catch(RuntimeException | LinkageError e){Log.w(TAG,"Standard interstitial load",e);loadTransitionBackup(result,reason+"; Start.io AUTOMATIC load error");}
    }
    private void showTransitionVideo(MethodChannel.Result result){
        if(!canTransition() || transitionLoad!=null || transitionShow!=null || System.currentTimeMillis()-transitionLoadedAt>=60000){result.success("not ready or frequency limit");return;}
        if(transitionBackup!=null){
            if(!inmobiAllowed || !transitionBackup.isReady()){transitionBackup=null;result.success("InMobi interstitial not ready");return;}
            transitionShow=result;startShowing=true;
            try{
                transitionBackup.show();lastInterstitial=System.currentTimeMillis();
                ui.postDelayed(()->{if(transitionShow==result)finishTransitionShow("InMobi interstitial callback timeout");},120000);
            }catch(RuntimeException | LinkageError e){Log.w(TAG,"InMobi transition show",e);finishTransitionShow("InMobi display error");}
            return;
        }
        if(transitionVideo==null || !startAllowed){result.success("Start.io video unavailable");return;}
        final StartAppAd ad=transitionVideo;
        final String format=transitionStatic?"Start.io AUTOMATIC interstitial":"Start.io VIDEO";
        transitionShow=result;transitionDisplayed=false;startShowing=true;
        try{
            boolean shown=ad.showAd(new AdDisplayListener(){
                public void adDisplayed(Ad a){ui.post(()->{if(transitionShow==result){transitionDisplayed=true;lastInterstitial=System.currentTimeMillis();Log.i(TAG,format+" displayed");}});}
                public void adHidden(Ad a){ui.post(()->{if(transitionShow==result)finishTransitionShow(transitionDisplayed?format+" displayed and closed":format+" closed");});}
                public void adClicked(Ad a){}
                public void adNotDisplayed(Ad a){ui.post(()->{if(transitionShow==result)finishTransitionShow("Start.io display failed: "+adError(a));});}
            });
            if(!shown){finishTransitionShow("Start.io display unavailable");return;}
            ui.postDelayed(()->{if(transitionShow==result){safe(ad::close);finishTransitionShow("Start.io display timeout");}},120000);
        }catch(RuntimeException | LinkageError e){Log.w(TAG,"Video transition show",e);finishTransitionShow("Start.io display error");}
    }
    private void preloadPrimary(){
        if(!visible() || !allowed || !frequencyOk() || transitionLoad!=null || transitionShow!=null || startShowing || showingInterstitial || showingReward || pendingReward!=null)return;
        if(!startAllowed || !startReady){ensure(ok->{if(ok)preload();});return;}
        if(startFull!=null&&!startLoading&&System.currentTimeMillis()-startFullLoadedAt>=60000L)startFull=null;
        if(startLoading || startFull!=null)return;
        startLoading=true; final int epoch=++startEpoch;
        try{
            StartAppAd ad=new StartAppAd(activity);startFull=ad;
            ad.loadAd(new AdEventListener(){
                public void onReceiveAd(Ad a){ui.post(()->{if(epoch==startEpoch){startLoading=false;startFullLoadedAt=System.currentTimeMillis();}});}
                public void onFailedToReceiveAd(Ad a){ui.post(()->{Log.i(TAG,"Start.io exit interstitial failed: "+adError(a));startFallback(epoch);});}
            });
            ui.postDelayed(()->{if(startLoading)startFallback(epoch);},12000);
        }catch(RuntimeException | LinkageError e){startFallback(epoch);}
    }
    private void startFallback(int epoch){
        if(epoch!=startEpoch)return; startEpoch++;startLoading=false;startFull=null;
        Log.i(TAG,"Start.io interstitial unavailable"+(inmobiAllowed?"; checking approved fallback":"; no fallback enabled"));
        if(inmobiAllowed)ensure(ok->{if(ok)preload();});
    }
    private void showPrimary(){
        if(!allowed || !visible() || !activity.hasWindowFocus() || !frequencyOk() || transitionLoad!=null || transitionShow!=null || startShowing || showingInterstitial || showingReward || pendingReward!=null)return;
        if(startFull!=null&&!startLoading&&System.currentTimeMillis()-startFullLoadedAt>=60000L)startFull=null;
        if(startAllowed && startFull!=null && !startLoading){
            StartAppAd ad=startFull;startFull=null; startShowing=true;activeExitAd=ad;
            try{
                boolean shown=ad.showAd(new AdDisplayListener(){
                    public void adDisplayed(Ad a){ui.post(()->{if(activeExitAd==ad)lastInterstitial=System.currentTimeMillis();});}
                    public void adHidden(Ad a){ui.post(()->finishExitAd(ad));}
                    public void adClicked(Ad a){}
                    public void adNotDisplayed(Ad a){ui.post(()->{Log.i(TAG,"Start.io exit display failed: "+adError(a));finishExitAd(ad);});}
                });
                if(shown){ui.postDelayed(()->{if(activeExitAd==ad){safe(ad::close);finishExitAd(ad);}},120000L);return;}
            }catch(RuntimeException | LinkageError e){Log.w(TAG,"Start.io display",e);}
            finishExitAd(ad);
        }
        showInterstitial();
    }
    private void finishExitAd(StartAppAd ad){if(activeExitAd==ad){activeExitAd=null;startShowing=false;}}
    private void showOfferwall(MethodChannel.Result result){
        if(!canTransition() || !startAllowed || !startReady || transitionLoad!=null || transitionShow!=null){result.success("unavailable");return;}
        if(System.currentTimeMillis()-lastTransitionRequest<30000){result.success("cooldown");return;}
        lastTransitionRequest=System.currentTimeMillis();
        final StartAppAd ad=new StartAppAd(activity);
        transitionVideo=ad;transitionBackup=null;transitionLoadedAt=0;transitionShow=result;startShowing=true;
        final boolean[] showing={false};
        try {
            ad.loadAd(StartAppAd.AdMode.OFFERWALL,new AdEventListener(){
                public void onReceiveAd(Ad a){ui.post(()->{
                    if(transitionShow!=result || transitionVideo!=ad)return;
                    if(!allowed || !startAllowed || !visible() || !activity.hasWindowFocus()){finishTransitionShow("unavailable");return;}
                    try {
                        showing[0]=true;
                        boolean ok=ad.showAd(new AdDisplayListener(){
                            public void adDisplayed(Ad a){ui.post(()->{if(transitionShow==result)lastInterstitial=System.currentTimeMillis();});}
                            public void adHidden(Ad a){ui.post(()->{if(transitionShow==result)finishTransitionShow("closed");});}
                            public void adClicked(Ad a){}
                            public void adNotDisplayed(Ad a){ui.post(()->{if(transitionShow==result)finishTransitionShow("unavailable");});}
                        });
                        if(!ok)finishTransitionShow("unavailable");
                        ui.postDelayed(()->{if(transitionShow==result){safe(ad::close);finishTransitionShow("timeout");}},120000);
                    }catch(RuntimeException | LinkageError e){finishTransitionShow("unavailable");}
                });}
                public void onFailedToReceiveAd(Ad a){ui.post(()->{if(transitionShow==result){Log.i(TAG,"Offerwall: "+adError(a));finishTransitionShow("unavailable");}});}
            });
            ui.postDelayed(()->{if(transitionShow==result && !showing[0])finishTransitionShow("timeout");},15000);
        }catch(RuntimeException | LinkageError e){finishTransitionShow("unavailable");}
    }
    private void rewardPrimary(MethodChannel.Result result){
        if(!allowed || !visible() || !videoFrequencyOk() || transitionLoad!=null || transitionShow!=null || startShowing || showingInterstitial || showingReward || pendingReward!=null){result.success(false);return;}
        if(!startAllowed || !startReady){beginReward(result);return;}
        pendingReward=result; final boolean[] completed={false}; final boolean[] displayed={false};
        final boolean[] done={false};
        Runnable fallback=()->{if(done[0] || pendingReward!=result)return;done[0]=true;pendingReward=null;startShowing=false;beginReward(result);};
        try{
            StartAppAd ad=new StartAppAd(activity);
            ad.setVideoListener(()->ui.post(()->{if(!done[0] && pendingReward==result)completed[0]=true;}));
            ad.loadAd(StartAppAd.AdMode.REWARDED_VIDEO,new AdEventListener(){
                public void onFailedToReceiveAd(Ad a){ui.post(fallback);}
                public void onReceiveAd(Ad a){ui.post(()->{
                    if(done[0] || pendingReward!=result)return;
                    if(!allowed || !visible() || !activity.hasWindowFocus()){done[0]=true;finishReward(false);return;}
                    startShowing=true;
                    try{
                        boolean ok=ad.showAd(new AdDisplayListener(){
                            public void adDisplayed(Ad x){ui.post(()->{displayed[0]=true;if(pendingReward==result)lastInterstitial=System.currentTimeMillis();});}
                            public void adClicked(Ad x){}
                            public void adNotDisplayed(Ad x){ui.post(fallback);}
                            public void adHidden(Ad x){ui.post(()->{if(!done[0] && pendingReward==result){done[0]=true;startShowing=false;finishReward(completed[0] && allowed);}});}
                        });
                        if(!ok)fallback.run();else { displayed[0]=true; ui.postDelayed(()->{if(!done[0] && pendingReward==result){done[0]=true;safe(ad::close);finishReward(false);}},120000); }
                    }catch(RuntimeException | LinkageError err){fallback.run();}
                });}
            });
            ui.postDelayed(()->{if(!displayed[0])fallback.run();},12000);
        }catch(RuntimeException | LinkageError err){fallback.run();}
    }
    private boolean frequencyOk(){return System.currentTimeMillis()-lastInterstitial>=180000;}
    // Explicit playback/download breaks use a separate 45-second minimum.
    // Generic/exit fullscreens keep the more conservative three-minute cap.
    private boolean videoFrequencyOk(){return System.currentTimeMillis()-lastInterstitial>=45000;}
    private void preload(){
        if(!allowed || !inmobiAllowed || !ready || !visible() || loadingInterstitial || showingInterstitial || showingReward || pendingReward!=null || interstitial!=null || !frequencyOk())return;
        loadingInterstitial=true;
        try{
            interstitial=new InMobiInterstitial(activity,INTERSTITIAL,new InterstitialAdEventListener(){
                @Override public void onAdLoadSucceeded(InMobiInterstitial a,AdMetaInfo info){ui.post(()->{if(interstitial==a){loadingInterstitial=false; if(!allowed)interstitial=null;}});}
                @Override public void onAdLoadFailed(InMobiInterstitial a,InMobiAdRequestStatus status){ui.post(()->{if(interstitial==a){Log.i(TAG,"Interstitial: "+status.getMessage());interstitial=null;loadingInterstitial=false;}});}
                @Override public void onAdDisplayFailed(InMobiInterstitial a){ui.post(()->{if(interstitial==a){interstitial=null;showingInterstitial=false;loadingInterstitial=false;}});}
                @Override public void onAdDismissed(InMobiInterstitial a){ui.post(()->{if(interstitial==a){interstitial=null;showingInterstitial=false;loadingInterstitial=false;}});}
            });
            final InMobiInterstitial current=interstitial; current.load();
            ui.postDelayed(()->{if(interstitial==current && loadingInterstitial){interstitial=null;loadingInterstitial=false;}},30000);
        }catch(RuntimeException | LinkageError e){Log.w(TAG,"Interstitial load",e);interstitial=null;loadingInterstitial=false;}
    }
    private void showInterstitial(){
        if(!allowed || !inmobiAllowed || !ready || !visible() || !activity.hasWindowFocus() || !frequencyOk() || startShowing || loadingInterstitial || showingInterstitial || showingReward || pendingReward!=null || interstitial==null)return;
        try{
            if(!interstitial.isReady()){interstitial=null;return;}
            showingInterstitial=true;lastInterstitial=System.currentTimeMillis();interstitial.show();
        }catch(RuntimeException | LinkageError e){Log.w(TAG,"Interstitial display",e);interstitial=null;showingInterstitial=false;}
    }
    private void beginReward(MethodChannel.Result result){
        if(!allowed || !visible() || pendingReward!=null || showingInterstitial || showingReward){result.success(false);return;}
        pendingReward=result;earned=false;
        ensure(ok->{
            if(pendingReward!=result)return;
            if(!ok || !visible() || !allowed){finishReward(false);return;}
            try{
                rewarded=new InMobiInterstitial(activity,REWARDED,new InterstitialAdEventListener(){
                    @Override public void onAdLoadSucceeded(InMobiInterstitial a,AdMetaInfo info){ui.post(()->{
                        if(rewarded!=a || pendingReward!=result)return;
                        if(!allowed || !visible() || !activity.hasWindowFocus()){finishReward(false);return;}
                        try{if(!a.isReady()){finishReward(false);return;}showingReward=true;a.show();}catch(RuntimeException | LinkageError e){Log.w(TAG,"Reward display",e);finishReward(false);}
                    });}
                    @Override public void onAdLoadFailed(InMobiInterstitial a,InMobiAdRequestStatus status){ui.post(()->{if(rewarded==a){Log.i(TAG,"Reward: "+status.getMessage());finishReward(false);}});}
                    @Override public void onAdDisplayFailed(InMobiInterstitial a){ui.post(()->{if(rewarded==a)finishReward(false);});}
                    @Override public void onRewardsUnlocked(InMobiInterstitial a,Map<Object,Object> rewards){ui.post(()->{if(rewarded==a && showingReward)earned=true;});}
                    @Override public void onAdDismissed(InMobiInterstitial a){ui.post(()->{if(rewarded==a)finishReward(earned && allowed);});}
                });
                rewarded.load();
                ui.postDelayed(()->{if(pendingReward==result && !showingReward)finishReward(false);},30000);
            }catch(RuntimeException | LinkageError e){Log.w(TAG,"Reward load",e);finishReward(false);}
        });
    }
    private void finishReward(boolean value){
        startShowing=false;
        MethodChannel.Result r=pendingReward;pendingReward=null;rewarded=null;showingReward=false;earned=false;
        if(r!=null)safe(()->r.success(value));
    }
    public PlatformViewFactory factory(){
        return new PlatformViewFactory(StandardMessageCodec.INSTANCE){
            @Override public PlatformView create(Context context,int id,Object args){
                boolean nativeAd=args instanceof Map && Boolean.TRUE.equals(((Map<?,?>)args).get("native"));
                boolean mrec=args instanceof Map && Boolean.TRUE.equals(((Map<?,?>)args).get("mrec"));
                boolean cover=args instanceof Map && Boolean.TRUE.equals(((Map<?,?>)args).get("cover"));
                Slot slot=new Slot(id,nativeAd,mrec,cover);slots.add(slot);return slot;
            }
        };
    }
    private final class Slot implements PlatformView {
        final FrameLayout root=new FrameLayout(activity);
        final MethodChannel pipe;
        final boolean nativeAd,mrec,cover;
        boolean disposed,started, triedStart, triedInMobi;
        Banner startBanner;
        Mrec startMrec;
        Cover startCover;
        StartAppNativeAd startNative;
        NativeAdDetails startDetails;
        boolean startFinished;
        String primaryFailure="";
        InMobiBanner banner;
        InMobiNative nativeUnit;
        boolean inmobiLoaded;
        Slot(int id,boolean isNative,boolean isMrec,boolean isCover){
            nativeAd=isNative;mrec=isMrec;cover=isCover;pipe=new MethodChannel(messenger,"mayajaal/ads/view/"+id);
            pipe.setMethodCallHandler((call,result)->{
                if(!"load".equals(call.method)){result.notImplemented();return;}
                result.success(null);
                if(disposed || started)return;started=true;
                if(startAllowed && startReady) loadStart();
                else {
                    if(startAllowed) primaryFailure="Start.io SDK unavailable";
                    loadBackup();
                }
            });
        }
        int dp(int n){return Math.round(n*activity.getResources().getDisplayMetrics().density);}
        void loaded(){if(!disposed)pipe.invokeMethod("loaded",startDetails!=null || startBanner!=null || startMrec!=null || startCover!=null ? "Start.io" : "InMobi");}
        void status(String message){if(!disposed){Log.i(TAG,message);pipe.invokeMethod("status",message);}}
        void loadBackup(){
            if (mrec || cover || !inmobiAllowed) {
                fail(primaryFailure.isEmpty() ? "No enabled network for this placement" : "");
                return;
            }
            if(triedInMobi){fail("InMobi already attempted");return;}
            triedInMobi=true;
            status((primaryFailure.isEmpty()?"":primaryFailure+"; ")+"InMobi: initializing / requesting ad");
            ensure(ok->{if(disposed)return;if(!ok || !visible() || !allowed){inmobiFailed("InMobi SDK unavailable or screen not visible");return;} if(nativeAd)loadNative();else loadBanner();});
        }
        void inmobiFailed(String reason){
            if(disposed)return;
            if(!triedStart && startAllowed && startReady && allowed && visible()){
                primaryFailure=reason;stopInMobi();loadStart();
            }else fail(reason);
        }
        void startFailed(String reason){
            if(disposed || startFinished)return;startFinished=true;
            primaryFailure="Start.io: "+reason;
            Log.i(TAG,primaryFailure); stopStart();loadBackup();
        }
        boolean useSdkBannerRetry() {
            return !nativeAd && (!inmobiAllowed || mrec || cover);
        }
        void startBannerFailed(String format) {
            if (disposed || startFinished) return;
            String reason = format + " request failed (no ad returned or network error)";
            // BannerListener failures can be temporary. Keep the view attached for the SDK's retry.
            if (useSdkBannerRetry()) {
                status("Start.io: " + reason + ". Waiting for SDK retry");
                if(!disposed)pipe.invokeMethod("sdkRetry",format);
            }
            else startFailed(reason);
        }
        void startBannerImpression(View view, String format) {
            ui.post(() -> {
                if (view == startBanner || view == startMrec || view == startCover) {
                    status("Start.io: " + format + " impression recorded");
                }
            });
        }
        void loadStart(){
            triedStart=true;startFinished=false;
            status("Start.io: requesting "+(nativeAd?"native":mrec?"MREC":cover?"Cover":"banner")+" ad");
            try{
                if(nativeAd){
                    final StartAppNativeAd ad=new StartAppNativeAd(activity);startNative=ad;
                    ad.loadAd(new NativeAdPreferences().setAdsNumber(1).setAutoBitmapDownload(true).setPrimaryImageSize(3),new AdEventListener(){
                        public void onReceiveAd(Ad a){ui.post(()->{
                            if(disposed || startFinished || startNative!=ad)return;
                            try{
                                if(!visible() || !startAllowed || ad.getNativeAds().isEmpty()){startFailed("Native unavailable");return;}
                                startDetails=(NativeAdDetails)ad.getNativeAds().get(0);
                                LinearLayout card=new LinearLayout(activity);card.setOrientation(LinearLayout.VERTICAL);card.setPadding(dp(12),dp(8),dp(12),dp(8));card.setBackgroundColor(0xff14221c);
                                card.addView(label("Sponsored",12));card.addView(label(startDetails.getTitle(),18));card.addView(label(startDetails.getDescription(),13));
                                ImageView image=new ImageView(activity);image.setScaleType(ImageView.ScaleType.FIT_CENTER);image.setImageBitmap(startDetails.getImageBitmap());card.addView(image,new LinearLayout.LayoutParams(-1,0,1));
                                card.addView(label(String.valueOf(startDetails.getCallToAction()),16));
                                root.addView(card,new FrameLayout.LayoutParams(-1,-1));startDetails.registerViewForInteraction(card);startFinished=true;loaded();
                            }catch(RuntimeException | LinkageError ex){startFailed("Native render: "+ex.getMessage());}
                        });}
                        public void onFailedToReceiveAd(Ad a){ui.post(()->startFailed("Native request failed: "+adError(a)));}
                    });
                }else if(cover){
                    startCover=new Cover(activity);
                    startCover.setBannerListener(new BannerListener(){
                        public void onReceiveAd(View v){ui.post(()->{if(!disposed && startCover==v && !startFinished){startFinished=true;loaded();}});}
                        public void onFailedToReceiveAd(View v){ui.post(()->{if(startCover==v)startBannerFailed("Cover");});}
                        public void onImpression(View v){startBannerImpression(v,"Cover");}
                        public void onClick(View v){}
                    });
                    root.addView(startCover,new FrameLayout.LayoutParams(dp(300),dp(157),Gravity.CENTER));
                }else if(mrec){
                    startMrec=new Mrec(activity);
                    startMrec.setBannerListener(new BannerListener(){
                        public void onReceiveAd(View v){ui.post(()->{if(!disposed && startMrec==v && !startFinished){startFinished=true;loaded();}});}
                        public void onFailedToReceiveAd(View v){ui.post(()->{if(startMrec==v)startBannerFailed("MREC");});}
                        public void onImpression(View v){startBannerImpression(v,"MREC");}
                        public void onClick(View v){}
                    });
                    root.addView(startMrec,new FrameLayout.LayoutParams(dp(300),dp(250),Gravity.CENTER));
                }else{
                    startBanner=new Banner(activity,new BannerListener(){
                        public void onReceiveAd(View v){ui.post(()->{if(!disposed && startBanner==v && !startFinished){startFinished=true;loaded();}});}
                        public void onFailedToReceiveAd(View v){ui.post(()->{if(startBanner==v)startBannerFailed("Banner");});}
                        public void onImpression(View v){startBannerImpression(v,"Banner");}
                        public void onClick(View v){}
                    });
                    root.addView(startBanner,new FrameLayout.LayoutParams(dp(320),dp(50),Gravity.CENTER));
                }
                // Keep SDK-managed banner retries alive while the slot is visible. Flutter
                // disposes the platform view when the user leaves or withdraws permission.
                if(!useSdkBannerRetry())ui.postDelayed(()->startFailed("Load timeout; check Start.io SDK log for delivery reason"),12000L);
            }catch(RuntimeException | LinkageError ex){startFailed(ex.toString());}
        }
        void stopStart(){
            Banner old=startBanner;startBanner=null;startNative=null;startDetails=null;
            if(old!=null)safe(old::hideBanner); Mrec rect=startMrec;startMrec=null;if(rect!=null)safe(rect::hideBanner); Cover wide=startCover;startCover=null;if(wide!=null)safe(wide::hideBanner);root.removeAllViews();
        }
        void fail(String why) {
            if (disposed) return;
            String report = primaryFailure.isEmpty() ? why : why.isEmpty() ? primaryFailure : primaryFailure + ". " + why;
            Log.i(TAG, report);
            stop();
            pipe.invokeMethod("failed", report);
        }
        void loadBanner(){
            try{
                banner=new InMobiBanner(activity,BANNER);
                banner.setListener(new BannerAdEventListener(){
                    @Override public void onAdLoadSucceeded(InMobiBanner a,AdMetaInfo info){ui.post(()->{if(!disposed && banner==a){inmobiLoaded=true;loaded();}});}
                    @Override public void onAdLoadFailed(InMobiBanner a,InMobiAdRequestStatus status){ui.post(()->{if(!disposed && banner==a)inmobiFailed("InMobi banner: "+status.getMessage());});}
                });
                final InMobiBanner requested=banner;
                root.addView(banner,new FrameLayout.LayoutParams(dp(320),dp(50),Gravity.CENTER));banner.load();
                ui.postDelayed(()->{if(!disposed && banner==requested && !inmobiLoaded)inmobiFailed("InMobi banner timeout");},12000);
            }catch(RuntimeException | LinkageError e){inmobiFailed("Banner: "+e.getMessage());}
        }
        void loadNative(){
            try{
                nativeUnit=new InMobiNative(activity,NATIVE,new NativeAdEventListener(){
                    @Override public void onAdLoadSucceeded(InMobiNative a,AdMetaInfo info){ui.post(()->{
                        if(disposed || nativeUnit!=a)return;
                        if(!allowed || !visible()){fail("Native no longer visible");return;}
                        try{render(a);inmobiLoaded=true;loaded();}catch(RuntimeException | LinkageError e){inmobiFailed("Native render: "+e.getMessage());}
                    });}
                    @Override public void onAdLoadFailed(InMobiNative a,InMobiAdRequestStatus status){ui.post(()->{if(!disposed && nativeUnit==a)inmobiFailed("Native: "+status.getMessage());});}
                });final InMobiNative requested=nativeUnit;nativeUnit.load();
                ui.postDelayed(()->{if(!disposed && nativeUnit==requested && !inmobiLoaded)inmobiFailed("InMobi native timeout");},12000);
            }catch(RuntimeException | LinkageError e){inmobiFailed("Native: "+e.getMessage());}
        }
        TextView label(String s,int size){TextView t=new TextView(activity);t.setText(s==null?"":s);t.setTextColor(Color.WHITE);t.setTextSize(size);t.setMaxLines(2);return t;}
        void detach(View v){if(v.getParent() instanceof ViewGroup)((ViewGroup)v.getParent()).removeView(v);}
        void render(InMobiNative ad){
            if(!ad.isReady())throw new IllegalStateException("Native not ready");
            LinearLayout card=new LinearLayout(activity);card.setOrientation(LinearLayout.VERTICAL);card.setPadding(dp(12),dp(8),dp(12),dp(8));card.setBackgroundColor(0xff14221c);
            LinearLayout heading=new LinearLayout(activity);heading.setGravity(Gravity.CENTER_VERTICAL);
            TextView sponsor=label("Sponsored • "+(ad.getAdvertiserName()==null?"":ad.getAdvertiserName()),12);
            heading.addView(sponsor,new LinearLayout.LayoutParams(0,-2,1));
            View choices=ad.getAdChoiceIcon();if(choices!=null){detach(choices);heading.addView(choices,new LinearLayout.LayoutParams(-2,dp(24)));}card.addView(heading);
            LinearLayout headline=new LinearLayout(activity);headline.setGravity(Gravity.CENTER_VERTICAL);
            ImageView icon=new ImageView(activity);icon.setScaleType(ImageView.ScaleType.FIT_CENTER);
            if(ad.getAdIcon()!=null && ad.getAdIcon().getUrl()!=null && !ad.getAdIcon().getUrl().isEmpty()){headline.addView(icon,new LinearLayout.LayoutParams(dp(40),dp(40)));Picasso.get().load(ad.getAdIcon().getUrl()).into(icon);}
            TextView title=label(ad.getAdTitle(),17),description=label(ad.getAdDescription(),12);
            headline.addView(title,new LinearLayout.LayoutParams(0,-2,1));card.addView(headline);card.addView(description);
            View media=ad.getMediaView();if(media!=null){detach(media);card.addView(media,new LinearLayout.LayoutParams(-1,0,1));}
            Button cta=new Button(activity);cta.setAllCaps(false);cta.setText(ad.getCtaText());card.addView(cta,new LinearLayout.LayoutParams(-1,dp(48)));
            root.removeAllViews();root.addView(card,new FrameLayout.LayoutParams(-1,-1));
            InMobiNativeViewData.Builder data=new InMobiNativeViewData.Builder(card).setTitleView(title).setDescriptionView(description).setCTAView(cta).setExtraViews(Collections.singletonList(sponsor));
            if(icon.getParent()!=null)data.setIconView(icon);ad.registerViewForTracking(data.build());
        }
        void stop(){
            startFinished=true;stopStart();stopInMobi();
        }
        void stopInMobi(){
            InMobiBanner b=banner;banner=null;InMobiNative n=nativeUnit;nativeUnit=null;inmobiLoaded=false;
            root.removeAllViews();if(b!=null)safe(b::destroy);if(n!=null){safe(n::unTrackViews);safe(n::destroy);}
        }
        @Override public View getView(){return root;}
        @Override public void dispose(){disposed=true;pipe.setMethodCallHandler(null);stop();slots.remove(this);}
    }
}
