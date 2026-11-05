#pragma once
// Source seam only: a bounded pure echo, not a registration, module resolver,
// Pool codec, host authority, or UE operation. No production target includes it.
// The caller must prove exact module provenance/lifetime, the incoming genuine
// lua_State and its owning thread. Never manufacture a LuaMadeSimple wrapper.
// Complete all native/UE mutation scopes before calling this boundary: Lua
// allocation can run GC and callbacks. Prefixes alone do not prove a binding.
#include <array>
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <type_traits>

#if defined(_MSC_VER)
#define ZFPV_LUA_BOUNDARY_CABI __cdecl
#else
#define ZFPV_LUA_BOUNDARY_CABI
#endif

namespace zonefpv::lua_string_boundary {
struct State;
using CFunction = int (ZFPV_LUA_BOUNDARY_CABI *)(State*);
using KFunction = int (ZFPV_LUA_BOUNDARY_CABI *)(State*, int, std::intptr_t);
inline constexpr std::size_t max_bytes = 512;
inline constexpr int string_tag = 4;
inline constexpr int light_userdata_tag = 2;
inline constexpr char module_sha256[] = "9ff380fb95a8ca205171c35050900855de671db984d55d7906c371cac63e526b";
inline constexpr char evidence_sha256[] = "94493abad6c51ae3b8b2c6a110dfeb813f7f327732446fe001db8222521cc24c";
static_assert(sizeof(void*) == 8 && sizeof(std::size_t) == 8 && sizeof(std::intptr_t) == 8 && sizeof(int) == 4,
              "This source seam describes only the pinned Windows x64 Lua ABI.");

struct Api {
    int (ZFPV_LUA_BOUNDARY_CABI *gettop)(State*);
    int (ZFPV_LUA_BOUNDARY_CABI *type)(State*, int);
    const char* (ZFPV_LUA_BOUNDARY_CABI *tolstring)(State*, int, std::size_t*);
    const char* (ZFPV_LUA_BOUNDARY_CABI *pushlstring)(State*, const char*, std::size_t);
    int (ZFPV_LUA_BOUNDARY_CABI *pcallk)(State*, int, int, int, std::intptr_t, KFunction);
    int (ZFPV_LUA_BOUNDARY_CABI *checkstack)(State*, int);
    void (ZFPV_LUA_BOUNDARY_CABI *pushcclosure)(State*, CFunction, int);
    void (ZFPV_LUA_BOUNDARY_CABI *pushlightuserdata)(State*, void*);
    void* (ZFPV_LUA_BOUNDARY_CABI *touserdata)(State*, int);
    bool complete() const noexcept {
        return gettop && type && tolstring && pushlstring && pcallk && checkstack &&
               pushcclosure && pushlightuserdata && touserdata;
    }
};
static_assert(std::is_trivially_copyable<Api>::value);

struct EntryProfile { const char* name; std::uint32_t rva; std::array<std::uint8_t, 32> prefix; };
constexpr std::uint8_t nibble(char c) noexcept {
    return static_cast<std::uint8_t>(c <= '9' ? c - '0' : c - 'a' + 10);
}
template<std::size_t N> constexpr std::array<std::uint8_t, 32> prefix32(const char (&hex)[N]) noexcept {
    static_assert(N == 65); std::array<std::uint8_t, 32> out{};
    for (std::size_t i = 0; i < out.size(); ++i)
        out[i] = static_cast<std::uint8_t>((nibble(hex[2 * i]) << 4) | nibble(hex[2 * i + 1]));
    return out;
}
// Descriptive immutable profiles from lua-abi-evidence.json, not addresses or a
// resolver. gettop's 32-byte profile intentionally includes its exact padding.
inline constexpr EntryProfile profiles[] = {
    {"gettop", 0x938580, prefix32("488b4120488b5110482b10488d42f048c1f804c3cccccccccccccccccccccccc")},
    {"type", 0x939b50, prefix32("4883ec28e867deffff4c8bc80fb64008a80f7517488b49184883c1504c3bc975")},
    {"tolstring", 0x939950, prefix32("48895c240848896c24104889742418574883ec20498bf88bea488bd9e80f5400")},
    {"pushlstring", 0x938cd0, prefix32("48895c24084889742410574883ec20498bf8488bf2488bd9e893600000488bcb")},
    {"pcallk", 0x938980, prefix32("48895c240848896c2410488974241857415641574883ec404963d9458bf0448b")},
    {"checkstack", 0x937bd0, prefix32("48895c240848896c24104889742418574883ec204863fa488bd9e89171000048")},
    {"pushcclosure", 0x938b30, prefix32("48895c24084889742410574883ec204963f8488bf2488bd9e83362000085ff75")},
    {"pushlightuserdata", 0x938c90, prefix32("48895c2408574883ec20488bda488bf9e8db600000488b4710488bcf488918c6")},
    {"touserdata", 0x939af0, prefix32("4883ec28e8c7deffff0fb6480883e10f83f902743583f907740733c04883c428")}
};

enum class Status : std::uint8_t {
    Ok, Busy, InvalidBinding, InvalidArity, WrongType, NullString, TooLong,
    EmbeddedNul, NoStack, ProtectedFailure, OutputShape, ReplayRejected, CppException
};
struct Trace { Status status; int lua_status; std::size_t bytes; unsigned callback_calls; };
static_assert(std::is_trivially_copyable<Trace>::value);

namespace detail {
struct Context {
    Api api;
    State* state;
    char bytes[max_bytes];
    std::size_t length;
    unsigned callback_calls;
    bool replay_rejected;
};
static_assert(std::is_trivial<Context>::value && std::is_trivially_destructible<Context>::value);
inline std::atomic_flag outer_busy = ATOMIC_FLAG_INIT;
inline thread_local Context* active = nullptr;

// This entire callback has POD locals. Actual Lua errors longjmp to our own
// pcallk below; neither this callback nor anything below its setjmp owns RAII.
inline int ZFPV_LUA_BOUNDARY_CABI output_shim(State* state) {
    Context* const ctx = active;
    if (!ctx || ctx->state != state) return 0;
    if (ctx->callback_calls != 0) { ctx->replay_rejected = true; return 0; }
    if (ctx->api.gettop(state) != 1 || ctx->api.type(state, 1) != light_userdata_tag ||
        ctx->api.touserdata(state, 1) != ctx) return 0;
    // Mark consumed before any allocation/GC, so a leaked shim cannot recurse.
    ctx->callback_calls = 1;
    ctx->api.pushlstring(state, ctx->bytes, ctx->length);
    return 1;
}
} // namespace detail

// Returns the Lua C-function result count (0 or 1). Never lua_error/settop/
// lua_remove: a protected failure's error value is discarded by returning 0
// from the eventual C frame. Trace is caller-owned POD, not a Lua error object.
// No yielding continuation is supplied. The injected Api must remain immutable.
inline int echo(const Api& input_api, State* state, Trace* trace = nullptr) noexcept {
    Trace result{Status::Busy, 0, 0, 0};
    // Reject ALL outer reentry, even on the same thread, before any Lua call.
    if (detail::outer_busy.test_and_set(std::memory_order_acquire)) {
        if (trace) *trace = result;
        return 0;
    }
    detail::Context ctx{};
    int count = 0;
    try {
        do {
            if (!state || !input_api.complete()) { result.status = Status::InvalidBinding; break; }
            ctx.api = input_api; ctx.state = state;
            if (ctx.api.gettop(state) != 1) { result.status = Status::InvalidArity; break; }
            if (ctx.api.type(state, 1) != string_tag) { result.status = Status::WrongType; break; }
            const char* const input = ctx.api.tolstring(state, 1, &ctx.length);
            if (!input) { result.status = Status::NullString; break; }
            if (ctx.length > max_bytes) { result.status = Status::TooLong; break; }
            if (std::memchr(input, '\0', ctx.length)) { result.status = Status::EmbeddedNul; break; }
            std::memcpy(ctx.bytes, input, ctx.length); result.bytes = ctx.length;
            if (!ctx.api.checkstack(state, 3)) { result.status = Status::NoStack; break; }
            detail::active = &ctx;
            // checkstack above returns false rather than throwing Lua ERRMEM;
            // zero-upvalue C closure + lightuserdata setup allocate no objects.
            ctx.api.pushcclosure(state, &detail::output_shim, 0);
            ctx.api.pushlightuserdata(state, &ctx);
            result.lua_status = ctx.api.pcallk(state, 1, 1, 0, 0, nullptr);
            if (result.lua_status != 0) { result.status = Status::ProtectedFailure; break; }
            if (ctx.replay_rejected) { result.status = Status::ReplayRejected; break; }
            if (ctx.callback_calls != 1 || ctx.api.gettop(state) != 2 || ctx.api.type(state, -1) != string_tag) {
                result.status = Status::OutputShape; break;
            }
            std::size_t output_length = 0;
            const char* const output = ctx.api.tolstring(state, -1, &output_length);
            if (!output || output_length != ctx.length || std::memcmp(output, ctx.bytes, ctx.length) != 0) {
                result.status = Status::OutputShape; break;
            }
            result.status = Status::Ok; count = 1;
        } while (false);
    } catch (...) {
        // A host C++ exception is distinct from Lua's proved setjmp/longjmp.
        // This catch cannot and does not claim to catch a Lua error or OOM.
        result.status = Status::CppException;
    }
    result.callback_calls = ctx.callback_calls;
    detail::active = nullptr;
    detail::outer_busy.clear(std::memory_order_release);
    if (trace) *trace = result;
    return count;
}
} // namespace zonefpv::lua_string_boundary

#undef ZFPV_LUA_BOUNDARY_CABI
