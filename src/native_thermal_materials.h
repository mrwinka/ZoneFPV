#pragma once
// Native typed material operations. No exports, Lua objects or caller-provided
// readiness flags. Service must finish its Host Call before allocating output.
#include "native_thermal_host.h"
#include "../tools/thermal-material/prototype/native/native_material_pool_port.h"

namespace zonefpv::thermal_runtime {class Service;}
namespace zonefpv::thermal_materials {
#ifdef ZFPV_THERMAL_MATERIALS_TEST
struct Fixture;
#endif
namespace cr=camera_reflection;namespace cp=camera_prototype;
namespace hn=holder_native;namespace mp=material_pool_port;
using Address=cr::Address;
enum class Function {Create,SetVector,GetVector,SetScalar,GetScalar,Count};
enum class Tier {Skin,Clothing,Gear,Metal};
enum class Parameter {EncodedTemperature,ThermalMode,StencilID,VolumeStrength,WorldFloor,WorldCeiling};
enum class Status {Unavailable,Ready,WrongContext,Binding,Schema,Changed,Budget,ReadFault,
    GetterFault,Reentry,Capacity,CreateUncertain,HoldUncertain,Held,ConfigureUncertain,Configured};
struct Counts {std::size_t calls=0,reads=0;};
struct Color {float r=0,g=0,b=0,a=0;};
static_assert(sizeof(Color)==16);
inline constexpr Color tierColor(Tier t) noexcept {
    return {t==Tier::Skin?.9f:t==Tier::Clothing?.65f:t==Tier::Gear?.4f:.2f,.0625f,.9375f,1.f};
}
// Exact parent/world identities and epoch are minted by the native root
// service from its current selected-view/root capture, never decoded from RPC.
struct AssetQualification {
    cp::Identity materialClass{},parentPackage{},enginePackage{};
    Address parentOuterCell=0,parentPackageOuterCell=0,classOuterCell=0,engineOuterCell=0;
};
class RootToken {
    hn::Context context_{};cp::Identity world_{},parent_{};AssetQualification qualification_{};bool compositor_=false;
    RootToken(hn::Context c,cp::Identity w,cp::Identity p,const AssetQualification&q,bool pp):context_(c),world_(w),parent_(p),qualification_(q),compositor_(pp){}
    friend class thermal_runtime::Service;friend class Factory;
#ifdef ZFPV_THERMAL_MATERIALS_TEST
public:static RootToken fixture(hn::Context c,cp::Identity w,cp::Identity p,const AssetQualification&q,bool pp=false){return {c,w,p,q,pp};}
#endif
};
class Bindings {
    cr::Bindings base_{};std::array<Address,21> extra_{};bool ready_=false;
    friend class Factory;
public:
    static Bindings bind(cr::Bindings,cr::Memory,cr::Resolver,void*) noexcept;
    bool ready()const noexcept{return ready_;}
#ifdef ZFPV_THERMAL_MATERIALS_TEST
    static Bindings fixture(cr::Bindings b,std::array<Address,21> e){Bindings r;r.base_=b;r.extra_=e;r.ready_=true;return r;}
#endif
};
// Opaque native handle; no material address is a public result. Each cell is a
// finite intent ledger. Ambiguous create/hold consumes its cell until explicit
// root-service debt reconciliation; no automatic retry/adoption exists.
class Handle {std::uint64_t owner_=0,nonce_=0;std::size_t cell_=0;friend class Factory;};
struct Result {Status status=Status::Unavailable;Handle handle{};mp::Text<64> nativeTicket{};Counts counts{};
    std::optional<mp::Outcome> holdOutcome{};cp::Identity material{};mp::Descriptor descriptor{};
    bool creationAttempted=false,holdAttempted=false;};
class Factory {
public:
    explicit Factory(Bindings b) noexcept:bindings_(b){}
    Factory(const Factory&)=delete;Factory&operator=(const Factory&)=delete;
    // Warm only exact fixed UFunctions/types. Can run in cold bounded Calls.
    // No constructed MID is ever kept alive merely by a cached address.
    Status prepare(thermal_host::Phase&,Function) noexcept;
    // Native inspection scope only: caller owns the bounded read port and
    // epoch/thread lifetime. Metadata callbacks may run; no mutation authority.
    Status prepareCold(cr::Memory,hn::Context,Function) noexcept;
    // One reserved4-unit Phase: factory<=128calls/2048reads, Port.capture2,
    // Port.Hold1. Capture.proof comes from the same actual Port acquisition.
    Result createAndHold(thermal_host::Phase&,const RootToken&,mp::Port&,std::size_t cell) noexcept;
    // Each step verifies its exact existing cell then changes/reads ONE param.
    // Hold first; no camera attachment or component assignment occurs here.
    Result configure(thermal_host::Phase&,const RootToken&,mp::Port&,const Handle&,Tier) noexcept;
    Result configure(thermal_host::Phase&,const RootToken&,mp::Port&,const Handle&,Parameter,float) noexcept;
    Result neutralize(thermal_host::Phase&,const RootToken&,mp::Port&,const Handle&) noexcept;
    // The native Service passes the actual Port clear outcome, never an RPC
    // decoded substitute. Exact ticket/cell/token/descriptor must match.
    bool released(const Handle&,const mp::Outcome&) noexcept;
    Counts lastCounts()const noexcept{return counts_;} // owner thread only
private:
    struct Cell {Address at=0;std::array<unsigned char,8> bytes{};std::uint8_t size=0;};
    struct Prepared {bool ready=false;Function kind=Function::Create;cp::Identity function{},owner{},context{};
        std::array<Cell,160> cells{};std::size_t count=0;std::array<cp::Identity,20> objects{};std::size_t objectCount=0;
        std::array<cp::TypeIdentity,5> types{};std::size_t typeCount=0;std::uint32_t size=0;
        std::array<Address,5> owners{};std::size_t ownerCount=0;Address enumOwnerVariant=0,enumOwnerField=0;
        cp::Identity resultClass{},transientPackage{};std::size_t outerOffset=0;};
    enum class State {Empty,Intent,Debt,Held};
    struct Record {State state=State::Empty;std::uint64_t nonce=0;cp::Identity material{},parent{};mp::Descriptor descriptor{};
        mp::Token token{};mp::Text<64> ticket{};bool compositor=false,temporaryRootIntent=false,temporaryRootOwned=false;};
    Bindings bindings_;std::array<Prepared,5> prepared_{};std::array<Record,129> records_{};
    std::atomic_flag busy_=ATOMIC_FLAG_INIT;std::uint64_t nonce_=0;Counts counts_{};std::size_t callLimit_=128;
    thermal_host::Phase* phase_=nullptr;hn::Context context_{};cr::Memory memory_{};Status error_=Status::Unavailable;bool cold_=false;
    bool start(thermal_host::Phase&) noexcept;bool current() noexcept;bool fail(Status) noexcept;
    bool bytes(Address,void*,std::size_t) noexcept;template<class T>bool read(Address a,T&v)noexcept{return bytes(a,&v,sizeof(v));}
    bool remember(Prepared&,Address,void*,std::size_t) noexcept;
    bool capture(Address,cp::Identity&,bool=false) noexcept;bool same(const cp::Identity&,bool=false) noexcept;
    bool object(Prepared&,const cp::Identity&) noexcept;bool renew(Prepared&) noexcept;
    bool ref(Prepared&,cr::Role,Address,void*,std::size_t) noexcept;
    bool extraRef(Prepared&,std::size_t,Address,void*,std::size_t) noexcept;
    bool literal(const wchar_t*,std::uint64_t&) noexcept;bool find(const wchar_t*,Address&) noexcept;
    bool qualified(Prepared&,const cp::Identity&,const wchar_t*,const wchar_t*) noexcept;
    bool type(Address,cp::TypeIdentity&,Prepared* =nullptr) noexcept;
    bool catalog(std::size_t,cp::TypeIdentity&,Prepared&) noexcept;
    bool acquire(Function,Prepared&) noexcept;
    bool invoke(Prepared&,const cp::Identity&,void*) noexcept;
    bool root(const RootToken&) noexcept;
    Record* held(const RootToken&,const Handle&) noexcept;
    bool verify(mp::Port&,Record&,std::size_t) noexcept;
    bool slot(const cp::Identity&,Address&,std::uint32_t&)noexcept;
    bool warmRoot(Prepared&)noexcept;
    bool rootRoute()noexcept;
    bool temporaryRoot(Record&,const cp::Identity&,bool)noexcept;
    Result configureColor(thermal_host::Phase&,const RootToken&,mp::Port&,const Handle&,Color)noexcept;
    Result result(Status,const Record* =nullptr,std::size_t=0)const noexcept;
#ifdef ZFPV_THERMAL_MATERIALS_TEST
    friend struct Fixture;
#endif
};
} // namespace zonefpv::thermal_materials
