// Standalone injected-API contracts only. Never loads UE4SS or invokes Lua/UE.
#include "native_lua_string_boundary.h"
#include <atomic>
#include <chrono>
#include <csetjmp>
#include <cstdio>
#include <cstdlib>
#include <thread>

namespace b = zonefpv::lua_string_boundary;
#ifndef ZFPV_LUA_FIXTURE_OUTPUT_CAP
#define ZFPV_LUA_FIXTURE_OUTPUT_CAP 512
#endif
namespace {
struct Slot { int tag; const char* text; std::size_t length; b::CFunction function; void* pointer; };
struct Fake {
    Slot slots[32]; int base; int top; int calls; int conversions; int pushes; int reserves;
    bool no_stack; bool oom; bool cpp_throw; bool reenter; bool replay; bool wrong_token;
    bool wrong_result_type; bool wrong_result_bytes; bool wrong_result_length; bool skip_callback;
    bool extra_callback_arg; bool null_result; bool extra_result;
    int nested_count; b::Trace nested_trace; int nested_api_delta; int replay_count;
    b::CFunction saved_shim; void* saved_token; std::jmp_buf* jump;
    std::atomic<bool>* entered; std::atomic<bool>* release;
    char output[ZFPV_LUA_FIXTURE_OUTPUT_CAP + 1];
};
static_assert(std::is_trivial<Fake>::value && std::is_trivially_destructible<Fake>::value);
Fake& f(b::State* state) { return *reinterpret_cast<Fake*>(state); }
b::State* l(Fake& fake) { return reinterpret_cast<b::State*>(&fake); }
Slot* slot(Fake& fake, int index) {
    const int actual = index > 0 ? fake.base + index - 1 : fake.top + index;
    return actual >= fake.base && actual < fake.top ? &fake.slots[actual] : nullptr;
}
int gettop(b::State* state) { Fake& x = f(state); ++x.calls; return x.top - x.base; }
int type(b::State* state, int index) { Fake& x = f(state); ++x.calls; Slot* s = slot(x, index); return s ? s->tag : -1; }
const char* tolstring(b::State* state, int index, std::size_t* length) {
    Fake& x = f(state); ++x.calls; ++x.conversions; Slot* s = slot(x, index);
    if (length) *length = s ? s->length : 0;
    return s && s->tag == b::string_tag ? s->text : nullptr;
}
int checkstack(b::State* state, int extra) {
    Fake& x = f(state); ++x.calls; x.reserves = extra;
    return !x.no_stack && extra >= 3 && x.top + extra <= 32;
}
void pushcclosure(b::State* state, b::CFunction function, int upvalues) {
    Fake& x = f(state); ++x.calls;
    if (upvalues != 0 || x.reserves < 3 || x.top >= 32) std::abort();
    x.saved_shim = function; x.slots[x.top++] = Slot{6, nullptr, 0, function, nullptr};
}
void pushlightuserdata(b::State* state, void* pointer) {
    Fake& x = f(state); ++x.calls;
    if (x.reserves < 3 || x.top >= 32) std::abort();
    x.saved_token = pointer;
    x.slots[x.top++] = Slot{b::light_userdata_tag, nullptr, 0, nullptr,
                           x.wrong_token ? reinterpret_cast<void*>(std::uintptr_t{0x1234}) : pointer};
}
void* touserdata(b::State* state, int index) {
    Fake& x = f(state); ++x.calls; Slot* s = slot(x, index);
    return s && s->tag == b::light_userdata_tag ? s->pointer : nullptr;
}
extern const b::Api api;
const char* pushlstring(b::State* state, const char* bytes, std::size_t length) {
    Fake& x = f(state); ++x.calls; ++x.pushes;
    if (!x.jump || length > ZFPV_LUA_FIXTURE_OUTPUT_CAP || x.top >= 32) std::abort();
    if (x.reenter) {
        const int before = x.calls;
        x.nested_count = b::echo(api, state, &x.nested_trace);
        x.nested_api_delta = x.calls - before;
    }
    if (x.replay) x.replay_count = x.saved_shim(state);
    if (x.entered && x.release) {
        x.entered->store(true, std::memory_order_release);
        while (!x.release->load(std::memory_order_acquire)) std::this_thread::yield();
    }
    if (x.cpp_throw) { x.cpp_throw = false; throw 7; }
    // Model Lua ERRMEM's actual nonlocal control flow inside our own pcall.
    // No C++ destructor-bearing object exists between this point and setjmp.
    if (x.oom) std::longjmp(*x.jump, 1);
    std::memcpy(x.output, bytes, length);
    if (x.wrong_result_bytes && length) x.output[0] ^= 1;
    x.slots[x.top++] = Slot{x.wrong_result_type ? 3 : b::string_tag,
                           x.null_result ? nullptr : x.output,
                           x.wrong_result_length ? length + 1 : length, nullptr, nullptr};
    return x.output;
}
// MSVC emits C4611 for using setjmp in a C++ function. This one deliberate
// control-flow fixture has only trivial locals (including Slot and Fake), and
// neither the output shim nor fake push owns an object requiring destruction.
// Keep the suppression local; the production source has no setjmp of its own.
#if defined(_MSC_VER)
#pragma warning(push)
#pragma warning(disable:4611)
#endif
int pcallk(b::State* state, int nargs, int nresults, int errfunc, std::intptr_t context, b::KFunction continuation) {
    Fake& x = f(state); ++x.calls;
    if (nargs != 1 || nresults != 1 || errfunc != 0 || context != 0 || continuation || x.top != 3) std::abort();
    const int old_base = x.base;
    const int function_index = x.top - nargs - 1;
    const b::CFunction callback = x.slots[function_index].function;
    std::jmp_buf* const old_jump = x.jump;
    std::jmp_buf jump;
    x.jump = &jump; x.base = function_index + 1;
    if (x.extra_callback_arg) x.slots[x.top++] = Slot{};
    if (setjmp(jump) != 0) {
        x.base = old_base; x.jump = old_jump; x.top = function_index + 1;
        x.slots[function_index] = Slot{b::string_tag, "fake ERRMEM", 11, nullptr, nullptr};
        return 4;
    }
    try {
        const int count = x.skip_callback ? 0 : callback(state);
        const Slot returned = count == 1 ? x.slots[x.top - 1] : Slot{};
        x.slots[function_index] = returned;
        x.top = function_index + 1 + (x.extra_result ? 1 : 0);
    } catch (...) {
        x.base = old_base; x.jump = old_jump; x.top = function_index + 1;
        throw;
    }
    x.base = old_base; x.jump = old_jump;
    return 0;
}
#if defined(_MSC_VER)
#pragma warning(pop)
#endif
const b::Api api{gettop, type, tolstring, pushlstring, pcallk, checkstack, pushcclosure, pushlightuserdata, touserdata};
Fake fresh(const char* text = "probe", std::size_t length = 5) {
    Fake x{}; x.top = 1; x.slots[0] = Slot{b::string_tag, text, length, nullptr, nullptr}; return x;
}
void require(bool condition, const char* message) {
    if (!condition) { std::printf("FAIL: %s\n", message); std::abort(); }
}
void pass(const char* name) { std::printf("PASS: %s\n", name); }
void healthy() {
    Fake x = fresh(); b::Trace trace{};
    require(b::echo(api, l(x), &trace) == 1 && trace.status == b::Status::Ok && trace.callback_calls == 1,
            "next call must recover after rejection/error");
}
void simple() {
    Fake x = fresh(); b::Trace trace{};
    require(b::echo(api, l(x), &trace) == 1 && trace.status == b::Status::Ok && trace.bytes == 5 &&
            x.reserves == 3 && x.pushes == 1 && x.top == 2 && std::memcmp(x.slots[1].text, "probe", 5) == 0,
            "exact bounded echo");
    pass("strict echo with three reserved slots and one protected callback");
}
void limits() {
    char bytes[b::max_bytes + 1]; std::memset(bytes, 'x', sizeof(bytes)); b::Trace trace{};
    Fake empty = fresh("", 0);
    require(b::echo(api, l(empty), &trace) == 1 && trace.bytes == 0, "empty string allowed");
    Fake maximum = fresh(bytes, b::max_bytes);
    require(b::echo(api, l(maximum), &trace) == 1 && trace.bytes == b::max_bytes &&
            std::memcmp(maximum.output, bytes, b::max_bytes) == 0, "exact 512 byte cap");
    Fake large = fresh(bytes, b::max_bytes + 1);
    require(b::echo(api, l(large), &trace) == 0 && trace.status == b::Status::TooLong && large.pushes == 0 &&
            large.reserves == 0, "reject oversized before output/setup");
    pass("empty, exact 512, and 513 byte bounds");
}
void input_guards() {
    b::Trace trace{}; Fake number = fresh(); number.slots[0].tag = 3;
    require(b::echo(api, l(number), &trace) == 0 && trace.status == b::Status::WrongType &&
            number.conversions == 0, "number never coerced");
    Fake null_text = fresh(nullptr);
    require(b::echo(api, l(null_text), &trace) == 0 && trace.status == b::Status::NullString, "null text");
    const char embedded[5]{'a', 'b', '\0', 'c', 'd'}; Fake nul = fresh(embedded, sizeof(embedded));
    require(b::echo(api, l(nul), &trace) == 0 && trace.status == b::Status::EmbeddedNul && nul.pushes == 0,
            "explicit length sees embedded NUL instead of strlen truncation");
    Fake zero = fresh(); zero.top = 0;
    require(b::echo(api, l(zero), &trace) == 0 && trace.status == b::Status::InvalidArity, "zero arguments");
    Fake two = fresh(); two.top = 2;
    require(b::echo(api, l(two), &trace) == 0 && trace.status == b::Status::InvalidArity, "two arguments");
    pass("arity, strict type, null, and embedded NUL guards");
}
void binding_guards() {
    b::Trace trace{}; Fake x = fresh(); b::Api missing = api; missing.pcallk = nullptr;
    require(b::echo(missing, l(x), &trace) == 0 && trace.status == b::Status::InvalidBinding && x.calls == 0,
            "incomplete API before any call");
    require(b::echo(api, nullptr, &trace) == 0 && trace.status == b::Status::InvalidBinding, "null state");
    healthy(); pass("null state and incomplete injected binding fail closed");
}
void stack_guard() {
    b::Trace trace{}; Fake x = fresh(); x.no_stack = true;
    require(b::echo(api, l(x), &trace) == 0 && trace.status == b::Status::NoStack && x.pushes == 0 &&
            x.saved_shim == nullptr && x.top == 1, "no setup after failed stack reserve");
    healthy(); pass("stack failure leaves no closure or output allocation");
}
void protected_failure() {
    b::Trace trace{}; Fake x = fresh(); x.oom = true;
    require(b::echo(api, l(x), &trace) == 0 && trace.status == b::Status::ProtectedFailure &&
            trace.lua_status == 4 && trace.callback_calls == 1 && x.jump == nullptr && x.base == 0,
            "fake actual-style Lua longjmp is protected");
    const int before = x.calls;
    require(x.saved_shim(l(x)) == 0 && x.calls == before, "TLS cleanup after protected longjmp");
    healthy(); pass("setjmp/longjmp ERRMEM model returns zero and clears context/gate");
}
void output_guards() {
    b::Trace trace{};
    for (int mode = 0; mode < 6; ++mode) {
        Fake x = fresh();
        x.wrong_result_type = mode == 0; x.wrong_result_bytes = mode == 1;
        x.wrong_result_length = mode == 2; x.skip_callback = mode == 3;
        x.null_result = mode == 4; x.extra_result = mode == 5;
        require(b::echo(api, l(x), &trace) == 0 && trace.status == b::Status::OutputShape,
                "reject bad output type/bytes/length/missing callback/null/stack shape");
    }
    healthy(); pass("six malformed protected output shapes fail closed");
}
void shim_guards() {
    b::Trace trace{}; Fake wrong = fresh(); wrong.wrong_token = true;
    require(b::echo(api, l(wrong), &trace) == 0 && trace.status == b::Status::OutputShape &&
            wrong.pushes == 0 && trace.callback_calls == 0, "foreign lightuserdata not dereferenced");
    Fake extra = fresh(); extra.extra_callback_arg = true;
    require(b::echo(api, l(extra), &trace) == 0 && trace.status == b::Status::OutputShape && extra.pushes == 0,
            "shim enforces one argument");
    Fake good = fresh(); require(b::echo(api, l(good), &trace) == 1, "good call for captured shim");
    const int before = good.calls;
    require(good.saved_shim(l(good)) == 0 && good.calls == before, "stale shim no TLS, no Lua access");
    Fake other = fresh(); require(good.saved_shim(l(other)) == 0 && other.calls == 0, "stale different state");
    pass("foreign token, callback arity, and stale shim rejected without adoption");
}
void same_thread_reentry() {
    b::Trace trace{}; Fake x = fresh(); x.reenter = true;
    require(b::echo(api, l(x), &trace) == 1 && trace.status == b::Status::Ok && x.nested_count == 0 &&
            x.nested_trace.status == b::Status::Busy && x.nested_api_delta == 0 && x.pushes == 1 &&
            std::memcmp(x.output, "probe", 5) == 0, "outer reentry rejected before touching Lua");
    healthy(); pass("same-thread GC callback outer entry is nonblocking Busy with zero Lua calls");
}
void replay_guard() {
    b::Trace trace{}; Fake x = fresh(); x.replay = true;
    require(b::echo(api, l(x), &trace) == 0 && trace.status == b::Status::ReplayRejected &&
            x.replay_count == 0 && x.pushes == 1 && trace.callback_calls == 1, "active shim is single-use");
    healthy(); pass("direct active shim replay cannot recurse or emit a second output");
}
void cpp_failure() {
    b::Trace trace{}; Fake x = fresh(); x.cpp_throw = true;
    require(b::echo(api, l(x), &trace) == 0 && trace.status == b::Status::CppException && x.jump == nullptr,
            "genuine injected C++ exception cleanup");
    const int before = x.calls; require(x.saved_shim(l(x)) == 0 && x.calls == before, "C++ cleanup TLS");
    healthy(); pass("separate genuine C++ exception cleanup, not a Lua OOM claim");
}
void concurrency_guard() {
    std::atomic<bool> entered{false}; std::atomic<bool> release{false};
    Fake first = fresh(); first.entered = &entered; first.release = &release;
    b::Trace first_trace{}; int first_count = 0;
    std::thread worker([&] { first_count = b::echo(api, l(first), &first_trace); });
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(3);
    while (!entered.load(std::memory_order_acquire)) {
        require(std::chrono::steady_clock::now() < deadline, "worker reached protected output");
        std::this_thread::yield();
    }
    Fake second = fresh("other", 5); b::Trace second_trace{};
    const int second_count = b::echo(api, l(second), &second_trace);
    release.store(true, std::memory_order_release); worker.join();
    require(first_count == 1 && first_trace.status == b::Status::Ok && second_count == 0 &&
            second_trace.status == b::Status::Busy && second.calls == 0 &&
            std::memcmp(first.output, "probe", 5) == 0, "concurrent outer entry rejected before Lua");
    healthy(); pass("concurrent distinct-state entry is nonblocking Busy with zero Lua calls");
}
} // namespace
int main() {
    simple(); limits(); input_guards(); binding_guards(); stack_guard(); protected_failure();
    output_guards(); shim_guards(); same_thread_reentry(); replay_guard(); cpp_failure(); concurrency_guard();
    std::puts("12 standalone Lua string boundary groups PASS; source seam only, no real module or Lua execution.");
    return 0;
}
