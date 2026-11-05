#pragma once
#include <array>
#include <chrono>
#include <cstdio>
#include <filesystem>
#include <functional>
#include <windows.h>

// Independent of joystick packet availability: short presses are retained in
// counters until Lua samples them, and publication never simulates OS keys.
namespace actionExchange {
struct Writer {
    ULONGLONG sequence=0;
    std::array<ULONGLONG,8> presses{};
    bool publish(const std::filesystem::path& root,bool gameEligible,const std::array<bool,8>& edges,const std::array<bool,8>& held={},bool visualHeld=false,bool pilotHeld=false){
        ++sequence;
        for(size_t i=0;i<presses.size();++i)if(edges[i])++presses[i];
        const auto epoch=std::chrono::duration_cast<std::chrono::milliseconds>(
            std::chrono::system_clock::now().time_since_epoch()).count();
        char line[256]{};
        unsigned mask=0;if(gameEligible)for(size_t i=0;i<held.size();++i)if(held[i])mask|=1u<<i;
        // Inactive menu packets carry only an already-established physical
        // visual hold. Counters/other action levels keep their old gating.
        if(visualHeld)mask|=128u;
        // This independently qualified existing pilot hold conveys liveness
        // while controls are paused; consumers cannot arm a new paused hold.
        if(pilotHeld)mask|=2u;
        const auto count=snprintf(line,sizeof(line),"5 %llu %lld %d %llu %llu %llu %llu %llu %llu %llu %llu %u %llu\n",
            sequence,epoch,gameEligible?1:0,presses[0],presses[1],presses[2],presses[3],presses[4],presses[5],presses[6],presses[7],mask,sequence);
        if(count<=0||count>=static_cast<int>(sizeof(line)))return false;
        // One fresh physical snapshot may publish through either atomic slot.
        // A primary reader can omit FILE_SHARE_DELETE on Windows; never wait,
        // replay an old heartbeat or alter its exact sequence/counters/mask.
        const auto write=[&](const wchar_t* tempName,const wchar_t* targetName){
            const auto temp=root/tempName,destination=root/targetName;
            const auto file=CreateFileW(temp.c_str(),GENERIC_WRITE,FILE_SHARE_READ,nullptr,CREATE_ALWAYS,FILE_ATTRIBUTE_TEMPORARY,nullptr);
            if(file==INVALID_HANDLE_VALUE)return false;
            DWORD written=0;
            const bool success=WriteFile(file,line,static_cast<DWORD>(count),&written,nullptr)&&written==static_cast<DWORD>(count);
            CloseHandle(file);
            return success&&MoveFileExW(temp.c_str(),destination.c_str(),MOVEFILE_REPLACE_EXISTING)!=0;
        };
        return write(L"action-input.tmp",L"action-input.txt")
            ||write(L"action-input-b.tmp",L"action-input-b.txt");
    }
};

// Win32 controls can run a nested message loop inside DispatchMessage. Its
// thread timer keeps fresh action sampling on this SAME UI thread, without
// extending leases or publishing cached controls from another worker.
class NestedMessagePump {
    std::function<void()> tick_;
    UINT_PTR timer_=0;
    bool running_=false,failed_=false;
    inline static thread_local NestedMessagePump* current_=nullptr;
    static void CALLBACK timerProc(HWND,UINT,UINT_PTR id,DWORD)noexcept{
        const auto owner=current_;
        if(owner&&owner->timer_==id)owner->invoke();
    }
public:
    explicit NestedMessagePump(std::function<void()> tick):tick_(std::move(tick)){}
    NestedMessagePump(const NestedMessagePump&)=delete;
    NestedMessagePump& operator=(const NestedMessagePump&)=delete;
    ~NestedMessagePump(){stop();}
    bool start(UINT interval=16){
        if(current_||timer_||failed_)return false;
        current_=this;timer_=SetTimer(nullptr,0,interval,timerProc);
        if(!timer_)current_=nullptr;
        return timer_!=0;
    }
    void stop()noexcept{
        if(timer_)KillTimer(nullptr,timer_);
        timer_=0;if(current_==this)current_=nullptr;
    }
    bool invoke()noexcept{
        if(running_||failed_)return false;
        running_=true;
        try{tick_();}
        catch(...){failed_=true;stop();}
        running_=false;return !failed_;
    }
    bool failed()const{return failed_;}
};
}
