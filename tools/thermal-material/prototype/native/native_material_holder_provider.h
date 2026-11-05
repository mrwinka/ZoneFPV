#pragma once
// Source-only candidate. No module load, Lua registration, hook installation,
// engine launch, arbitrary memory writer or borrowed-object root operation.
#include "ue4ss_holder_profile.h"
#include <bitset>
#include <cstdio>
#include <cstring>
#include <string>
#include <type_traits>

namespace zonefpv::holder_native {
namespace cr = camera_reflection;
namespace cp = camera_prototype;
using Address = cr::Address;
constexpr std::size_t capacity = 2177;
constexpr std::size_t prepareBatchCells = 256;
inline constexpr wchar_t holderPath[] = L"/ZoneFPVThermal/Thermal/BP_ThermalRetentionHolder.BP_ThermalRetentionHolder_C";
inline constexpr wchar_t propertyName[] = L"RetainedMaterials";
enum class Status { Unbound, Available, Pending, Ready, Closed, BadBinding, MissingContext,
    WrongContext, Reentry, ProcessHolderExists, FactoryUnavailable, ObjectUnavailable,
    IdentityChanged, WrongClass, WrongOuter, BorrowedRoot, RootUncertain,
    SerialUnavailable, WrongSchema, MemoryUnavailable, ForeignCell, BadIndex,
    BadToken, SourceChanged, SetterUncertain, ReadbackUnavailable, Busy, Quarantined, UnrootUnavailable, PreflightUnavailable };

// The RC-specific, target-proven parameter ABI, not an assumed engine struct.
// Zero-initialize even padding; the exported ctor leaves bytes34..39 untouched.
struct alignas(8) ConstructParameters {
    Address klass = 0, outer = 0;
    std::uint64_t name = 0;
    std::uint32_t flags = 0, internalFlags = 0;
    std::uint8_t copyTransients = 0, assumeTemplate = 0;
    std::array<std::uint8_t,6> padding{};
    Address objectTemplate = 0, instanceGraph = 0, externalPackage = 0;
};
static_assert(sizeof(ConstructParameters) == 64 && offsetof(ConstructParameters, copyTransients) == 32 &&
    offsetof(ConstructParameters, objectTemplate) == 40 && offsetof(ConstructParameters, externalPackage) == 56);
struct ArrayRead { Address data = 0; std::int32_t num = 0, max = 0; };
static_assert(sizeof(ArrayRead) == 16 && offsetof(ArrayRead,num) == 8 && offsetof(ArrayRead,max) == 12);

#ifdef _WIN32
template<class... A> bool voidSeh(Address address, A... args) {
    using Fn = void(__fastcall*)(A...);
    __try { reinterpret_cast<Fn>(address)(args...); return true; }
    __except(cr::getterExceptionFilter(GetExceptionCode())) { return false; }
}
#else
template<class... A> bool voidSeh(Address address, A... args) { reinterpret_cast<void(*)(A...)>(address)(args...); return true; }
#endif
template<class... A> bool callVoid(Address address, A... args) {
    if (!address) return false;
    try { return voidSeh(address,args...); } catch (...) { return false; }
}

struct BindingResult;
class Bindings {
public:
    bool ready() const { return ready_; }
    Address get(Entry entry) const { return functions_[static_cast<std::size_t>(entry)]; }
    const cr::Bindings& reflection() const { return reflection_; }
#ifdef ZFPV_HOLDER_TEST
    static Bindings fixture(cr::Bindings reflection, std::array<Address,static_cast<std::size_t>(Entry::Count)> functions,bool legacyCreateLookups=false,bool legacySetCell=false,Address nativeSetCellDispatch=0) {
        Bindings b; b.reflection_ = reflection; b.functions_ = functions; b.ready_ = reflection.ready();b.fixtureLegacyCreateLookups_=legacyCreateLookups;
        b.fixtureLegacySetCell_=legacySetCell;b.fixtureNativeSetCellDispatch_=nativeSetCellDispatch;return b;
    }
#endif
private:
    bool ready_ = false;
    cr::Bindings reflection_{};
    std::array<Address,static_cast<std::size_t>(Entry::Count)> functions_{};
#ifdef ZFPV_HOLDER_TEST
    bool fixtureLegacyCreateLookups_=false;
    bool fixtureLegacySetCell_=false;Address fixtureNativeSetCellDispatch_=0;
#endif
    friend class Provider;
    friend BindingResult bindModules(cr::Memory,Address,Address,cr::Resolver,void*);
};
enum class BindingFamily : unsigned { None,Core,Entry,ReadWindow,Factory };
enum class BindingReason : unsigned { None,ResolveException,Missing,WrongAddress,ReadFailure,WrongBytes,CoreFailure };
struct BindingObservation {
    BindingFamily family=BindingFamily::None;BindingReason reason=BindingReason::None;
    unsigned index=0,coreStatus=0;std::uint32_t mismatchMask=0;
    std::uint8_t first=0,second=0,factoryKnown=0,targetRelation=0,cacheRelation=0,flagRelation=0;
};
struct BindingResult { Status status = Status::Unbound; Bindings bindings{};BindingObservation observation{}; };
// Exact windows from UE4SS9ff380..., modern installer branch only.
inline constexpr ReadWindow factoryCallback={0x3daa30,{0x48,0x89,0x5c,0x24,0x08,0x57,0x48,0x83,0xec,0x70,0x48,0x8b,0xf9,0xe8,0x5e,0x07,0xfe,0xff,0x48,0x8d,0x54,0x24,0x20,0x48,0x8b,0xd8,0x48,0x8d,0x4c,0x24,0x30,0x0f}};
inline constexpr ReadWindow factoryInstaller={0x3cf911,{0x4c,0x8d,0x4b,0x20,0x4c,0x8d,0x05,0x14,0xb1,0x00,0x00,0x48,0x8b,0xd5,0x48,0x8b,0xc8,0xe8,0x19,0x85,0x52,0x00,0x48,0x8b,0xf8,0x48,0x8b,0x4b,0x18,0x48,0x89,0x7b}};
enum class FactoryCheck : unsigned { None,Native,Version,Target,Flag,Cache,Callback,Installer,Dispatch,Trampoline,Jumpback,Range,Overlap,Executable,Controller,ControllerLayout,Selector,Guard };
// This pinned detour copies four two-byte PUSH instructions, although its
// native FF25 patch occupies six bytes. No other stolen length is accepted.
inline constexpr std::size_t factoryStolenLength=8,factoryTrampolineSize=14;
struct FactoryProof {
    bool hooked=false;Address target=0,cached=0,dispatchSlot=0,dispatch=0,jumpSlot=0,controller=0,detour=0,original=0,function=0;
    std::int32_t guard=0;
    std::array<unsigned char,factoryStolenLength> prefix{};
    std::array<unsigned char,factoryTrampolineSize> originalBytes{};
    bool operator==(const FactoryProof& b)const{return hooked==b.hooked&&target==b.target&&cached==b.cached&&dispatchSlot==b.dispatchSlot&&dispatch==b.dispatch&&jumpSlot==b.jumpSlot&&controller==b.controller&&detour==b.detour&&original==b.original&&function==b.function&&guard==b.guard&&prefix==b.prefix&&originalBytes==b.originalBytes;}
};
// One bounded read covers the function target and its separate CRT guard.
// Intervening/reserved bytes are observed storage, never interpreted as proof.
struct FactoryTargetState {Address target=0;std::array<unsigned char,16> reserved{};std::int32_t guard=0;std::uint32_t padding=0;};
static_assert(sizeof(FactoryTargetState)==32&&offsetof(FactoryTargetState,guard)==factoryGuardRva-0xf66860);
struct FactoryControllerFields {Address detour=0,original=0,function=0;};
static_assert(sizeof(FactoryControllerFields)==24);
inline bool factoryRange(Address at,std::size_t size){return size&&at>=0x10000&&at<0x800000000000ull&&size<=0x800000000000ull-at;}
inline bool factoryRelative(Address end,std::int32_t displacement,Address& out){
    if(!factoryRange(end,1))return false;
    if(displacement<0){const auto n=static_cast<Address>(-static_cast<std::int64_t>(displacement));if(end<n)return false;out=end-n;}
    else{const auto n=static_cast<Address>(displacement);if(n>=0x800000000000ull-end)return false;out=end+n;}
    return factoryRange(out,1);
}
inline bool factoryOverlap(Address a,std::size_t an,Address b,std::size_t bn){return a<b+bn&&b<a+an;}
#ifdef ZFPV_HOLDER_TEST
inline bool(*factoryExecutableFixture)(Address,std::size_t)=nullptr;
#endif
inline bool factoryExecutable(Address at,std::size_t size){
    if(!factoryRange(at,size))return false;
#ifdef ZFPV_HOLDER_TEST
    return factoryExecutableFixture&&factoryExecutableFixture(at,size);
#elif defined(_WIN32)
    MEMORY_BASIC_INFORMATION p{};if(VirtualQuery(reinterpret_cast<const void*>(at),&p,sizeof(p))!=sizeof(p)||p.State!=MEM_COMMIT||p.Protect&(PAGE_GUARD|PAGE_NOACCESS))return false;
    const auto protection=p.Protect&255u;const auto start=reinterpret_cast<Address>(p.BaseAddress);
    return (protection==PAGE_EXECUTE||protection==PAGE_EXECUTE_READ||protection==PAGE_EXECUTE_READWRITE||protection==PAGE_EXECUTE_WRITECOPY)&&start<=at&&size<=p.RegionSize&&at-start<=p.RegionSize-size;
#else
    return false;
#endif
}
// At most15 content reads, including version and an indirect jumpback slot.
// Read is cr::rawRead during cold binding, Provider::read during live renewal.
template<class Read>bool factoryRoute(Read read,Address game,Address runtime,bool directState,FactoryProof& proof,BindingObservation& o,bool updated=false){
    const auto selectedFactory=factoryWindowFor(updated);
    proof={};o={};o.family=BindingFamily::Factory;
    const auto reject=[&](FactoryCheck check,BindingReason why){o.index=static_cast<unsigned>(check);o.reason=why;return false;};
    if(!factoryRange(game,static_cast<std::size_t>(selectedFactory.rva)+32)||!factoryRange(runtime,static_cast<std::size_t>(factorySingletonRva)+8))return reject(FactoryCheck::Range,BindingReason::WrongAddress);
    const Address entry=game+selectedFactory.rva;
    std::array<unsigned char,32> native{};
    if(!read(entry,native))return reject(FactoryCheck::Native,BindingReason::ReadFailure);
    o.first=native[0];o.second=native[1];
    for(unsigned i=0;i<32;++i)if(native[i]!=selectedFactory.bytes[i])o.mismatchMask|=std::uint32_t{1}<<i;
    const bool direct=native==selectedFactory.bytes;
    if(direct&&!directState)return true; // Preserve exact native cold binding.
    if(!direct){if(native[0]!=0xff||native[1]!=0x25)return reject(FactoryCheck::Native,BindingReason::WrongBytes);
        for(unsigned i=6;i<32;++i)if(native[i]!=selectedFactory.bytes[i])return reject(FactoryCheck::Native,BindingReason::WrongBytes);}
    std::array<std::int32_t,2> version{};if(!read(runtime+0xee8150,version))return reject(FactoryCheck::Version,BindingReason::ReadFailure);
    if(version[0]!=5||version[1]!=5)return reject(FactoryCheck::Version,BindingReason::WrongBytes);
    FactoryTargetState targetState{};Address cached=0;std::uint8_t flag=0;
    if(!read(runtime+0xf66860,targetState))return reject(FactoryCheck::Target,BindingReason::ReadFailure);
    const Address target=targetState.target;proof.guard=targetState.guard;
    o.factoryKnown|=1;o.targetRelation=static_cast<std::uint8_t>(target==entry?1:2);proof.target=target;
    if(target!=entry)return reject(FactoryCheck::Target,BindingReason::WrongAddress);
    if(proof.guard==-1||proof.guard>0)return reject(FactoryCheck::Guard,BindingReason::WrongBytes);
    if(!read(runtime+factoryFlagRva,flag))return reject(FactoryCheck::Flag,BindingReason::ReadFailure);
    o.factoryKnown|=4;o.flagRelation=static_cast<std::uint8_t>(flag==0?1:(flag==1?2:3));
    if(flag>1||(!direct&&flag!=1))return reject(FactoryCheck::Flag,BindingReason::WrongBytes);
    if(flag){if(!read(runtime+factoryCacheRva,cached))return reject(FactoryCheck::Cache,BindingReason::ReadFailure);
        o.factoryKnown|=2;o.cacheRelation=static_cast<std::uint8_t>(cached==target?1:2);proof.cached=cached;}
    if(direct){
        // Preserve the prior exact-native, no-cache live variant. Fresh NULL
        // with ready==1 is accepted only after the full hooked proof below.
        if(!flag)return true;
        return proof.guard<-1&&cached==target?true:reject(FactoryCheck::Cache,BindingReason::WrongAddress);
    }
    // Prove the native hook and controller.original before accepting any
    // wrapper-cache identity. The public RC wrapper remains the call route.
    proof.hooked=true;for(std::size_t i=0;i<proof.prefix.size();++i)proof.prefix[i]=native[i];
    std::array<unsigned char,32> bytes{};
    if(!read(runtime+factoryCallback.rva,bytes))return reject(FactoryCheck::Callback,BindingReason::ReadFailure);
    if(bytes!=factoryCallback.bytes)return reject(FactoryCheck::Callback,BindingReason::WrongBytes);
    if(!read(runtime+factoryInstaller.rva,bytes))return reject(FactoryCheck::Installer,BindingReason::ReadFailure);
    if(bytes!=factoryInstaller.bytes)return reject(FactoryCheck::Installer,BindingReason::WrongBytes);
    if(!read(runtime+factorySingletonGetter.rva,bytes))return reject(FactoryCheck::Controller,BindingReason::ReadFailure);
    if(bytes!=factorySingletonGetter.bytes)return reject(FactoryCheck::Controller,BindingReason::WrongBytes);
    if(!read(runtime+factoryOriginalCall.rva,bytes))return reject(FactoryCheck::ControllerLayout,BindingReason::ReadFailure);
    if(bytes!=factoryOriginalCall.bytes)return reject(FactoryCheck::ControllerLayout,BindingReason::WrongBytes);
    // Raw read only. Calling3bb1a0 could lazily allocate the native controller.
    if(!read(runtime+factorySingletonRva,proof.controller))return reject(FactoryCheck::Controller,BindingReason::ReadFailure);
    if(!factoryRange(proof.controller,0x110))return reject(FactoryCheck::Controller,BindingReason::WrongAddress);
    FactoryControllerFields fields{};std::uint32_t selector=0;
    if(!read(proof.controller+0x18,fields))return reject(FactoryCheck::ControllerLayout,BindingReason::ReadFailure);
    proof.detour=fields.detour;proof.original=fields.original;proof.function=fields.function;
    if(!factoryRange(fields.detour,1)||fields.function!=runtime+factoryFunctionRva)return reject(FactoryCheck::ControllerLayout,BindingReason::WrongAddress);
    if(!read(proof.controller+0x108,selector))return reject(FactoryCheck::Selector,BindingReason::ReadFailure);
    if(selector!=1)return reject(FactoryCheck::Selector,BindingReason::WrongBytes);
    const Address original=proof.original;
    std::int32_t displacement=0;std::memcpy(&displacement,native.data()+2,4);
    if(!factoryRelative(entry+6,displacement,proof.dispatchSlot)||!factoryRange(proof.dispatchSlot,8)||!factoryRange(original,factoryTrampolineSize))return reject(FactoryCheck::Range,BindingReason::WrongAddress);
    const auto protectedSpan=[&](Address at,std::size_t size){return factoryOverlap(at,size,entry,32)||factoryOverlap(at,size,runtime+factoryCallback.rva,32)||factoryOverlap(at,size,runtime+factoryInstaller.rva,32)||factoryOverlap(at,size,runtime+factorySingletonGetter.rva,32)||factoryOverlap(at,size,runtime+factoryOriginalCall.rva,32)||factoryOverlap(at,size,proof.controller,0x110);};
    if(protectedSpan(proof.dispatchSlot,8)||protectedSpan(original,factoryTrampolineSize)||factoryOverlap(original,factoryTrampolineSize,proof.dispatchSlot,8))return reject(FactoryCheck::Overlap,BindingReason::WrongAddress);
    if(!read(proof.dispatchSlot,proof.dispatch))return reject(FactoryCheck::Dispatch,BindingReason::ReadFailure);
    if(proof.dispatch!=runtime+factoryCallback.rva)return reject(FactoryCheck::Dispatch,BindingReason::WrongAddress);
    if(!factoryExecutable(entry+6,26)||!factoryExecutable(proof.dispatch,32)||!factoryExecutable(original,factoryTrampolineSize))return reject(FactoryCheck::Executable,BindingReason::WrongAddress);
    std::array<unsigned char,factoryTrampolineSize> trampoline{};if(!read(original,trampoline))return reject(FactoryCheck::Trampoline,BindingReason::ReadFailure);
    proof.originalBytes=trampoline;
    for(std::size_t i=0;i<factoryStolenLength;++i)if(trampoline[i]!=selectedFactory.bytes[i])return reject(FactoryCheck::Trampoline,BindingReason::WrongBytes);
    Address back=0;
    if(trampoline[8]==0xe9){std::memcpy(&displacement,trampoline.data()+9,4);if(!factoryRelative(original+13,displacement,back))return reject(FactoryCheck::Range,BindingReason::WrongAddress);}
    else if(trampoline[8]==0xff&&trampoline[9]==0x25){std::memcpy(&displacement,trampoline.data()+10,4);
        if(!factoryRelative(original+14,displacement,proof.jumpSlot)||!factoryRange(proof.jumpSlot,8))return reject(FactoryCheck::Range,BindingReason::WrongAddress);
        if(protectedSpan(proof.jumpSlot,8)||factoryOverlap(proof.jumpSlot,8,original,factoryTrampolineSize)||factoryOverlap(proof.jumpSlot,8,proof.dispatchSlot,8))return reject(FactoryCheck::Overlap,BindingReason::WrongAddress);
        if(!read(proof.jumpSlot,back))return reject(FactoryCheck::Jumpback,BindingReason::ReadFailure);
    }else return reject(FactoryCheck::Jumpback,BindingReason::WrongBytes);
    if(back!=entry+factoryStolenLength)return reject(FactoryCheck::Jumpback,BindingReason::WrongAddress);
    // ready==1 is already present in the PE before dynamic initialization.
    // guard0/cacheNULL lets only the proven public wrapper initialize itself;
    // an initialized CRT epoch requires an exact known callable identity.
    const bool cacheAllowed=proof.guard==0?cached==0:(cached==target||cached==proof.original||cached==runtime+factoryCallback.rva);
    if(!cacheAllowed){
        // Diagnostic classification only, never a fourth callable target.
        // Module-relative offsets contain no process/ASLR address.
        o.coreStatus=cached==0?0x10000000u:(cached<0x10000?0x20000000u:
            (cached>=0x800000000000ull?0x30000000u:
             (cached>=runtime&&cached-runtime<0xfca000?0x40000000u|static_cast<unsigned>(cached-runtime):
              (cached>=game&&cached-game<0xb963000?0x50000000u|static_cast<unsigned>(cached-game):0x60000000u))));
        return reject(FactoryCheck::Cache,BindingReason::WrongAddress);
    }
    return true;
}
inline BindingResult bindModules(cr::Memory memory, Address game, Address runtime, cr::Resolver resolver, void* user) {
    BindingResult out;
    const auto failed=[&](BindingFamily family,unsigned index,BindingReason reason){out.status=Status::BadBinding;
        out.observation.family=family;out.observation.index=index;out.observation.reason=reason;return out;};
    const auto mismatch=[&](const auto& actual,const auto& expected){out.observation.first=actual[0];out.observation.second=actual[1];
        for(unsigned i=0;i<32;++i)if(actual[i]!=expected[i])out.observation.mismatchMask|=std::uint32_t{1}<<i;};
    auto base = cr::bindModules(memory,game,runtime,resolver,user);
    if (!base.bindings.ready()) {out.observation.coreStatus=static_cast<unsigned>(base.status);return failed(BindingFamily::Core,0,BindingReason::CoreFailure);}
    for (const auto& entry : entries) {
        Address address = 0; std::array<unsigned char,32> bytes{};
        const auto index=static_cast<unsigned>(entry.role);
        try { address = resolver(user,runtime,entry.name); } catch (...) {return failed(BindingFamily::Entry,index,BindingReason::ResolveException);}
        if(!address)return failed(BindingFamily::Entry,index,BindingReason::Missing);
        if(address!=runtime+entry.rva)return failed(BindingFamily::Entry,index,BindingReason::WrongAddress);
        if(!cr::rawRead(memory,address,bytes.data(),bytes.size()))return failed(BindingFamily::Entry,index,BindingReason::ReadFailure);
        if(bytes!=entry.bytes){mismatch(bytes,entry.bytes);return failed(BindingFamily::Entry,index,BindingReason::WrongBytes);}
        out.bindings.functions_[static_cast<std::size_t>(entry.role)] = address;
    }
    unsigned windowIndex=0;
    for (const auto& window : readWindows) {
        std::array<unsigned char,32> bytes{};
        if(!cr::rawRead(memory,runtime+window.rva,bytes.data(),bytes.size()))return failed(BindingFamily::ReadWindow,windowIndex,BindingReason::ReadFailure);
        if(bytes!=window.bytes){mismatch(bytes,window.bytes);return failed(BindingFamily::ReadWindow,windowIndex,BindingReason::WrongBytes);}
        ++windowIndex;
    }
    {
        const auto selectedTransient=transientPackageWindowFor(base.bindings.updated());
        std::array<unsigned char,32> bytes{};
        if(!cr::rawRead(memory,game+selectedTransient.rva,bytes.data(),bytes.size()))return failed(BindingFamily::ReadWindow,windowIndex,BindingReason::ReadFailure);
        if(bytes!=selectedTransient.bytes){mismatch(bytes,selectedTransient.bytes);return failed(BindingFamily::ReadWindow,windowIndex,BindingReason::WrongBytes);}
    }
    FactoryProof route{};BindingObservation factoryObservation{};
    if(!factoryRoute([&](Address at,auto& value){return cr::rawRead(memory,at,value);},game,runtime,false,route,factoryObservation,base.bindings.updated())){
        out.observation=factoryObservation;out.status=Status::BadBinding;return out;}
    out.bindings.reflection_ = base.bindings; out.bindings.ready_ = true;
    out.status = Status::Available; return out;
}

// These are native-host values, not pointers/booleans accepted from Lua. The
// future bridge must own their lifetime and supply only its actual EngineTick
// game-thread phase; IsInGameThreadRaw independently rejects an uninitialized
// target game-thread cache. No caller-provided 'private/rooted/verified' flag.
struct Context {
    const std::atomic<std::uint64_t>* epoch = nullptr;
    std::uint64_t expectedEpoch = 0, expectedThread = 0;
};
struct Descriptor {
    cp::Identity identity{};
    std::string key{};
    bool operator==(const Descriptor& b) const { return identity == b.identity && key == b.key; }
    bool operator!=(const Descriptor& b) const { return !(*this == b); }
};
inline std::string canonical(const cp::Identity& id) {
    char text[128]{};
    std::snprintf(text,sizeof(text),"%016llx:%016llx:%016llx:%08x:%08x",
        static_cast<unsigned long long>(id.address),static_cast<unsigned long long>(id.klass),
        static_cast<unsigned long long>(id.name),static_cast<unsigned>(id.index),static_cast<unsigned>(id.serial));
    return text;
}
struct Proof {
    cp::Identity holder{};
    std::uint64_t generation = 0, rootLease = 0;
    std::string holderKey{};
    bool verified = false, current = false, privateHolder = false, rootOwned = false, transient = false;
    // Future bridge emits raw full Pool schema1/cap2177/exact class/property/
    // FArrayProperty/MaterialInterface constants ONLY when all five flags hold.
};
struct Material { Descriptor descriptor{}; Address object = 0; };
enum class Operation { Hold, Verify, Clear };
struct Result {
    Status status = Status::Unbound;
    Proof proof{};
    std::size_t index = 0;
    bool readback = false, matched = false, writeAttempted = false, setterOK = false;
    std::optional<Descriptor> before{}, after{};
    std::size_t calls = 0, reads = 0;
};
struct Report { Status status = Status::Unbound; Proof proof{}; std::size_t checkedCells = 0, calls = 0, reads = 0; };
enum class BootstrapResume { None, EmptyPreIntent, ConstructorReturned, RootDebt, SerialKnown,
    SchemaPending, Preparing, ReadyUnpublished };

class Provider {
public:
    Provider(Bindings bindings, cr::Memory memory) : bindings_(bindings), memory_(memory) {}
    Provider(const Provider&) = delete;
    Provider& operator=(const Provider&) = delete;
    // No destructor native callbacks: intended process-lifetime host ownership.
    // Destroying an active provider deliberately leaks at most its one root,
    // rather than touching a potentially stale UObject during DLL teardown.
    ~Provider() = default;

    // Inert observations only: an expired Host context must never be queried.
    // Service separately restricts resumption to a closed, unpublished initial
    // bootstrap Deadline and a later native frame with a fresh Host context.
    BootstrapResume bootstrapResumeState() const noexcept {
        if(bootstrapCommitted_||revoked_.load()||!bindings_.ready()||touched_.any())return BootstrapResume::None;
        if(state_==State::Empty&&!rootIntent_&&!holder_&&!processClaim_)return BootstrapResume::EmptyPreIntent;
        if(!processClaim_||!rootIntent_||!constructorReturned_||!cp::pointer(holder_))return BootstrapResume::None;
        if(state_==State::Constructed)return BootstrapResume::ConstructorReturned;
        if(!rootOwned_)return BootstrapResume::None;
        if(state_==State::RootDebt)return BootstrapResume::RootDebt;
        if(state_==State::SerialKnown&&serialReturned_&&serialValue_>0)return BootstrapResume::SerialKnown;
        if(state_==State::SchemaPending)return BootstrapResume::SchemaPending;
        if(state_==State::Preparing)return BootstrapResume::Preparing;
        if(state_==State::Ready)return BootstrapResume::ReadyUnpublished;
        return BootstrapResume::None;
    }
    bool canResumeBootstrap() const noexcept { return bootstrapResumeState()!=BootstrapResume::None; }
    std::size_t bootstrapResumeCursor() const noexcept { return checked_; }
    void commitBootstrap() noexcept { bootstrapCommitted_=true; }

    // Fixed metadata only, under the caller's current native GT/epoch and
    // bounded memory port. Static metadata keeps its existing capture(false)
    // contract; no borrowed material or serial allocator is involved. Ready
    // here is a private candidate cache, never a verified holder/root proof.
    Report preflight(Context context) {
        Phase phase(*this,context);if(!phase)return phase.failed();
        if(state_!=State::Empty){error_=Status::Busy;return report();}
        creationMetadata_={};CreationMetadata prepared{};
        std::array<Address,6> values{};
        if(!find(holderPath,values[0])||!read(bindings_.reflection().game()+transientPackageRvaFor(bindings_.reflection().updated()),values[1])||
            !find(L"/Script/Engine.MaterialInterface",values[2])||!find(L"/Script/Engine.PrimaryDataAsset",values[3])||
            !entry(Entry::BlueprintType,values[4])||!entry(Entry::PackageType,values[5])){fail(Status::ObjectUnavailable);return report();}
        for(std::size_t i=0;i<values.size();++i){
            if(!capture(values[i],prepared.ids[i],false)||!getter(cr::Role::Outer,prepared.outerCells[i],values[i])||
                prepared.outerCells[i]!=values[i]+0x20||!read(prepared.outerCells[i],prepared.outers[i])){
                fail(Status::WrongOuter);return report();
            }
        }
        Address parent=0;bool rooted=false;
        if(prepared.ids[0].klass!=values[4]||prepared.ids[1].klass!=values[5]||!getter(cr::Role::SuperStruct,prepared.superCell,values[0])||
            !read(prepared.superCell,parent)||parent!=values[3]){fail(Status::WrongClass);return report();}
        if(prepared.outers[1]){fail(Status::WrongOuter);return report();}
        // Warm the supported read-only root/offset path on known metadata;
        // neither its root bit nor any other borrowed object is changed.
        if(!entry(Entry::IsRoot,rooted,values[0])||!renewCreationMetadata(prepared))return report();
        prepared.ready=true;creationMetadata_=prepared;error_=Status::Ready;return report();
    }

    Report create(Context context,bool deferFinalization=false) {
        Phase phase(*this,context); if (!phase) return phase.failed();
        if(deferFinalization&&state_==State::Constructed&&constructorReturned_&&!bootstrapCommitted_)
            return finishConstructed(true,true);
        if (state_ != State::Empty) { error_ = Status::Busy; return report(); }
        bool legacyLookups=false;
#ifdef ZFPV_HOLDER_TEST
        legacyLookups=bindings_.fixtureLegacyCreateLookups_;
#endif
        const bool prepared=creationMetadata_.ready;
        if(!prepared&&!legacyLookups){error_=Status::PreflightUnavailable;return report();}
        void* empty = nullptr;
        if (!processOwner_.compare_exchange_strong(empty,this)) { error_ = Status::ProcessHolderExists; return report(); }
        processClaim_ = true;
        FactoryProof initialFactory{};
        if(!factory(initialFactory))return failedCreate();
        Address parent=0;
        if(prepared){
            if(!renewCreationMetadata(creationMetadata_)){if(!contextLost())creationMetadata_.ready=false;return failedCreate();}
            klass_=creationMetadata_.ids[0].address;outer_=creationMetadata_.ids[1].address;
            materialClass_=creationMetadata_.ids[2].address;parentClass_=creationMetadata_.ids[3].address;
            classId_=creationMetadata_.ids[0];outerId_=creationMetadata_.ids[1];materialClassId_=creationMetadata_.ids[2];
        }else{
            // Historical injected fixtures opt into the old lookup path;
            // production Bindings have no way to enable this branch.
            if(!find(holderPath,klass_)||!read(bindings_.reflection().game()+transientPackageRvaFor(bindings_.reflection().updated()),outer_)||!find(L"/Script/Engine.MaterialInterface",materialClass_)||
                !find(L"/Script/Engine.PrimaryDataAsset",parentClass_))return failedCreate();
            Address blueprint=0,packageType=0,packageOuter=0;cp::Identity classId{},outerId{},materialId{};
            if(!entry(Entry::BlueprintType,blueprint)||!entry(Entry::PackageType,packageType)||!capture(klass_,classId,false)||classId.klass!=blueprint||
                !reference(cr::Role::SuperStruct,klass_,parent)||parent!=parentClass_||!capture(outer_,outerId,false)||outerId.klass!=packageType||
                !reference(cr::Role::Outer,outer_,packageOuter)||packageOuter||!capture(materialClass_,materialId,false)){
                fail(Status::WrongClass);return failedCreate();
            }
            classId_=classId;outerId_=outerId;materialClassId_=materialId;
        }
        ConstructParameters parameters{}; Address initialized = 0;
        if (!entry(Entry::Parameters,initialized,&parameters,klass_,outer_) || initialized != reinterpret_cast<Address>(&parameters) ||
            parameters.klass != klass_ || parameters.outer != outer_ || parameters.name || parameters.flags ||
            parameters.internalFlags || parameters.copyTransients || parameters.assumeTemplate || parameters.objectTemplate ||
            parameters.instanceGraph || parameters.externalPackage) { fail(Status::FactoryUnavailable); return failedCreate(); }
        // Pinned allocator23e9b0d gives Name=None a fresh allocation, applies
        // Internal_RootSet before creation listeners and the class constructor.
        // Exact ABI/route proof: holder-gc-production-policy-review.json.
        parameters.flags = 0x40;
        parameters.internalFlags = 0x40000000;
        FactoryProof closingFactory{};
        if (!factory(closingFactory)) return failedCreate();
        if((initialFactory.hooked||closingFactory.hooked)&&!(initialFactory==closingFactory)){fail(Status::FactoryUnavailable);return failedCreate();}
        if(prepared&&!renewCreationMetadata(creationMetadata_)){if(!contextLost())creationMetadata_.ready=false;return failedCreate();}
        // Intent precedes dispatch: unknown/throwing construction may already
        // own its one root. Never retry, adopt an argument, or root a fallback.
        if(!passive()||++calls_>128)return failedCreate();
        rootIntent_ = true;
        state_ = State::Constructing;
        // Keep the native return acknowledgement distinct from the subsequent
        // Host/epoch closure. Unknown construction can never be dispatched again.
        const bool returned=cr::callGetter(bindings_.get(Entry::Construct),holder_,static_cast<const ConstructParameters*>(&parameters));
        if (!returned || !cp::pointer(holder_)) {
            state_ = State::Quarantine; return failedCreate();
        }
        constructorReturned_=true;state_ = State::Constructed;
        if(!passive())return report();
        return finishConstructed(deferFinalization,false);
    }

    Report reconcileRoot(Context context,bool deferSchema=false) {
        Phase phase(*this,context); if (!phase) return phase.failed();
        if(state_==State::SerialKnown&&serialReturned_&&!bootstrapCommitted_){
            if(!reconcileSerial())return report();
            return finishRoot(deferSchema);
        }
        if(state_==State::SchemaPending&&!bootstrapCommitted_)return finishSchema();
        if (state_ != State::RootDebt || !rootIntent_ || !rootOwned_ || !ownRoot(false)) { fail(Status::RootUncertain); return report(); }
        return finishRoot(deferSchema);
    }

    // Production may validate up to256 private zero cells per game-thread unit.
    // Default1 preserves the resolver-based compatibility path. Batch mode
    // accepts only actual zero storage, never decodes a nonzero object handle.
    // Each raw span stays<=512B, with epoch/thread checks around every span.
    Report prepareStep(Context context, std::size_t maxCells = 1) {
        Phase phase(*this,context); if (!phase) return phase.failed();
        if (!maxCells || maxCells > prepareBatchCells) { fail(Status::BadIndex); return report(); }
        if(state_==State::Ready&&!bootstrapCommitted_){
            // A final successful unit may have lost its enclosing Host close.
            // Reprove the full array under the fresh context before republishing.
            if(!guard(true)||!zeroCells(0,capacity)||!guard(true)||!zeroCells(0,capacity))return report();
            error_=Status::Ready;return report();
        }
        if (state_ != State::Preparing || !guard(false)) { fail(Status::Busy); return report(); }
        if (maxCells > 1) {
            const std::size_t left = capacity-checked_, count = maxCells < left ? maxCells : left;
            if (!zeroCells(checked_,count) || !guard(false) || !zeroCells(checked_,count)) return report();
            // One final fixed sweep catches a prior batch changed between
            // phases. Each read is <=512B; no UObject getter follows it.
            if (checked_+count == capacity && !zeroCells(0,capacity)) return report();
            checked_ += count;
            if (checked_ == capacity) state_ = State::Ready;
            error_ = state_ == State::Ready ? Status::Ready : Status::Pending;
            return report();
        }
        std::optional<Descriptor> value;
        if (!cell(checked_+1,value)) return report();
        if (value) { fail(Status::ForeignCell); state_ = State::Quarantine; return report(); }
        ++checked_;
        if (checked_ == capacity) state_ = State::Ready;
        error_ = state_ == State::Ready ? Status::Ready : Status::Pending;
        return report();
    }
    Report snapshot(Context context) {
        Phase phase(*this,context); if (!phase) return phase.failed();
        if (!guard(true)) return report();
        error_ = Status::Ready; return report();
    }
    std::optional<Material> captureMaterial(Context context, Address object) {
        Phase phase(*this,context); if (!phase || !guard(true)) return {};
        Descriptor descriptor;
        if (!describe(object,descriptor)) return {};
        return Material{descriptor,object};
    }
    Result transact(Context context, const Proof& token, std::size_t index, Operation operation,
                    const Descriptor& expected, const Material* value = nullptr) {
        Result out; out.index = index;
        Phase phase(*this,context);
        if (!phase) { out.status = phase.failed().status; return out; }
        const auto finish = [&]() {
            if (out.readback && !out.proof.verified && guard(true)) out.proof = proof();
            out.status = error_; out.calls = calls_; out.reads = reads_; return out;
        };
        if (!validIndex(index)) return finish();
        if (!guard(true) || !tokenMatches(token)) { fail(Status::BadToken); return finish(); }
        if (!validDescriptor(expected)) { fail(Status::SourceChanged); return finish(); }
        if (!cell(index,out.before)) return finish();
        if (operation == Operation::Hold) {
            if (out.before || !value || value->object != expected.identity.address || value->descriptor != expected) {
                fail(Status::ForeignCell); out.after = out.before; out.readback = true; return finish();
            }
            // Only acquisition reads the supplied original/material object.
            Descriptor fresh;
            if (!describe(value->object,fresh) || fresh != expected) { fail(Status::SourceChanged); return finish(); }
        } else if (operation == Operation::Clear) {
            if (value || (out.before && *out.before != expected)) {
                fail(Status::ForeignCell); out.after = out.before; out.readback = true; return finish();
            }
        } else if (operation != Operation::Verify || value || !out.before || *out.before != expected) {
            fail(Status::ForeignCell); out.after = out.before; out.readback = true; return finish();
        }
        // Conditional same-thread comparison, not a hardware atomic CAS or
        // proof against every external writer. The native host serializes
        // these operations in its actual native game-thread scope; this does
        // not claim a global GC lock or protection from arbitrary foreign hooks.
        std::optional<Descriptor> immediate;
        std::uint64_t observedBits = 0, finalBits = 0;
        const Address cellAddress = array_.data+(index-1)*8;
        // Bind the resolved comparison to the entire getter interval. Reading
        // bits after GetCell/describe would miss a callback's foreign write.
        // An FObjectPtr resolve that changes encoding conservatively rejects
        // this phase and can be retried with its now-stable representation.
        if (!guard(true) || !read(cellAddress,observedBits) || !cell(index,immediate)) return finish();
        if (immediate != out.before) { fail(Status::ForeignCell); out.after = immediate; out.readback = true; return finish(); }
        if (!guard(true)) return finish();
        // Recheck AFTER all callback-producing getters, then perform only
        // fixed native memory reads before the setter. For clear this is the
        // actual current cell object, never a lookup of the saved original.
        if (operation == Operation::Hold) {
            if (!same(expected.identity,true)) { fail(Status::SourceChanged); return finish(); }
        } else if (immediate && !same(immediate->identity,true)) return finish();
        if (!read(cellAddress,finalBits) || observedBits != finalBits) { fail(Status::ForeignCell); return finish(); }
        out.matched = true;
        if (operation == Operation::Verify || (operation == Operation::Clear && !immediate)) out.setterOK = true;
        else {
            out.writeAttempted = true;
            touched_.set(index-1); // intent recorded before a possibly throwing setter
            out.setterOK = mutationSetCell(cellAddress,
                operation == Operation::Hold ? value->object : Address{0});
        }
        // Readback runs even after write-then-throw. Preserve setterOK=false:
        // Pool must resolve the debt, never turn a thrown call into success.
        if (!guard(true) || !cell(index,out.after) || !guard(true)) { error_ = Status::ReadbackUnavailable; return finish(); }
        out.readback = true;
        if (operation == Operation::Clear && !out.after) touched_.reset(index-1);
        out.proof = proof();
        const bool expectedAfter = operation == Operation::Clear ? !out.after : out.after && *out.after == expected;
        error_ = out.setterOK && expectedAfter ? Status::Ready : Status::SetterUncertain;
        return finish();
    }

    // Separate from world abandonment. This bounded scan is diagnostic only:
    // it cannot detect a foreign write into an already-checked cell. Therefore
    // actual unroot remains UNAVAILABLE until the native host supplies an
    // enforceable exclusive closing boundary. Never infer it from a boolean,
    // cached all-null observation, Lua claim count or a 2177-phase scan.
    Report closeStep(Context context) {
        Phase phase(*this,context); if (!phase) return phase.failed();
        if (state_ != State::Ready && state_ != State::Closing) { fail(Status::Busy); return report(); }
        if (!guard(state_ == State::Ready)) return report();
        if (touched_.any()) { fail(Status::Busy); return report(); }
        state_ = State::Closing;
        std::optional<Descriptor> value;
        if (!cell(closeChecked_+1,value)) return report();
        if (value) { fail(Status::ForeignCell); state_ = State::Quarantine; return report(); }
        ++closeChecked_;
        if (closeChecked_ != capacity) { error_ = Status::Pending; return report(); }
        if (!ownRoot(true)) return report();
        state_ = State::Quarantine; error_ = Status::UnrootUnavailable;
        return report();
    }
#ifdef ZFPV_HOLDER_TEST
    // Test-only accessor; production never publishes an owned holder address.
    Address fixtureHolder() const { return holder_; }
    static void fixtureResetProcess() { processOwner_.store(nullptr); }
#endif
private:
    enum class State { Empty, Constructing, Constructed, RootDebt, SerialKnown, SchemaPending, Preparing, Ready, Closing, Closed, Quarantine };
    inline static std::atomic<void*> processOwner_{nullptr};
    inline static std::atomic<std::uint64_t> nextLease_{1};
    Bindings bindings_{}; cr::Memory memory_{}; Context context_{};
    std::atomic_flag busy_ = ATOMIC_FLAG_INIT;
    State state_ = State::Empty; Status error_ = Status::Unbound;
    bool processClaim_ = false, rootIntent_ = false, rootOwned_ = false;
    bool constructorReturned_=false,constructorObserved_=false,serialReturned_=false,bootstrapCommitted_=false;
    std::int32_t serialValue_=0;
    std::atomic<bool> revoked_{false};
    Address klass_ = 0, outer_ = 0, holder_ = 0, materialClass_ = 0, parentClass_ = 0, property_ = 0, inner_ = 0;
    cp::Identity holderId_{}, classId_{}, outerId_{}, materialClassId_{};
    struct CreationMetadata {
        bool ready=false;std::array<cp::Identity,6> ids{};
        std::array<Address,6> outerCells{},outers{};Address superCell=0;
    } creationMetadata_{};
    cp::TypeIdentity arrayType_{}, innerType_{};
    struct CellSetterRoute {bool ready=false;Address inner=0,vtable=0,target=0;cp::TypeIdentity type{};} cellSetter_{};
    ArrayRead array_{}; std::int32_t offset_ = 0;
    std::uint64_t generation_ = 0, rootLease_ = 0;
    std::size_t calls_ = 0, reads_ = 0, checked_ = 0, closeChecked_ = 0;
    std::bitset<capacity> touched_{};
    struct MetadataMark { Address at = 0; std::uint64_t value = 0; std::size_t size = 0; };
    std::array<MetadataMark,12> metadata_{};
    std::size_t metadataCount_ = 0;
    Address innerReference_ = 0;
    struct Phase {
        Provider& p; bool entered = false, ok = false;
        Phase(Provider& owner,Context context) : p(owner) {
            if (p.busy_.test_and_set(std::memory_order_acquire)) { p.revoked_.store(true); return; }
            entered = true; p.context_ = context; p.calls_ = p.reads_ = 0; p.error_ = Status::Available;
            bool gameThread = false;
            ok = p.bindings_.ready() && p.passive() && p.entry(Entry::GameThread,gameThread) && gameThread;
            if (!ok && p.error_ == Status::Available) p.error_ = Status::WrongContext;
        }
        ~Phase() { if (entered) p.busy_.clear(std::memory_order_release); }
        explicit operator bool() const { return ok; }
        Report failed() const { return entered ? p.report() : Report{Status::Reentry}; }
    };
    void fail(Status status) { if (error_ == Status::Available || error_ == Status::Ready || error_ == Status::Pending) error_ = status; }
    bool contextLost() const noexcept {
        return context_.epoch&&context_.expectedEpoch&&context_.epoch->load(std::memory_order_acquire)!=context_.expectedEpoch;
    }
    bool passive() {
        if (revoked_.load()) { error_ = Status::Reentry; return false; }
        if (!context_.epoch || !context_.expectedEpoch || !context_.expectedThread || !memory_.thread) { fail(Status::MissingContext); return false; }
        std::uint64_t thread = 0;
        try { thread = memory_.thread(memory_.user); } catch (...) { fail(Status::WrongContext); return false; }
        if (thread != context_.expectedThread || context_.epoch->load(std::memory_order_acquire) != context_.expectedEpoch) {
            fail(Status::WrongContext); return false;
        }
        return true;
    }
    template<class T> bool read(Address at,T& result) {
        if (!passive() || ++reads_ > 2048 || !cr::rawRead(memory_,at,result)) { fail(Status::MemoryUnavailable); return false; }
        return passive();
    }
    bool zeroCells(std::size_t start,std::size_t count) {
        if (!count || start >= capacity || count > capacity-start) { fail(Status::BadIndex); return false; }
        std::array<Address,64> cells{}; // preserve reflection rawRead's512B cap
        while (count) {
            const std::size_t amount = count < cells.size() ? count : cells.size();
            if (!passive() || ++reads_ > 2048 ||
                !cr::rawRead(memory_,array_.data+start*8,cells.data(),amount*8) || !passive()) {
                fail(Status::MemoryUnavailable); return false;
            }
            for (std::size_t i=0;i<amount;++i) if (cells[i]) {
                fail(Status::ForeignCell); state_ = State::Quarantine; return false;
            }
            start += amount; count -= amount;
        }
        return true;
    }
    template<class R,class... A> bool entry(Entry role,R& result,A... args) {
        if (!passive() || ++calls_ > 128 || !cr::callGetter(bindings_.get(role),result,args...)) { fail(Status::ObjectUnavailable); return false; }
        return passive();
    }
    template<class... A> bool mutation(Entry role,A... args) {
        if (!passive() || ++calls_ > 128) return false;
        const bool acknowledged = callVoid(bindings_.get(role),args...);
        return passive() && acknowledged;
    }
    bool cellSetterCurrent(const CellSetterRoute& route) {
        const bool updated=bindings_.reflection().updated();
        const auto selectedSetterRva=updated?thermal_updated::cellSetterRva:holder_native::cellSetterRva;
        const auto selectedBarrierRva=updated?thermal_updated::cellSetterBarrierRva:holder_native::cellSetterBarrierRva;
        const auto& selectedSetterBytes=updated?thermal_updated::cellSetterBytes:holder_native::cellSetterBytes;
        const auto& selectedBarrierBytes=updated?thermal_updated::cellSetterBarrierBytes:holder_native::cellSetterBarrierBytes;
        std::int32_t major=0,minor=0;Address inner=0,vtable=0,target=0;
        std::array<unsigned char,72> code{};std::array<unsigned char,5> barrier{};
        if(!route.ready||route.inner!=inner_||!(route.type==innerType_)||!passive()||
            !read(bindings_.reflection().runtime()+0xee8150,major)||major!=5||
            !read(bindings_.reflection().runtime()+0xee8154,minor)||minor!=5||
            !read(innerReference_,inner)||inner!=route.inner||!read(inner,vtable)||vtable!=route.vtable||
            !cp::pointer(vtable+cellSetterSlot)||!read(vtable+cellSetterSlot,target)||target!=route.target||
            target!=bindings_.reflection().game()+selectedSetterRva||!read(target,code)||code!=selectedSetterBytes||
            !read(bindings_.reflection().game()+selectedBarrierRva,barrier)||barrier!=selectedBarrierBytes){fail(Status::WrongSchema);return false;}
        return passive();
    }
    bool prepareCellSetter() {
        cellSetter_={};
#ifdef ZFPV_HOLDER_TEST
        if(bindings_.fixtureLegacySetCell_)return true;
#endif
        CellSetterRoute route;route.inner=inner_;route.type=innerType_;
        if(!read(inner_,route.vtable)||!cp::pointer(route.vtable)||!cp::pointer(route.vtable+cellSetterSlot)||
            !read(route.vtable+cellSetterSlot,route.target)||route.target!=bindings_.reflection().game()+(bindings_.reflection().updated()?thermal_updated::cellSetterRva:cellSetterRva)){fail(Status::WrongSchema);return false;}
        route.ready=true;if(!cellSetterCurrent(route))return false;cellSetter_=route;return true;
    }
    bool mutationSetCell(Address cell,Address object) {
#ifdef ZFPV_HOLDER_TEST
        if(bindings_.fixtureLegacySetCell_)return mutation(Entry::SetCell,inner_,cell,object);
#endif
        // Only this Provider's typed schema may mint a route. Recheck it after
        // all preceding getter callbacks, then invoke the real native body so
        // its dynamic incremental-GC barriers remain intact.
        if(!cellSetterCurrent(cellSetter_)||!passive()||++calls_>128)return false;
        Address callable=cellSetter_.target;
#ifdef ZFPV_HOLDER_TEST
        if(bindings_.fixtureNativeSetCellDispatch_)callable=bindings_.fixtureNativeSetCellDispatch_;
#endif
        const bool acknowledged=callVoid(callable,inner_,cell,object);
        const bool closed=cellSetterCurrent(cellSetter_); // also after throw
        return passive()&&acknowledged&&closed;
    }
    template<class R,class... A> bool getter(cr::Role role,R& result,A... args) {
        if (!passive() || ++calls_ > 128 || !cr::callGetter(bindings_.reflection().getter(role),result,args...)) { fail(Status::ObjectUnavailable); return false; }
        return passive();
    }
    template<class T> bool reference(cr::Role role,Address object,T& out) {
        Address at = 0; return getter(role,at,object) && read(at,out);
    }
    template<class T> bool entryReference(Entry role,Address object,T& out) {
        Address at = 0; return entry(role,at,object) && read(at,out);
    }
    template<class T> bool track(Address at,const T& value) {
        static_assert(sizeof(T) <= 8);
        if (metadataCount_ == metadata_.size()) { fail(Status::WrongSchema); return false; }
        MetadataMark mark; mark.at = at; mark.size = sizeof(T); std::memcpy(&mark.value,&value,sizeof(T));
        metadata_[metadataCount_++] = mark; return true;
    }
    template<class T> bool schemaReference(cr::Role role,Address object,T& out) {
        Address at = 0; return getter(role,at,object) && read(at,out) && track(at,out);
    }
    template<class T> bool schemaEntryReference(Entry role,Address object,T& out) {
        Address at = 0;
        if (!entry(role,at,object) || !read(at,out) || !track(at,out)) return false;
        if (role == Entry::Inner) innerReference_ = at;
        return true;
    }
    bool find(const wchar_t* path,Address& out) {
        static_assert(cr::exportProfiles[static_cast<std::size_t>(cr::Role::FindObject)].abi == cr::Abi::FindObject5,
            "Shared FindObject must retain its profiled five-argument ABI");
        return getter(cr::Role::FindObject,out,static_cast<const void*>(nullptr),static_cast<const void*>(nullptr),
            path,false,static_cast<const void*>(nullptr)) && cp::pointer(out);
    }
    bool factory(FactoryProof& proof) {
        BindingObservation observation{};
        if(!factoryRoute([&](Address at,auto& value){return read(at,value);},bindings_.reflection().game(),bindings_.reflection().runtime(),true,proof,observation,bindings_.reflection().updated())){
            fail(Status::FactoryUnavailable);return false;
        }
        return true;
    }
    bool capture(Address object,cp::Identity& id,bool dynamic) {
        id = {}; std::uint32_t flags = 0, slotFlags = 0; std::int32_t count = 0; Address chunks = 0, chunk = 0, actual = 0;
        // One fresh native header and one fresh FUObjectItem span per capture.
        // Extract only the same authoritative fields; item padding is read and
        // charged, but never compared or used as identity. read() brackets each
        // span with the existing native thread/private epoch checks.
        std::array<unsigned char,32> header{};
        if(!cp::pointer(object)||!read(object,header)){fail(Status::ObjectUnavailable);return false;}
        std::memcpy(&id.vtable,header.data(),8);std::memcpy(&flags,header.data()+8,4);
        std::memcpy(&id.index,header.data()+12,4);std::memcpy(&id.klass,header.data()+16,8);std::memcpy(&id.name,header.data()+24,8);
        if ((flags & (dynamic ? 0x18030u : 0x18000u)) || id.index < 0 ||
            !read(bindings_.reflection().objectCount(),count) || count < 1 || count > 32000000 || id.index >= count ||
            !read(bindings_.reflection().objectChunks(),chunks) || !cp::pointer(chunks) || !read(chunks+static_cast<Address>(id.index/65536)*8,chunk) || !cp::pointer(chunk)) {
            fail(Status::ObjectUnavailable); return false;
        }
        const Address slot = chunk+static_cast<Address>(id.index%65536)*24;
        std::array<unsigned char,24> item{};
        if(!read(slot,item)){fail(Status::ObjectUnavailable);return false;}
        std::memcpy(&actual,item.data(),8);std::memcpy(&slotFlags,item.data()+8,4);std::memcpy(&id.serial,item.data()+16,4);
        if (actual != object || (slotFlags & 0x10200000u)) {
            fail(Status::ObjectUnavailable); return false;
        }
        id.address = object;
        if (!cp::identity(id,dynamic)) { fail(Status::ObjectUnavailable); return false; }
        return true;
    }
    bool same(const cp::Identity& expected,bool dynamic) {
        cp::Identity actual{};
        if (!capture(expected.address,actual,dynamic) || actual != expected) { fail(Status::IdentityChanged); return false; }
        return true;
    }
    bool renewCreationMetadata(const CreationMetadata& prepared) {
        Address currentPackage=0;
        if(!read(bindings_.reflection().game()+transientPackageRvaFor(bindings_.reflection().updated()),currentPackage)||currentPackage!=prepared.ids[1].address){fail(Status::IdentityChanged);return false;}
        for(const auto& id:prepared.ids)if(!same(id,false))return false;
        Address value=0;
        if(prepared.ids[0].klass!=prepared.ids[4].address||prepared.ids[1].klass!=prepared.ids[5].address||
            !read(prepared.superCell,value)||value!=prepared.ids[3].address){fail(Status::WrongClass);return false;}
        if(prepared.outers[1]){fail(Status::WrongOuter);return false;}
        for(std::size_t i=0;i<prepared.ids.size();++i)if(prepared.outerCells[i]!=prepared.ids[i].address+0x20||
            !read(prepared.outerCells[i],value)||value!=prepared.outers[i]){fail(Status::WrongOuter);return false;}
        return passive();
    }
    bool objectTransient(Address object) {
        std::uint32_t flags = 0;
        if (!read(object+8,flags) || !(flags & 0x40u) || (flags & 0x30u)) { fail(Status::WrongClass); return false; }
        return true;
    }
    bool ownRoot(bool dynamic) {
        bool rooted = false;
        if (!rootOwned_ || !rootIntent_ || !same(holderId_,dynamic) || !objectTransient(holder_) ||
            !entry(Entry::IsRoot,rooted,holder_)) {
            if (error_ == Status::IdentityChanged || error_ == Status::ObjectUnavailable || error_ == Status::WrongClass)
                state_ = State::Quarantine;
            fail(Status::RootUncertain); return false;
        }
        if (!rooted) { state_ = State::Quarantine; fail(Status::RootUncertain); return false; }
        return true;
    }
    bool type(Address at,cp::TypeIdentity& out) {
        Address name = 0;
        out.address = at;
        return cp::pointer(at) && getter(cr::Role::TypeName,name,at) &&
            getter(cr::Role::NameWord,out.name,name) && getter(cr::Role::TypeCastFlags,out.castFlags,at) && cp::typeIdentity(out);
    }
    bool catalog(Entry role,std::uint32_t rva,cp::TypeIdentity& out) {
        Address storage = 0, field = 0;
        return entry(role,storage) && storage == bindings_.reflection().runtime()+rva &&
            getter(cr::Role::ToFieldClass,field,storage) && type(field,out);
    }
    bool fieldOwner(Address field,bool object,Address expected) {
        Address variant = 0, owner = 0; bool isObject = !object;
        if (!getter(cr::Role::FieldOwner,variant,field) || !getter(cr::Role::OwnerIsObject,isObject,variant) || isObject != object) return false;
        return object ? getter(cr::Role::OwnerToObject,owner,variant) && owner == expected :
            entry(Entry::OwnerToField,owner,variant) && owner == expected;
    }
    bool schema() {
        metadataCount_ = 0;cellSetter_={};
        Address typeAddress = 0, value = 0, propertyClass = 0;
        std::int32_t dim = 0, size = 0; cp::TypeIdentity objectType{}, objectPtrType{}, actualArray{};
        if (!entry(Entry::Property,property_,holder_,propertyName) || !cp::pointer(property_) ||
            !catalog(Entry::ArrayType,0xf676d8,arrayType_) || !catalog(Entry::ObjectType,0xf67588,objectType) ||
            !schemaReference(cr::Role::FieldClass,property_,typeAddress) || !type(typeAddress,actualArray) || !(actualArray == arrayType_) ||
            !fieldOwner(property_,true,klass_) || !schemaReference(cr::Role::ArrayDim,property_,dim) || dim != 1 ||
            !schemaReference(cr::Role::ElementSize,property_,size) || size != 16 || !schemaReference(cr::Role::PropertyOffset,property_,offset_) ||
            offset_ < 0x28 || offset_ > 65536 || !schemaEntryReference(Entry::Inner,property_,inner_) || !cp::pointer(inner_) ||
            !schemaReference(cr::Role::FieldClass,inner_,typeAddress) || !type(typeAddress,innerType_) ||
            (!(innerType_ == objectType) &&
                (!catalog(Entry::ObjectPtrType,0xf67570,objectPtrType) || !(innerType_ == objectPtrType))) ||
            !fieldOwner(inner_,false,property_) ||
            !schemaReference(cr::Role::ArrayDim,inner_,dim) || dim != 1 || !schemaReference(cr::Role::ElementSize,inner_,size) || size != 8 ||
            !schemaEntryReference(Entry::PropertyClass,inner_,propertyClass) || propertyClass != materialClass_ ||
            !entry(Entry::Value,value,holder_,propertyName) || value != holder_+static_cast<Address>(offset_) ||
            !read(value,array_) || !arrayValid(array_)) { fail(Status::WrongSchema); return false; }
        return prepareCellSetter();
    }
    bool schemaGuard() {
        Address property = 0, reference = 0, inner = 0;
        cp::TypeIdentity arrayType{}, innerType{};
        if (!entry(Entry::Property,property,holder_,propertyName) || property != property_ ||
            !entry(Entry::Inner,reference,property_) || reference != innerReference_ || !read(reference,inner) || inner != inner_ ||
            !fieldOwner(property_,true,klass_) || !fieldOwner(inner_,false,property_) ||
            !type(arrayType_.address,arrayType) || !(arrayType == arrayType_) ||
            !type(innerType_.address,innerType) || !(innerType == innerType_) || !same(materialClassId_,false)) return false;
        // Addresses/sizes come from actual reference getters, not guessed
        // property offsets. Constant9 metadata fields; no array/cell scan.
        for (std::size_t i = 0; i < metadataCount_; ++i) {
            std::uint64_t current = 0;
            if (!passive() || ++reads_ > 2048 || !cr::rawRead(memory_,metadata_[i].at,&current,metadata_[i].size) ||
                current != metadata_[i].value || !passive()) return false;
        }
        return metadataCount_ == 9;
    }
    bool arrayValid(const ArrayRead& a) const {
        return cp::pointer(a.data) && a.num == static_cast<std::int32_t>(capacity) && a.max >= a.num && a.max <= 4096 &&
            a.data <= 0x800000000000ull-capacity*8 && !(a.data >= holder_ && a.data < holder_+65552);
    }
    bool guard(bool ready) {
        if ((ready && state_ != State::Ready) || (!ready && state_ != State::Preparing && state_ != State::Closing) ||
            !rootLease_ || !generation_) { fail(Status::Busy); return false; }
        if (!ownRoot(true)) return false;
        if (!same(classId_,false) || !same(outerId_,false)) {
            if (error_ != Status::WrongContext && error_ != Status::MissingContext) state_ = State::Quarantine;
            return false;
        }
        Address outer = 0; ArrayRead fresh{};
        if (!reference(cr::Role::Outer,holder_,outer) || outer != outer_ || !schemaGuard() || !read(holder_+static_cast<Address>(offset_),fresh) ||
            !arrayValid(fresh) || fresh.data != array_.data || fresh.max != array_.max) {
            fail(Status::WrongSchema);
            if (error_ != Status::WrongContext && error_ != Status::MissingContext) state_ = State::Quarantine;
            return false;
        }
        return true;
    }
    bool validIndex(std::size_t index) { if (!index || index > capacity) { fail(Status::BadIndex); return false; } return true; }
    bool validDescriptor(const Descriptor& d) const { return cp::identity(d.identity,true) && d.key == canonical(d.identity); }
    bool describe(Address object,Descriptor& out) {
        if (!capture(object,out.identity,true)) return false;
        Address current = out.identity.klass;
        for (std::size_t i = 0; i < 32 && current; ++i) {
            if (current == materialClass_) { out.key = canonical(out.identity); return same(out.identity,true); }
            Address parent = 0;
            if (!reference(cr::Role::SuperStruct,current,parent) || parent == current) break;
            current = parent;
        }
        fail(Status::WrongClass); return false;
    }
    bool cell(std::size_t index,std::optional<Descriptor>& out) {
        if (!validIndex(index)) return false;
        Address object = 0; out.reset();
        if (!entry(Entry::GetCell,object,inner_,array_.data+(index-1)*8)) { fail(Status::ReadbackUnavailable); return false; }
        if (object) { Descriptor descriptor; if (!describe(object,descriptor)) return false; out = descriptor; }
        return true;
    }
    bool tokenMatches(const Proof& token) const {
        return token.holder == holderId_ && token.holderKey == canonical(holderId_) &&
            token.generation == generation_ && token.rootLease == rootLease_;
    }
    Proof proof() const {
        Proof out;
        if (state_ != State::Ready || !rootOwned_) return out;
        out.holder = holderId_; out.holderKey = canonical(holderId_); out.generation = generation_; out.rootLease = rootLease_;
        out.verified = out.current = out.privateHolder = out.rootOwned = out.transient = true;
        return out;
    }
    Report report() const { return {error_,error_ == Status::Ready ? proof() : Proof{},checked_,calls_,reads_}; }
    void releaseProcess() {
        if (processClaim_) { void* expected = this; processOwner_.compare_exchange_strong(expected,nullptr); processClaim_ = false; }
    }
    Report failedCreate() {
        if (state_ == State::Empty) releaseProcess();
        if (error_ == Status::Available) error_ = Status::FactoryUnavailable;
        return report();
    }
    Report finishConstructed(bool deferFinalization,bool resumed) {
        // The pointer comes only from our one acknowledged fresh allocation,
        // never from a wire argument. A later context must renew its metadata.
        if(resumed&&creationMetadata_.ready&&!renewCreationMetadata(creationMetadata_)){
            if(!contextLost())state_=State::Quarantine;return report();
        }
        cp::Identity observed{};Address outerReference=0,parent=0;
        if(!capture(holder_,observed,false)||observed.klass!=klass_||!observed.name){
            fail(Status::WrongOuter);if(!contextLost())state_=State::Quarantine;return report();
        }
        if(constructorObserved_&&observed!=holderId_){
            fail(Status::IdentityChanged);if(!contextLost())state_=State::Quarantine;return report();
        }
        holderId_=observed;constructorObserved_=true;
        if(!getter(cr::Role::Outer,outerReference,holder_)||!read(outerReference,parent)||parent!=outer_||
            !objectTransient(holder_)||!same(classId_,false)||!same(outerId_,false)){
            fail(Status::WrongOuter);if(!contextLost())state_=State::Quarantine;return report();
        }
        bool rooted=false;
        if(!entry(Entry::IsRoot,rooted,holder_)||!rooted||!same(holderId_,false)||
            !same(classId_,false)||!same(outerId_,false)||!read(outerReference,parent)||parent!=outer_||
            !objectTransient(holder_)||!passive()){
            error_=Status::RootUncertain;if(!contextLost())state_=State::Quarantine;return report();
        }
        rootOwned_=true;state_=State::RootDebt;
        if(deferFinalization){error_=Status::Pending;return report();}
        return finishRoot(false);
    }
    bool ownedMetadata() {
        if(creationMetadata_.ready&&!renewCreationMetadata(creationMetadata_))return false;
        Address parent=0,outer=0;
        return same(classId_,false)&&same(outerId_,false)&&same(materialClassId_,false)&&
            reference(cr::Role::SuperStruct,klass_,parent)&&parent==parentClass_&&
            reference(cr::Role::Outer,holder_,outer)&&outer==outer_&&objectTransient(holder_)&&passive();
    }
    bool reconcileSerial() {
        cp::Identity actual{};bool rooted=false;
        if(!rootIntent_||!rootOwned_||!serialReturned_||serialValue_<=0||
            !capture(holder_,actual,true)||actual.address!=holderId_.address||actual.klass!=holderId_.klass||
            actual.name!=holderId_.name||actual.index!=holderId_.index||actual.vtable!=holderId_.vtable||
            actual.serial!=serialValue_||!ownedMetadata()||!entry(Entry::IsRoot,rooted,holder_)||!rooted||
            !objectTransient(holder_)||!passive()){
            fail(Status::SerialUnavailable);if(!contextLost())state_=State::Quarantine;return false;
        }
        holderId_=actual;state_=State::RootDebt;return true;
    }
    Report finishRoot(bool deferSchema) {
        // Only our known rooted construction may allocate one serial. The raw
        // returned acknowledgement survives epoch loss; unknown returns do not.
        if(holderId_.serial<=0){
            if(!passive()||++calls_>128)return report();
            std::int32_t allocated=0;
            const bool returned=cr::callGetter(bindings_.get(Entry::Serial),allocated,holderId_.index);
            if(!returned||allocated<=0){fail(Status::SerialUnavailable);state_=State::Quarantine;return report();}
            serialReturned_=true;serialValue_=allocated;state_=State::SerialKnown;
            if(!passive()||!reconcileSerial())return report();
        }
        if(!ownRoot(true)){if(!contextLost())state_=State::Quarantine;return report();}
        state_=State::SchemaPending;
        if(deferSchema){error_=Status::Pending;return report();}
        return finishSchema();
    }
    Report finishSchema() {
        // Instance schema construction is read-only and must restart from
        // scratch after an expired context, never adopt a partial cache.
        metadataCount_=0;cellSetter_={};property_=inner_=innerReference_=0;
        arrayType_={};innerType_={};array_={};offset_=0;
        if(!ownRoot(true)||!ownedMetadata()||!schema()){
            fail(Status::WrongSchema);
            metadataCount_=0;cellSetter_={};
            if(contextLost())state_=State::SchemaPending;else state_=State::Quarantine;
            return report();
        }
        generation_ = nextLease_.fetch_add(1); rootLease_ = nextLease_.fetch_add(1);
        if (!generation_ || !rootLease_) { fail(Status::Quarantined); state_ = State::Quarantine; return report(); }
        state_ = State::Preparing; error_ = Status::Pending; return report();
    }
};
} // namespace zonefpv::holder_native
