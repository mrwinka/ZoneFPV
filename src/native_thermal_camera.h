#pragma once
// Native camera row owner. No Lua ABI, interface-address fabrication, direct
// array writes or generic TScriptInterface marshalling exists in this unit.
#include "native_thermal_host.h"
#include <memory>

namespace zonefpv::thermal_runtime {class Service;}
namespace zonefpv::thermal_camera {
namespace cr=camera_reflection;namespace cp=camera_prototype;
using Address=cr::Address;
enum class Status {Unavailable,Pending,Ready,Context,Reentry,Binding,Read,Getter,
    Budget,Identity,Schema,Changed,Ticket,Capacity,ForeignRow,Mode,Intent,
    Verified,DispatchUncertain,Postcheck,Quarantined};
enum class Action {Stage,Activate,Quench,Remove,Audit};
struct Context {cr::Context objects{};cp::Identity controller{},manager{};
    std::uint64_t generation=0;};
// Service creates this from its private *verified* PP cell ledger. Decoding a
// Lua address/ticket never creates a Material capability.
class Material {
    cp::Identity identity_{};std::uint64_t ticket_=0,generation_=0;
    Material(cp::Identity i,std::uint64_t t,std::uint64_t g):identity_(i),ticket_(t),generation_(g){}
    friend class thermal_runtime::Service;friend class Provider;
#ifdef ZFPV_THERMAL_CAMERA_TEST
public:static Material fixture(cp::Identity i,std::uint64_t t,std::uint64_t g){return {i,t,g};}
#endif
};
struct Ports {void* user=nullptr;
    // Fresh native selected-view proof and genuine Host phase, never a Lua flag.
    bool (*current)(void*,const Context&)=nullptr;
    // Must verify actual cell2177 AND exact acquisition ticket/descriptor.
    bool (*verifyPP)(void*,const Context&,const cp::Identity&,std::uint64_t)=nullptr;
    // Configure/read back owned ThermalMode only. Zero before Stage/Quench/
    // Remove; supported finite mode before Activate. No foreign material work.
    bool (*mode)(void*,const Context&,const cp::Identity&,std::uint64_t,unsigned)=nullptr;
};
struct Result {Status status=Status::Unavailable;std::size_t reads=0,getters=0;
    bool dispatched=false,rowOwned=false,cleanupDebt=false;};
struct BindingResult;
class Bindings {
    struct Data;std::shared_ptr<const Data> data_{};friend class Provider;
    friend BindingResult bindModules(cr::Memory,Address,Address,cr::Resolver,void*) noexcept;
#ifdef ZFPV_THERMAL_CAMERA_TEST
    friend struct FixtureAccess;
#endif
public:bool ready()const noexcept{return static_cast<bool>(data_);}
};
struct BindingResult {Status status=Status::Unavailable;Bindings bindings{};};
BindingResult bindModules(cr::Memory,Address game,Address runtime,cr::Resolver,void*) noexcept;
class Provider {
    struct Impl;std::unique_ptr<Impl> impl_;
#ifdef ZFPV_THERMAL_CAMERA_TEST
    friend struct FixtureAccess;
#endif
public:
    Provider(Bindings,Ports);~Provider();Provider(const Provider&)=delete;Provider&operator=(const Provider&)=delete;
    // Finite cold stages; caller reserves its native Host Provider unit first.
    // No camera/material mutation during preparation.
    Result prepareStep(const Context&,cr::Memory) noexcept;
    // Owner-thread scalar diagnostic; no native read or getter.
    std::size_t preparationStage()const noexcept;
    // Reserve at least TWO Provider units for the local <=4096 reads/128
    // getters, PLUS the same-Call current/verifyPP/mode callback work. The
    // shared Host port/deadline remains authoritative for the combined cost.
    // One operation, one owned material/generation, <=64 rows. Intent is stored
    // before dispatch. Unknown dispatch is terminal for assignment; cleanup can
    // only Quench/Remove the same exact owned row, at most two attempts.
    Result operate(const Context&,cr::Memory,const Material&,Action,unsigned mode=0) noexcept;
    // Pure native scalar cancellation. No saved UObject is queried here.
    void abandon(std::uint64_t generation) noexcept;
};
} // namespace zonefpv::thermal_camera
