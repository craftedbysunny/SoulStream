// Original AutoMix native/Android translation component, separately LGPL-2.1.
// Based on VertexSelection/automix-engine, revision b2d4df969e4d999905145cb17bc48b137b666b8b.
// Original copyright remains with the respective upstream copyright holders.
// Modified for Android interoperability: Dec 29, 2026.
// License text: docs/original_automix/COPYING.LGPL-2.1; provenance and dependency terms in README.md.
// Faithful native port of VertexSelection/automix-engine stem_transition.py,
// upstream b2d4df969e4d999905145cb17bc48b137b666b8b (LGPL-2.1).
#include <algorithm>
#include <cmath>
#include <cstddef>
#include <vector>
#include "transition_filter_tables.h"
namespace {
constexpr int SR=44100;
constexpr double PI=3.14159265358979323846;
double ramp(double x,double a,double b,double l=0,double h=1) {
 if(b<=a) return x<b?l:h;
 x=std::clamp((x-a)/(b-a),0.,1.); return l+(h-l)*x*x*(3-2*x);
}
float fi(float x,double a,double b){return std::sin(float(PI/2)*float(ramp(x,a,b)));}
float fo(float x,double a,double b){return std::cos(float(PI/2)*float(ramp(x,a,b)));}
std::vector<float> gauss(const std::vector<float>& a,double sigma){
 int r=int(4*sigma+.5);std::vector<double> k(2*r+1);double sum=0;
 for(int j=-r;j<=r;j++){k[j+r]=std::exp(-.5*j*j/(sigma*sigma));sum+=k[j+r];}
 std::vector<float> b(a.size());
 for(int i=0;i<int(a.size());i++){
  double x=0;for(int j=-r;j<=r;j++)x+=a[std::clamp(i+j,0,int(a.size())-1)]*k[j+r]/sum;b[i]=x;
 }return b;
}
void sos(std::vector<double>& x,const double s[2][6],const double zi[2][2]){
 double first=x.front();
 for(int j=0;j<2;j++) {
  double z1=zi[j][0]*first,z2=zi[j][1]*first;
  for(double& v:x){double u=v;v=s[j][0]*u+z1;z1=s[j][1]*u-s[j][4]*v+z2;z2=s[j][2]*u-s[j][5]*v;}
 }
}
std::vector<float> filtered(const float* x,int n,const double s[2][6],const double z[2][2]){
 const int pad=15;std::vector<float> result(2*n);
 for(int c=0;c<2;c++){const float* a=x+c*n;std::vector<double> y(n+2*pad);
 for(int i=0;i<pad;i++)y[i]=2.*a[0]-a[pad-i];
 for(int i=0;i<n;i++)y[i+pad]=a[i];
 for(int i=0;i<pad;i++)y[n+pad+i]=2.*a[n-1]-a[n-2-i];
 sos(y,s,z);std::reverse(y.begin(),y.end());sos(y,s,z);std::reverse(y.begin(),y.end());
 for(int i=0;i<n;i++)result[c*n+i]=float(y[i+pad]);}
 return result;
}
double rms(const float* x,int n){double z=0;for(int i=0;i<n;i++)z+=double(x[i])*x[i];return std::sqrt(z/n);}
double median(std::vector<float> v){std::sort(v.begin(),v.end());auto n=v.size();return n%2?v[n/2]:.5*(v[n/2]+v[n/2-1]);}
std::vector<float> frame_rms(const float* x,int n,int frame,int count){
 std::vector<float> r(count);for(int j=0;j<count;j++){double z=0;for(int c=0;c<2;c++)for(int k=j*frame;k<std::min(n,(j+1)*frame);k++)z+=double(x[c*n+k])*x[c*n+k];r[j]=std::sqrt(z/(2*frame)+1e-10);}return r;
}
void loudness(float* mix,const float* a,const float* b,int n,float* curve){
 int frame=SR/10,count=(n+frame-1)/frame,w=std::min(count,std::max(2,count/8));
 auto curr=frame_rms(mix,n,frame,count),ar=frame_rms(a,n,frame,count),br=frame_rms(b,n,frame,count);
 double start=median({ar.begin(),ar.begin()+w}),end=median({br.end()-w,br.end()});
 std::vector<float> gain(count);
 for(int j=0;j<count;j++){double v=count==1?start:start+(end-start)*j/(count-1);gain[j]=std::clamp(v/curr[j],std::pow(10.,-3./20),std::pow(10.,5./20));}
 gain=gauss(gain,2);
 int edge=std::min(SR/2,n/2),j=0;
 for(int i=0;i<n;i++){while(j+1<count&&std::min((j+1)*frame+frame/2,n-1)<=i)j++;
 int p=std::min(j*frame+frame/2,n-1),q=std::min((j+1)*frame+frame/2,n-1);double v=gain[j];
 if(i>p&&j+1<count&&q>p)v+=(gain[j+1]-v)*(i-p)/(q-p);
 int k=std::min(i,n-1-i);double t=k<edge?std::pow(std::sin(PI*.5*k/std::max(1,edge-1)),2):1;
 curve[i]=1+(v-1)*t;for(int c=0;c<2;c++)mix[c*n+i]*=curve[i];
 }
}
}
// Stereo channel-first, stems contiguous drums,bass,other,vocals.
extern "C" int automix_transition_mix(const float* outgoing,const float* incoming,const float* out_stems,const float* in_stems,int n,const double* targets,double cue,double vocal_start,double vocal_end,double fill,bool cue_sync,double incoming_start,double incoming_end,float* result,float* curve){
 if(!outgoing||!incoming||!out_stems||!in_stems||!targets||!result||!curve||n<=15)return -1;
 auto oh=filtered(in_stems+4*n,n,other_high,other_high_zi),dh=filtered(in_stems,n,drum_high,drum_high_zi),od=filtered(out_stems+4*n,n,other_dark,other_dark_zi);
 double ow[4],iw[3],os=0,is=0;for(int k=0;k<4;k++){ow[k]=std::max(rms(out_stems+k*2*n,2*n),1e-5);os+=ow[k];if(k<3){iw[k]=std::max(rms(in_stems+k*2*n,2*n),1e-5);is+=iw[k];}}
 double bed=std::min(7.5,cue+.25),rhythm=std::min(7.7,cue+.15),rs=std::max(3.,cue-2.5),tail=std::min(7.5,cue+.45);
 int j=0;
 for(int i=0;i<n;i++){
 double t=double(i)/SR;while(j<31&&targets[j+1]<t)j++;float bar=std::clamp((j+(t-targets[j])/(targets[j+1]-targets[j]))/4.,0.,8.);
 float og[4]={.68f*fo(bar,tail,8)+.32f*fo(bar,rs,tail),.28f*fo(bar,tail,8)+.72f*fo(bar,std::max(3.,cue-2.2),tail),.72f*fo(bar,tail,8)+.28f*fo(bar,2,tail),fo(bar,vocal_start,vocal_end)};
 float ig[4]={fi(bar,.75,rhythm),fi(bar,2,rhythm),fi(bar,.35,bed),float(cue_sync?ramp(t,incoming_start,incoming_end):0)};
 double or_gain=0,ir_gain=0;for(int k=0;k<4;k++){og[k]=fill+(1-fill)*og[k];or_gain+=ow[k]*og[k]/os;if(k<3)ir_gain+=iw[k]*ig[k]/is;}float boundary=fi(bar,7.5,8);ir_gain=ir_gain*(1-boundary)+boundary;
 float other=fi(bar,1.5,bed),drums=fi(bar,2,rhythm),dark=fi(bar,4,6.5)*fo(bar,7,8);
 for(int c=0;c<2;c++){int p=c*n+i;float a=0,b=0,ar=0,br=0;for(int k=0;k<4;k++){float x=out_stems[k*2*n+p],y=in_stems[k*2*n+p];ar+=x;if(k<3)br+=y;
 if(k==2){x=x*(1-dark)+od[p]*dark;y=oh[p]*(1-other)+y*other;}if(k==0)y=dh[p]*(1-drums)+y*drums;a+=x*og[k];b+=y*ig[k];}
 result[p]=a+b+(outgoing[p]-ar)*or_gain+(incoming[p]-br)*ir_gain;
 }
 }
 loudness(result,outgoing,incoming,n,curve);return 0;
}
extern "C" int automix_suppress_projection(float* instrumental,const float* vocal,int n,int first,int last,double threshold){
 if(!instrumental||!vocal||first<0||last>n||last<=first)return -1;
 int step=SR/4,corrected=0;std::vector<float> correction(last-first,0);
 for(int p=first;p<last;p+=step){int e=std::min(last,p+step);double power=0,dot=0;for(int c=0;c<2;c++)for(int i=p;i<e;i++){double v=vocal[c*n+i];power+=v*v;dot+=instrumental[c*n+i]*v;}double db=20*std::log10(std::max(std::sqrt(power/(2*(e-p))),1e-9));if(power<=1e-10||db<threshold)continue;double co=dot/power;if(std::abs(co)<=.1)continue;std::fill(correction.begin()+p-first,correction.begin()+e-first,co-std::copysign(std::pow(10.,-30./20),co));corrected++;}
 if(corrected){correction=gauss(correction,.005*SR);for(int c=0;c<2;c++)for(int i=first;i<last;i++)instrumental[c*n+i]-=vocal[c*n+i]*correction[i-first];}
 return corrected;
}
extern "C" int automix_suffix_mix(float* suffix,const float* vocal,const float* raw_fill,const float* matched_fill,int n,double in_end,double line_start,double fade_start,double fade_end,double line_gain,double fill,bool sync){
 if(!suffix||!vocal||!raw_fill||!matched_fill||n<=0)return -1;
 for(int i=0;i<n;i++){double t=in_end+double(i)/SR;float vg=sync?1:float(t<line_start?ramp(t,fade_start,line_start,0,line_gain):ramp(t,line_start,fade_end,line_gain,1));float reveal=ramp(t,in_end,in_end+.35);float fg=sync?0:fill*ramp(t,std::max(in_end,fade_start),fade_end,1,0);for(int c=0;c<2;c++){int p=c*n+i;suffix[p]+=vocal[p]*vg;suffix[p]+=(raw_fill[p]*(1-reveal)+matched_fill[p]*reveal)*fg;}}
 return 0;
}
