// Original AutoMix native/Android translation component, separately LGPL-2.1.
// Based on VertexSelection/automix-engine, revision b2d4df969e4d999905145cb17bc48b137b666b8b.
// Original copyright remains with the respective upstream copyright holders.
// Modified for Android interoperability: Dec 29, 2026.
// License text: docs/original_automix/COPYING.LGPL-2.1; provenance and dependency terms in README.md.
// Port of the exact data transforms in VertexSelection/automix-engine
// vendor/cue-detr/cue_points.py (LGPL-2.1, upstream commit in UPSTREAM_COMMIT).
// The trained network is exported separately; mel basis, Hann and RGB LUT are
// produced by its original pinned librosa/SciPy/Matplotlib versions.
#include <algorithm>
#include <cmath>
#include <complex>
#include <cstdint>
#include <vector>
namespace {
using C=std::complex<double>;constexpr double PI=3.1415926535897932384626433832795;
constexpr int FFT=2048,HOP=512,FREQ=1025,MELS=128,W=355,PADDING=266;
void fft(std::vector<C>& a){size_t n=a.size();for(size_t i=1,j=0;i<n;++i){size_t bit=n>>1;for(;j&bit;bit>>=1)j^=bit;j^=bit;if(i<j)std::swap(a[i],a[j]);}for(size_t len=2;len<=n;len<<=1){double angle=-2*PI/double(len);C base(cos(angle),sin(angle));for(size_t i=0;i<n;i+=len){C w(1,0);for(size_t j=0;j<len/2;++j){C u=a[i+j],v=a[i+j+len/2]*w;a[i+j]=u+v;a[i+j+len/2]=u-v;w*=base;}}}}
}
extern "C" int automix_cue_mel_rgb(const float* mono,int64_t samples,const float* mel,const float* hann,const uint8_t* viridis,uint8_t* rgb,float* db_out){
 if(!mono||!mel||!hann||!viridis||!rgb||samples<FFT/2||samples>44100LL*3600)return -1;
 const int64_t T=1+samples/HOP;std::vector<float> power(FREQ),db(int64_t(MELS)*T);std::vector<C>x(FFT);
 int starts[MELS],ends[MELS];for(int m=0;m<MELS;++m){starts[m]=0;ends[m]=FREQ;while(starts[m]<FREQ&&mel[m*FREQ+starts[m]]==0)++starts[m];while(ends[m]>starts[m]&&mel[m*FREQ+ends[m]-1]==0)--ends[m];}
 float maxmel=0;for(int64_t t=0;t<T;++t){for(int k=0;k<FFT;++k){int64_t p=t*HOP-FFT/2+k;x[k]=C(p>=0&&p<samples?double(mono[p])*hann[k]:0.0,0);}fft(x);for(int f=0;f<FREQ;++f){float re=float(x[f].real()),im=float(x[f].imag());float mag=std::hypot(re,im);power[f]=mag*mag;}for(int m=0;m<MELS;++m){float value=0;for(int f=starts[m];f<ends[m];++f)value+=mel[m*FREQ+f]*power[f];db[int64_t(m)*T+t]=value;maxmel=std::max(maxmel,value);}}
 const float ref=10.0f*std::log10(std::max(1e-10f,maxmel));float min_db=0,max_db=-1e30f;
 for(auto&v:db){v=10.0f*std::log10(std::max(1e-10f,v))-ref;max_db=std::max(max_db,v);}min_db=max_db;
 for(auto&v:db){v=std::max(v,max_db-80.0f);min_db=std::min(min_db,v);}if(db_out)std::copy(db.begin(),db.end(),db_out);
 for(int m=0;m<MELS;++m)for(int64_t t=0;t<T;++t){float v=db[int64_t(MELS-1-m)*T+t];float norm=max_db==min_db?0.0f:(v-min_db)/(max_db-min_db);int index=std::clamp(int(norm*256.0f),0,255);for(int c=0;c<3;++c)rgb[(int64_t(m)*T+t)*3+c]=viridis[index*3+c];}
 return 0;
}
extern "C" int64_t automix_cue_windows(int64_t columns){return columns<89?-1:int64_t(std::floor(double(columns+PADDING)/(W*0.25)));}
extern "C" int automix_cue_window(const uint8_t* rgb,int64_t columns,int64_t i,const float* mean,const float* std,float* chw,int64_t* border){
 if(!rgb||!mean||!std||!chw||!border||i<0||i>=automix_cue_windows(columns))return -1;
 const int64_t l=int64_t(std::floor(double(i)*W*0.25))-PADDING,r=l+W;*border=l;
 for(int c=0;c<3;++c)for(int m=0;m<MELS;++m)for(int k=0;k<W;++k){const int64_t col=l+k;int value;
  if(col<0){int64_t pad=-l;value=int(std::floor(double(k)*(double(rgb[int64_t(m)*columns*3+c])/pad)));}
  else if(col>=columns){if(l<0){chw[(c*MELS+m)*W+k]=0.0f;continue;}int64_t pad=r-columns,tail=col-columns;value=int(std::floor(double(pad-tail-1)*(double(rgb[(int64_t(m)*columns+columns-1)*3+c])/pad)));}
  else value=rgb[(int64_t(m)*columns+col)*3+c];
  float scaled=float(double(value)/255.0);chw[(c*MELS+m)*W+k]=(scaled-mean[c])/std[c];
 }
 return 0;
}
extern "C" int automix_cue_peaks(const float* logits,const float* boxes,const int64_t* borders,int windows,int queries,float sensitivity,int radius,double* out_seconds,int max_out){
 if(!logits||!boxes||!borders||!out_seconds||windows<1||queries<1||radius<1||max_out<0)return -1;
 struct Item{int64_t pos;float score;};size_t total=size_t(windows)*queries;std::vector<Item> items;items.reserve(total);float minscore=1,maxscore=0;
 for(int win=0;win<windows;++win)for(int q=0;q<queries;++q){size_t i=size_t(win)*queries+q;float a=logits[i*2],b=logits[i*2+1],m=std::max(a,b);float e0=std::exp(a-m),e1=std::exp(b-m);float score=e0/(e0+e1);if(!(score>0)||!std::isfinite(score))continue;float center=boxes[i*4],width=boxes[i*4+2];float xmin=(center-width/2)*W,xmax=(center+width/2)*W;int64_t pos=int64_t(std::floor((xmin+xmax)/2))+borders[win];items.push_back({pos,score});minscore=std::min(minscore,score);maxscore=std::max(maxscore,score);}
 if(items.size()<3||maxscore==minscore)return 0;
 for(auto&i:items)i.score=(i.score-minscore)/(maxscore-minscore);
 std::sort(items.begin(),items.end(),[](const Item&a,const Item&b){return a.pos==b.pos?a.score<b.score:a.pos<b.pos;});
 std::vector<int> peaks;for(int i=1;i+1<int(items.size());){if(items[i-1].score<items[i].score){int k=i;while(k+1<int(items.size())&&items[k+1].score==items[i].score)++k;if(k+1<int(items.size())&&items[k+1].score<items[i].score&&items[i].score>=sensitivity)peaks.push_back((i+k)/2);i=k+1;}else ++i;}
 std::vector<int> priority=peaks;std::sort(priority.begin(),priority.end(),[&](int a,int b){return items[a].score==items[b].score?a>b:items[a].score>items[b].score;});std::vector<int> kept;for(int p:priority){if(std::none_of(kept.begin(),kept.end(),[&](int k){return std::abs(k-p)<radius;}))kept.push_back(p);}std::sort(kept.begin(),kept.end());
 if(int(kept.size())>max_out)return -2;for(size_t k=0;k<kept.size();++k)out_seconds[k]=double(items[kept[k]].pos)*HOP/22050.0;return int(kept.size());
}
