// Original AutoMix native/Android translation component, separately LGPL-2.1.
// Based on VertexSelection/automix-engine, revision b2d4df969e4d999905145cb17bc48b137b666b8b.
// Original copyright remains with the respective upstream copyright holders.
// Modified for Android interoperability: Dec 29, 2026.
// License text: docs/original_automix/COPYING.LGPL-2.1; provenance and dependency terms in README.md.
// Adapter around the original Rubber Band v4.0.0 R3 API. Parameters and
// two-pass block processing follow the upstream CLI used by the AutoMix engine:
// --quiet --fine --ignore-clipping --timemap MAP --duration DURATION.
// No replacement resampling/stretching algorithm is introduced here.
#include "RubberBandStretcher.h"
#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <map>
#include <thread>
#include <vector>
extern "C" int automix_rubberband_r3(const float* input,int channels,int sample_rate,int64_t frames,const int64_t* from,const int64_t* to,int points,int64_t target_frames,float* output,int64_t capacity,int64_t* written){
 if(!input||!from||!to||!output||!written||channels<1||channels>2||sample_rate!=44100||frames<=0||target_frames<=0||capacity<target_frames||points<1)return -1;
 std::map<size_t,size_t> keyframes;
 for(int i=0;i<points;++i){if(from[i]<=0||to[i]<=0||from[i]>=frames||to[i]>=target_frames||(i>0&&(from[i]<=from[i-1]||to[i]<=to[i-1])))return -2;keyframes[size_t(from[i])]=size_t(to[i]);}
 *written=0;
 try{
  using RB=RubberBand::RubberBandStretcher;
  const size_t bs=1024;
  RB::Options options=RB::OptionEngineFiner|RB::OptionProcessOffline|RB::OptionThreadingAuto|RB::OptionTransientsCrisp|RB::OptionDetectorCompound;
  RB stretcher(sample_rate,channels,options,double(target_frames)/double(frames),1.0);
  stretcher.setExpectedInputDuration(size_t(frames));stretcher.setMaxProcessSize(bs);
  std::vector<const float*> ptrs(channels);
  for(int64_t offset=0;offset<frames;offset+=bs){size_t count=std::min<int64_t>(bs,frames-offset);for(int c=0;c<channels;++c)ptrs[c]=input+int64_t(c)*frames+offset;stretcher.study(ptrs.data(),count,offset+count==frames);}
  stretcher.setKeyFrameMap(keyframes);
  std::vector<float> buf(bs*channels);std::vector<float*> outptrs(channels);for(int c=0;c<channels;++c)outptrs[c]=buf.data()+c*bs;
  auto drain=[&]()->int{
   const int avail=stretcher.available();if(avail<=0)return avail;
   const size_t count=std::min<size_t>(size_t(avail),bs);
   const size_t got=stretcher.retrieve(outptrs.data(),count);if(got!=count)return -3;
   if(*written+int64_t(got)>capacity)return -4;
   for(int c=0;c<channels;++c)for(size_t k=0;k<got;++k)output[int64_t(c)*capacity+*written+k]=std::clamp(outptrs[c][k],-1.0f,1.0f);
   *written+=int64_t(got);return int(got);
  };
  for(int64_t offset=0;offset<frames;offset+=bs){size_t count=std::min<int64_t>(bs,frames-offset);for(int c=0;c<channels;++c)ptrs[c]=input+int64_t(c)*frames+offset;stretcher.process(ptrs.data(),count,offset+count==frames);int n;while((n=drain())>0){}if(n<-1)return n;}
  int empty=0;while(true){int n=drain();if(n==-1)break;if(n<-1)return n;if(n==0){if(++empty>1000)return -5;std::this_thread::sleep_for(std::chrono::milliseconds(10));}else empty=0;}
  return *written==target_frames?0:-6;
 }catch(...){return -7;}
}
