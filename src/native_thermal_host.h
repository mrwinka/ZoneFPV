#pragma once
// Native-only ownership/budget seam. Not linked into the bridge yet. No exports,
// Lua API, holder construction, object mutation or writer permission exists here.
#include "../tools/thermal-material/prototype/native/native_camera_reflection_provider.h"
#include <atomic>
#include <cstdint>

namespace zonefpv::thermal_host {
namespace cr = camera_reflection;
using Address = cr::Address;
enum class State { Empty, Starting, Resident, Quarantined };
enum class Status { Ok, Unavailable, Reentry, Duplicate, BadPlatform, WrongOwner,
    OwnerReattached, OwnerLost, WrongThread, FrameUnavailable, FrameChanged,
    Budget, Deadline, ClockFault, ReadFault, Cancelled, Quarantined };
enum class Acquisition { Acquired, Duplicate, Unavailable, Ambiguous };
enum class WriterPermission { Unavailable };
inline constexpr Address frameCounterRva=0x9fe3660;
struct ReadCost {std::uint64_t reads=0,bytes=0;};
struct ResidentLease { Address self=0,runtime=0,game=0,claim=0;ReadCost frameProfileCost{};Address frameCounterOffset=frameCounterRva; };
// All services are trusted native integrations, never callbacks decoded from Lua.
// acquire publishes any acquired handles before a possible exception. claim is
// published only for a freshly created process claim, never an opened duplicate.
struct Platform {
    void* user=nullptr;
    Acquisition (*acquire)(void*,ResidentLease&)=nullptr;
    void (*releaseFailed)(void*,ResidentLease&) noexcept=nullptr;
    std::uint64_t (*thread)(void*)=nullptr;
    bool (*nowNanoseconds)(void*,std::uint64_t&)=nullptr;
};
struct NativeFrame { std::uint64_t sequence=0,thread=0; };
// Native scalar budget key only, not a UE4SS callback/GT/GC/writer witness.
// A sample may read ONLY the aligned counter through the supplied nonrecursive
// metered port. A bootstrap probe is counted separately so spent old-frame
// quotas cannot prevent discovery of a later real frame. No Lua frame IDs.
struct FrameSource {
    void* user=nullptr;
    bool (*sample)(void*,Address,cr::Memory,NativeFrame&)=nullptr;
};
inline constexpr Address frameExecRva=0x58058b8,frameIncrementRva=0x58894e;
inline constexpr std::array<unsigned char,27> frameExec{{0x48,0x8b,0x42,0x20,0x48,0x83,0xf8,0x01,0x48,0x83,0xd8,0xff,0x48,0x89,0x42,0x20,0x48,0x8b,0x05,0x91,0xdd,0x7d,0x04,0x49,0x89,0x00,0xc3}};
inline constexpr std::array<unsigned char,17> frameIncrement{{0x4c,0x8b,0x35,0x0b,0xad,0xa5,0x09,0x49,0xff,0xc6,0x4c,0x89,0x35,0x01,0xad,0xa5,0x09}};
// Fixed native descriptors selected only after the corresponding exact core binding.
// This scalar keys budgets; it never grants view/thread/GC/writer authority.
struct FrameProfile {Address counter=0,exec=0,increment=0,imageSize=0;std::array<unsigned char,27> execBytes{};std::array<unsigned char,17> incrementBytes{};};
inline constexpr FrameProfile legacyFrameProfile{frameCounterRva,frameExecRva,frameIncrementRva,0xb963000,frameExec,frameIncrement};
inline constexpr FrameProfile updatedFrameProfile{0x9fd16e0,0x57b2aba,0x5ad0491,0xb954000,{{0x48,0x8b,0x42,0x20,0x48,0x83,0xf8,0x01,0x48,0x83,0xd8,0xff,0x48,0x89,0x42,0x20,0x48,0x8b,0x05,0x0f,0xec,0x81,0x04,0x49,0x89,0x00,0xc3}},{{0x4c,0x8b,0x35,0x48,0x12,0x50,0x04,0x49,0xff,0xc6,0x4c,0x89,0x35,0x3e,0x12,0x50,0x04}}};
inline constexpr const FrameProfile& frameProfileFor(bool updated)noexcept{return updated?updatedFrameProfile:legacyFrameProfile;}
// Cold validation only, max2 attempts/44B, cost set BEFORE each read even on
// fault. Actual Windows acquisition checks these before creating the claim.
bool validateFrameProfile(Address,cr::Memory,ReadCost&,bool updated=false) noexcept;
bool sampleFrameCounterForProfile(bool updated,Address,cr::Memory,NativeFrame&) noexcept;
bool sampleFrameCounter(void*,Address,cr::Memory,NativeFrame&) noexcept;
struct ControlCounts {
    std::uint64_t totalReads=0,totalBytes=0,coldReads=0,coldBytes=0;
    std::uint64_t bootstrapReads=0,bootstrapBytes=0,unassignedBootstrapReads=0;
    std::uint64_t callReads=0,callBytes=0,frameReads=0,frameBytes=0;
    std::uint64_t frameBootstrapReads=0,frameSequence=0;
};
// Native C++ policy only. Provider and frame-control quotas are independent.
struct Limits {
    std::uint32_t callCalls=512,frameCalls=1024;
    std::uint32_t callReads=8192,frameReads=16384;
    std::uint64_t callBytes=1048576,frameBytes=2097152;
    std::uint64_t callNanoseconds=1000000,frameNanoseconds=1000000;
    // A Provider unit can require <=4 control checks per data read plus two
    // per getter (2048*4+128*2). Allow that finite unit without a hidden cap;
    // the cooperative1ms deadline still applies independently.
    std::uint32_t controlCallReads=16384,controlFrameReads=32768;
    std::uint64_t controlCallBytes=131072,controlFrameBytes=262144;
};
struct Counts {
    std::uint32_t units=0,callsReserved=0,readsReserved=0,reads=0;
    std::uint64_t bytes=0,checks=0;
};
struct EpochView {
    const std::atomic<std::uint64_t>* epoch=nullptr;
    std::uint64_t expectedEpoch=0,expectedThread=0;
};
class Host;
class Owner {
    Host* host_=nullptr;std::uint64_t nonce_=0;
    friend class Host;
public: explicit operator bool() const noexcept { return host_&&nonce_; }
};
class Phase {
    Host* host_=nullptr;std::uint64_t epoch_=0;
    Phase(Host*,std::uint64_t) noexcept;
    friend class Host;
public:
    Phase()=default;Phase(const Phase&)=delete;Phase& operator=(const Phase&)=delete;
    Phase(Phase&&) noexcept;Phase& operator=(Phase&&) noexcept;~Phase();
    explicit operator bool() const noexcept;
    EpochView context() const noexcept;
    cr::Memory memory() const noexcept;
};
class Call {
    Host* host_=nullptr;std::uint64_t epoch_=0;Status failure_=Status::Unavailable;
    Call(Host*,std::uint64_t) noexcept;explicit Call(Status) noexcept;
    friend class Host;
public:
    Call()=default;Call(const Call&)=delete;Call& operator=(const Call&)=delete;
    Call(Call&&) noexcept;Call& operator=(Call&&) noexcept;~Call();
    explicit operator bool() const noexcept;
    Status status() const noexcept;
    // Check the measured deadline, revoke the native epoch and release the
    // busy gate BEFORE any Lua allocation/output; return the final native status.
    Status finish() noexcept;
    // Reserve BEFORE invoking existing Provider/Port, not after its result.
    // Provider unit<=128 target calls/2048 explicit reads. Port.capture needs2;
    // Port.transact needs1; a post-snapshot needs1, all in the SAME Call epoch.
    Phase reserve(std::uint32_t providerUnits=1) noexcept;
    // Same Call only: a later nonoverlapping phase may consume read capacity
    // already reserved but unused by an earlier closed phase. No reservation,
    // Call/frame cap, epoch or deadline is reset or increased.
    Phase reserveShared(std::uint32_t providerUnits) noexcept;
    Counts counts() const noexcept;
};
class Host {
    Platform platform_;FrameSource frames_;Limits limits_;
    ResidentLease lease_{};
    std::atomic<State> state_{State::Empty};std::atomic<Status> reason_{Status::Unavailable};
    std::atomic_flag busy_=ATOMIC_FLAG_INIT;
    std::atomic<std::uint64_t> epoch_{1};std::atomic<bool> attached_{false};
    Address ownerState_=0;std::uint64_t ownerThread_=0,ownerNonce_=0;
    std::atomic<std::uint64_t> activeEpoch_{0};
    std::uint64_t frameSequence_=0,callStarted_=0,frameStarted_=0,lastClock_=0;
    std::atomic<bool> phaseActive_{false};
    std::uint32_t phaseReads_=0,phaseReadsLimit_=0;
    Counts call_{},frame_{};cr::Memory backing_{};
    ControlCounts control_{};std::atomic<bool> sampling_{false};
    bool bootstrap_=false;std::uint64_t samplingEpoch_=0,sampleReads_=0;
    std::atomic<Status> samplingStatus_{Status::FrameUnavailable};
    std::atomic<Status> callStatus_{Status::Unavailable};
    friend class Call;friend class Phase;
    bool advanceEpoch() noexcept;
    bool checkpoint(std::uint64_t) noexcept;
    void failCall(Status) noexcept;
    Phase reserve(std::uint64_t,std::uint32_t,bool shared=false) noexcept;
    Status endCall(std::uint64_t) noexcept;
    void endPhase(std::uint64_t) noexcept;
    bool active(std::uint64_t) const noexcept;
    EpochView context(std::uint64_t) const noexcept;
    cr::Memory memory(std::uint64_t) noexcept;
    bool sample(std::uint64_t,bool,NativeFrame&) noexcept;
    static bool controlRead(void*,Address,void*,std::size_t);
    static std::uint64_t controlThread(void*);
    static bool read(void*,Address,void*,std::size_t);
    static std::uint64_t thread(void*);
public:
    Host(Platform,FrameSource={},Limits={}) noexcept;
    Host(const Host&)=delete;Host& operator=(const Host&)=delete;
    // Deliberately no platform/native cleanup in destruction, Lua loss or exit.
    // Production uses one processHost object; successful refs/claim remain owned
    // until OS process exit, even after terminal quarantine.
    ~Host()=default;
    Status ensureResident() noexcept;
    Owner attachOwner(void* genuineIncomingLuaState) noexcept;
    Call beginCall(const Owner&,void* genuineIncomingLuaState,cr::Memory) noexcept;
    ControlCounts controlCounts(const Owner&) noexcept;
    // The shared RPC entry gate may reject before beginCall. Revoke only a
    // currently active native Call; Lua output after finish has no such Call.
    void reentryObserved() noexcept;
    void ownerLost() noexcept;
    void quarantine(Status) noexcept;
    State state() const noexcept { return state_.load(); }
    Status reason() const noexcept { return state_.load()==State::Resident?Status::Ok:reason_.load(); }
    static constexpr WriterPermission writerPermission() noexcept { return WriterPermission::Unavailable; }
};
// No side effect on declaration. First explicit ensureResident runs outside
// DllMain. Windows uses the cold-profiled retained-main-image frame counter.
Host& processHost() noexcept;
} // namespace zonefpv::thermal_host
