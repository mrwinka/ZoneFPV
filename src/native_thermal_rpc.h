#pragma once
// Bounded string transport for native thermal operations. The handler finishes
// every native/RAII scope before protected Lua output can allocate or run GC.
#include "../tools/thermal-material/prototype/native/native_lua_string_boundary.h"
#include <string_view>

namespace zonefpv::thermal_rpc {
namespace lua = lua_string_boundary;
constexpr std::size_t inputLimit = 512, outputLimit = 4096;
struct Output { char bytes[outputLimit]; std::size_t size; };
static_assert(std::is_trivial<Output>::value);
struct Handler {
    void* user = nullptr;
    bool (*execute)(void*, std::string_view, Output&) = nullptr;
    // Scalar ledger acknowledgement only: no UObject, Lua, or new native scope.
    void (*delivered)(void*, bool) noexcept = nullptr;
};
enum class Status { Busy, InvalidBinding, InvalidInput, NoHandler, HandlerFailure,
    InvalidOutput, NoStack, ProtectedFailure, Replay, OutputShape, Exception, Ok };
struct Trace { Status status = Status::Busy; std::size_t inputBytes=0, outputBytes=0;
    unsigned handlerCalls=0, callbackCalls=0; int luaStatus=0; };
namespace detail {
struct Context {
    lua::Api api;
    lua::State* state;
    Output output;
    unsigned callbacks;
    bool replay;
};
static_assert(std::is_trivial<Context>::value && std::is_trivially_destructible<Context>::value);
inline thread_local Context* active = nullptr;
inline int output(lua::State* state) {
    Context* const c = active;
    if (!c || c->state != state) return 0;
    if (c->callbacks) { c->replay = true; return 0; }
    if (c->api.gettop(state) != 1 || c->api.type(state, 1) != lua::light_userdata_tag ||
        c->api.touserdata(state, 1) != c) return 0;
    c->callbacks = 1;
    c->api.pushlstring(state, c->output.bytes, c->output.size);
    return 1;
}
}

inline int exchange(const lua::Api& inputApi, lua::State* state, Handler handler,
                    Trace* report = nullptr) noexcept {
    Trace trace{};
    // Shared with the proven echo boundary: cross-export GC reentry is denied
    // before touching either Lua stack, not just reentry to this operation.
    if (lua::detail::outer_busy.test_and_set(std::memory_order_acquire)) {
        if (report) *report = trace;
        return 0;
    }
    detail::Context context{};
    char input[inputLimit]{};
    int count = 0;
    try {
        do {
            if (!state || !inputApi.complete()) { trace.status=Status::InvalidBinding; break; }
            if (!handler.execute) { trace.status=Status::NoHandler; break; }
            if (inputApi.gettop(state) != 1 || inputApi.type(state, 1) != lua::string_tag) {
                trace.status=Status::InvalidInput; break;
            }
            std::size_t size=0;
            const char* text=inputApi.tolstring(state,1,&size);
            if (!text || !size || size>inputLimit || std::memchr(text,0,size)) {
                trace.status=Status::InvalidInput; break;
            }
            std::memcpy(input,text,size); trace.inputBytes=size;
            // No Lua API occurs within execute. Its stack and RAII have ended
            // when it returns. A failed/uncertain output never retries execute.
            trace.handlerCalls=1;
            if (!handler.execute(handler.user,{input,size},context.output)) {
                trace.status=Status::HandlerFailure; break;
            }
            if (!context.output.size || context.output.size>outputLimit ||
                std::memchr(context.output.bytes,0,context.output.size)) {
                trace.status=Status::InvalidOutput; break;
            }
            trace.outputBytes=context.output.size;
            if (!inputApi.checkstack(state,3)) { trace.status=Status::NoStack; break; }
            context.api=inputApi; context.state=state;
            detail::active=&context;
            inputApi.pushcclosure(state,&detail::output,0);
            inputApi.pushlightuserdata(state,&context);
            trace.luaStatus=inputApi.pcallk(state,1,1,0,0,nullptr);
            if (trace.luaStatus) { trace.status=Status::ProtectedFailure; break; }
            if (context.replay) { trace.status=Status::Replay; break; }
            if (context.callbacks!=1 || inputApi.gettop(state)!=2 || inputApi.type(state,-1)!=lua::string_tag) {
                trace.status=Status::OutputShape; break;
            }
            std::size_t finalSize=0;
            const char* result=inputApi.tolstring(state,-1,&finalSize);
            if (!result || finalSize!=context.output.size ||
                std::memcmp(result,context.output.bytes,finalSize)) {
                trace.status=Status::OutputShape; break;
            }
            trace.status=Status::Ok; count=1;
        } while (false);
    } catch (...) { trace.status=Status::Exception; }
    trace.callbackCalls=context.callbacks;
    detail::active=nullptr;
    if (trace.handlerCalls && handler.delivered) handler.delivered(handler.user,count==1);
    lua::detail::outer_busy.clear(std::memory_order_release);
    if (report) *report=trace;
    return count;
}
}
