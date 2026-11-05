// Standalone injected binding/state/thread tests. No real DLL or Lua execution.
#include "native_lua_probe_binding.h"
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <thread>

namespace p = zonefpv::lua_probe;
namespace b = zonefpv::lua_string_boundary;
namespace {
void need(bool value, const char* why) { if (!value) { std::printf("FAIL: %s\n", why); std::abort(); } }
void pass(const char* name) { std::printf("PASS: %s\n", name); }
struct Host;
struct FakeState { Host* host; };
int fake_echo(const b::Api&, b::State*, b::Trace*) noexcept;
using Gate = p::Gate<&fake_echo>;
struct Host {
    Gate* gate = nullptr; FakeState* incoming = nullptr;
    std::uint64_t thread = 17;
    std::uintptr_t runtime = 0x180000000, game = 0x140000000;
    int thread_calls = 0, acquire_calls = 0, release_calls = 0, echo_calls = 0, lua_calls = 0;
    int nested_count = -1; p::Trace nested{};
    bool accepted = true, incomplete_api = false, wrong_retention = false, retain_on_failure = false;
    bool throw_acquire = false, cpp_result = false, reenter_acquire = false, reenter_echo = false;
    bool reenter_release = false, retained = false, inside_echo = false;
    std::atomic<bool>* entered = nullptr; std::atomic<bool>* release = nullptr;
};
b::State* state(FakeState& value) { return reinterpret_cast<b::State*>(&value); }
Host& owner(b::State* value) { return *reinterpret_cast<FakeState*>(value)->host; }
int gettop(b::State* value) { ++owner(value).lua_calls; return 1; }
int type(b::State*, int) { std::abort(); }
const char* tolstring(b::State*, int, std::size_t*) { std::abort(); }
const char* pushlstring(b::State*, const char*, std::size_t) { std::abort(); }
int pcallk(b::State*, int, int, int, std::intptr_t, b::KFunction) { std::abort(); }
int checkstack(b::State*, int) { std::abort(); }
void pushcclosure(b::State*, b::CFunction, int) { std::abort(); }
void pushlightuserdata(b::State*, void*) { std::abort(); }
void* touserdata(b::State*, int) { std::abort(); }
const b::Api api{gettop, type, tolstring, pushlstring, pcallk, checkstack, pushcclosure, pushlightuserdata, touserdata};
p::Source source(Host&);
std::uint64_t thread_id(void* user) { Host& h = *static_cast<Host*>(user); ++h.thread_calls; return h.thread; }
bool acquire(void* user, p::Binding& out) {
    Host& h = *static_cast<Host*>(user); ++h.acquire_calls;
    if (h.reenter_acquire) h.nested_count = h.gate->invoke(source(h), state(*h.incoming), &h.nested);
    if (h.accepted || h.retain_on_failure || h.throw_acquire) {
        out = {h.runtime, h.game, h.wrong_retention ? h.runtime + 8 : h.runtime, api}; h.retained = true;
        if (h.incomplete_api) out.api.pcallk = nullptr;
    }
    if (h.throw_acquire) throw 7;
    return h.accepted;
}
void release_binding(void* user, p::Binding& out) noexcept {
    Host& h = *static_cast<Host*>(user); ++h.release_calls;
    need(h.retained && !h.inside_echo && out.retained_runtime != 0, "release after echo/exception, not inside echo");
    if (h.reenter_release) h.nested_count = h.gate->invoke(source(h), state(*h.incoming), &h.nested);
    h.retained = false; out = {};
}
p::Source source(Host& h) { return {&h, thread_id, acquire, release_binding}; }
int fake_echo(const b::Api& bound, b::State* incoming, b::Trace* trace) noexcept {
    Host& h = owner(incoming); ++h.echo_calls; h.inside_echo = true;
    need(h.retained && bound.complete(), "valid synchronous module retained throughout echo");
    bound.gettop(incoming); // exactly one modeled Lua touch for gate assertions
    if (h.reenter_echo) h.nested_count = h.gate->invoke(source(h), incoming, &h.nested);
    if (h.entered && h.release) {
        h.entered->store(true, std::memory_order_release);
        while (!h.release->load(std::memory_order_acquire)) std::this_thread::yield();
    }
    *trace = {h.cpp_result ? b::Status::CppException : b::Status::Ok, 0, 5, 1};
    h.inside_echo = false;
    return h.cpp_result ? 0 : 1;
}
struct ProfileFixture {
    std::array<std::array<std::uint8_t, 32>, 9> bytes{};
    std::uintptr_t runtime = 0x180000000;
    int reads = 0, regions = 0, fail_read = -1, bad_region = -1;
    ProfileFixture() { for (std::size_t i = 0; i < bytes.size(); ++i) bytes[i] = b::profiles[i].prefix; }
};
int profile_index(ProfileFixture& f, std::uintptr_t at) {
    for (std::size_t i = 0; i < f.bytes.size(); ++i) if (at == f.runtime + b::profiles[i].rva) return static_cast<int>(i);
    return -1;
}
bool read_profile(void* user, std::uintptr_t at, void* out, std::size_t size) {
    ProfileFixture& f = *static_cast<ProfileFixture*>(user); ++f.reads; const int i = profile_index(f, at);
    if (i < 0 || i == f.fail_read || size != 32) return false;
    std::memcpy(out, f.bytes[static_cast<std::size_t>(i)].data(), size); return true;
}
bool region_profile(void* user, std::uintptr_t base, std::uintptr_t at, std::size_t size) {
    ProfileFixture& f = *static_cast<ProfileFixture*>(user); ++f.regions; const int i = profile_index(f, at);
    return base == f.runtime && i >= 0 && i != f.bad_region && size == 32;
}
p::ProfileMemory memory(ProfileFixture& f) { return {&f, read_profile, region_profile}; }
void profiles() {
    ProfileFixture exact;
    need(p::exact_entry_profiles(memory(exact), exact.runtime) && exact.reads == 9 && exact.regions == 9, "all nine exact windows");
    for (std::size_t i = 0; i < exact.bytes.size(); ++i) {
        ProfileFixture wrong; wrong.bytes[i][0] ^= 1;
        need(!p::exact_entry_profiles(memory(wrong), wrong.runtime) && wrong.reads == static_cast<int>(i + 1), "each single profile mismatch rejects");
    }
    ProfileFixture nonexec; nonexec.bad_region = 4;
    need(!p::exact_entry_profiles(memory(nonexec), nonexec.runtime) && nonexec.reads == 4, "region fails before reading bad entry");
    ProfileFixture unreadable; unreadable.fail_read = 7;
    need(!p::exact_entry_profiles(memory(unreadable), unreadable.runtime) && unreadable.reads == 8, "bounded read failure");
    ProfileFixture invalid;
    need(!p::exact_entry_profiles(memory(invalid), 0) && invalid.reads == 0 && invalid.regions == 0, "null base no access");
    need(!p::exact_entry_profiles(memory(invalid), 0x7fffffff0000ull) && invalid.reads == 0, "image range overflow no access");
    pass("nine exact profile windows, each mismatch, executable-image/read/range failures");
}
void binding_lifecycle() {
    Gate gate; Host h; FakeState s{&h}; h.gate = &gate; h.incoming = &s; p::Trace t{};
    need(gate.invoke(source(h), state(s), &t) == 1 && t.status == p::Status::Returned && h.acquire_calls == 1 &&
         h.release_calls == 1 && !h.retained && h.echo_calls == 1 && h.lua_calls == 1, "retained successful echo");
    need(gate.invoke(source(h), state(s), &t) == 1 && h.acquire_calls == 2 && h.release_calls == 2, "renew every call");
    pass("first profiled state/thread binding and synchronous per-call retain/release");
}
void changed_identity() {
    Gate gate; Host h; FakeState first{&h}, changed{&h}; p::Trace t{};
    need(gate.invoke(source(h), state(first), &t) == 1, "initial binding");
    need(gate.invoke(source(h), state(changed), &t) == 0 && t.status == p::Status::StateChanged &&
         h.acquire_calls == 1 && h.lua_calls == 1, "changed state no acquire/Lua");
    h.thread = 18;
    need(gate.invoke(source(h), state(first), &t) == 0 && t.status == p::Status::ThreadChanged &&
         h.acquire_calls == 1 && h.lua_calls == 1, "changed thread no acquire/Lua");
    h.thread = 17; h.runtime += 0x1000000;
    need(gate.invoke(source(h), state(first), &t) == 0 && t.status == p::Status::ModuleChanged &&
         h.acquire_calls == 2 && h.release_calls == 2 && h.lua_calls == 1, "changed module releases without Lua");
    pass("state, OS thread, and runtime changes reject before Lua");
}
void invalid_binding() {
    Gate gate; Host h; FakeState s{&h}; p::Trace t{};
    need(gate.invoke(source(h), nullptr, &t) == 0 && t.status == p::Status::InvalidState && h.thread_calls == 0,
         "null state fails before callbacks");
    p::Source bad = source(h); bad.release = nullptr;
    need(gate.invoke(bad, state(s), &t) == 0 && t.status == p::Status::InvalidSource && h.acquire_calls == 0, "missing release no acquire");
    h.thread = 0;
    need(gate.invoke(source(h), state(s), &t) == 0 && t.status == p::Status::InvalidThread && h.acquire_calls == 0, "zero thread");
    h.thread = 17; h.incomplete_api = true;
    need(gate.invoke(source(h), state(s), &t) == 0 && t.status == p::Status::ProfileRejected &&
         h.release_calls == 1 && h.lua_calls == 0, "missing one API releases/fails before Lua");
    h.incomplete_api = false; h.wrong_retention = true;
    need(gate.invoke(source(h), state(s), &t) == 0 && t.status == p::Status::ProfileRejected &&
         h.release_calls == 2 && h.lua_calls == 0, "mismatched retention");
    h.wrong_retention = false; h.accepted = false; h.retain_on_failure = true;
    need(gate.invoke(source(h), state(s), &t) == 0 && t.status == p::Status::ProfileRejected &&
         h.release_calls == 3 && h.lua_calls == 0, "failed preflight partial retention release");
    h.accepted = true; FakeState replacement{&h};
    need(gate.invoke(source(h), state(replacement), &t) == 1, "failed preflight never captured rejected first state");
    pass("source/state/thread/API/retention guards and no adoption after failed preflight");
}
void reentry() {
    for (int mode = 0; mode < 3; ++mode) {
        Gate gate; Host h; FakeState s{&h}; h.gate = &gate; h.incoming = &s;
        h.reenter_acquire = mode == 0; h.reenter_echo = mode == 1; h.reenter_release = mode == 2; p::Trace t{};
        need(gate.invoke(source(h), state(s), &t) == 1 && h.nested_count == 0 && h.nested.status == p::Status::Busy &&
             h.thread_calls == 1 && h.acquire_calls == 1 && h.release_calls == 1 && h.lua_calls == 1,
             "acquire/echo/release reentry never reaches host or Lua");
    }
    pass("all same-thread outer reentry rejected during acquire, echo, and release");
}
void quarantine() {
    for (int mode = 0; mode < 2; ++mode) {
        Gate gate; Host h; FakeState s{&h}; h.cpp_result = mode == 0; h.throw_acquire = mode == 1; p::Trace t{};
        need(gate.invoke(source(h), state(s), &t) == 0 && t.status == p::Status::CppException && h.release_calls == 1 &&
             !h.retained, "boundary or acquire C++ error releases/quarantines");
        const int old_thread = h.thread_calls, old_acquire = h.acquire_calls, old_lua = h.lua_calls;
        h.cpp_result = false; h.throw_acquire = false;
        need(gate.invoke(source(h), state(s), &t) == 0 && t.status == p::Status::Quarantined &&
             h.thread_calls == old_thread && h.acquire_calls == old_acquire && h.lua_calls == old_lua,
             "terminal quarantine no host or Lua even after error clears");
    }
    pass("terminal quarantine for both output CppException and thrown preflight exception");
}
void concurrent() {
    Gate gate; Host h; FakeState s{&h}; p::Trace first{}, second{}; int count = 0;
    std::atomic<bool> entered{false}, release{false}; h.entered = &entered; h.release = &release;
    std::thread worker([&] { count = gate.invoke(source(h), state(s), &first); });
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(3);
    while (!entered.load(std::memory_order_acquire)) {
        need(std::chrono::steady_clock::now() < deadline, "worker inside echo"); std::this_thread::yield();
    }
    // Host counters are not touched by the rejected caller (and read only after
    // join), so this fixture does not create a counter data race.
    const int rejected = gate.invoke(source(h), state(s), &second);
    release.store(true, std::memory_order_release); worker.join();
    need(count == 1 && rejected == 0 && second.status == p::Status::Busy && h.thread_calls == 1 &&
         h.acquire_calls == 1 && h.release_calls == 1 && h.lua_calls == 1, "concurrent caller no host/Lua");
    pass("concurrent entry rejected before thread, binding, or Lua callbacks");
}
} // namespace
int main() {
    profiles(); binding_lifecycle(); changed_identity(); invalid_binding(); reentry(); quarantine(); concurrent();
    std::puts("7 injected Lua probe binding groups PASS; no target module or Lua execution."); return 0;
}
