// Original AutoMix native/Android translation component, separately LGPL-2.1.
// Based on VertexSelection/automix-engine, revision b2d4df969e4d999905145cb17bc48b137b666b8b.
// Original copyright remains with the respective upstream copyright holders.
// Modified for Android interoperability: Dec 29, 2026.
// License text: docs/original_automix/COPYING.LGPL-2.1; provenance and dependency terms in README.md.
package com.soulstream.app.automix;
import java.nio.*;
import java.util.*;
import java.util.concurrent.CancellationException;
/**
 * Port of upstream b2d4df9 cue_analysis.py and stem_transition.py.
 * Uses the actual trained CUE-DETR/HTDemucs exports and source algorithms.
 * No track acquisition, network, playback or app lifecycle changes occur here.
 * Caller supplies already-authorized source PCM and original analysis PCM.
 * Execute off the audio thread. A failure/cancellation returns no mix.
 */
public final class OriginalTransitionEngine {
 public static final int SR=44100, ANALYSIS_SR=22050;
 interface ModelPort {
  double[] detectCues(FloatBuffer pcm,DemucsWindowSeparator.CancellationCheck canceled)throws Exception;
  FloatBuffer separateWindow(FloatBuffer pcm,int frames,DemucsWindowSeparator.CancellationCheck canceled)throws Exception;
  void close()throws Exception;
 }
 private final ModelPort models;
 private final FloatBuffer mel22,mel44,hann;
 private final DemucsWindowSeparator.CancellationCheck canceled;
 public OriginalTransitionEngine(OriginalAutoMixModels models,FloatBuffer mel22,FloatBuffer mel44,FloatBuffer hann,DemucsWindowSeparator.CancellationCheck canceled){
  this(new ModelPort(){
   public double[] detectCues(FloatBuffer pcm,DemucsWindowSeparator.CancellationCheck canceled)throws Exception{return models.detectCues(pcm,canceled);}
   public FloatBuffer separateWindow(FloatBuffer pcm,int frames,DemucsWindowSeparator.CancellationCheck canceled)throws Exception{return models.separateWindow(pcm,frames,canceled);}
   public void close()throws Exception{models.close();}
  },mel22,mel44,hann,canceled);
 }
 // Package-private only: permits parity replay of exact original model outputs.
 OriginalTransitionEngine(ModelPort models,FloatBuffer mel22,FloatBuffer mel44,FloatBuffer hann,DemucsWindowSeparator.CancellationCheck canceled){
  this.models=Objects.requireNonNull(models);this.mel22=mel22;this.mel44=mel44;this.hann=hann;this.canceled=Objects.requireNonNull(canceled);
  if(!mel22.isDirect()||mel22.capacity()!=128*1025||!mel44.isDirect()||mel44.capacity()!=128*1025||!hann.isDirect()||hann.capacity()!=2048)throw new IllegalArgumentException("Pinned mel tables");
 }
 public static final class Source {
  public final FloatBuffer stereo44100, mono22050;
  public final int frames;
  public Source(FloatBuffer stereo,FloatBuffer mono){
   if(!stereo.isDirect()||stereo.capacity()%2!=0||!mono.isDirect()||mono.capacity()<1)throw new IllegalArgumentException("Expected direct channel-first stereo/mono source");
   frames=stereo.capacity()/2;
   if(frames<SR*16||frames>SR*600||Math.abs(frames-2L*mono.capacity())>4)throw new IllegalArgumentException("Incompatible original source durations");
   stereo44100=stereo;mono22050=mono;
  }
 }
 public static final class Result {
  public final FloatBuffer pcm;
  public final int frames,transitionStartFrame,transitionFrames;
  public final double incomingWarpStart,incomingWarpEnd,releaseTargetEnd,masterGain;
  public final Map<String,Boolean> quality;
  public final double[] incomingSourceMap,incomingTargetMap;
  public final boolean accepted;
  Result(FloatBuffer p,int f,int start,int count,double inStart,double inEnd,double release,double master,Map<String,Boolean> qa,double[] srcMap,double[] tgtMap){
   pcm=p;frames=f;transitionStartFrame=start;transitionFrames=count;incomingWarpStart=inStart;incomingWarpEnd=inEnd;releaseTargetEnd=release;masterGain=master;quality=Collections.unmodifiableMap(qa);accepted=!qa.containsValue(false);incomingSourceMap=srcMap;incomingTargetMap=tgtMap;
  }
 }
 private void check(){if(canceled.canceled())throw new CancellationException();}
 private static void status(int value,String what){if(value<0)throw new IllegalStateException(what+" failed: "+value);}
 private static FloatBuffer f(int n){return DemucsWindowSeparator.direct(n);}
 private static DoubleBuffer d(int n){return AutoMixNative.doubles(n);}
 private static LongBuffer l(int n){return AutoMixNative.longs(n);}
 private static int frame(double v){return Math.toIntExact((long)Math.rint(v*SR));}
 private static FloatBuffer sub(FloatBuffer x,int offset,int length){FloatBuffer v=x.duplicate();v.position(offset).limit(offset+length);return v.slice();}
 private static DoubleBuffer sub(DoubleBuffer x,int offset,int length){DoubleBuffer v=x.duplicate();v.position(offset).limit(offset+length);return v.slice();}
 private static FloatBuffer section(FloatBuffer x,int n,int start,int length){
  FloatBuffer out=f(2*length);int a=Math.max(start,0),b=Math.min(n,start+length);
  if(b>a)for(int c=0;c<2;c++){FloatBuffer src=sub(x,c*n+a,b-a);FloatBuffer dst=out.duplicate();dst.position(c*length+a-start);dst.put(src);}return out;
 }
 private static FloatBuffer stereoStem(FloatBuffer all,int n,int name){return sub(all,name*2*n,2*n);}
 private static FloatBuffer mono(FloatBuffer stereo,int n){FloatBuffer out=f(n);for(int i=0;i<n;i++)out.put(i,(stereo.get(i)+stereo.get(n+i))*.5f);return out;}
 private static double rms(FloatBuffer x){double sum=0;for(int i=0;i<x.capacity();i++){double y=x.get(i);sum+=y*y;}return Math.sqrt(sum/x.capacity());}
 private static void scale(FloatBuffer x,double g){for(int i=0;i<x.capacity();i++)x.put(i,(float)(x.get(i)*g));}
 private static double clamp(double v,double a,double b){return Math.max(a,Math.min(b,v));}
 private static double ramp(double x,double a,double b,double l,double h){if(b<=a)return x<b?l:h;double z=clamp((x-a)/(b-a),0,1);return l+(h-l)*z*z*(3-2*z);}
 private static DoubleBuffer values(double[] arr){DoubleBuffer b=d(arr.length);b.put(arr).rewind();return b;}
 private static FloatBuffer sections(FloatBuffer x,int n,int start,int len){FloatBuffer out=f(8*len);for(int k=0;k<4;k++){FloatBuffer a=section(stereoStem(x,n,k),n,start,len);out.position(k*2*len);out.put(a);}out.rewind();return out;}
 private FloatBuffer onset(FloatBuffer x,int sr,int hop){
  FloatBuffer out=f(1+x.capacity()/hop);status(AutoMixNative.onsetStrength(x,x.capacity(),hop,sr==SR?mel44:mel22,hann,out),"original mel onset");return out;
 }
 private static double[] toArray(DoubleBuffer x,int n){double[] a=new double[n];for(int i=0;i<n;i++)a[i]=x.get(i);return a;}
 private static double median(double[] a){return quantile(a,.5);}
 private static double quantile(double[] a,double q){if(a.length==0)return Double.NaN;a=a.clone();Arrays.sort(a);double p=q*(a.length-1);int i=(int)p;return a[i]+(p-i)*(a[Math.min(i+1,a.length-1)]-a[i]);}
 private static double interp(DoubleBuffer x,DoubleBuffer y,int n,double v){if(v<=x.get(0))return y.get(0);for(int i=1;i<n;i++)if(v<=x.get(i))return y.get(i-1)+(v-x.get(i-1))/(x.get(i)-x.get(i-1))*(y.get(i)-y.get(i-1));return y.get(n-1);}
 private static DoubleBuffer beats(FloatBuffer onset,double bpm,boolean trim){
  LongBuffer idx=l(onset.capacity());int n=AutoMixNative.trackBeats(onset,onset.capacity(),ANALYSIS_SR,512,bpm,trim,idx);status(n,"original static tempo beat grid");
  DoubleBuffer out=d(n);for(int i=0;i<n;i++)out.put(i,idx.get(i)*512.0/ANALYSIS_SR);return out;
 }
 private static DoubleBuffer grid(FloatBuffer onset,double bpm,double dur){
  LongBuffer idx=l(onset.capacity());int n=AutoMixNative.trackBeats(onset,onset.capacity(),ANALYSIS_SR,512,bpm,false,idx);status(n,"original untrimmed beat grid");
  int cap=idx.capacity()+1000;DoubleBuffer out=d(cap);int m=AutoMixNative.extendGrid(idx,n,dur,bpm,out,cap);status(m,"original extended beat grid");return sub(out,0,m);
 }
 private static final class Track {
  Source source;FloatBuffer onset,stems;DoubleBuffer candidates,beats,cue;double bpm,period,micro;LongBuffer bounds;DoubleBuffer pulse;
  Track(Source src){source=src;}
 }
 private void prepareStems(Track t)throws Exception{
  check();int index=(int)t.cue.get(2);
  t.bounds=l(2);status(AutoMixNative.stemWindow(t.source.frames,t.beats.get(index-32),t.bounds),"original cue-aware stem window");
  int a=(int)t.bounds.get(0),b=(int)t.bounds.get(1),n=t.source.frames;FloatBuffer part=section(t.source.stereo44100,n,a,b-a);
  FloatBuffer sep=models.separateWindow(part,b-a,canceled);check();t.stems=f(Math.multiplyExact(n,8));status(AutoMixNative.compositeStems(t.source.stereo44100,n,sep,a,b,t.stems),"original composite stems");
 }
 private void pulse(Track t,double start,double end){
  check();int n=t.source.frames;FloatBuffer drums=mono(stereoStem(t.stems,n,0),n);FloatBuffer fullOnset=onset(drums,SR,128);DoubleBuffer reg=d(1);status(AutoMixNative.regularPulse(fullOnset,fullOnset.capacity(),t.bpm,reg),"original regular drum period");t.period=reg.get(0);
  int a=Math.max(0,frame(start)),b=Math.min(n,frame(end));t.pulse=d(3);
  FloatBuffer seg=b>a?sub(drums,a,b-a):f(0);FloatBuffer local=b-a>=4*SR&&rms(seg)>=1e-5?onset(seg,SR,128):f(0);
  status(AutoMixNative.drumPulse(local,local.capacity(),t.bpm,t.pulse),"original drum subdivision");t.micro=t.pulse.get(2);
  t.beats=grid(t.onset,60/t.period,t.source.mono22050.capacity()/(double)ANALYSIS_SR);
 }
 private static void coverage(Track t,double a,double b){
  double start=t.bounds.get(0)/(double)SR+(t.bounds.get(0)>0?2:0),end=t.bounds.get(1)/(double)SR-(t.bounds.get(1)<t.source.frames?2:0);
  if(a<start-.05||b>end+.05)throw new IllegalStateException("Selected transition exceeds original 60-second stem window");
 }
 private FloatBuffer warp(FloatBuffer source,int n,LongBuffer keys,int count,int target){
  check();LongBuffer from=l(count),to=l(count);for(int j=0;j<count;j++){from.put(j,keys.get(2*j));to.put(j,keys.get(2*j+1));}
  FloatBuffer out=f(2*target);LongBuffer written=l(1);
  status(AutoMixNative.rubberbandR3(source,2,SR,n,from,to,count,target,out,written),"original Rubber Band R3 map");check();return out;
 }
 public Result render(Source outgoing,Source incoming)throws Exception{
  check();Track a=new Track(outgoing),b=new Track(incoming);
  a.onset=onset(outgoing.mono22050,ANALYSIS_SR,512);b.onset=onset(incoming.mono22050,ANALYSIS_SR,512);
  DoubleBuffer ba=d(8),sa=d(8),bb=d(8),sb=d(8),tempo=d(2);
  int na=AutoMixNative.tempoCandidates(a.onset,a.onset.capacity(),ANALYSIS_SR,ba,sa),nb=AutoMixNative.tempoCandidates(b.onset,b.onset.capacity(),ANALYSIS_SR,bb,sb);status(na,"outgoing tempo candidates");status(nb,"incoming tempo candidates");
  status(AutoMixNative.selectTempoPair(ba,sa,na,bb,sb,nb,tempo),"original tempo pair");a.bpm=tempo.get(0);b.bpm=tempo.get(1);
  for(Track t:new Track[]{a,b}){check();t.candidates=values(models.detectCues(t.source.mono22050,canceled));t.beats=beats(t.onset,t.bpm,true);t.cue=d(4);status(AutoMixNative.chooseCue(t.candidates,t.candidates.capacity(),t.beats,t.beats.capacity(),t.source.mono22050.capacity()/(double)ANALYSIS_SR,t.bpm,t==a,t.cue),"original cue choice");}
  double initialOutStart=a.beats.get((int)a.cue.get(2)-32);
  prepareStems(a);prepareStems(b);models.close();
  pulse(a,Math.max(0,initialOutStart-2),a.cue.get(1)+1);pulse(b,Math.max(0,b.cue.get(1)-4),b.cue.get(1)+40);
  int an=a.source.frames,bn=b.source.frames;DoubleBuffer timing=d(51);
  status(AutoMixNative.outgoingTiming(a.beats,a.beats.capacity(),mono(stereoStem(a.stems,an,3),an),an,a.cue.get(1),a.period,a.micro,timing),"original vocal-safe outgoing rhythm");
  DoubleBuffer refinement=d(24),ranked=d(30);
  status(AutoMixNative.refineIncoming(b.beats,b.beats.capacity(),stereoStem(b.stems,bn,0),stereoStem(b.stems,bn,1),bn,b.candidates,b.candidates.capacity(),b.cue.get(1),b.cue.get(0),(int)timing.get(10),b.period,b.micro,refinement,ranked),"original rhythm-onset cue refinement");
  DoubleBuffer offsets=sub(timing,18,33),mapSrc=d(51),mapTgt=d(51),release=d(96),meta=d(8);LongBuffer keys=l(102);
  int count=AutoMixNative.tempoMap(b.beats,b.beats.capacity(),refinement.get(4),(int)timing.get(10),offsets,timing.get(1),timing.get(0),refinement.get(9),b.period,bn,mapSrc,mapTgt,release,keys,meta);status(count,"original incoming tempo map");
  double outStart=timing.get(6),outEnd=timing.get(7),inStart=meta.get(1),inEnd=meta.get(4),releaseEnd=meta.get(6);
  coverage(a,outStart,outEnd);coverage(b,refinement.get(7),meta.get(5));
  int target=frame(meta.get(0)),keycount=(int)meta.get(7);
  FloatBuffer instrument=f(2*bn);for(int i=0;i<instrument.capacity();i++)instrument.put(i,b.stems.get(i)+b.stems.get(2*bn+i)+b.stems.get(4*bn+i));
  FloatBuffer inFull=warp(incoming.stereo44100,bn,keys,keycount,target);
  FloatBuffer inInstrument=warp(instrument,bn,keys,keycount,target);instrument=null;
  FloatBuffer inStems=f(8*target);
  for(int k=0;k<4;k++){FloatBuffer w=warp(stereoStem(b.stems,bn,k),bn,keys,keycount,target);inStems.position(k*2*target);inStems.put(w);}inStems.rewind();b.stems=null;
  DoubleBuffer lu1=d(1),lu2=d(1);status(AutoMixNative.integratedLoudness(outgoing.stereo44100,an,lu1),"outgoing original LUFS");status(AutoMixNative.integratedLoudness(inFull,target,lu2),"incoming original LUFS");
  double db=clamp(lu1.get(0)-lu2.get(0),-3,3);if(!Double.isFinite(db))throw new IllegalStateException("No finite original loudness match");double gain=Math.pow(10,db/20);scale(inInstrument,gain);scale(inStems,gain);inFull=null;
  FloatBuffer inV=stereoStem(inStems,target,3),outV=stereoStem(a.stems,an,3);
  DoubleBuffer entry=d(12),reveal=d(6),sync=d(15);
  status(AutoMixNative.nextVocalLine(inV,target,releaseEnd,entry),"original incoming vocal line");status(AutoMixNative.vocalReveal(releaseEnd,entry.get(2),reveal),"original native vocal reveal");
  double tempoRate=timing.get(0)/refinement.get(9);
  status(AutoMixNative.cueSyncVocal(inV,target,outV,an,meta.get(2),inStart,inEnd,outStart+meta.get(2)-inStart,timing.get(16),tempoRate,sync),"original cue-synchronous vocal");
  boolean cueSync=sync.get(0)!=0;double planned=cueSync?sync.get(3):reveal.get(0);
  int first=frame(Math.max(inStart,planned-3)),last=frame(planned);
  if(last>first)status(AutoMixNative.suppressProjection(inInstrument,inV,target,first,last,entry.get(6)),"original local vocal leakage suppression");
  Map<String,Boolean> qa=new LinkedHashMap<>();qa.put("stem_window_coverage",true);
  qa.put("instrumental_vocal_leakage",leakagePass(inInstrument,inV,target,first,last,entry.get(6)));
  int fillAnalysis=frame(Math.min(3,Math.max(.5,entry.get(2)-inEnd)));
  double incomingRms=Math.max(rms(section(inInstrument,target,frame(inEnd),fillAnalysis)),1e-9);
  DoubleBuffer fillSrc=d(18),fillTgt=d(18),matched=d(1000),fillMeta=d(6);LongBuffer fillKeys=l(36);
  int fillCount=AutoMixNative.fillMap(mapSrc,mapTgt,count,release,inEnd,meta.get(3),a.period,b.period,timing.get(1),reveal.get(2)-inEnd,fillSrc,fillTgt,fillKeys,matched,1000,fillMeta);status(fillCount,"original outgoing fill tempo map");
  int sourceFill=frame(fillMeta.get(0)),targetFill=frame(fillMeta.get(1));
  FloatBuffer rawForWarp=section(outgoing.stereo44100,an,frame(outEnd),sourceFill),warpedFill=warp(rawForWarp,sourceFill,fillKeys,(int)fillMeta.get(4),targetFill);
  double outgoingRms=Math.max(rms(section(warpedFill,targetFill,0,fillAnalysis)),1e-9),fill=clamp(incomingRms/outgoingRms*Math.pow(10,-6.0/20),.28,.65);
  int transition=frame(timing.get(8));FloatBuffer out=section(outgoing.stereo44100,an,frame(outStart),transition),in=section(inInstrument,target,frame(inStart),transition);
  FloatBuffer os=sections(a.stems,an,frame(outStart),transition),is=sections(inStems,target,frame(inStart),transition);
  qa.put("beat_alignment",beatPass(os,is,transition,offsets,(int)timing.get(4),(int)refinement.get(11),timing.get(1)));
  qa.put("outgoing_fill_pulse_drift",fillPulsePass(fillSrc,fillTgt,fillCount,fillMeta,matched,a.period));
  DoubleBuffer handoff=d(21);status(AutoMixNative.vocalHandoff(stereoStem(os,transition,3),transition,timing.get(16),handoff),"original outgoing vocal handoff");
  FloatBuffer mix=f(2*transition),loudnessCurve=f(transition);
  status(AutoMixNative.transitionMix(out,in,os,is,transition,offsets,timing.get(11),handoff.get(0),handoff.get(1),fill,cueSync,sync.get(3)-inStart,sync.get(4)-inStart,mix,loudnessCurve),"original stem-aware eight-bar mix");
  qa.put("handoff_smoothness",handoffPass(mix,transition,offsets,(int)timing.get(10)));
  double lastSample=Math.min(transition-1,Math.max(0,frame(handoff.get(3))-1))/(double)SR;
  DoubleBuffer beatIndices=d(33);for(int i=0;i<33;i++)beatIndices.put(i,i/4.0);
  double bar=interp(offsets,beatIndices,33,lastSample);qa.put("vocal_continuity",fill+(1-fill)*Math.cos(Math.PI/2*ramp(bar,handoff.get(0),handoff.get(1),0,1))>=.98);
  int suffixStart=frame(inEnd),suffixFrames=target-suffixStart;if(suffixFrames<=0)throw new IllegalStateException("No native-speed suffix");
  FloatBuffer suffix=section(inInstrument,target,suffixStart,suffixFrames),suffixVocal=section(inV,target,suffixStart,suffixFrames);
  FloatBuffer rawFill=section(outgoing.stereo44100,an,frame(outEnd),suffixFrames),matchedFill=section(warpedFill,targetFill,0,suffixFrames);
  status(AutoMixNative.suffixMix(suffix,suffixVocal,rawFill,matchedFill,suffixFrames,inEnd,reveal.get(1),reveal.get(0),reveal.get(2),reveal.get(5),fill,cueSync),"original native-speed vocal/fill continuation");
  qa.put("incoming_vocal_entry",entryPass(cueSync,sync,reveal,entry,releaseEnd,inStart,inEnd,transition,suffixFrames));
  qa.put("outgoing_fill",fillPass(cueSync,fill,inEnd,reveal,suffixFrames));
  int prefix=frame(outStart),total=Math.addExact(Math.addExact(prefix,transition),suffixFrames);
  FloatBuffer full=f(Math.multiplyExact(total,2));for(int c=0;c<2;c++){full.position(c*total);full.put(sub(outgoing.stereo44100,c*an,prefix));full.put(sub(mix,c*transition,transition));full.put(sub(suffix,c*suffixFrames,suffixFrames));}full.rewind();
  double peak=0;for(int i=0;i<full.capacity();i++)peak=Math.max(peak,Math.abs(full.get(i)));double master=Math.min(1,Math.pow(10,-1.0/20)/peak);if(!Double.isFinite(master))throw new IllegalStateException("Invalid master peak");scale(full,master);check();
  return new Result(full,total,prefix,transition,inStart,inEnd,releaseEnd,master,qa,toArray(mapSrc,count),toArray(mapTgt,count));
 }
 private static double energy(FloatBuffer a,int n,int lo,int hi){double sum=0;int count=2*(hi-lo);if(count<=0)return 0;for(int c=0;c<2;c++)for(int i=lo;i<hi;i++){double x=a.get(c*n+i);sum+=x*x;}return sum/count;}
 private static double projection(FloatBuffer a,FloatBuffer b,int n,int lo,int hi){double dot=0,power=0;for(int c=0;c<2;c++)for(int i=lo;i<hi;i++){double y=b.get(c*n+i);dot+=a.get(c*n+i)*y;power+=y*y;}return dot/Math.max(power,1e-12);}
 private static boolean leakagePass(FloatBuffer a,FloatBuffer b,int n,int lo,int hi,double threshold){
  if(lo<0||hi>n||hi<lo)return false;double local=0;for(int i=lo;i<hi;i+=SR/4){int j=Math.min(hi,i+SR/4);if(20*Math.log10(Math.max(Math.sqrt(energy(b,n,i,j)),1e-9))<threshold)continue;local=Math.max(local,Math.abs(projection(a,b,n,i,j)));}return 20*Math.log10(Math.max(Math.abs(projection(a,b,n,lo,hi)),1e-9))<=-24&&20*Math.log10(Math.max(local,1e-9))<=-18;
 }
 private double[] drumQa(FloatBuffer drums,int n,DoubleBuffer offsets,int subdivision){
  FloatBuffer o=onset(mono(drums,n),SR,128);ArrayList<Integer> peaks=new ArrayList<>();int last=-100;double duration=offsets.get(32);
  for(int i=0;i<o.capacity();i++){if(i-last<=7)continue;double x=o.get(i),m=-Double.MAX_VALUE,avg=0;int a=Math.max(0,i-12),b=Math.min(o.capacity(),i+12);for(int j=Math.max(0,i-4);j<Math.min(o.capacity(),i+4);j++)m=Math.max(m,o.get(j));for(int j=a;j<b;j++)avg+=o.get(j);if(x>=m&&x>=avg/(b-a)+.15){last=i;double t=i*128.0/SR;if(t>=duration/2-.15&&t<=duration-.2)peaks.add(i);}}
  if(peaks.isEmpty())return new double[]{0,Double.NaN};
  double[] levels=new double[peaks.size()];for(int i=0;i<levels.length;i++)levels[i]=o.get(peaks.get(i));double thresh=quantile(levels,.35);
  ArrayList<Double> error=new ArrayList<>();double[] grid=new double[32*subdivision+1],delta=new double[32*subdivision];
  for(int i=0;i<32;i++)for(int k=0;k<subdivision;k++)grid[i*subdivision+k]=offsets.get(i)+(offsets.get(i+1)-offsets.get(i))*k/subdivision;grid[grid.length-1]=offsets.get(32);
  for(int i=0;i<delta.length;i++)delta[i]=grid[i+1]-grid[i];
  for(int i:peaks)if(o.get(i)>=thresh){double t=i*128.0/SR,best=t-grid[0];for(double g:grid)if(Math.abs(t-g)<Math.abs(best))best=t-g;error.add(best);}
  double[] e=new double[error.size()],abs=new double[e.length];for(int i=0;i<e.length;i++){e[i]=error.get(i);abs[i]=Math.abs(e[i]);}
  return new double[]{quantile(abs,.9)<=.32*median(delta)?1:0,median(e)};
 }
 private boolean beatPass(FloatBuffer a,FloatBuffer b,int n,DoubleBuffer offsets,int sa,int sb,double period){
  double[] qa=drumQa(stereoStem(a,n,0),n,offsets,sa),qb=drumQa(stereoStem(b,n,0),n,offsets,sb);
  return qa[0]==1&&qb[0]==1&&Math.abs(qa[1]-qb[1])<=.12*period;
 }
 private static boolean fillPulsePass(DoubleBuffer src,DoubleBuffer tgt,int n,DoubleBuffer meta,DoubleBuffer matched,double outPeriod){
  double[] rates=new double[n-1];for(int i=0;i<rates.length;i++)rates[i]=(src.get(i+1)-src.get(i))/(tgt.get(i+1)-tgt.get(i));boolean monotonic=true;
  double first=rates[0],last=rates[rates.length-1];for(int i=1;i<rates.length;i++){if(last<first-.01)monotonic&=rates[i]<=rates[i-1]+1e-6;else if(last>first+.01)monotonic&=rates[i]>=rates[i-1]-1e-6;else monotonic&=Math.abs(rates[i]-rates[i-1])<=.01;}
  int count=Math.min((int)Math.floor((meta.get(0)+1e-9)/outPeriod),(int)meta.get(5)-1);if(count<4)return false;double[] drift=new double[count];for(int i=0;i<count;i++)drift[i]=Math.abs(interp(src,tgt,n,(i+1)*outPeriod)-matched.get(i+1))*1000;return monotonic&&quantile(drift,.9)<=20&&quantile(drift,1)<=30;
 }
 private static boolean handoffPass(FloatBuffer mix,int n,DoubleBuffer offsets,int cue){double[] levels=new double[32];for(int i=0;i<32;i++){int a=Math.max(0,frame(offsets.get(i))),b=Math.min(n,frame(offsets.get(i+1)));levels[i]=20*Math.log10(Math.max(Math.sqrt(energy(mix,n,a,b)),1e-9));}double max=0;for(int i=1;i<32;i++)max=Math.max(max,Math.abs(levels[i]-levels[i-1]));return Math.abs(levels[16]-levels[15])<=2.5&&Math.abs(levels[cue]-levels[cue-1])<=3&&max<=6;}
 private static double sampleAt(double t,double begin,int n){return begin+clamp(frame(t-begin),0,n-1)/SR;}
 private static double revealGain(double t,DoubleBuffer r){return t<r.get(1)?ramp(t,r.get(0),r.get(1),0,r.get(5)):ramp(t,r.get(1),r.get(2),r.get(5),1);}
 private static boolean entryPass(boolean sync,DoubleBuffer s,DoubleBuffer r,DoubleBuffer e,double release,double start,double end,int n,int suffix){
  if(sync){double a=s.get(3),b=s.get(4),line=s.get(2),g=ramp(sampleAt(line,start,n),a,b,0,1);return a>=start&&b<=end&&ramp(sampleAt(a,start,n),a,b,0,1)<=.01&&g>=.50&&g<=.90&&ramp(sampleAt(b,start,n),a,b,0,1)>=.99;}
  double line=r.get(1),g=revealGain(sampleAt(line,end,suffix),r);return line>=release&&r.get(0)>=release-1e-5&&revealGain(sampleAt(release,end,suffix),r)<=.01&&revealGain(sampleAt(r.get(0),end,suffix),r)<=.01&&g>=.30&&g<=.55&&revealGain(sampleAt(r.get(2),end,suffix),r)>=.99&&e.get(4)>=.04;
 }
 private static boolean fillPass(boolean sync,double fill,double end,DoubleBuffer r,int n){if(sync)return true;double start=Math.max(end,r.get(0)),fade=r.get(2);return Math.abs(fill*ramp(end,start,fade,1,0)-fill)<=1e-5&&fill*ramp(sampleAt(fade,end,n),start,fade,1,0)<=1e-5&&r.get(1)>end;}
}
