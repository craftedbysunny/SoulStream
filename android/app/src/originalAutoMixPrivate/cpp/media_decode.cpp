// Original AutoMix native/Android translation component, separately LGPL-2.1.
// Based on VertexSelection/automix-engine, revision b2d4df969e4d999905145cb17bc48b137b666b8b.
// Original copyright remains with the respective upstream copyright holders.
// Modified for Android interoperability: Dec 29, 2026.
// License text: docs/original_automix/COPYING.LGPL-2.1; provenance and dependency terms in README.md.
// Decode an already-authorized local file only, using the original FFmpeg
// f32 stereo 44100 Hz convention and librosa's exact soxr HQ mono resampling.
// No network protocol or download support is linked.
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <memory>
#include <vector>
extern "C" {
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/channel_layout.h>
#include <libavutil/opt.h>
#include <libswresample/swresample.h>
#include "soxr.h"
}
namespace {
constexpr int MAX_SECONDS=600;
struct Format {AVFormatContext* p=nullptr;~Format(){avformat_close_input(&p);}};
struct Codec {AVCodecContext* p=nullptr;~Codec(){avcodec_free_context(&p);}};
struct Frame {AVFrame* p=av_frame_alloc();~Frame(){av_frame_free(&p);}};
struct Packet {AVPacket* p=av_packet_alloc();~Packet(){av_packet_free(&p);}};
struct Resample {SwrContext* p=nullptr;~Resample(){swr_free(&p);}};
struct Layout {AVChannelLayout p{};~Layout(){av_channel_layout_uninit(&p);}};
bool writef(const char* filename,const std::vector<float>& a,const std::vector<float>* b=nullptr){
 FILE* f=fopen(filename,"wb");if(!f)return false;
 bool ok=fwrite(a.data(),sizeof(float),a.size(),f)==a.size();
 if(ok&&b)ok=fwrite(b->data(),sizeof(float),b->size(),f)==b->size();
 return fclose(f)==0&&ok;
}
int swrinit(Resample& dst,const AVChannelLayout& in,AVSampleFormat fmt,int sr,const AVChannelLayout& out,int rate){
 AVChannelLayout a{},b{};if(av_channel_layout_copy(&a,&in)<0||av_channel_layout_copy(&b,&out)<0){av_channel_layout_uninit(&a);av_channel_layout_uninit(&b);return -1;}
 int rc=swr_alloc_set_opts2(&dst.p,&b,AV_SAMPLE_FMT_FLTP,rate,&a,fmt,sr,0,nullptr);av_channel_layout_uninit(&a);av_channel_layout_uninit(&b);
 return rc<0?rc:swr_init(dst.p);
}
}
extern "C" int automix_decode_local(const char* input,const char* stereo_path,const char* mono_path,int64_t* frames){
 if(!input||!stereo_path||!mono_path||!frames||input[0]!='/'||stereo_path[0]!='/'||mono_path[0]!='/')return -1;
 try{
 Format fmt;AVDictionary* opts=nullptr;av_dict_set(&opts,"protocol_whitelist","file",0);
 int rc=avformat_open_input(&fmt.p,input,nullptr,&opts);av_dict_free(&opts);if(rc<0)return -2;
 if(avformat_find_stream_info(fmt.p,nullptr)<0)return -3;
 const AVCodec* decoder=nullptr;int stream=av_find_best_stream(fmt.p,AVMEDIA_TYPE_AUDIO,-1,-1,&decoder,0);if(stream<0||!decoder)return -4;
 Codec codec;codec.p=avcodec_alloc_context3(decoder);if(!codec.p||avcodec_parameters_to_context(codec.p,fmt.p->streams[stream]->codecpar)<0||avcodec_open2(codec.p,decoder,nullptr)<0)return -5;
 Frame frame;Packet packet;if(!frame.p||!packet.p)return -6;Resample stereo,native;Layout original,twoc;av_channel_layout_default(&twoc.p,2);
 int sr=0,channels=0;AVSampleFormat format=AV_SAMPLE_FMT_NONE;
 std::vector<float> left,right,mono;
 auto process=[&]()->int{
  AVFrame* f=frame.p;if(f->nb_samples<=0)return 0;
  if(!sr){
   sr=f->sample_rate;channels=f->ch_layout.nb_channels;format=static_cast<AVSampleFormat>(f->format);
   if(sr<8000||sr>192000||channels<1||channels>8||av_channel_layout_copy(&original.p,&f->ch_layout)<0)return -7;
   if(swrinit(stereo,original.p,format,sr,twoc.p,44100)<0||swrinit(native,original.p,format,sr,original.p,sr)<0)return -8;
  }
  if(f->sample_rate!=sr||f->ch_layout.nb_channels!=channels||f->format!=format||av_channel_layout_compare(&f->ch_layout,&original.p)!=0)return -9;
  if(mono.size()+f->nb_samples>size_t(sr)*MAX_SECONDS)return -10;
  int capacity=swr_get_out_samples(native.p,f->nb_samples);if(capacity<0||capacity>sr*10)return -11;
  std::vector<float> temp(size_t(capacity)*channels);std::vector<uint8_t*> out(channels);
  for(int i=0;i<channels;i++)out[i]=reinterpret_cast<uint8_t*>(temp.data()+size_t(i)*capacity);
  int n=swr_convert(native.p,out.data(),capacity,const_cast<const uint8_t**>(f->extended_data),f->nb_samples);if(n<0)return -12;
  for(int i=0;i<n;i++){float v=0;for(int c=0;c<channels;c++)v+=temp[c*capacity+i];mono.push_back(v/channels);}
  int c=swr_get_out_samples(stereo.p,f->nb_samples);if(c<0||c>44100*10)return -13;
  std::vector<float> tmp(2*c);uint8_t* dst[]={reinterpret_cast<uint8_t*>(tmp.data()),reinterpret_cast<uint8_t*>(tmp.data()+c)};
  n=swr_convert(stereo.p,dst,c,const_cast<const uint8_t**>(f->extended_data),f->nb_samples);if(n<0)return -14;
  left.insert(left.end(),tmp.begin(),tmp.begin()+n);right.insert(right.end(),tmp.begin()+c,tmp.begin()+c+n);return 0;
 };
 auto receive=[&]()->int{while(true){int result=avcodec_receive_frame(codec.p,frame.p);if(result==AVERROR(EAGAIN)||result==AVERROR_EOF)return 0;if(result<0)return -15;int code=process();av_frame_unref(frame.p);if(code<0)return code;}};
 while((rc=av_read_frame(fmt.p,packet.p))>=0){if(packet.p->stream_index==stream){if(avcodec_send_packet(codec.p,packet.p)<0)return -16;int code=receive();if(code<0)return code;}av_packet_unref(packet.p);}
 if(rc!=AVERROR_EOF)return -17;
 if(avcodec_send_packet(codec.p,nullptr)<0)return -18;rc=receive();if(rc<0)return rc;
 if(sr<=0||mono.empty())return -19;
 // Flush FFmpeg resampling; original FFmpeg decode uses the same swresample defaults.
 while(true){int c=swr_get_out_samples(stereo.p,0);if(c<=0)break;std::vector<float> tmp(2*c);uint8_t* dst[]={reinterpret_cast<uint8_t*>(tmp.data()),reinterpret_cast<uint8_t*>(tmp.data()+c)};int n=swr_convert(stereo.p,dst,c,nullptr,0);if(n<0)return -20;if(!n)break;left.insert(left.end(),tmp.begin(),tmp.begin()+n);right.insert(right.end(),tmp.begin()+c,tmp.begin()+c+n);}
 if(left.size()!=right.size()||left.size()<44100*16||left.size()>44100LL*MAX_SECONDS+1)return -21;
 size_t monoExpected=size_t(std::ceil(double(mono.size())*22050/sr));std::vector<float> analysis(monoExpected,0);
 if(sr==22050)analysis=std::move(mono);
 else {size_t read=0,written=0;soxr_io_spec_t io=soxr_io_spec(SOXR_FLOAT32_I,SOXR_FLOAT32_I);soxr_quality_spec_t q=soxr_quality_spec(SOXR_HQ,0);soxr_runtime_spec_t runtime=soxr_runtime_spec(1);
  soxr_error_t err=soxr_oneshot(sr,22050,1,mono.data(),mono.size(),&read,analysis.data(),analysis.size(),&written,&io,&q,&runtime);
  if(err||read!=mono.size()||written>analysis.size())return -22;
 }
 if(std::abs(int64_t(left.size())-2*int64_t(analysis.size()))>4)return -23;
 if(!writef(stereo_path,left,&right)||!writef(mono_path,analysis))return -24;
 frames[0]=left.size();frames[1]=analysis.size();return 0;
 }catch(...){return -25;}
}
