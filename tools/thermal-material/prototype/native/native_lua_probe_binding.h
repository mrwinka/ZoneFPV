#pragma once
// Narrow pure-probe binding gate. No UE/Pool/object operations or module loads.
// Source must synchronously retain an already-loaded runtime and finish its
// preflight scopes before returning the POD Binding. Nothing here proves a
// Lua state by dereferencing it: its genuine origin is the Lua C-call ABI.
#include "native_lua_string_boundary.h"
#include <limits>

namespace zonefpv::lua_probe {
namespace lb = lua_string_boundary;
inline constexpr std::uintptr_t runtime_image_size = 0xfca000;
inline bool address(std::uintptr_t p) noexcept { return p >= 0x10000 && p < 0x800000000000ull; }
struct ProfileMemory {
    void* user;
    bool (*read)(void*, std::uintptr_t, void*, std::size_t);
    bool (*executable_image)(void*, std::uintptr_t, std::uintptr_t, std::size_t);
};
inline bool exact_entry_profiles(ProfileMemory memory, std::uintptr_t runtime) {
    if (!address(runtime) || runtime > 0x800000000000ull - runtime_image_size ||
        !memory.read || !memory.executable_image) return false;
    for (const auto& p : lb::profiles) {
        std::array<std::uint8_t, 32> bytes{};
        if (p.rva > runtime_image_size - bytes.size() ||
            !memory.executable_image(memory.user, runtime, runtime + p.rva, bytes.size()) ||
            !memory.read(memory.user, runtime + p.rva, bytes.data(), bytes.size()) || bytes != p.prefix) return false;
    }
    return true;
}
struct Binding {
    std::uintptr_t runtime;
    std::uintptr_t game;
    std::uintptr_t retained_runtime;
    lb::Api api;
    bool ready() const noexcept {
        return address(runtime) && address(game) && retained_runtime == runtime && api.complete();
    }
};
static_assert(std::is_trivial<Binding>::value && std::is_trivially_destructible<Binding>::value);
struct Source {
    void* user;
    std::uint64_t (*thread)(void*);
    bool (*acquire)(void*, Binding&);
    void (*release)(void*, Binding&) noexcept;
    bool complete() const noexcept { return thread && acquire && release; }
};
enum class Status : std::uint8_t {
    Returned, Busy, Quarantined, InvalidSource, InvalidState, InvalidThread,
    StateChanged, ThreadChanged, ProfileRejected, ModuleChanged, CppException
};
struct Trace { Status status; lb::Trace boundary; };
static_assert(std::is_trivially_copyable<Trace>::value);
using Echo = int(*)(const lb::Api&, lb::State*, lb::Trace*) noexcept;

// Template injection is a compile-time standalone fixture seam. Production uses
// Gate<> exclusively, with the reviewed echo; no Lua/file-supplied function.
template<Echo invoke_echo = &lb::echo> class Gate final {
public:
    Gate() = default;
    Gate(const Gate&) = delete;
    Gate& operator=(const Gate&) = delete;
    int invoke(Source source, lb::State* incoming, Trace* trace = nullptr) noexcept {
        Trace result{Status::Busy, {lb::Status::Busy, 0, 0, 0}};
        // ALL reentry/concurrent calls stop before thread/acquire/Lua callbacks.
        if (busy_.test_and_set(std::memory_order_acquire)) {
            if (trace) *trace = result;
            return 0;
        }
        Binding binding{}; int count = 0;
        try {
            do {
                if (quarantined_) { result.status = Status::Quarantined; break; }
                if (!source.complete()) { result.status = Status::InvalidSource; break; }
                if (!incoming || !address(reinterpret_cast<std::uintptr_t>(incoming))) {
                    result.status = Status::InvalidState; break;
                }
                const auto thread = source.thread(source.user);
                if (!thread) { result.status = Status::InvalidThread; break; }
                if (state_ && state_ != incoming) { result.status = Status::StateChanged; break; }
                if (thread_ && thread_ != thread) { result.status = Status::ThreadChanged; break; }
                if (!source.acquire(source.user, binding) || !binding.ready()) {
                    result.status = Status::ProfileRejected; break;
                }
                if ((runtime_ && runtime_ != binding.runtime) || (game_ && game_ != binding.game)) {
                    result.status = Status::ModuleChanged; break;
                }
                // Only the first successfully profiled genuine C call binds.
                if (!state_) { state_ = incoming; thread_ = thread; runtime_ = binding.runtime; game_ = binding.game; }
                // Only POD/module-retention data is live here. No UObject,
                // host/reference/UE mutation scope exists beneath own pcall.
                count = invoke_echo(binding.api, incoming, &result.boundary);
                result.status = Status::Returned;
                if (result.boundary.status == lb::Status::CppException) {
                    // C-built Lua VM validity after C++ unwinding is unknown.
                    quarantined_ = true; result.status = Status::CppException; count = 0;
                }
            } while (false);
        } catch (...) {
            quarantined_ = true; result.status = Status::CppException; count = 0;
        }
        // No Lua API after echo, including on errors. This synchronous module
        // release is above its own pcall/setjmp and cannot be skipped by a
        // handled Lua longjmp. It never self-pins or unloads executing code.
        if (binding.retained_runtime && source.release) source.release(source.user, binding);
        busy_.clear(std::memory_order_release);
        if (trace) *trace = result;
        return count;
    }
private:
    std::atomic_flag busy_ = ATOMIC_FLAG_INIT;
    lb::State* state_ = nullptr; // no registry reference / retention authority
    std::uint64_t thread_ = 0;
    std::uintptr_t runtime_ = 0, game_ = 0;
    bool quarantined_ = false;
};
static_assert(std::is_trivially_destructible<Gate<>>::value, "No loader-lock teardown or retained module state");
} // namespace zonefpv::lua_probe
