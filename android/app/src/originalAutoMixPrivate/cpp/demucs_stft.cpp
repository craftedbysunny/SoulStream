// Original AutoMix native/Android translation component, separately LGPL-2.1.
// Based on VertexSelection/automix-engine, revision b2d4df969e4d999905145cb17bc48b137b666b8b.
// Original copyright remains with the respective upstream copyright holders.
// Modified for Android interoperability: Dec 29, 2026.
// License text: docs/original_automix/COPYING.LGPL-2.1; provenance and dependency terms in README.md.
// Native port of the STFT and iSTFT boundaries used by Demucs 4.0.1
// (Meta Platforms, Inc., MIT). Keeps the original model's reflect padding,
// periodic Hann, normalized FFT, Nyquist removal and frame slicing exactly.
// No cue selection, rhythm, stem separation or transition algorithm lives here.
#include <algorithm>
#include <cmath>
#include <complex>
#include <cstdint>
#include <vector>
namespace {
using C=std::complex<double>;
const double PI=3.1415926535897932384626433832795;
int64_t reflected(int64_t i,int64_t n){
 if(n<=1)return 0;
 const int64_t period=2*(n-1); i%=period;if(i<0)i+=period;
 return i<n?i:period-i;
}
bool valid(int c,int64_t n,int N){
 return c>0&&c<=32&&n>0&&n<=60LL*44100&&N>=8&&N<=8192&&(N&(N-1))==0&&n>3LL*(N/4)/2;
}
void fft(std::vector<C>&a,bool inverse){
 size_t n=a.size();
 for(size_t i=1,j=0;i<n;++i){size_t bit=n>>1;for(;j&bit;bit>>=1)j^=bit;j^=bit;if(i<j)std::swap(a[i],a[j]);}
 for(size_t len=2;len<=n;len<<=1){
  const double angle=(inverse?2.0:-2.0)*PI/double(len); C wlen(std::cos(angle),std::sin(angle));
  for(size_t i=0;i<n;i+=len){C w(1,0);for(size_t j=0;j<len/2;++j){C u=a[i+j],v=a[i+j+len/2]*w;a[i+j]=u+v;a[i+j+len/2]=u-v;w*=wlen;}}
 }
 // PyTorch normalized=True: both transform and inverse use unitary scaling.
 const double invsqrt=1.0/std::sqrt(double(n));for(auto&v:a)v*=invsqrt;
}
std::vector<double> hann(int N){std::vector<double>w(N);for(int i=0;i<N;++i)w[i]=0.5-0.5*std::cos(2*PI*double(i)/N);return w;}
}
extern "C" int automix_htdemucs_stft(const float* wave,int channels,int64_t n,int N,float* out){
 if(!wave||!out||!valid(channels,n,N))return -1;
 const int H=N/4,F=N/2;const int64_t T=(n+H-1)/H,pad=(H/2)*3,outer_len=T*H+2*pad;
 const auto w=hann(N);std::vector<C>buf(N);
 // Output shape [channels*2, N/2, T] with real/imag packed in adjacent channels.
 for(int c=0;c<channels;++c)for(int64_t t=0;t<T;++t){
  for(int k=0;k<N;++k){
   const int64_t p=reflected((t+2)*H-N/2+k,outer_len);
   const auto i=reflected(p-pad,n);
   buf[k]=C(wave[int64_t(c)*n+i]*w[k],0);
  }
  fft(buf,false);
  for(int f=0;f<F;++f){out[(int64_t(2*c)*F+f)*T+t]=float(buf[f].real());out[(int64_t(2*c+1)*F+f)*T+t]=float(buf[f].imag());}
 }
 return 0;
}
extern "C" int automix_htdemucs_istft(const float* in,int channels,int64_t n,int N,float* wave){
 if(!in||!wave||!valid(channels,n,N))return -1;
 const int H=N/4,F=N/2;const int64_t T=(n+H-1)/H,pad=(H/2)*3,full=(T+3)*H+N;
 const auto w=hann(N);std::vector<C>buf(N);
 std::vector<double>denom(full,0),samples(full,0);
 for(int64_t j=0;j<T+4;++j)for(int k=0;k<N;++k)denom[j*H+k]+=w[k]*w[k];
 for(int c=0;c<channels;++c){
  std::fill(samples.begin(),samples.end(),0.0);
  // Official _ispec pads two zero frames each side and restores zero Nyquist.
  for(int64_t j=2;j<T+2;++j){const int64_t t=j-2;std::fill(buf.begin(),buf.end(),C(0,0));
   for(int f=0;f<F;++f){buf[f]=C(in[(int64_t(2*c)*F+f)*T+t],in[(int64_t(2*c+1)*F+f)*T+t]);if(f)buf[N-f]=std::conj(buf[f]);}
   fft(buf,true);for(int k=0;k<N;++k)samples[j*H+k]+=buf[k].real()*w[k];
  }
  for(int64_t i=0;i<n;++i){auto k=i+N/2+pad;if(denom[k]<1e-10)return -2;wave[int64_t(c)*n+i]=float(samples[k]/denom[k]);}
 }
 return 0;
}
