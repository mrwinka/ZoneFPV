#pragma once
#include <atomic>
#include <cmath>
#include "drone_audio_synth.h"
namespace droneAudio {
inline std::atomic<float> volume{0.5f};
inline std::atomic<int> soundProfile{0};
inline void run(const fs::path& root,const std::atomic<bool>& stop){
    constexpr int frames=1024,rate=48000,count=3;
    WAVEFORMATEX format{};format.wFormatTag=WAVE_FORMAT_PCM;format.nChannels=2;
    format.nSamplesPerSec=rate;format.wBitsPerSample=16;format.nBlockAlign=4;format.nAvgBytesPerSec=rate*4;
    HWAVEOUT device=nullptr;
    if(waveOutOpen(&device,WAVE_MAPPER,&format,0,0,CALLBACK_NULL)!=MMSYSERR_NOERROR){
        std::cerr<<"Drone audio: output unavailable; flight input continues.\n";return;
    }
    std::cerr<<"Drone audio: output ready (48 kHz stereo).\n";
    std::array<std::array<short,frames*2>,count> samples{};
    std::array<WAVEHDR,count> buffers{};
    for(int b=0;b<count;++b){buffers[b].lpData=reinterpret_cast<LPSTR>(samples[b].data());buffers[b].dwBufferLength=frames*4;
        waveOutPrepareHeader(device,&buffers[b],sizeof(WAVEHDR));}
    Synth synth;ULONGLONG lastChange=0,nextStateRead=0;std::string lastSeq;
    {std::ifstream previous(root/L"audio.txt");int version=0;previous>>version>>lastSeq;}
    double target=0;bool enabled=false;
    while(!stop){
        const auto now=GetTickCount64();
        // Lua publishes active audio at 25 Hz; state polling is independent of
        // the 4 ms buffer-service loop so queued audio still fills on time.
        if(now>=nextStateRead){
            nextStateRead=now+20;
            int version=0,active=0;std::string seq;double thrust=0;
            std::ifstream state(root/L"audio.txt");
            if(state>>version>>seq>>active>>thrust && version==1 && std::isfinite(thrust) && thrust>=0 && thrust<=1){
                if(seq!=lastSeq){lastSeq=seq;lastChange=GetTickCount64();}
                target=thrust;enabled=active==1;
            }
        }
        if(GetTickCount64()-lastChange>350)enabled=false;
        const bool audible=enabled&&volume.load()>0;
        // Once the fade is silent, let queued buffers drain. No oscillator work
        // or 250 Hz disk polling while walking around or when the game is closed.
        if(!audible&&synth.silent()){synth.silence();Sleep(50);continue;}
        for(int b=0;b<count;++b){
            auto& buffer=buffers[b];
            if((buffer.dwFlags&WHDR_INQUEUE)!=0)continue;
            synth.render(samples[b].data(),frames,target,audible,volume.load(),soundProfile.load());
            waveOutWrite(device,&buffer,sizeof(WAVEHDR));
        }
        Sleep(4);
    }
    waveOutReset(device);
    for(auto& buffer:buffers)waveOutUnprepareHeader(device,&buffer,sizeof(WAVEHDR));
    waveOutClose(device);
}
}
