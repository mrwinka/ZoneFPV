#pragma once
// Native component operations. Lua addresses are candidates only; tokens and
// ancestry are acquired here from the actual game-thread context. No Lua API.
#include "../tools/thermal-material/prototype/native/native_camera_reflection_provider.h"
#include <memory>

namespace zonefpv::thermal_components {
namespace cr=camera_reflection;
namespace cp=camera_prototype;
using Address=cr::Address;
enum class Status { Unbound, Pending, Ready, BadBinding, Context, Reentry,
    Budget, Read, NativeCall, Identity, Schema, Owner, World, Path, Capacity,
    Token, SourceChanged, UnsupportedSource, Ticket, WriteUncertain, Quarantined };
enum class Field { RenderCustomDepth, StencilValue, StencilWriteMask };
struct Context {
    const std::atomic<std::uint64_t>* epoch=nullptr;
    std::uint64_t expectedEpoch=0,expectedThread=0,generation=0;
    cp::Identity world{};
    // Actual native selected-view PlayerController identity, supplied by the
    // Service after its fresh view proof. Lua candidates cannot assert this.
    cp::Identity selectedPlayerController{};
};
struct Token { std::uint64_t value=0; };
struct RootToken { std::uint64_t value=0; };
struct Capture { Status status=Status::Unbound;Token token{};RootToken root{};
    cp::Identity component{},actor{},rootComponent{},world{}; };
struct Read { Status status=Status::Unbound;std::int32_t value=0;cp::Identity material{}; };
struct FieldsRead {Status status=Status::Unbound;std::array<std::int32_t,3> values{};};
// Process-owned scalar journal only. These hooks never acquire UObject or
// selected-view authority; Service supplies them from its private lease ledger.
struct FieldsJournal {
    void* user=nullptr;
    bool (*plan)(void*,const std::array<std::int32_t,3>&,std::array<std::int32_t,3>&,std::uint8_t&)=nullptr;
    bool (*intent)(void*,Field,std::int32_t,std::int32_t)=nullptr;
    void (*finish)(void*,Field,Status)=nullptr;
    // Optional explicit render refresh. Service must already own original0 /
    // intended1 depth plus the exact tier; the existing lease covers either
    // possible0/1 partial outcome and is never cleared by these callbacks.
    bool (*refreshIntent)(void*)=nullptr;
    void (*refreshFinish)(void*,Status)=nullptr;
};
struct FieldsWork {std::size_t reads=0,scopeChecks=0;bool bounded=false;};
// Private native observation, never decoded from the wire. An extinct acquired
// identity is proved from its old weak slot without touching either UObject.
struct ExtinctionProof {
    Status status=Status::Unbound;bool extinct=false;Token token{};RootToken root{};
    std::uint64_t generation=0;cp::Identity component{},world{},selectedPlayerController{};
    Address countCell=0,chunksCell=0,chunkCell=0,itemCell=0;
    std::int32_t count=0;Address chunks=0,chunk=0;std::array<unsigned char,24> item{};
};
// An acquisition is decoded/resolved by the native Bridge's private ledger,
// never used directly from a JSON/Lua assertion. The callback must verify the
// exact original cell/index/ticket and desired original OR this root's tier MID.
struct Acquisition { std::uint32_t index=0;std::uint64_t ticket=0; };
struct Ports {
    void* user=nullptr;
    // Actual native selected-view renewal/closing proof. Must perform bounded
    // native reads only; Service acquires the full view proof before this unit.
    // The final writer callback cannot invoke a UObject getter or dispatch.
    bool (*current)(void*,const Context&)=nullptr;
    bool (*verifyAcquisition)(void*,const Context&,RootToken,std::uint32_t,
        const cp::Identity&,const cp::Identity&,const Acquisition&)=nullptr;
};
struct BindingResult;
class Bindings {
    struct Data;
    std::shared_ptr<const Data> data_{};
    friend BindingResult bindModules(cr::Memory,Address,Address,cr::Resolver,void*) noexcept;
    friend class Provider;
#ifdef ZFPV_COMPONENT_TEST
    friend struct FixtureAccess;
#endif
public: bool ready()const noexcept {return static_cast<bool>(data_);}
};
struct BindingResult {Status status=Status::Unbound;Bindings bindings{};};
BindingResult bindModules(cr::Memory,Address game,Address runtime,cr::Resolver,void*) noexcept;
class Provider {
    struct Impl;std::unique_ptr<Impl> impl_;
#ifdef ZFPV_COMPONENT_TEST
    friend struct FixtureAccess;
#endif
public:
    Provider(Bindings,Ports);
    ~Provider();Provider(const Provider&)=delete;Provider& operator=(const Provider&)=delete;
    // One bounded cold unit per actual Host phase. No component mutation.
    Status prepareStep(const Context&,cr::Memory) noexcept;
    // Owner-thread scalar diagnostic; no native read or getter.
    std::size_t preparationStage()const noexcept;
    // Pure diagnostic for Service's failure-provenance latch; never a permit.
    bool reentryObserved()const noexcept;
    // Fully qualify the physical NPC graph before requesting any missing weak
    // serial through the pinned native primitive. A partial preparation owns
    // no token or render fields; every published identity remains positive.
    Capture capture(const Context&,cr::Memory,Address componentCandidate,Address actorCandidate,
        bool readOnlyShallow=false,bool* created=nullptr,bool prepareShallowSerial=false,bool siblingOnly=false) noexcept;
    // Optional batch lane bounds the spine to four nodes. With explicit
    // prepareShallowSerial it may prepare at most one physically qualified
    // zero weak identity, using the ordinary complete before/after proof.
    // More missing identities fall back before any serial side effect.
    // Common final sweep is raw after its shared metadata entry; no getter may
    // invalidate an earlier candidate after this full graph verification.
    Status verifyCaptures(const Context&,cr::Memory,const Token*,std::size_t) noexcept;
    template<std::size_t N>Status verifyCaptures(const Context& c,cr::Memory m,const std::array<Token,N>& tokens,std::size_t count)noexcept{
        return count<=N?verifyCaptures(c,m,tokens.data(),count):Status::Schema;}
    // Pure bound only. The extra sibling's entire final graph is reserved;
    // actual acquisition must still prove its physical same-actor join.
    FieldsWork verifyCapturesWork(const Token*,std::size_t,bool additionalSibling=false)const noexcept;
    FieldsWork positiveSiblingWork()const noexcept;
    Status current(const Context&,cr::Memory,Token,bool restoring=false) noexcept;
    Read field(const Context&,cr::Memory,Token,Field,bool restoring=false) noexcept;
    // One bounded unit: all three reflected scalar fields under one complete
    // component/path proof, closed again before publishing the tuple.
    FieldsRead fields(const Context&,cr::Memory,Token,bool restoring=false) noexcept;
    // One native transaction: shared metadata/baseline, exact CAS intent for
    // each entered typed setter, fresh full renewal after EVERY engine call,
    // and a complete final tuple. Local2048read/128call caps remain unchanged.
    // Explicit unchanged refresh uses the fully pinned engine dirty helper;
    // it never temporarily disables the owned depth field.
    FieldsRead transactFields(const Context&,cr::Memory,Token,bool restoring,const FieldsJournal&,bool refresh=false) noexcept;
    // Scalar fallback for an explicitly owned unchanged tuple. The exact
    // tuple is proved again around one non-toggling render dirty callback.
    FieldsRead refreshRenderState(const Context&,cr::Memory,Token,const std::array<std::int32_t,3>& expected) noexcept;
    // Pure native scheduling bound for the immutable acquired graph/schema.
    // It grants no writer proof; every admitted operation still replays them.
    FieldsWork fieldsWork(Token,bool restoring)const noexcept;
    // One shared read-only closing sweep after the batch's LAST engine
    // setter. Every earlier item's exact graph and full scalar tuple is read
    // again before any common batch release/retirement acknowledgment.
    FieldsWork verifyFieldsWork(const std::array<Token,3>&,std::size_t,bool restoring)const noexcept;
    Status verifyFields(const Context&,cr::Memory,const std::array<Token,3>&,
        const std::array<std::array<std::int32_t,3>,3>&,std::size_t,bool restoring)noexcept;
    ExtinctionProof extinction(const Context&,cr::Memory,Token) noexcept;
    // Pure bounded byte closure. Safe under a fresh inspection budget after the
    // writer Host context has ended; no Provider state, getter or old UObject.
    static bool extinctionCurrentRaw(cr::Memory,const ExtinctionProof&) noexcept;
    Read numMaterials(const Context&,cr::Memory,Token,bool restoring=false) noexcept;
    Read material(const Context&,cr::Memory,Token,std::uint32_t slot,bool restoring=false) noexcept;
    Read customDepthMode(const Context&,cr::Memory) noexcept;
    Read replaceField(const Context&,cr::Memory,Token,Field,std::int32_t expected,
        std::int32_t wanted,bool restoring=false) noexcept;
    Read replaceMaterial(const Context&,cr::Memory,Token,std::uint32_t slot,
        const cp::Identity& expected,const cp::Identity& wanted,
        const Acquisition&,bool restoring=false) noexcept;
    bool enumValue(std::uint8_t)const noexcept;
    bool defaultWriteMask(std::uint8_t&)const noexcept;
    void retireGeneration(std::uint64_t) noexcept;
    // Service-only logical retirement after its closed field/slot ledger.
    // No UObject access; shared root storage waits for every child record.
    bool retireToken(Token,std::uint64_t) noexcept;
};
} // namespace zonefpv::thermal_components
