#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <istream>
#include <string>

namespace droneAudio {
enum class SoundProfile:int {Standard=0,Light=1,Heavy=2};
constexpr int soundProfileCount=3;
inline bool validSoundProfile(int value){return value>=0&&value<soundProfileCount;}
inline int loadSoundProfile(std::istream& input){
    std::string token,extra;if(!(input>>token)||input>>extra||token.size()!=1||token[0]<'0'||token[0]>'2')return 0;
    return token[0]-'0';
}
struct SoundParameters {
    double idle,range,detune,airFilter,airIdle,airThrust;
    std::array<double,6> harmonics;
};
inline constexpr std::array<SoundParameters,soundProfileCount> soundParameters{{
    {85,450,.007,.14,.08,.24,{{.48,.24,.13,.08,.04,0}}},
    {105,560,.010,.10,.05,.20,{{.36,.22,.14,.035,.006,0}}},
    {55,310,.004,.055,.13,.28,{{.65,.28,.07,.025,.008,0}}}
}};
// Pure PCM generator, shared by the actual waveOut producer and DSP tests.
// Standard's initial state/formula match the previous synthesizer exactly.
class Synth {
    double phase_[4]={0,.17,.43,.79},rpm_=0,envelope_=0,filteredNoise_=0;
    std::uint32_t noise_=0x51f0ac31;
    SoundParameters p_=soundParameters[0];
public:
    bool silent()const{return envelope_<.00001;}
    void silence(){envelope_=0;}
    void render(short* stereo,int frames,double target,bool enabled,double volume,int requested){
        if(!stereo||frames<=0)return;
        target=std::isfinite(target)?std::clamp(target,0.,1.):0;
        volume=std::isfinite(volume)?std::clamp(volume,0.,1.):0;
        const auto& wanted=soundParameters[validSoundProfile(requested)?requested:0];
        const double throttle=std::sqrt(target);
        const double targetEnvelope=enabled?(0.12+0.88*throttle)*volume:0;
        for(int i=0;i<frames;++i){
            // A live choice changes timbre and pitch without restarting phases,
            // opening a new audio device, or clicking at a buffer boundary.
            constexpr double change=.002;
            p_.idle+=(wanted.idle-p_.idle)*change;p_.range+=(wanted.range-p_.range)*change;
            p_.detune+=(wanted.detune-p_.detune)*change;p_.airFilter+=(wanted.airFilter-p_.airFilter)*change;
            p_.airIdle+=(wanted.airIdle-p_.airIdle)*change;p_.airThrust+=(wanted.airThrust-p_.airThrust)*change;
            for(unsigned h=0;h<p_.harmonics.size();++h)p_.harmonics[h]+=(wanted.harmonics[h]-p_.harmonics[h])*change;
            const double targetRpm=p_.idle+p_.range*throttle;
            rpm_+=(targetRpm-rpm_)*.0004;envelope_+=(targetEnvelope-envelope_)*.001;
            double left=0,right=0;
            for(int motor=0;motor<4;++motor){
                const double detune=1+(motor-1.5)*p_.detune;
                phase_[motor]+=rpm_*detune/48000;phase_[motor]-=std::floor(phase_[motor]);
                const double a=phase_[motor]*6.283185307179586;
                const double tone=p_.harmonics[0]*std::sin(a)+p_.harmonics[1]*std::sin(2*a)+
                    p_.harmonics[2]*std::sin(3*a)+p_.harmonics[3]*std::sin(7*a)+p_.harmonics[4]*std::sin(13*a)+
                    (p_.harmonics[5]?p_.harmonics[5]*std::sin(19*a):0);
                left+=tone*(motor%2==0?.31:.19);right+=tone*(motor%2==0?.19:.31);
            }
            noise_^=noise_<<13;noise_^=noise_>>17;noise_^=noise_<<5;
            const double white=(noise_/4294967295.0)*2-1;
            filteredNoise_+=p_.airFilter*(white-filteredNoise_);
            const double air=filteredNoise_*(p_.airIdle+p_.airThrust*target);
            stereo[i*2]=static_cast<short>(std::tanh((left+air)*envelope_)*13000);
            stereo[i*2+1]=static_cast<short>(std::tanh((right+air)*envelope_)*13000);
        }
    }
};
}
