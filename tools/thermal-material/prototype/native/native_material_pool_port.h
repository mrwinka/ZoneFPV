#pragma once
// Source-only typed codec/ledger for the frozen Lua Pool protocol. Not a Lua
// ABI registration, filesystem format, host authority or module-lifetime owner.
// Every native action goes through the real, frozen holder_native::Provider.
#include "native_material_holder_provider.h"
#include <memory>
#include <string_view>
#ifdef ZFPV_POOL_PORT_TEST
#include <functional>
#endif

namespace zonefpv::material_pool_port {
namespace hn = holder_native;
namespace cp = camera_prototype;
using Address = hn::Address;

template<std::size_t N> class Text {
public:
    bool assign(std::string_view value) noexcept {
        if (value.empty() || value.size()>N || value.find('\0')!=std::string_view::npos) {size_=0;bytes_.fill(0);return false;}
        std::array<char,N> next{};std::memcpy(next.data(),value.data(),value.size());bytes_=next;size_=value.size();return true;
    }
    std::string_view view() const noexcept { return {bytes_.data(),size_}; }
    bool present() const noexcept { return size_>0 && size_<=N; }
    bool operator==(const Text& b) const noexcept { return view()==b.view(); }
    bool operator!=(const Text& b) const noexcept { return !(*this==b); }
private:
    std::array<char,N> bytes_{};
    std::size_t size_=0;
};
struct Identity4 {
    std::uint64_t address=0, klass=0, serial=0; // klass -> Lua field "class"
    Text<16> name{}; // all64 FName bits, never a double or truncated index
    bool operator==(const Identity4& b) const noexcept {return address==b.address&&klass==b.klass&&serial==b.serial&&name==b.name;}
};
struct Descriptor {
    Text<128> key{};
    Identity4 identity{};
    bool operator==(const Descriptor& b) const noexcept {return key==b.key&&identity==b.identity;}
    bool operator!=(const Descriptor& b) const noexcept {return !(*this==b);}
};
struct Token {
    Text<128> holderKey{},generation{},rootLease{};
    Identity4 identity{};
    bool operator==(const Token& b) const noexcept {return holderKey==b.holderKey&&generation==b.generation&&rootLease==b.rootLease&&identity==b.identity;}
};
struct RawProof {
    bool verified=false,current=false,privateHolder=false,rootOwned=false,transient=false; // privateHolder -> "private"
    std::uint32_t schema=0,capacity=0;
    Text<128> holderClass{},property{},arrayClass{},innerClass{};
    Token token{}; // marshals flat holderKey/generation/rootLease/identity
};

class Port;
class CaptureToken {
    std::uint64_t port_=0,nonce_=0,invalidation_=0;
    friend class Port;
};
class Receipt {
    std::uint64_t port_=0,cell_=0,operation_=0;
    std::size_t index_=0;
    friend class Port;
};
// This proof was captured inside the same native capture phase. A production
// capture->Hold batch can use it without a redundant cross-Lua snapshot.
struct Capture { Descriptor descriptor{}; CaptureToken object{}; RawProof proof{}; };
enum class State { Empty,Intent,Held,Debt,Cleared,Quarantined,Count };
enum class Status { Unavailable,Rejected,Uncertain,Applied,Verified,Cleared,Foreign,Poisoned,Reentry };
struct RawResult {
    RawProof proof{};
    Text<64> nativeTicket{}; // exact acquisition, stable through verify/clear
    std::size_t index=0;
    bool readback=false,matched=false,writeAttempted=false,setterOK=false;
    std::optional<Descriptor> before{},after{};
};
struct Outcome {
    Status status=Status::Rejected;
    std::optional<RawResult> raw{};
    Receipt receipt{};
    bool nativeBudgetKnown=false;
    std::size_t nativeCalls=0,nativeReads=0;
};
struct Stats {
    bool available=false,poisoned=false;
    std::array<std::size_t,static_cast<std::size_t>(State::Count)> states{};
    std::size_t pendingCaptures=0,recordCapacity=hn::capacity,recordBytes=0;
    std::uint64_t snapshots=0,captures=0,transactions=0,cellNonce=0,operationNonce=0;
};

inline Text<16> hex(std::uint64_t value) noexcept {
    Text<16> out; char buffer[17]{};
    std::snprintf(buffer,sizeof(buffer),"%016llx",static_cast<unsigned long long>(value));out.assign(buffer);return out;
}
inline bool project(const cp::Identity& native,Identity4& out) noexcept {
    if (!cp::identity(native,true) || native.address>9007199254740991ull || native.klass>9007199254740991ull) return false;
    out.address=native.address;out.klass=native.klass;out.serial=static_cast<std::uint64_t>(native.serial);out.name=hex(native.name);return true;
}
inline bool project(const cp::Identity& native,Descriptor& out) noexcept {
    if (!project(native,out.identity)) return false;
    char key[128]{};
    // Includes vtable AND index despite the four-field identity projection.
    std::snprintf(key,sizeof(key),"%016llx:%016llx:%016llx:%016llx:%08x:%08x",
        static_cast<unsigned long long>(native.address),static_cast<unsigned long long>(native.vtable),
        static_cast<unsigned long long>(native.klass),static_cast<unsigned long long>(native.name),
        static_cast<unsigned>(native.index),static_cast<unsigned>(native.serial));
    return out.key.assign(key);
}

class Port {
public:
    explicit Port(hn::Provider& provider,bool requireNativeTickets=false) : provider_(provider),records_(std::make_unique<Records>()),requireTickets_(requireNativeTickets) {
        port_=takePort();if(!port_)poisoned_.store(true);
        states_[static_cast<std::size_t>(State::Empty)]=hn::capacity;
    }
    Port(const Port&)=delete;Port& operator=(const Port&)=delete;

    std::optional<RawProof> snapshot(hn::Context context) noexcept {
        Phase phase(*this);if(!phase||poisoned_.load())return {};
        return snapshotInside(context);
    }
    std::optional<Capture> capture(hn::Context context,Address address) noexcept {
        Phase phase(*this);if(!phase||poisoned_.load())return {};
        pending_={}; // dedup captures that never Hold cannot accumulate
        const auto invalidationAtEntry=captureInvalidation_.load();
        try {
            if(!snapshotInside(context)||poisoned_.load()||captureInvalidation_.load()!=invalidationAtEntry||!advance(captureNonce_))return {};
            ++captures_;auto native=provider_.captureMaterial(context,address);
            if(poisoned_.load()||captureInvalidation_.load()!=invalidationAtEntry||!native||native->object!=address||!nativeDescriptor(native->descriptor))return {};
            Pending pending;pending.full=native->descriptor.identity;pending.object=address;
            if(!project(pending.full,pending.projected))return {};
            pending.nonce=captureNonce_;pending.invalidation=invalidationAtEntry;
            pending.epoch=context.expectedEpoch;pending.epochAddress=context.epoch;pending_=pending;
            Capture result;result.descriptor=pending.projected;result.proof=projected_;result.object.port_=port_;result.object.nonce_=pending.nonce;
            result.object.invalidation_=pending.invalidation;return result;
        }catch(...){pending_={};return {};}
    }
    // Pure scalar cancellation. It neither calls Provider nor dereferences any
    // saved context/material/world. Old pending object addresses become inert.
    void invalidateCapture() noexcept {if(captureInvalidation_.fetch_add(1)==UINT64_MAX)poisoned_.store(true);}

    Outcome transact(hn::Context context,const Token& supplied,std::size_t index,std::string_view operation,
                     const Descriptor& expected,const Capture* value=nullptr,std::string_view ticket={}) noexcept {
        Outcome out;Phase phase(*this);
        if(!phase){out.status=Status::Reentry;return out;}
        if(poisoned_.load()){out.status=Status::Poisoned;return out;}
        if(!bound_||!(supplied==projected_.token)||index<1||index>hn::capacity)return out;
        hn::Operation kind;
        if(operation=="hold")kind=hn::Operation::Hold;
        else if(operation=="verify")kind=hn::Operation::Verify;
        else if(operation=="clear")kind=hn::Operation::Clear;
        else return out;
        Record& record=(*records_)[index-1];
        if(kind==hn::Operation::Hold) { if(!ticket.empty())return out; }
        else if((requireTickets_||!ticket.empty())&&ticket!=cellTicket(index,record).view())return out;
        cp::Identity full{};Address source=0;
        if(kind==hn::Operation::Hold){
            if(!value||(record.state!=State::Empty&&record.state!=State::Cleared)||
                !captureMatches(context,*value,expected))return out;
            full=pending_.full;source=pending_.object;pending_={};
            if(!advance(cellNonce_))return poisoned(out);
            record.full=full;record.projected=expected;record.cell=cellNonce_;record.operation=0;
            record.clearAttempts=0;setState(record,State::Intent); // before native dispatch or allocation
        }else{
            if(value||record.state==State::Empty||record.state==State::Quarantined||record.projected!=expected)return out;
            if(kind==hn::Operation::Verify&&record.state!=State::Held)return out;
            if(kind==hn::Operation::Clear&&record.clearAttempts>=2){setState(record,State::Quarantined);return out;}
            full=record.full; // no query of saved original to reconstruct this
        }
        if(!advance(operationNonce_)){setState(record,State::Debt);return poisoned(out);}
        record.operation=operationNonce_;
        out.receipt.port_=port_;out.receipt.index_=index;out.receipt.cell_=record.cell;out.receipt.operation_=record.operation;
        try {
            hn::Descriptor nativeExpected{full,hn::canonical(full)};
            hn::Material nativeValue{nativeExpected,source};
            if(poisoned_.load()){setState(record,State::Debt);return poisoned(out);}
            ++transactions_;
            if(kind==hn::Operation::Clear)++record.clearAttempts;
            const auto native=provider_.transact(context,*bound_,index,kind,nativeExpected,
                kind==hn::Operation::Hold?&nativeValue:nullptr);
            out.nativeBudgetKnown=true;out.nativeCalls=native.calls;out.nativeReads=native.reads;
#ifdef ZFPV_POOL_PORT_TEST
            if(fixtureAfterNative)fixtureAfterNative();
#endif
            if(poisoned_.load()){setState(record,State::Debt);return poisoned(out);}
            RawResult raw;raw.index=index;raw.nativeTicket=cellTicket(index,record);raw.readback=native.readback;raw.matched=native.matched;
            raw.writeAttempted=native.writeAttempted;raw.setterOK=native.setterOK;
            const bool valid=native.index==index&&acceptProof(native.proof,raw.proof)&&
                descriptorResult(native.before,raw.before)&&descriptorResult(native.after,raw.after);
            if(!valid){setState(record,State::Debt);out.status=Status::Uncertain;return out;}
            out.raw=raw;
            const bool expectedBefore=raw.before&&*raw.before==expected,expectedAfter=raw.after&&*raw.after==expected;
            if(kind==hn::Operation::Hold&&raw.readback&&raw.matched&&raw.writeAttempted&&raw.setterOK&&!raw.before&&expectedAfter){
                setState(record,State::Held);out.status=Status::Applied;
            }else if(kind==hn::Operation::Verify&&raw.readback&&raw.matched&&!raw.writeAttempted&&raw.setterOK&&expectedBefore&&expectedAfter){
                out.status=Status::Verified;
            }else if(kind==hn::Operation::Clear&&raw.readback&&raw.matched&&raw.setterOK&&!raw.after&&(!raw.before||expectedBefore)){
                // Keep full scalar tombstone: Pool's post-transact snapshot or
                // future marshalling may fail and retry the same empty Clear.
                setState(record,State::Cleared);out.status=Status::Cleared;
            }else if(raw.readback&&!raw.matched&&!raw.writeAttempted&&raw.before&&raw.before==raw.after&&!expectedBefore){
                setState(record,State::Quarantined);out.status=Status::Foreign;
            }else{setState(record,State::Debt);out.status=Status::Uncertain;}
            return out;
        }catch(...){setState(record,State::Debt);out.status=Status::Uncertain;return out;}
    }
    // Native integration only: resolve the exact held acquisition through a
    // fresh typed Verify, never by inspecting a saved UObject or Lua descriptor.
    Outcome verifyCell(hn::Context context,std::size_t index,std::string_view ticket) noexcept {
        if(index<1||index>hn::capacity)return {};
        Descriptor expected;Token token;
        {
            Phase phase(*this);if(!phase||poisoned_.load())return {};
            const auto& record=(*records_)[index-1];
            if(record.state!=State::Held||ticket.empty()||ticket!=cellTicket(index,record).view())return {};
            expected=record.projected;token=projected_.token;
        }
        return transact(context,token,index,"verify",expected,nullptr,ticket);
    }
    // A future protected ABI marshaller can report failure AFTER native result.
    // Exact receipt prevents late error callbacks from poisoning a reused cell.
    bool deliveryUncertain(const Receipt& receipt) noexcept {
        Phase phase(*this);if(!phase||poisoned_.load()||receipt.port_!=port_||receipt.index_<1||receipt.index_>hn::capacity)return false;
        Record& record=(*records_)[receipt.index_-1];
        if(record.cell!=receipt.cell_||record.operation!=receipt.operation_||record.state==State::Empty||record.state==State::Quarantined)return false;
        setState(record,State::Debt);return true;
    }
    Stats stats() noexcept {
        Stats out;
        if(busy_.test_and_set(std::memory_order_acquire))return out;
        out.available=true;out.poisoned=poisoned_.load();out.states=states_;
        out.pendingCaptures=pending_.nonce&&pending_.invalidation==captureInvalidation_.load()?1u:0u;
        out.recordBytes=sizeof(Records);out.snapshots=snapshots_;out.captures=captures_;out.transactions=transactions_;
        out.cellNonce=cellNonce_;out.operationNonce=operationNonce_;busy_.clear(std::memory_order_release);return out;
    }
#ifdef ZFPV_POOL_PORT_TEST
    std::function<void()> fixtureAfterNative{};
    cp::Identity fixtureSavedIdentity(std::size_t index) const {return (*records_)[index-1].full;}
#endif
private:
    struct Record {State state=State::Empty;cp::Identity full{};Descriptor projected{};std::uint64_t cell=0,operation=0;unsigned clearAttempts=0;};
    using Records=std::array<Record,hn::capacity>;
    struct Pending {cp::Identity full{};Descriptor projected{};Address object=0;std::uint64_t nonce=0,invalidation=0,epoch=0;const std::atomic<std::uint64_t>* epochAddress=nullptr;};
    inline static std::atomic<std::uint64_t> nextPort_{1};
    static std::uint64_t takePort() noexcept {
        auto value=nextPort_.load();
        while(value&&value<UINT64_MAX){if(nextPort_.compare_exchange_weak(value,value+1))return value;}
        return 0;
    }
    hn::Provider& provider_;std::unique_ptr<Records> records_;bool requireTickets_=false;
    std::atomic_flag busy_=ATOMIC_FLAG_INIT;std::atomic<bool> poisoned_{false};std::atomic<std::uint64_t> captureInvalidation_{1};
    std::uint64_t port_=0,captureNonce_=0,cellNonce_=0,operationNonce_=0,snapshots_=0,captures_=0,transactions_=0;
    std::array<std::size_t,static_cast<std::size_t>(State::Count)> states_{};
    Pending pending_{};std::optional<hn::Proof> bound_{};RawProof projected_{};
    struct Phase {
        Port& port;bool entered=false;
        explicit Phase(Port& p):port(p){if(port.busy_.test_and_set(std::memory_order_acquire)){port.poisoned_.store(true);return;}entered=true;}
        ~Phase(){if(entered)port.busy_.clear(std::memory_order_release);}
        explicit operator bool()const{return entered;}
    };
    bool advance(std::uint64_t& value) noexcept {if(value==UINT64_MAX){poisoned_.store(true);return false;}++value;return true;}
    static Outcome poisoned(Outcome out) noexcept {out.status=Status::Poisoned;return out;}
    Text<64> cellTicket(std::size_t index,const Record& record) const noexcept {
        Text<64> result;
        if(!port_||!record.cell||index<1||index>hn::capacity)return result;
        char bytes[65]{};
        std::snprintf(bytes,sizeof(bytes),"%016llx:%016llx:%04x",static_cast<unsigned long long>(port_),
                      static_cast<unsigned long long>(record.cell),static_cast<unsigned>(index));
        result.assign(bytes);return result;
    }
    void setState(Record& record,State state) noexcept {--states_[static_cast<std::size_t>(record.state)];record.state=state;++states_[static_cast<std::size_t>(state)];}
    static bool nativeDescriptor(const hn::Descriptor& value){return cp::identity(value.identity,true)&&value.key==hn::canonical(value.identity);}
    static bool sameProof(const hn::Proof& a,const hn::Proof& b) noexcept {
        return a.holder==b.holder&&a.generation==b.generation&&a.rootLease==b.rootLease&&a.holderKey==b.holderKey;
    }
    bool acceptProof(const hn::Proof& native,RawProof& out) {
        if(!native.verified||!native.current||!native.privateHolder||!native.rootOwned||!native.transient||
            !native.generation||!native.rootLease||!cp::identity(native.holder,true)||native.holderKey!=hn::canonical(native.holder))return false;
        if(bound_&&!sameProof(*bound_,native)){poisoned_.store(true);return false;}
        Descriptor holder;
        if(!project(native.holder,holder))return false;
        out.token.holderKey=holder.key;out.token.identity=holder.identity;
        out.token.generation.assign(hex(native.generation).view());out.token.rootLease.assign(hex(native.rootLease).view());
        if(!out.holderClass.assign("/ZoneFPVThermal/Thermal/BP_ThermalRetentionHolder.BP_ThermalRetentionHolder_C")||
            !out.property.assign("RetainedMaterials")||!out.arrayClass.assign("FArrayProperty")||!out.innerClass.assign("/Script/Engine.MaterialInterface"))return false;
        if(!bound_)bound_=native;
        out.schema=1;out.capacity=2177;out.verified=out.current=out.privateHolder=out.rootOwned=out.transient=true;return true;
    }
    std::optional<RawProof> snapshotInside(hn::Context context) noexcept {
        try {
            ++snapshots_;const auto report=provider_.snapshot(context);RawProof raw;
            if(poisoned_.load())return {};
            if(!acceptProof(report.proof,raw)){
                if(report.status==hn::Status::IdentityChanged||report.status==hn::Status::RootUncertain||report.status==hn::Status::WrongSchema)poisoned_.store(true);
                return {};
            }
            projected_=raw;return raw;
        }catch(...){return {};}
    }
    static bool descriptorResult(const std::optional<hn::Descriptor>& native,std::optional<Descriptor>& raw){
        raw.reset();if(!native)return true;if(!nativeDescriptor(*native))return false;
        Descriptor converted;if(!project(native->identity,converted))return false;raw=converted;return true;
    }
    bool captureMatches(hn::Context context,const Capture& value,const Descriptor& expected) const noexcept {
        return value.object.port_==port_&&value.object.nonce_&&value.object.nonce_==pending_.nonce&&
            value.object.invalidation_==pending_.invalidation&&pending_.invalidation==captureInvalidation_.load()&&
            pending_.epoch==context.expectedEpoch&&pending_.epochAddress==context.epoch&&
            value.descriptor==expected&&pending_.projected==expected&&pending_.object==pending_.full.address;
    }
};
} // namespace zonefpv::material_pool_port
