// Cold Windows residency only. Never invoked by a static initializer/DllMain.
// No target getter, holder construction, rooting, GC or Lua API is called.
#include "native_thermal_host.h"
#include "native_thermal_init_status.h"
#include <tlhelp32.h>
#include <cwchar>

namespace zonefpv::thermal_host {
namespace {
void selfAnchor() noexcept {}
struct FrameSelection {bool ready=false,updated=false;};
bool selectedFrame(void* user,Address game,cr::Memory memory,NativeFrame& out){
    const auto* selection=static_cast<const FrameSelection*>(user);
    return selection&&selection->ready&&sampleFrameCounterForProfile(selection->updated,game,memory,out);
}
bool uniqueRuntime(HMODULE expected) noexcept {
    HANDLE snapshot=CreateToolhelp32Snapshot(TH32CS_SNAPMODULE|TH32CS_SNAPMODULE32,GetCurrentProcessId());
    if(snapshot==INVALID_HANDLE_VALUE)return false;
    MODULEENTRY32W entry{};entry.dwSize=sizeof(entry);unsigned count=0,seen=0;bool ok=Module32FirstW(snapshot,&entry)!=FALSE;
    while(ok){
        if(++count>1024){ok=false;break;}
        if(_wcsicmp(entry.szModule,L"UE4SS.dll")==0){++seen;if(entry.hModule!=expected){ok=false;break;}}
        if(!Module32NextW(snapshot,&entry)){ok=GetLastError()==ERROR_NO_MORE_FILES;break;}
    }
    CloseHandle(snapshot);return ok&&seen==1;
}
bool ownImage(HMODULE module) noexcept {
    MEMORY_BASIC_INFORMATION page{};
    if(!VirtualQuery(reinterpret_cast<const void*>(&selfAnchor),&page,sizeof(page))||page.Type!=MEM_IMAGE||page.AllocationBase!=module)return false;
    wchar_t path[32768]{};const auto size=GetModuleFileNameW(module,path,32768);
    if(!size||size>=32768)return false;
    const auto slash=std::wcsrchr(path,L'\\');const auto leaf=slash?slash+1:path;
    return _wcsicmp(leaf,L"ZoneFPVNative.dll")==0;
}
Acquisition acquire(void* context,ResidentLease& out) {
    auto* selection=static_cast<FrameSelection*>(context);if(!selection)return Acquisition::Unavailable;selection->ready=false;
    namespace log=thermal_init_status;using S=log::HostStage;
    const auto failed=[](S stage,Acquisition result=Acquisition::Unavailable,unsigned code=1u){log::host(stage,code);return result;};
    HMODULE self=nullptr,runtime=nullptr;
    log::host(S::SelfModule);
    if(!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS,reinterpret_cast<LPCWSTR>(&selfAnchor),&self)||!self)return failed(S::SelfModule,Acquisition::Unavailable,GetLastError());
    out.self=reinterpret_cast<Address>(self);
    if(!ownImage(self))return failed(S::OwnImage);
    if(!GetModuleHandleExW(0,L"UE4SS.dll",&runtime)||!runtime)return failed(S::RuntimeModule,Acquisition::Unavailable,GetLastError());
    out.runtime=reinterpret_cast<Address>(runtime);
    const auto game=GetModuleHandleW(nullptr);out.game=reinterpret_cast<Address>(game);
    // Selected exact PE/export/body profile validation, not a full mapped hash.
    if(!game)return failed(S::GameModule);
    if(self==runtime)return failed(S::RuntimeIdentity);
    if(!uniqueRuntime(runtime))return failed(S::RuntimeUniqueBefore);
    const auto core=cr::bindAlreadyLoaded(game,runtime);
    if(!core.bindings.ready())return failed(S::CoreProfile);
    const bool updated=core.bindings.updated();
    if(!uniqueRuntime(runtime))return failed(S::RuntimeUniqueAfter);
    // Two exact cold code windows, explicitly counted even when a read faults.
    // No VM thunk/interior function is ever called.
    if(!validateFrameProfile(out.game,cr::Memory{nullptr,&cr::windowsRead,&cr::windowsThread},out.frameProfileCost,updated))return failed(S::FrameProfile);
    out.frameCounterOffset=frameProfileFor(updated).counter;
    FILETIME creation{},exit{},kernel{},user{};
    if(!GetProcessTimes(GetCurrentProcess(),&creation,&exit,&kernel,&user))return failed(S::ProcessTimes,Acquisition::Unavailable,GetLastError());
    const auto born=(std::uint64_t{creation.dwHighDateTime}<<32)|creation.dwLowDateTime;
    if(!born)return failed(S::ProcessBirth);
    wchar_t name[128]{};
    if(swprintf_s(name,L"Local\\ZoneFPVThermalHost-%08lx-%016llx",GetCurrentProcessId(),static_cast<unsigned long long>(born))<0)return failed(S::ClaimName);
    SetLastError(ERROR_SUCCESS);
    HANDLE claim=CreateMutexW(nullptr,FALSE,name);
    const auto error=GetLastError();
    if(!claim)return failed(S::ClaimCreate,Acquisition::Unavailable,error);
    if(error==ERROR_ALREADY_EXISTS){CloseHandle(claim);return failed(S::ClaimDuplicate,Acquisition::Duplicate,error);}
    // Existence is the claim; no thread owns/waits/releases this mutex. Only a
    // fresh claim is published, LAST after the normal module refs are validated.
    out.claim=reinterpret_cast<Address>(claim);
    if(error==ERROR_SUCCESS){selection->updated=updated;selection->ready=true;log::host(S::Acquired);}else log::host(S::ClaimAmbiguous,error);
    return error==ERROR_SUCCESS?Acquisition::Acquired:Acquisition::Ambiguous;
}
void releaseFailed(void*,ResidentLease& lease) noexcept {
    // Host calls only for known failure before a fresh claim. Never tear down a
    // successful resident lease, including owner loss or process destruction.
    if(lease.claim)return;
    const auto runtime=reinterpret_cast<HMODULE>(lease.runtime),self=reinterpret_cast<HMODULE>(lease.self);
    lease={};if(runtime)FreeLibrary(runtime);if(self)FreeLibrary(self);
}
std::uint64_t thread(void*) {return GetCurrentThreadId();}
bool now(void*,std::uint64_t& value) {
    LARGE_INTEGER counter{},frequency{};
    if(!QueryPerformanceCounter(&counter)||!QueryPerformanceFrequency(&frequency)||counter.QuadPart<0||frequency.QuadPart<=0)return false;
    const auto count=static_cast<std::uint64_t>(counter.QuadPart),hz=static_cast<std::uint64_t>(frequency.QuadPart);
    const auto seconds=count/hz,remainder=count%hz;
    if(seconds>UINT64_MAX/1000000000ull||remainder>UINT64_MAX/1000000000ull)return false;
    const auto whole=seconds*1000000000ull,fraction=(remainder*1000000000ull)/hz;
    if(fraction>UINT64_MAX-whole)return false;
    value=whole+fraction;return true;
}
}
Host& processHost() noexcept {
    // The real frame counter only keys budgets. It grants no tick/GC/writer
    // permission, and all later scalar reads use Host's metered control port.
    // One cached-view unit plus up to seven combined provider/typed-pool
    // units. Reservations
    // include callback bodies, rather than hiding their cost in a provider.
    static const Limits limits=[](){Limits value;value.callCalls=1024;value.frameCalls=2048;
        value.callReads=16384;value.frameReads=32768;
        // The measured supported build spent 1.059ms on 396 guarded reads
        // before its first constructor. A 1ms whole-call cutoff made valid
        // initialization impossible. The complete coarse MID creation proof
        // alone uses1775 data reads plus its typed-pool checks. Give that
        // finite native work one60Hz frame (16ms), rather than cancel a valid
        // allocation partway through its ownership handoff. Calls in the same
        // frame share this bound; identity/epoch/read/call quotas still apply.
        // This is cooperative and cannot preempt a UE constructor.
        value.callNanoseconds=16000000;value.frameNanoseconds=16000000;
        // Eight units:4 control samples/data-read+2/getter=67584, plus
        // bounded scope overhead. Two such calls/frame remain finite. This
        // counts every checkpoint independently of the wall-time bound.
        value.controlCallReads=69632;value.controlFrameReads=139264;
        value.controlCallBytes=557056;value.controlFrameBytes=1114112;return value;}();
    static FrameSelection selection{};
    static Host host(Platform{&selection,&acquire,&releaseFailed,&thread,&now},FrameSource{&selection,&selectedFrame},limits);return host;
}
} // namespace zonefpv::thermal_host
