#pragma once
// Best-effort first-init diagnostics only. No request data, pointers, retries,
// UObject/Lua calls, existing-file adoption or changes to initialization gates.
#include <Windows.h>
#include <atomic>
#include <cstdio>
#include <cwchar>

namespace zonefpv::thermal_init_status {
enum class Stage : unsigned { Start,OwnerChanged,Terminal,NullState,HostResident,AttachOwner,Modules,
    HolderBinding,LuaProfile,ViewBinding,MaterialBinding,ComponentBinding,CameraBinding,Random,
    ViewAllocation,HolderAllocation,AnchorAllocation,PoolAllocation,MaterialAllocation,ComponentAllocation,CameraAllocation,Ready,Exception,ServiceAllocation,RpcOutput };
enum class HostStage : unsigned { None,SelfModule,OwnImage,RuntimeModule,GameModule,RuntimeIdentity,
    RuntimeUniqueBefore,CoreProfile,RuntimeUniqueAfter,FrameProfile,ProcessTimes,ProcessBirth,ClaimName,
    ClaimCreate,ClaimDuplicate,ClaimAmbiguous,Acquired };
struct State {
    // 0=unused,1=creator owns HANDLE,2=published,3=finished. A finish
    // during creation claims3 without touching the creator's plain HANDLE.
    std::atomic<unsigned> publication{0},stage{0},hostStage{0},hostStatus{0};
    std::atomic<unsigned> bindFamily{0},bindIndex{0},bindReason{0},bindMask{0},opcode0{0},opcode1{0},factoryKnown{0},factoryTarget{0},factoryCache{0},factoryFlag{0},coreStatus{0};
    HANDLE file=INVALID_HANDLE_VALUE;
};
inline State state{};
inline void imageAnchor() noexcept {}
inline bool ordinary(HANDLE file,bool directory) noexcept {
    BY_HANDLE_FILE_INFORMATION info{};
    return GetFileInformationByHandle(file,&info)&&!(info.dwFileAttributes&FILE_ATTRIBUTE_REPARSE_POINT)&&
        !!(info.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY)==directory&&(directory||info.nNumberOfLinks==1);
}
inline HANDLE create() noexcept {
    HMODULE module=nullptr;
    if(!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS|GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
        reinterpret_cast<LPCWSTR>(&imageAnchor),&module)||!module)return INVALID_HANDLE_VALUE;
    wchar_t path[1024]{};const DWORD size=GetModuleFileNameW(module,path,1024);
    if(size<4||size>=1024||path[1]!=L':'||path[2]!=L'\\')return INVALID_HANDLE_VALUE;
    auto* slash=std::wcsrchr(path,L'\\');
    if(!slash||_wcsicmp(slash+1,L"ZoneFPVNative.dll"))return INVALID_HANDLE_VALUE;
    constexpr wchar_t leaf[]=L"native-thermal-init-status.txt";
    const auto directory=static_cast<std::size_t>(slash-path);
    if(directory+1+sizeof(leaf)/sizeof(*leaf)>1024)return INVALID_HANDLE_VALUE;
    for(std::size_t i=0;i<sizeof(leaf)/sizeof(*leaf);++i)slash[1+i]=leaf[i];
    HANDLE parents[64]{};std::size_t count=0;bool valid=true;
    // No write/delete sharing: keep every lexical parent pinned until the new
    // file has been exclusively created. Never traverse a reparse component.
    for(std::size_t i=2;i<=directory&&valid;++i)if(path[i]==L'\\'){
        if(count==64){valid=false;break;}const auto end=i==2?i+1:i;const wchar_t saved=path[end];path[end]=0;
        const HANDLE parent=CreateFileW(path,FILE_READ_ATTRIBUTES,FILE_SHARE_READ,nullptr,OPEN_EXISTING,
            FILE_FLAG_BACKUP_SEMANTICS|FILE_FLAG_OPEN_REPARSE_POINT,nullptr);path[end]=saved;
        if(parent==INVALID_HANDLE_VALUE){valid=false;break;}parents[count++]=parent;
        if(!ordinary(parent,true))valid=false;
    }
    HANDLE file=INVALID_HANDLE_VALUE;
    if(valid){file=CreateFileW(path,GENERIC_WRITE|FILE_READ_ATTRIBUTES,FILE_SHARE_READ,nullptr,CREATE_NEW,
        FILE_ATTRIBUTE_NORMAL|FILE_FLAG_OPEN_REPARSE_POINT,nullptr);
        if(file!=INVALID_HANDLE_VALUE&&!ordinary(file,false)){CloseHandle(file);file=INVALID_HANDLE_VALUE;}}
    while(count)CloseHandle(parents[--count]);return file;
}
inline void line(bool final,unsigned code,unsigned count=0) noexcept {
    if(state.file==INVALID_HANDLE_VALUE||!ordinary(state.file,false))return;
    char text[512]{};
    const int length=std::snprintf(text,sizeof(text),"thermal_init_v1 final=%u stage=%u status=%u count=%u host_stage=%u host_status=%u bf=%u bi=%u br=%u bm=%u b0=%u b1=%u fk=%u ft=%u fc=%u ff=%u cs=%u\r\n",
        final?1u:0u,state.stage.load(),code,count,state.hostStage.load(),state.hostStatus.load(),
        state.bindFamily.load(),state.bindIndex.load(),state.bindReason.load(),state.bindMask.load(),state.opcode0.load(),state.opcode1.load(),
        state.factoryKnown.load(),state.factoryTarget.load(),state.factoryCache.load(),state.factoryFlag.load(),state.coreStatus.load());
    if(length<=0||static_cast<std::size_t>(length)>=sizeof(text))return;
    DWORD written=0;WriteFile(state.file,text,static_cast<DWORD>(length),&written,nullptr);
}
inline bool begin() noexcept {
    unsigned empty=0;if(!state.publication.compare_exchange_strong(empty,1))return false;
    state.file=create();if(state.publication.load()==1)line(false,0);
    unsigned creating=1;
    if(!state.publication.compare_exchange_strong(creating,2)){
        if(state.file!=INVALID_HANDLE_VALUE)CloseHandle(state.file);state.file=INVALID_HANDLE_VALUE;
    }
    return true;
}
inline void stage(Stage value) noexcept {const auto p=state.publication.load();if(p==1||p==2)state.stage.store(static_cast<unsigned>(value));}
inline void host(HostStage value,unsigned code=0) noexcept {
    const auto p=state.publication.load();if(p==1||p==2){state.hostStage.store(static_cast<unsigned>(value));state.hostStatus.store(code);}
}
template<class Observation>inline void binding(const Observation& o) noexcept {
    const auto p=state.publication.load();if(p!=1&&p!=2)return;
    state.bindFamily.store(static_cast<unsigned>(o.family));state.bindIndex.store(o.index);state.bindReason.store(static_cast<unsigned>(o.reason));
    state.bindMask.store(o.mismatchMask);state.opcode0.store(o.first);state.opcode1.store(o.second);state.coreStatus.store(o.coreStatus);
    state.factoryKnown.store(o.factoryKnown);state.factoryTarget.store(o.targetRelation);state.factoryCache.store(o.cacheRelation);state.factoryFlag.store(o.flagRelation);
}
inline void finish(Stage value,unsigned code=0,unsigned count=0) noexcept {
    auto prior=state.publication.load();if(prior!=1&&prior!=2)return;
    if(!state.publication.compare_exchange_strong(prior,3)){
        // Only possible useful race is creating->published; one bounded retry.
        if(prior!=2||!state.publication.compare_exchange_strong(prior,3))return;
    }
    if(prior==1)return; // Creator observes3 and closes; no HANDLE race/leak.
    state.stage.store(static_cast<unsigned>(value));line(true,code,count);
    if(state.file!=INVALID_HANDLE_VALUE){CloseHandle(state.file);state.file=INVALID_HANDLE_VALUE;}
}
inline void exception() noexcept {finish(static_cast<Stage>(state.stage.load()),0xffffffffu);}
}
