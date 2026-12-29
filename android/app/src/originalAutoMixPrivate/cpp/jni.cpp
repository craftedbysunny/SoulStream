// Original AutoMix native/Android translation component, separately LGPL-2.1.
// Based on VertexSelection/automix-engine, revision b2d4df969e4d999905145cb17bc48b137b666b8b.
// Original copyright remains with the respective upstream copyright holders.
// Modified for Android interoperability: Dec 29, 2026.
// License text: docs/original_automix/COPYING.LGPL-2.1; provenance and dependency terms in README.md.
#include <jni.h>
#include <cstdint>
#include <limits>
extern "C" int automix_htdemucs_stft(const float*,int,int64_t,int,float*);
extern "C" int automix_htdemucs_istft(const float*,int,int64_t,int,float*);
extern "C" int64_t automix_cue_windows(int64_t);
extern "C" int automix_cue_mel_rgb(const float*,int64_t,const float*,const float*,const uint8_t*,uint8_t*,float*);
extern "C" int automix_cue_window(const uint8_t*,int64_t,int64_t,const float*,const float*,float*,int64_t*);
extern "C" int automix_cue_peaks(const float*,const float*,const int64_t*,int,int,float,int,double*,int);
extern "C" int automix_rubberband_r3(const float*,int,int,int64_t,const int64_t*,const int64_t*,int,int64_t,float*,int64_t,int64_t*);
namespace {
template<class T> T* ptr(JNIEnv*e,jobject b,jlong min){if(!b||min<0||e->GetDirectBufferCapacity(b)<min)return nullptr;return static_cast<T*>(e->GetDirectBufferAddress(b));}
bool dimensions(jint c,jlong n,jint fft){return c>0&&c<=32&&n>0&&n<=60LL*44100&&fft>=8&&fft<=8192&&(fft&(fft-1))==0;}
constexpr int BAD=-100,ERROR=-101;
}
#define FN(name) Java_com_soulstream_app_automix_AutoMixNative_##name
extern "C" JNIEXPORT jint JNICALL FN(demucsStft)(JNIEnv*e,jclass,jobject wave,jint c,jlong n,jint fft,jobject out){if(!dimensions(c,n,fft))return BAD;try{jlong t=(n+fft/4-1)/(fft/4),sz=c*2LL*(fft/2)*t;auto w=ptr<float>(e,wave,c*n);auto o=ptr<float>(e,out,sz);return w&&o?automix_htdemucs_stft(w,c,n,fft,o):BAD;}catch(...){return ERROR;}}
extern "C" JNIEXPORT jint JNICALL FN(demucsIstft)(JNIEnv*e,jclass,jobject spec,jint c,jlong n,jint fft,jobject wave){if(!dimensions(c,n,fft))return BAD;try{jlong t=(n+fft/4-1)/(fft/4),sz=c*2LL*(fft/2)*t;auto s=ptr<float>(e,spec,sz);auto w=ptr<float>(e,wave,c*n);return s&&w?automix_htdemucs_istft(s,c,n,fft,w):BAD;}catch(...){return ERROR;}}
extern "C" JNIEXPORT jlong JNICALL FN(cueWindowCount)(JNIEnv*,jclass,jlong columns){return columns>3600LL*22050/512+1?-1:automix_cue_windows(columns);}
extern "C" JNIEXPORT jint JNICALL FN(cueMelRgb)(JNIEnv*e,jclass,jobject mono,jlong n,jobject mel,jobject hann,jobject lut,jobject rgb){if(n<2048/2||n>3600LL*22050)return BAD;try{auto m=ptr<float>(e,mono,n);auto f=ptr<float>(e,mel,128*1025);auto h=ptr<float>(e,hann,2048);auto l=ptr<uint8_t>(e,lut,256*3);auto r=ptr<uint8_t>(e,rgb,(1+n/512)*128*3);return m&&f&&h&&l&&r?automix_cue_mel_rgb(m,n,f,h,l,r,nullptr):BAD;}catch(...){return ERROR;}}
extern "C" JNIEXPORT jint JNICALL FN(cueWindow)(JNIEnv*e,jclass,jobject rgb,jlong cols,jlong i,jobject mean,jobject std,jobject chw,jobject border){if(cols<89||cols>3600LL*22050/512+1)return BAD;try{auto r=ptr<uint8_t>(e,rgb,cols*128*3);auto m=ptr<float>(e,mean,3);auto s=ptr<float>(e,std,3);auto o=ptr<float>(e,chw,3*128*355);auto b=ptr<int64_t>(e,border,1);return r&&m&&s&&o&&b?automix_cue_window(r,cols,i,m,s,o,b):BAD;}catch(...){return ERROR;}}
extern "C" JNIEXPORT jint JNICALL FN(cuePeaks)(JNIEnv*e,jclass,jobject logits,jobject boxes,jobject borders,jint windows,jint queries,jfloat sensitivity,jint radius,jobject out){if(windows<=0||windows>10000||queries<=0||queries>1000)return BAD;try{jlong n=windows*1LL*queries;auto l=ptr<float>(e,logits,n*2);auto b=ptr<float>(e,boxes,n*4);auto p=ptr<int64_t>(e,borders,windows);auto o=ptr<double>(e,out,1);jlong cap=e->GetDirectBufferCapacity(out);return l&&b&&p&&o&&cap<=std::numeric_limits<int>::max()?automix_cue_peaks(l,b,p,windows,queries,sensitivity,radius,o,int(cap)):BAD;}catch(...){return ERROR;}}
extern "C" JNIEXPORT jint JNICALL FN(rubberbandR3)(JNIEnv*e,jclass,jobject input,jint c,jint rate,jlong frames,jobject from,jobject to,jint points,jlong target,jobject out,jobject written){if(c<1||c>2||rate!=44100||frames<=0||frames>3600LL*44100||target<=0||target>3600LL*44100||points<1||points>10000)return BAD;try{auto i=ptr<float>(e,input,frames*c);auto f=ptr<int64_t>(e,from,points);auto t=ptr<int64_t>(e,to,points);auto o=ptr<float>(e,out,target*c);auto w=ptr<int64_t>(e,written,1);return i&&f&&t&&o&&w?automix_rubberband_r3(i,c,rate,frames,f,t,points,target,o,target,w):BAD;}catch(...){return ERROR;}}
extern "C" int automix_onset_strength(const float*,int64_t,int,const float*,const float*,float*);
extern "C" int automix_tempo_candidates(const float*,int,int,double*,double*);
extern "C" int automix_select_tempo_pair(const double*,const double*,int,const double*,const double*,int,double*);
extern "C" int automix_track_beats(const float*,int,int,int,double,int,int64_t*,int);
extern "C" int automix_choose_cue(const double*,int,const double*,int,double,double,int,double*);
extern "C" int automix_regular_pulse_interval(const float*,int,int,int,double,double*);
extern "C" int automix_drum_pulse(const float*,int,double,double*);
extern "C" int automix_extend_grid(const int64_t*,int,int,int,double,double,double*,int);
extern "C" int automix_stem_window(int64_t,double,int64_t*);
extern "C" int automix_composite_stems(const float*,int64_t,const float*,int64_t,int64_t,float*);
extern "C" int automix_integrated_loudness(const float*,int64_t,double*);
extern "C" int automix_outgoing_timing(const double*,int,const float*,int64_t,double,double,double,double*);
extern "C" int automix_refine_incoming(const double*,int,const float*,const float*,int64_t,const double*,int,double,double,int,double,double,double*,double*);
extern "C" int automix_build_tempo_map(const double*,int,double,int,const double*,double,double,double,double,int64_t,double*,double*,double*,int64_t*,double*);
extern "C" int automix_build_fill_map(const double*,const double*,int,const double*,double,double,double,double,double,double,double*,double*,int64_t*,double*,int,double*);
extern "C" int automix_vocal_handoff(const float*,int64_t,double,double*);
extern "C" int automix_next_vocal_line(const float*,int64_t,double,double*);
extern "C" int automix_vocal_reveal(double,double,double*);
extern "C" int automix_cue_sync_vocal(const float*,int64_t,const float*,int64_t,double,double,double,double,double,double,double*);
extern "C" int automix_transition_mix(const float*,const float*,const float*,const float*,int,const double*,double,double,double,double,bool,double,double,float*,float*);
extern "C" int automix_suppress_projection(float*,const float*,int,int,int,double);
extern "C" int automix_suffix_mix(float*,const float*,const float*,const float*,int,double,double,double,double,double,double,bool);
namespace {
bool framesok(jlong n){return n>0&&n<=600LL*44100;}
bool countok(jint n){return n>0&&n<=2'000'000;}
}
#define P(t,b,n) ptr<t>(e,b,n)
#define JSTART if(false)return BAD;try{
#define JEND }catch(...){return ERROR;}
extern "C" JNIEXPORT jint JNICALL FN(onsetStrength)(JNIEnv*e,jclass,jobject mono,jlong n,jint hop,jobject mel,jobject hann,jobject out){if(!framesok(n)||hop<1||hop>2048)return BAD;JSTART auto a=P(float,mono,n),m=P(float,mel,128*1025),h=P(float,hann,2048),o=P(float,out,1+n/hop);return a&&m&&h&&o?automix_onset_strength(a,n,hop,m,h,o):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(tempoCandidates)(JNIEnv*e,jclass,jobject onset,jint n,jint sr,jobject bpm,jobject scores){if(!countok(n)||sr!=22050)return BAD;JSTART auto a=P(float,onset,n);auto b=P(double,bpm,8),s=P(double,scores,8);return a&&b&&s?automix_tempo_candidates(a,n,sr,b,s):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(selectTempoPair)(JNIEnv*e,jclass,jobject b1,jobject s1,jint n1,jobject b2,jobject s2,jint n2,jobject out){if(n1<1||n1>8||n2<1||n2>8)return BAD;JSTART auto a=P(double,b1,n1),b=P(double,s1,n1),c=P(double,b2,n2),d=P(double,s2,n2),o=P(double,out,2);return a&&b&&c&&d&&o?automix_select_tempo_pair(a,b,n1,c,d,n2,o):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(trackBeats)(JNIEnv*e,jclass,jobject onset,jint n,jint sr,jint hop,jdouble bpm,jboolean trim,jobject out){if(!countok(n)||hop<1||sr<=0||bpm<=0)return BAD;JSTART auto a=P(float,onset,n);auto o=P(int64_t,out,n);return a&&o?automix_track_beats(a,n,sr,hop,bpm,trim,o,n):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(chooseCue)(JNIEnv*e,jclass,jobject cand,jint nc,jobject beats,jint nb,jdouble duration,jdouble bpm,jboolean outgoing,jobject out){if(nc<0||nc>10000||!countok(nb))return BAD;JSTART auto c=P(double,cand,nc),b=P(double,beats,nb),o=P(double,out,4);return (c||nc==0)&&b&&o?automix_choose_cue(c,nc,b,nb,duration,bpm,outgoing,o):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(regularPulse)(JNIEnv*e,jclass,jobject onset,jint n,jdouble bpm,jobject out){if(!countok(n))return BAD;JSTART auto a=P(float,onset,n);auto o=P(double,out,1);return a&&o?automix_regular_pulse_interval(a,n,44100,128,bpm,o):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(drumPulse)(JNIEnv*e,jclass,jobject onset,jint n,jdouble bpm,jobject out){if(n<0||n>2000000)return BAD;JSTART auto a=P(float,onset,n);auto o=P(double,out,3);return (a||n==0)&&o?automix_drum_pulse(a,n,bpm,o):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(extendGrid)(JNIEnv*e,jclass,jobject tracked,jint n,jdouble duration,jdouble bpm,jobject out,jint cap){if(n<0||n>2000000||!countok(cap))return BAD;JSTART auto a=P(int64_t,tracked,n);auto o=P(double,out,cap);return (a||n==0)&&o?automix_extend_grid(a,n,22050,512,duration,bpm,o,cap):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(stemWindow)(JNIEnv*e,jclass,jlong n,jdouble start,jobject out){if(!framesok(n))return BAD;JSTART auto o=P(int64_t,out,2);return o?automix_stem_window(n,start,o):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(compositeStems)(JNIEnv*e,jclass,jobject source,jlong n,jobject generated,jlong a,jlong b,jobject out){if(!framesok(n)||a<0||b>n||b<=a)return BAD;JSTART auto s=P(float,source,2*n),g=P(float,generated,8*(b-a)),o=P(float,out,8*n);return s&&g&&o?automix_composite_stems(s,n,g,a,b,o):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(integratedLoudness)(JNIEnv*e,jclass,jobject stereo,jlong n,jobject out){if(!framesok(n))return BAD;JSTART auto a=P(float,stereo,2*n);auto o=P(double,out,1);return a&&o?automix_integrated_loudness(a,n,o):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(outgoingTiming)(JNIEnv*e,jclass,jobject beats,jint nb,jobject vocal,jlong n,jdouble cue,jdouble period,jdouble micro,jobject out){if(!framesok(n)||!countok(nb))return BAD;JSTART auto b=P(double,beats,nb),o=P(double,out,51);auto v=P(float,vocal,n);return b&&v&&o?automix_outgoing_timing(b,nb,v,n,cue,period,micro,o):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(refineIncoming)(JNIEnv*e,jclass,jobject beats,jint nb,jobject drums,jobject bass,jlong n,jobject cand,jint nc,jdouble cue,jdouble original,jint pulse,jdouble period,jdouble micro,jobject out,jobject ranked){if(!framesok(n)||!countok(nb)||nc<=0||nc>10000)return BAD;JSTART auto b=P(double,beats,nb),c=P(double,cand,nc),o=P(double,out,24),r=P(double,ranked,30);auto d=P(float,drums,2*n),a=P(float,bass,2*n);return b&&d&&a&&c&&o&&r?automix_refine_incoming(b,nb,d,a,n,c,nc,cue,original,pulse,period,micro,o,r):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(tempoMap)(JNIEnv*e,jclass,jobject beats,jint nb,jdouble cue,jint pulse,jobject offset,jdouble target,jdouble outBpm,jdouble inBpm,jdouble period,jlong n,jobject src,jobject tgt,jobject release,jobject keys,jobject meta){if(!framesok(n)||!countok(nb))return BAD;JSTART auto b=P(double,beats,nb),o=P(double,offset,33),s=P(double,src,51),t=P(double,tgt,51),r=P(double,release,96),m=P(double,meta,8);auto k=P(int64_t,keys,102);return b&&o&&s&&t&&r&&k&&m?automix_build_tempo_map(b,nb,cue,pulse,o,target,outBpm,inBpm,period,n,s,t,r,k,m):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(fillMap)(JNIEnv*e,jclass,jobject inSrc,jobject inTgt,jint count,jobject release,jdouble endT,jdouble endS,jdouble outPeriod,jdouble inPeriod,jdouble target,jdouble duration,jobject src,jobject tgt,jobject keys,jobject matched,jint maxMatched,jobject meta){if(count<2||count>51||maxMatched<1||maxMatched>1000)return BAD;JSTART auto a=P(double,inSrc,count),b=P(double,inTgt,count),r=P(double,release,96),s=P(double,src,18),t=P(double,tgt,18),m=P(double,matched,maxMatched),o=P(double,meta,6);auto k=P(int64_t,keys,36);return a&&b&&r&&s&&t&&k&&m&&o?automix_build_fill_map(a,b,count,r,endT,endS,outPeriod,inPeriod,target,duration,s,t,k,m,maxMatched,o):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(vocalHandoff)(JNIEnv*e,jclass,jobject vocal,jlong n,jdouble quiet,jobject out){if(!framesok(n))return BAD;JSTART auto v=P(float,vocal,2*n);auto o=P(double,out,21);return v&&o?automix_vocal_handoff(v,n,quiet,o):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(nextVocalLine)(JNIEnv*e,jclass,jobject vocal,jlong n,jdouble release,jobject out){if(!framesok(n))return BAD;JSTART auto v=P(float,vocal,2*n);auto o=P(double,out,12);return v&&o?automix_next_vocal_line(v,n,release,o):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(vocalReveal)(JNIEnv*e,jclass,jdouble release,jdouble line,jobject out){JSTART auto o=P(double,out,6);return o?automix_vocal_reveal(release,line,o):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(cueSyncVocal)(JNIEnv*e,jclass,jobject in,jlong ni,jobject out,jlong no,jdouble cue,jdouble start,jdouble end,jdouble outCue,jdouble quiet,jdouble rate,jobject result){if(!framesok(ni)||!framesok(no))return BAD;JSTART auto a=P(float,in,2*ni),b=P(float,out,2*no);auto o=P(double,result,15);return a&&b&&o?automix_cue_sync_vocal(a,ni,b,no,cue,start,end,outCue,quiet,rate,o):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(transitionMix)(JNIEnv*e,jclass,jobject out,jobject in,jobject outStems,jobject inStems,jint n,jobject targets,jdouble cue,jdouble vs,jdouble ve,jdouble fill,jboolean sync,jdouble ins,jdouble ine,jobject result,jobject curve){if(!framesok(n))return BAD;JSTART auto a=P(float,out,2LL*n),b=P(float,in,2LL*n),c=P(float,outStems,8LL*n),d=P(float,inStems,8LL*n),o=P(float,result,2LL*n),g=P(float,curve,n);auto t=P(double,targets,33);return a&&b&&c&&d&&o&&g&&t?automix_transition_mix(a,b,c,d,n,t,cue,vs,ve,fill,sync,ins,ine,o,g):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(suppressProjection)(JNIEnv*e,jclass,jobject instrumental,jobject vocal,jint n,jint a,jint b,jdouble threshold){if(!framesok(n))return BAD;JSTART auto i=P(float,instrumental,2LL*n),v=P(float,vocal,2LL*n);return i&&v?automix_suppress_projection(i,v,n,a,b,threshold):BAD;JEND}
extern "C" JNIEXPORT jint JNICALL FN(suffixMix)(JNIEnv*e,jclass,jobject suffix,jobject vocal,jobject raw,jobject match,jint n,jdouble end,jdouble line,jdouble start,jdouble fadeEnd,jdouble gain,jdouble fill,jboolean sync){if(!framesok(n))return BAD;JSTART auto s=P(float,suffix,2LL*n),v=P(float,vocal,2LL*n),r=P(float,raw,2LL*n),m=P(float,match,2LL*n);return s&&v&&r&&m?automix_suffix_mix(s,v,r,m,n,end,line,start,fadeEnd,gain,fill,sync):BAD;JEND}
