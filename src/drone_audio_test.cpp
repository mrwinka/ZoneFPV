#include "drone_audio_synth.h"
#include <complex>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <stdexcept>
#include <vector>
#define CHECK(x) do{if(!(x))throw std::runtime_error("line "+std::to_string(__LINE__)+": " #x);}while(0)
namespace {
std::uint64_t pcmHash(const std::vector<short>& samples,std::uint64_t h=14695981039346656037ULL){for(short s:samples){const auto b=static_cast<unsigned short>(s);for(int j=0;j<2;++j){h^=(b>>(8*j))&255;h*=1099511628211ULL;}}return h;}
struct Spectrum {double centroid,highBand,rms;};
Spectrum spectrum(const std::vector<short>& samples){
 const size_t n=samples.size()/2;CHECK((n&(n-1))==0);std::vector<std::complex<double>> bins(n);
 for(size_t i=0;i<n;++i)bins[i]=(samples[i*2]+double(samples[i*2+1]))*.5*(.5-.5*std::cos(6.283185307179586*i/(n-1)));
 for(size_t i=1,j=0;i<n;++i){size_t b=n>>1;for(;j&b;b>>=1)j^=b;j^=b;if(i<j)std::swap(bins[i],bins[j]);}
 for(size_t length=2;length<=n;length<<=1){const std::complex<double> w=std::polar(1.,-6.283185307179586/length);for(size_t at=0;at<n;at+=length){std::complex<double> p=1;for(size_t j=0;j<length/2;++j){auto a=bins[at+j],b=bins[at+j+length/2]*p;bins[at+j]=a+b;bins[at+j+length/2]=a-b;p*=w;}}}
 double sum=0,weighted=0,high=0,squares=0;
 for(size_t i=1;i<n/2;++i){const double e=std::norm(bins[i]),frequency=i*48000./n;sum+=e;weighted+=e*frequency;if(frequency>=3000)high+=e;}
 for(auto sample:samples)squares+=double(sample)*sample;
 CHECK(sum>0);return{weighted/sum,high/sum,std::sqrt(squares/samples.size())};
}
void wave(const std::filesystem::path& path,int profile){
 droneAudio::Synth synth;std::vector<short> pcm(48000*3*2);for(int s=0;s<3;++s)synth.render(pcm.data()+s*48000*2,48000,(s+1)/3.,true,.7,profile);
 std::ofstream f(path,std::ios::binary);const auto u16=[&](unsigned v){char b[]={char(v),char(v>>8)};f.write(b,2);};const auto u32=[&](unsigned v){u16(v&65535);u16(v>>16);};
 f.write("RIFF",4);u32(unsigned(pcm.size()*2+36));f.write("WAVEfmt ",8);u32(16);u16(1);u16(2);u32(48000);u32(192000);u16(4);u16(16);f.write("data",4);u32(unsigned(pcm.size()*2));f.write(reinterpret_cast<const char*>(pcm.data()),std::streamsize(pcm.size()*2));CHECK(f.good());
}
}
int main(int argc,char**argv){try{
 std::vector<short> samples(8192*2);const double target[]={0,.25,.5,1,.7},volume[]={.73,.73,.37,1,1};
 // Constants come from independently compiled frozen pre-change PCM, not the candidate.
 constexpr std::uint64_t expectedStandard=0x170f44b402c3ec86ULL,expectedHeavy=0x18c6e5bb79bf0955ULL;
 for(int profile:{0,2}){droneAudio::Synth synth;std::uint64_t h=14695981039346656037ULL;
  for(int s=0;s<5;++s){synth.render(samples.data(),8192,target[s],s<4,volume[s],profile);h=pcmHash(samples,h);}
  CHECK(h==(profile==0?expectedStandard:expectedHeavy));
 }
 std::puts("PASS Standard and Heavy PCM bit-exact with frozen DSP across throttle, volume and exit fade");
 std::array<double,3> centroids{};
 for(int profile=0;profile<3;++profile){droneAudio::Synth synth;std::vector<short> warm(48000*2),steady(16384*2);synth.render(warm.data(),48000,.65,true,.73,profile);synth.render(steady.data(),16384,.65,true,.73,profile);centroids[profile]=spectrum(steady).centroid;
  for(auto value:steady)CHECK(std::abs(int(value))<13000);synth.render(warm.data(),48000,1,false,1,profile);CHECK(synth.silent());for(int i=47000;i<48000;++i)CHECK(warm[i*2]==0&&warm[i*2+1]==0);
  droneAudio::Synth muted;muted.render(warm.data(),48000,1,true,0,profile);for(auto value:warm)CHECK(value==0);
 }
 std::printf("PCM spectral centroids Standard %.1f Hz; Light %.1f Hz; Heavy %.1f Hz\n",centroids[0],centroids[1],centroids[2]);
 for(double throttle:{.15,.65,1.}){droneAudio::Synth synth;std::vector<short> warm(48000*2),steady(16384*2);synth.render(warm.data(),48000,throttle,true,.73,1);synth.render(steady.data(),16384,throttle,true,.73,1);const auto measured=spectrum(steady);
  std::printf("Light throttle %.2f centroid %.1f Hz high_band_fraction %.6f rms %.1f\n",throttle,measured.centroid,measured.highBand,measured.rms);
  CHECK(measured.highBand<.08&&measured.centroid<1500&&measured.rms>200&&measured.rms<3200);
 }
 std::puts("PASS Light keeps upper-band energy below eight percent through low, cruise and full throttle");
 CHECK(centroids[1]>centroids[0]*1.1&&centroids[1]<centroids[0]*2&&centroids[2]<centroids[0]*.9);
 std::puts("PASS three distinct measured PCM spectra, bounded peaks, volume-zero mute and normal exit fade");
 for(int from=0;from<3;++from)for(int to=0;to<3;++to)if(from!=to){droneAudio::Synth live;std::vector<short> warm(48000*2),changed(4096*2);live.render(warm.data(),48000,.65,true,.73,from);live.render(changed.data(),4096,.65,true,.73,to);
  CHECK(std::abs(int(changed[0])-warm[warm.size()-2])<1500);CHECK(spectrum(changed).rms>100); // no phase reset or silent restart
 }
 for(const auto* text:{"","3","-1","1.5","2 extra","02"}){std::istringstream input(text);CHECK(droneAudio::loadSoundProfile(input)==0);}
 for(int p=0;p<3;++p){std::istringstream input(std::to_string(p)+"\n");CHECK(droneAudio::loadSoundProfile(input)==p);}
 std::puts("PASS live profile switch keeps phase/envelope continuous; strict persisted enum and legacy-default fallback");
 if(argc>=2){const auto out=std::filesystem::path(argv[1]);wave(out/"drone-standard.wav",0);wave(out/"drone-light.wav",1);wave(out/"drone-heavy.wav",2);}
 return 0;
}catch(const std::exception&e){std::fprintf(stderr,"FAIL %s\n",e.what());return 1;}}
