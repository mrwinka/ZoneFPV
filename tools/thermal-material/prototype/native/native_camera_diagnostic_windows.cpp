// Compile-only in this prototype's test runner. Do not call this factory in
// standalone fixtures; it is intended for a FUTURE authorized in-process run.
#include "native_camera_diagnostic_windows.h"
#ifdef _WIN32
#include <bcrypt.h>
#pragma comment(lib, "bcrypt.lib")
namespace zonefpv::camera_diagnostic {
namespace {
bool retainLoaded(void*, const wchar_t* name, Address& address) {
    address = 0; HMODULE module = nullptr;
    // Flags zero increments the existing module's reference count. No
    // UNCHANGED_REFCOUNT, permanent PIN, LoadLibrary or module execution.
    if (!GetModuleHandleExW(0, name, &module) || !module) return false;
    address = reinterpret_cast<Address>(module); return true;
}
void releaseLoaded(void*, Address address) { FreeLibrary(reinterpret_cast<HMODULE>(address)); }
std::uint64_t milliseconds(void*) { return GetTickCount64(); }
}
LoadedDiagnostic::~LoadedDiagnostic() { close(); }
Report LoadedDiagnostic::inspect(Request request) {
    // Every proof is a fresh synchronous observation, never a stored phase or
    // caller-supplied authority. No UObject getter runs on missing stack proof.
    if(queryBusy_.test_and_set(std::memory_order_acquire)){Report out;out.session=candidate_->session();out.sequence=request.sequence;out.status=Status::Reentry;return out;}
    budget_.reset();budgetActive_.store(true,std::memory_order_release);
    struct Guard{std::atomic<bool>& active;std::atomic_flag& busy;~Guard(){active.store(false,std::memory_order_release);busy.clear(std::memory_order_release);}}guard{budgetActive_,queryBusy_};
    const auto before=camera_stack::captureWindows(modules_.runtime(),budget_);
    if(before.status!=camera_stack::Status::Observed){
        Report out;out.session=candidate_->session();out.sequence=request.sequence;
        out.status=budget_.exhausted?Status::Budget:Status::NativeStackUnavailable;out.stackBefore=before;
        out.memoryReads=budget_.used;out.memoryReadsIncludeStack=true;return out;
    }
    auto out=candidate_->inspect(request,before.nativeEngineCandidate);
    out.metadataMemoryReads=budget_.used-before.reads;
    out.stackBefore=before;out.stackAfter=camera_stack::captureWindows(modules_.runtime(),budget_);
    out.memoryReads=budget_.used;out.memoryReadsIncludeStack=true;
    if(!camera_stack::same(out.stackBefore,out.stackAfter)){
        out.status=budget_.exhausted?Status::Budget:Status::NativeStackUnavailable;out.metadataComplete=false;out.strictSignatureValidated=false;
        out.currentViewObserved=false;
        out.add={};out.remove={};out.cameraClasses={};out.classCount=0;return out;
    }
    out.nativeTickStackVerified=true;out.currentViewObserved=out.viewChainConsistent&&out.metadataComplete&&out.status==Status::MetadataObserved;return out;
}
OpenResult LoadedDiagnostic::openForCallingThread() {
    OpenResult out;
    auto host = std::unique_ptr<LoadedDiagnostic>(new LoadedDiagnostic({nullptr, &retainLoaded, &releaseLoaded}));
    if (!host->modules_.acquire()) return out;
    if (reinterpret_cast<HMODULE>(host->modules_.game()) != GetModuleHandleW(nullptr)) {
        out.status = OpenStatus::ProfileRejected; out.bindingStatus = cr::Status::BadModule; return out;
    }
    const auto bound = cr::bindAlreadyLoaded(reinterpret_cast<HMODULE>(host->modules_.game()), reinterpret_cast<HMODULE>(host->modules_.runtime()));
    out.bindingStatus = bound.status;
    if (!bound.bindings.ready()) { out.status = OpenStatus::ProfileRejected; return out; }
    Session nonce{};
    if (BCryptGenRandom(nullptr, reinterpret_cast<PUCHAR>(&nonce), static_cast<ULONG>(sizeof(nonce)), BCRYPT_USE_SYSTEM_PREFERRED_RNG) < 0 ||
        !sessionValid(nonce)) { out.status = OpenStatus::NonceUnavailable; return out; }
    const auto viewBindings=camera_view::Bindings::bind(bound.bindings,{nullptr,&cr::windowsRead,&cr::windowsThread},&cr::windowsResolve,nullptr);
    // Missing optional typed-view binding is reported unavailable; existing
    // strict metadata remains independent and never becomes mutation authority.
    host->candidate_ = std::make_unique<CandidateHost>(bound.bindings,
        cr::Memory{host.get(), &LoadedDiagnostic::queryRead, &cr::windowsThread}, Clock{nullptr, &milliseconds}, nonce,
        MetadataMode::StrictLiteralSignature,viewBindings);
    if (!host->candidate_->open()) { out.status = OpenStatus::HostUnavailable; return out; }
    out.status = OpenStatus::OpenCandidateDiagnosticOnly; out.host = std::move(host); return out;
}
} // namespace zonefpv::camera_diagnostic
#endif
