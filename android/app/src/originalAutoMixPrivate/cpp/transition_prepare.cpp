// Original AutoMix native/Android translation component, separately LGPL-2.1.
// Based on VertexSelection/automix-engine, revision b2d4df969e4d999905145cb17bc48b137b666b8b.
// Original copyright remains with the respective upstream copyright holders.
// Modified for Android interoperability: Dec 29, 2026.
// License text: docs/original_automix/COPYING.LGPL-2.1; provenance and dependency terms in README.md.
// Faithful translations of original source-window, stem, pulse and
// loudness functions. Original source commit b2d4df9 (LGPL-2.1).
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <vector>
#include "loudness_tables.h"
namespace {
constexpr int SR=44100;
double median(std::vector<double> x){std::sort(x.begin(),x.end());auto n=x.size();return n%2?x[n/2]:.5*(x[n/2-1]+x[n/2]);}
}
extern "C" int automix_stem_window(int64_t n,double start,int64_t* bounds){
 if(n<=0||!bounds||!std::isfinite(start))return -1;
 int64_t count=std::min(n,int64_t(60*SR));bounds[0]=std::clamp(int64_t(std::nearbyint((start-5)*SR)),int64_t(0),n-count);bounds[1]=bounds[0]+count;return 0;
}
extern "C" int automix_composite_stems(const float* source,int64_t n,const float* generated,int64_t first,int64_t last,float* output){
 if(!source||!generated||!output||n<=0||first<0||last>n||last<=first)return -1;
 int64_t w=last-first,f=std::min(int64_t(2*SR),std::max(int64_t(1),w/2));
 for(int64_t i=0;i<n;i++){
 float weight=0;if(i>=first&&i<last){weight=1;int64_t p=i-first;auto fade=[&](int64_t x){float a=f==1?0:float(double(x)/(f-1));return a*a*(3-2*a);};
 if(first>0&&p<f)weight=fade(p);if(last<n&&w-1-p<f)weight=std::min(weight,fade(w-1-p));}
 for(int k=0;k<4;k++)for(int c=0;c<2;c++){int64_t p=c*n+i;float a=0;if(weight>0)a=generated[(2*k+c)*w+i-first]*weight;if(k==2)a+=source[p]*(1-weight);output[k*2*n+p]=a;}
 }return 0;
}
extern "C" int automix_integrated_loudness(const float* stereo,int64_t n,double* out){
 if(!stereo||!out||n<17640)return -1;
 std::vector<float> x(n);int blocks=int(std::nearbyint((double(n)/SR-.4)/(.4*.25)))+1;std::vector<double> z(blocks);
 for(int c=0;c<2;c++){
 std::copy(stereo+c*n,stereo+(c+1)*n,x.begin());
 for(const double* f: {filter_0,filter_1}){double z1=0,z2=0;for(float& v:x){double u=v,y=f[0]*u+z1;z1=f[1]*u-f[4]*y+z2;z2=f[2]*u-f[5]*y;v=y;}}
 for(int j=0;j<blocks;j++){int64_t a=int64_t(.4*(j*.25)*SR),b=std::min(n,int64_t(.4*(j*.25+1)*SR));double energy=0;for(int64_t i=a;i<b;i++)energy+=x[i]*x[i];z[j]+=energy/(.4*SR);}
 }
 double sum=0;int count=0;for(double e:z)if(-.691+10*std::log10(e)>=-70){sum+=e;count++;}
 double rel=count?-.691+10*std::log10(sum/count)-10: -INFINITY;sum=0;count=0;
 for(double e:z){double l=-.691+10*std::log10(e);if(l>rel&&l>-70){sum+=e;count++;}}
 *out=count?-.691+10*std::log10(sum/count):-INFINITY;return 0;
}
extern "C" int automix_drum_pulse(const float* onset,int n,double fallback,double* out){
 if(!out||fallback<=0||(!onset&&n>0))return -1;
 while(fallback>110)fallback*=.5;while(fallback<55)fallback*=2;
 out[0]=fallback;out[1]=1;out[2]=fallback;if(n<=0)return 0;
 std::vector<int> peaks;int last=-100;
 // librosa.util.peak_pick: half-open local max and avg windows.
 for(int i=0;i<n;i++){if(i-last<=7)continue;float x=onset[i],m=-INFINITY;double avg=0;int a=std::max(0,i-12),b=std::min(n,i+12);for(int k=std::max(0,i-4);k<std::min(n,i+4);k++)m=std::max(m,onset[k]);for(int k=a;k<b;k++)avg+=onset[k];avg/=b-a;if(x>=m&&x>=avg+.15){peaks.push_back(i);last=i;}}
 if(peaks.empty())return 0;std::vector<float> val;for(int p:peaks)val.push_back(onset[p]);std::sort(val.begin(),val.end());double q=.35*(val.size()-1);int lo=int(q);double th=val[lo]+(q-lo)*(val[std::min(lo+1,int(val.size())-1)]-val[lo]);std::vector<double> intervals;last=-1;
 for(int p:peaks)if(onset[p]>=th){if(last>=0){double d=double(p)*128/SR-double(last)*128/SR;if(d>=.12&&d<=.75)intervals.push_back(d);}last=p;}
 if(intervals.empty())return 0;
 std::vector<double> edges;for(int i=0;i<65;i++)edges.push_back(.12+i*(.13-.12));int counts[64]={};for(double d:intervals){int k=int(std::upper_bound(edges.begin(),edges.end(),d)-edges.begin())-1;if(k>=0&&k<64)counts[k]++;}
 int mode=int(std::max_element(counts,counts+64)-counts);std::vector<double> group;for(double d:intervals)if(d>=edges[mode]&&d<edges[mode+1])group.push_back(d);if(group.empty())return 0;
 double micro=60/median(group),bpm=micro;int sub=1;while(bpm>110){bpm*=.5;sub*=2;}while(bpm<55){bpm*=2;sub=std::max(1,sub/2);}
 if(std::abs(std::log(bpm/fallback))<std::log(1.06)){bpm=fallback;sub=1;for(int i:{2,4})if(std::abs(std::log(micro/(bpm*i)))<std::abs(std::log(micro/(bpm*sub))))sub=i;}
 out[0]=bpm;out[1]=sub;out[2]=micro;return 0;
}
extern "C" int automix_extend_grid(const int64_t* tracked,int n,int sr,int hop,double duration,double bpm,double* out,int cap){
 if(!out||cap<=0||n<0||sr<=0||hop<=0||duration<=0||bpm<=0||(!tracked&&n))return -1;
 int count=0;auto emit=[&](double t){if(t>=0&&t<=duration){if(count>=cap)return false;out[count++]=t;}return true;};
 if(n<2){double period=60/bpm;for(int i=0;i*period<duration;i++)if(!emit(i*period))return -2;return count;}
 std::vector<double> time(n),delta;for(int i=0;i<n;i++){time[i]=double(tracked[i]*hop)/sr;if(i)delta.push_back(time[i]-time[i-1]);}double period=median(delta);if(period<=0)return -1;
 int before=int(std::floor(time.front()/period)),after=int(std::ceil((duration-time.back())/period));
 for(int i=before;i>0;i--)if(!emit(time.front()-period*i))return -2;for(double t:time)if(!emit(t))return -2;for(int i=1;i<=after;i++)if(!emit(time.back()+period*i))return -2;return count;
}
