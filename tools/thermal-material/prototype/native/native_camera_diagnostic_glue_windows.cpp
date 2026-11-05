// Native diagnostic adapter; runtime build/install is separately controlled.
#include "native_camera_diagnostic_glue_windows.h"
#include "native_camera_diagnostic_thread_gate.h"
#include "native_lua_probe_binding.h"
#ifdef _WIN32
#include <type_traits>
#include <vector>
#include <tlhelp32.h>
namespace zonefpv::camera_diagnostic::glue {
namespace {
constexpr wchar_t controlName[] = L"native-camera-diagnostic-control.txt";
constexpr wchar_t statusName[] = L"native-camera-diagnostic-status.json";
std::atomic<std::uint64_t> fileSerial{0};
struct Handle {
    HANDLE value = INVALID_HANDLE_VALUE;
    ~Handle() { if (value != INVALID_HANDLE_VALUE) CloseHandle(value); }
};
struct LoadedModule {
    HMODULE value = nullptr;
    ~LoadedModule() { if (value) FreeLibrary(value); }
};
bool rawThreadSeh(std::uintptr_t entry, bool& allowed) {
    using Function = bool(__fastcall*)();
    __try { allowed = reinterpret_cast<Function>(entry)(); return true; }
    __except(cr::getterExceptionFilter(GetExceptionCode())) { return false; }
}
bool uniqueRuntime(HMODULE expected) {
    if(GetModuleHandleW(L"UE4SS.dll")!=expected)return false;
    Handle snapshot{CreateToolhelp32Snapshot(TH32CS_SNAPMODULE|TH32CS_SNAPMODULE32,GetCurrentProcessId())};
    if(snapshot.value==INVALID_HANDLE_VALUE)return false;
    MODULEENTRY32W entry{};entry.dwSize=sizeof(entry);
    if(!Module32FirstW(snapshot.value,&entry))return false;
    RuntimeInventory inventory{reinterpret_cast<std::uintptr_t>(expected)};
    do {
        const auto end=std::find(std::begin(entry.szModule),std::end(entry.szModule),L'\0');
        if(end==std::end(entry.szModule))return false;
        inventory.observe({entry.szModule,static_cast<std::size_t>(end-entry.szModule)},reinterpret_cast<std::uintptr_t>(entry.hModule));
        if(inventory.invalid)return false;
    } while(Module32NextW(snapshot.value,&entry));
    return GetLastError()==ERROR_NO_MORE_FILES && inventory.unique() && GetModuleHandleW(L"UE4SS.dll")==expected;
}
bool probeExecutableImage(void*, std::uintptr_t module, std::uintptr_t at, std::size_t size) {
    if (!size || size > 32 || at > std::numeric_limits<std::uintptr_t>::max() - size) return false;
    const auto end = at + size;
    while (at < end) {
        MEMORY_BASIC_INFORMATION region{};
        if (VirtualQuery(reinterpret_cast<const void*>(at), &region, sizeof(region)) != sizeof(region) ||
            region.State != MEM_COMMIT || region.Type != MEM_IMAGE ||
            reinterpret_cast<std::uintptr_t>(region.AllocationBase) != module ||
            (region.Protect & (PAGE_GUARD | PAGE_NOACCESS))) return false;
        const auto access = region.Protect & 0xffu;
        if (access != PAGE_EXECUTE && access != PAGE_EXECUTE_READ &&
            access != PAGE_EXECUTE_READWRITE && access != PAGE_EXECUTE_WRITECOPY) return false;
        const auto base = reinterpret_cast<std::uintptr_t>(region.BaseAddress);
        if (base > at || !region.RegionSize || base > std::numeric_limits<std::uintptr_t>::max() - region.RegionSize ||
            base + region.RegionSize <= at) return false;
        at = (std::min)(end, base + region.RegionSize);
    }
    return true;
}
bool acquireLuaProbe(void*, lua_probe::Binding& out) {
    LoadedModule runtime;
    if (!GetModuleHandleExW(0, L"UE4SS.dll", &runtime.value) || !runtime.value || !uniqueRuntime(runtime.value)) return false;
    const auto game = GetModuleHandleW(nullptr);
    // PE identity + exact existing export/body profiles. No full mapped-image
    // SHA is claimed; no target getter, constructor or game function is called.
    if (!cr::bindAlreadyLoaded(game, runtime.value).bindings.ready()) return false;
    const auto base = reinterpret_cast<std::uintptr_t>(runtime.value);
    if (!lua_probe::exact_entry_profiles({nullptr, &cr::windowsRead, &probeExecutableImage}, base) ||
        !uniqueRuntime(runtime.value)) return false;
    lua_string_boundary::Api api{};
    api.gettop = reinterpret_cast<decltype(api.gettop)>(base + 0x938580);
    api.type = reinterpret_cast<decltype(api.type)>(base + 0x939b50);
    api.tolstring = reinterpret_cast<decltype(api.tolstring)>(base + 0x939950);
    api.pushlstring = reinterpret_cast<decltype(api.pushlstring)>(base + 0x938cd0);
    api.pcallk = reinterpret_cast<decltype(api.pcallk)>(base + 0x938980);
    api.checkstack = reinterpret_cast<decltype(api.checkstack)>(base + 0x937bd0);
    api.pushcclosure = reinterpret_cast<decltype(api.pushcclosure)>(base + 0x938b30);
    api.pushlightuserdata = reinterpret_cast<decltype(api.pushlightuserdata)>(base + 0x938c90);
    api.touserdata = reinterpret_cast<decltype(api.touserdata)>(base + 0x939af0);
    out = {base, reinterpret_cast<std::uintptr_t>(game), base, api};
    runtime.value = nullptr; // transfer this synchronous reference to release
    return true;
}
void releaseLuaProbe(void*, lua_probe::Binding& binding) noexcept {
    const auto retained = reinterpret_cast<HMODULE>(binding.retained_runtime);
    binding = {};
    if (retained) FreeLibrary(retained);
}
lua_probe::Gate<> stringProbe;
int pureStringProbe(void* incoming) noexcept {
    // Caller owns ZoneFPVNative for this synchronous Lua C call. No self-pin,
    // combat setup, hooks, UE object access, or file protocol is used here.
    return stringProbe.invoke({nullptr, &cr::windowsThread, &acquireLuaProbe, &releaseLuaProbe},
        reinterpret_cast<lua_string_boundary::State*>(incoming));
}
bool regularSingleFile(HANDLE file, std::size_t cap, std::size_t& size) {
    BY_HANDLE_FILE_INFORMATION information{}; LARGE_INTEGER length{};
    if (!GetFileInformationByHandle(file, &information) || !GetFileSizeEx(file, &length) || length.QuadPart < 0 ||
        static_cast<unsigned long long>(length.QuadPart) > cap || information.nNumberOfLinks != 1 ||
        (information.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT))) return false;
    size = static_cast<std::size_t>(length.QuadPart); return true;
}
class NativeHost final : public Host {
public:
    explicit NativeHost(std::unique_ptr<LoadedDiagnostic> host) : value_(std::move(host)) {}
    Session session() const override { return value_->session(); }
    Report inspect(Request request) override { return value_->inspect(request); }
    void close() noexcept override { if (value_) value_->close(); }
private:
    std::unique_ptr<LoadedDiagnostic> value_;
};
class NativeFactory final : public Factory {
public:
    Opened open() override {
        // Pin an EXISTING module only for this synchronous preflight. Full
        // pinned PE/export windows are checked before the extra raw bool call.
        LoadedModule runtime; Opened out;
        if (!GetModuleHandleExW(0,L"UE4SS.dll",&runtime.value) || !runtime.value) { out.status="missing_loaded_modules"; return out; }
        if (!uniqueRuntime(runtime.value)) { out.status="runtime_ambiguous"; return out; }
        const auto verified = cr::bindAlreadyLoaded(GetModuleHandleW(nullptr),runtime.value);
        out.bindingStatus = static_cast<unsigned>(verified.status);
        if (!verified.bindings.ready()) { out.status="profile_rejected"; return out; }
        const auto entry = reinterpret_cast<std::uintptr_t>(GetProcAddress(runtime.value,rawThreadExport));
        if (!rawThreadAllowed({nullptr,&cr::windowsRead,&cr::windowsThread},reinterpret_cast<std::uintptr_t>(runtime.value),entry,&rawThreadSeh)) {
            out.status="game_thread_rejected"; return out;
        }
        auto result = LoadedDiagnostic::openForCallingThread();
        // Frozen factory resolves basename independently. Both references are
        // still held here: reject a second runtime BEFORE any UE inspection.
        // Toolhelp is not an atomic loader lock; that residual race is explicit.
        if (!uniqueRuntime(runtime.value)) { out.status="runtime_ambiguous"; return out; }
        out.bindingStatus = static_cast<unsigned>(result.bindingStatus);
        switch (result.status) {
        case OpenStatus::OpenCandidateDiagnosticOnly: out.status = "host_opened_candidate_only"; break;
        case OpenStatus::MissingLoadedModules: out.status = "missing_loaded_modules"; break;
        case OpenStatus::ProfileRejected: out.status = "profile_rejected"; break;
        case OpenStatus::NonceUnavailable: out.status = "nonce_unavailable"; break;
        case OpenStatus::HostUnavailable: out.status = "host_unavailable"; break;
        }
        if (result.host) out.host = std::make_unique<NativeHost>(std::move(result.host));
        return out;
    }
};
Server server; // trivially destructible: NO target references or teardown calls
static_assert(std::is_trivially_destructible<Server>::value, "No loader-lock teardown");
void serve(Operation operation, const void* ownEntry) noexcept {
    try {
        HMODULE ownModule = nullptr;
        // Caller must own the DLL for the whole synchronous Lua/native call.
        // No self-PIN or self-FreeLibrary that could unload executing code.
        if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
            reinterpret_cast<LPCWSTR>(ownEntry), &ownModule) || !ownModule) return;
        auto files = WindowsFiles::forModule(ownModule); if (!files) return;
        NativeFactory factory;
        server.invoke(operation, *files, factory, GetTickCount64(), GetCurrentThreadId());
    } catch (...) { /* Zero-Lua-ABI boundary cannot propagate C++ exceptions. */ }
}
}
WindowsFiles::~WindowsFiles() { if (directoryHandle_ != INVALID_HANDLE_VALUE) CloseHandle(directoryHandle_); }
std::unique_ptr<WindowsFiles> WindowsFiles::forModule(HMODULE module) {
    if (!module) return {};
    std::array<wchar_t, 32768> path{};
    const auto length = GetModuleFileNameW(module, path.data(), static_cast<DWORD>(path.size()));
    if (!length || length >= path.size()) return {};
    std::wstring directory(path.data(), length); const auto slash = directory.find_last_of(L"\\/");
    if (slash == directory.npos) return {};
    directory.resize(slash + 1); return forDirectory(std::move(directory));
}
std::unique_ptr<WindowsFiles> WindowsFiles::forDirectory(std::wstring directory) {
    if (directory.empty() || directory.size() > 32000 || directory.find(L'\0') != directory.npos) return {};
    HANDLE handle = CreateFileW(directory.c_str(), FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE,
        nullptr, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    if (handle == INVALID_HANDLE_VALUE) return {};
    Handle owned{handle};
    BY_HANDLE_FILE_INFORMATION information{};
    std::array<wchar_t, 32768> finalName{};
    const auto length = GetFinalPathNameByHandleW(handle, finalName.data(), static_cast<DWORD>(finalName.size()), FILE_NAME_NORMALIZED);
    if (!GetFileInformationByHandle(handle, &information) || !(information.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) ||
        (information.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) || !length || length >= finalName.size()) {
        return {};
    }
    directory.assign(finalName.data(), length); if (directory.back() != L'\\') directory += L'\\';
    auto result = std::unique_ptr<WindowsFiles>(new WindowsFiles(handle, std::move(directory)));
    owned.value = INVALID_HANDLE_VALUE; return result;
}
std::wstring WindowsFiles::unique(const wchar_t* suffix) const {
    const auto serial = fileSerial.fetch_add(1, std::memory_order_relaxed) + 1;
    return directory_ + L"native-camera-diagnostic-" + std::to_wstring(GetCurrentProcessId()) + L"-" +
        std::to_wstring(GetCurrentThreadId()) + L"-" + std::to_wstring(serial) + suffix;
}
bool WindowsFiles::consume(std::string& text) {
    text.clear();
    // Lock and consume this exact handle, not a later path lookup. No directory
    // rename and no deletion by a racy request filename after closing it.
    HANDLE file = CreateFileW((directory_ + controlName).c_str(), GENERIC_READ | DELETE, 0, nullptr, OPEN_EXISTING,
        FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_DELETE_ON_CLOSE, nullptr);
    if (file == INVALID_HANDLE_VALUE) return false;
    std::size_t size = 0; bool good = regularSingleFile(file, 384, size) && size > 0;
    std::array<char, 385> buffer{}; DWORD count = 0;
    if (good) good = ReadFile(file, buffer.data(), static_cast<DWORD>(buffer.size()), &count, nullptr) && count == size;
    const bool closed = CloseHandle(file) != FALSE;
    if (!good || !closed || std::memchr(buffer.data(), 0, count)) return false;
    text.assign(buffer.data(), count); return true;
}
bool WindowsFiles::replace(std::string_view text) {
    if (text.size() > Server::maximumStatusBytes) return false;
    const auto temporary = unique(L".tmp");
    const auto destination = directory_ + statusName;
    HANDLE file = CreateFileW(temporary.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW,
        FILE_ATTRIBUTE_NORMAL | FILE_FLAG_WRITE_THROUGH, nullptr);
    if (file == INVALID_HANDLE_VALUE) return false;
    DWORD count = 0; bool good = WriteFile(file, text.data(), static_cast<DWORD>(text.size()), &count, nullptr) && count == text.size();
    if (good) good = FlushFileBuffers(file) != FALSE;
    if (!CloseHandle(file)) good = false;
    if (good) good = MoveFileExW(temporary.c_str(), destination.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH) != FALSE;
    if (!good) DeleteFileW(temporary.c_str()); return good;
}
bool WindowsFiles::clearStatus() { return replace({}); }
bool WindowsFiles::publish(std::string_view text) { return replace(text); }
} // namespace zonefpv::camera_diagnostic::glue
extern "C" __declspec(dllexport) int zonefpv_camera_diagnostic_open(void*) noexcept {
    zonefpv::camera_diagnostic::glue::serve(zonefpv::camera_diagnostic::glue::Operation::Open, reinterpret_cast<const void*>(&zonefpv_camera_diagnostic_open)); return 0;
}
extern "C" __declspec(dllexport) int zonefpv_camera_diagnostic_query(void*) noexcept {
    zonefpv::camera_diagnostic::glue::serve(zonefpv::camera_diagnostic::glue::Operation::Query, reinterpret_cast<const void*>(&zonefpv_camera_diagnostic_query)); return 0;
}
extern "C" __declspec(dllexport) int zonefpv_camera_diagnostic_close(void*) noexcept {
    zonefpv::camera_diagnostic::glue::serve(zonefpv::camera_diagnostic::glue::Operation::Close, reinterpret_cast<const void*>(&zonefpv_camera_diagnostic_close)); return 0;
}
extern "C" __declspec(dllexport) int zonefpv_thermal_string_probe(void* incoming) noexcept {
    return zonefpv::camera_diagnostic::glue::pureStringProbe(incoming);
}
#endif
