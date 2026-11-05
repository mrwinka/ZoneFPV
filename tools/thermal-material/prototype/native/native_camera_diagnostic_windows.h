#pragma once
#include "native_camera_diagnostic_host.h"
#ifdef _WIN32
namespace zonefpv::camera_diagnostic {
enum class OpenStatus { OpenCandidateDiagnosticOnly, MissingLoadedModules, ProfileRejected, NonceUnavailable, HostUnavailable };
class LoadedDiagnostic;
struct OpenResult { OpenStatus status = OpenStatus::MissingLoadedModules; cr::Status bindingStatus = cr::Status::Unbound; std::unique_ptr<LoadedDiagnostic> host{}; };
// No exported Lua function, worker, hooks or request-file access is installed.
// A future bridge owner must keep this object/code alive until synchronous
// acquisition finishes, call close(), then destroy it before unloading code.
class LoadedDiagnostic {
public:
    static OpenResult openForCallingThread();
    ~LoadedDiagnostic();
    LoadedDiagnostic(const LoadedDiagnostic&) = delete;
    LoadedDiagnostic& operator=(const LoadedDiagnostic&) = delete;
    Session session() const { return candidate_->session(); }
    Report inspect(Request request);
    void close() { if (candidate_) candidate_->close(); }
private:
    explicit LoadedDiagnostic(ModuleApi api) : modules_(api) {}
    RetainedModules modules_; // declared first: destroyed AFTER candidate_
    camera_stack::ReadBudget budget_{{nullptr,&cr::windowsRead,&cr::windowsThread}};
    std::atomic<bool> budgetActive_{false};std::atomic_flag queryBusy_=ATOMIC_FLAG_INIT;
    static bool queryRead(void* user,Address at,void* out,std::size_t size){auto& self=*static_cast<LoadedDiagnostic*>(user);
        return self.budgetActive_.load(std::memory_order_acquire)&&camera_stack::ReadBudget::read(&self.budget_,at,out,size);}
    std::unique_ptr<CandidateHost> candidate_{};
};
} // namespace zonefpv::camera_diagnostic
#endif
