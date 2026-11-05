#pragma once
// Tools-only synchronous diagnostic host. Candidate addresses are NOT current
// camera authority. Its native epoch cancels this query; it is NOT a world or
// Lua owner epoch. No policy, validation capability, dispatch or GC API exits.
// StrictLiteralSignature optionally validates metadata in-place; its cached
// boolean result is not current-camera/EngineTick/material mutation authority.
#include "native_camera_reflection_provider.h"
#include "native_camera_stack_attestation.h"
#include "native_camera_view_provider.h"
#include <charconv>
#include <limits>
#include <locale>
#include <memory>
#include <sstream>
#include <string>
#include <string_view>

namespace zonefpv::camera_diagnostic {
namespace cr = camera_reflection;
namespace cp = camera_prototype;
using Address = cr::Address;
struct Session { std::uint64_t high = 0, low = 0; };
inline bool operator==(Session a, Session b) { return a.high == b.high && a.low == b.low; }
inline bool operator!=(Session a, Session b) { return !(a == b); }
inline bool sessionValid(Session value) { return value.high != 0 && value.low != 0; }
struct Request { Session session{}; std::uint64_t sequence = 0; Address camera = 0, cameraActor = 0, world = 0; };
// No caller epoch, FName, flags, function pointer, interface value or policy.
inline bool parseRequest(std::string_view text, Request& out) {
    out = {};
    if (text.empty() || text.size() > 256 || text.find('\0') != text.npos) return false;
    if (text.back() == '\n') text.remove_suffix(1);
    constexpr std::string_view prefix = "ZFPVCD1 ";
    if (text.substr(0, prefix.size()) != prefix) return false;
    text.remove_prefix(prefix.size());
    std::array<std::uint64_t, 6> values{};
    for (std::size_t i = 0; i < values.size(); ++i) {
        const auto space = text.find(' ');
        const auto token = text.substr(0, space);
        if (token.empty() || token.front() == '+' || token.front() == '-') return false;
        const auto result = std::from_chars(token.data(), token.data() + token.size(), values[i], i == 2 ? 10 : 16);
        if (result.ec != std::errc{} || result.ptr != token.data() + token.size()) return false;
        if (i + 1 < values.size()) { if (space == text.npos) return false; text.remove_prefix(space + 1); }
        else if (space != text.npos) return false;
    }
    Request parsed{{values[0], values[1]}, values[2], values[3], values[4], values[5]};
    if (!sessionValid(parsed.session) || !parsed.sequence || !cp::pointer(parsed.camera) ||
        !cp::pointer(parsed.cameraActor) || !cp::pointer(parsed.world)) return false;
    out = parsed; return true;
}
enum class Status {
    MetadataObserved, NotOpen, Reentry, WrongThread, WrongSession, WrongSequence,
    QueryLimit, Expired, CandidateRejected, MemoryUnavailable, IdentityChanged,
    SerialUnavailable, ProviderRejected, PairChanged, Cancelled, Budget, NativeStackUnavailable
};
inline const char* statusName(Status status) {
    switch (status) {
    case Status::MetadataObserved: return "metadata_observed_candidate_only";
    case Status::NotOpen: return "not_open";
    case Status::Reentry: return "reentry";
    case Status::WrongThread: return "wrong_thread";
    case Status::WrongSession: return "wrong_session";
    case Status::WrongSequence: return "wrong_sequence";
    case Status::QueryLimit: return "query_limit";
    case Status::Expired: return "expired";
    case Status::CandidateRejected: return "candidate_rejected";
    case Status::MemoryUnavailable: return "memory_unavailable";
    case Status::IdentityChanged: return "identity_changed";
    case Status::SerialUnavailable: return "serial_unavailable";
    case Status::ProviderRejected: return "provider_rejected";
    case Status::PairChanged: return "pair_changed";
    case Status::Cancelled: return "cancelled";
    case Status::Budget: return "budget";
    case Status::NativeStackUnavailable: return "native_stack_unavailable";
    }
    return "unknown_rejected";
}
struct Clock { void* user = nullptr; std::uint64_t (*milliseconds)(void*) = nullptr; };
struct Observation { cp::Identity identity{}; std::uint32_t objectFlags = 0, slotFlags = 0; };
inline bool operator==(const Observation& a, const Observation& b) {
    return a.identity == b.identity && a.objectFlags == b.objectFlags && a.slotFlags == b.slotFlags;
}
struct Report {
    Status status = Status::NotOpen;
    Session session{};
    std::uint64_t sequence = 0, queryEpoch = 0, callingThread = 0;
    std::array<Observation, 3> candidates{};
    cr::Status addStatus = cr::Status::Unbound, removeStatus = cr::Status::Unbound;
    cr::AcquisitionTrace addTrace{}, removeTrace{};
    cp::FunctionSnapshot add{}, remove{};
    std::array<cp::Identity, 16> cameraClasses{};
    std::size_t classCount = 0, memoryReads = 0, getterCalls = 0, metadataMemoryReads = 0;
    bool memoryReadsIncludeStack = false;
    bool candidatesComplete = false, metadataComplete = false, strictSignatureValidated = false;
    bool nativeTickStackVerified = false;
    camera_stack::Observation stackBefore{},stackAfter{};
    camera_view::Observation viewBefore{},viewConfirm{},viewAfter{};
    bool currentViewObserved=false,viewChainConsistent=false;
    std::size_t viewGetterCalls=0,viewMemoryReads=0;
    // Deliberately no ValidatedFunction, Contract, Lease, InterfaceValue or
    // ScopeSnapshot that could be mistaken for a production mutation proof.
};
enum class MetadataMode { RawObserved, StrictLiteralSignature };

class CandidateHost {
public:
    static constexpr std::uint64_t lifetimeMilliseconds = 60000;
    static constexpr std::uint64_t maximumQueries = 8;
    // Owner must outlive all synchronous calls. close() invalidates in-flight
    // work but does not release module references or destroy the host.
    CandidateHost(cr::Bindings bindings, cr::Memory memory, Clock clock, Session nonce,
        MetadataMode mode = MetadataMode::RawObserved, camera_view::Bindings viewBindings = {})
        : bindings_(bindings), memory_(memory), clock_(clock), nonce_(nonce),
          provider_(bindings, {this, &guardedRead, &guardedThread}), mode_(mode),
          viewProvider_(bindings,viewBindings,{this,&guardedRead,&guardedThread}) {
        if (!bindings_.ready() || !sessionValid(nonce_) || !memory_.read || !memory_.thread || !clock_.milliseconds) return;
        try { thread_ = memory_.thread(memory_.user); started_ = clock_.milliseconds(clock_.user); }
        catch (...) { return; }
        if (!thread_ || started_ > std::numeric_limits<std::uint64_t>::max() - lifetimeMilliseconds) return;
        deadline_ = started_ + lifetimeMilliseconds;
        open_.store(true, std::memory_order_release);
    }
    CandidateHost(const CandidateHost&) = delete;
    CandidateHost& operator=(const CandidateHost&) = delete;
    Session session() const { return nonce_; }
    bool open() const { return open_.load(std::memory_order_acquire); }
    void close() { open_.store(false, std::memory_order_release); epoch_.fetch_add(1, std::memory_order_acq_rel); }
#ifdef _MSC_VER
    __declspec(noinline)
#endif
    Report inspect(Request request,Address nativeEngineCandidate=0) {
        Report out; out.session = nonce_; out.sequence = request.sequence;
        if (busy_.test_and_set(std::memory_order_acquire)) { out.status = Status::Reentry; return out; }
        struct Guard { std::atomic_flag& flag; ~Guard() { flag.clear(std::memory_order_release); } } guard{busy_};
        fault_ = Status::MetadataObserved; reads_ = 0;
        if (!open()) { out.status = Status::NotOpen; return out; }
        if (!passive()) { out.status = fault_; return out; }
        if (request.session != nonce_) { out.status = Status::WrongSession; return out; }
        if (lastSequence_ >= maximumQueries) { out.status = Status::QueryLimit; return out; }
        if (request.sequence != lastSequence_ + 1) { out.status = Status::WrongSequence; return out; }
        // Accepted attempts are consumed BEFORE memory/getters, even on error.
        // There is no same-sequence automatic retry after a failed acquisition.
        lastSequence_ = request.sequence;
        out.queryEpoch = epoch_.fetch_add(1, std::memory_order_acq_rel) + 1;
        out.callingThread = thread_;
        const auto finish = [&](Status status) { out.status = status; out.memoryReads = reads_; return out; };
        if (!cp::pointer(request.camera) || !cp::pointer(request.cameraActor) || !cp::pointer(request.world) ||
            request.camera == request.cameraActor || request.camera == request.world || request.cameraActor == request.world)
            return finish(Status::CandidateRejected);
        const std::array<Address, 3> addresses{request.camera, request.cameraActor, request.world};
        std::array<Observation, 3> first{}, second{};
        for (std::size_t i = 0; i < addresses.size(); ++i) if (!capture(addresses[i], first[i])) return finish(fault_);
        for (std::size_t i = 0; i < addresses.size(); ++i) {
            if (!capture(addresses[i], second[i])) return finish(fault_);
            if (!(first[i] == second[i])) return finish(Status::IdentityChanged);
        }
        out.candidates = first; out.candidatesComplete = true;
        for (const auto& candidate : first) if (candidate.identity.serial == 0) return finish(Status::SerialUnavailable);
        const cr::Context context{first[0].identity, first[1].identity, first[2].identity, &epoch_, out.queryEpoch, thread_};
        const auto observeView=[&](){const auto before=reads_;auto observed=viewProvider_.observe(context,nativeEngineCandidate);
            out.viewMemoryReads+=reads_-before;out.viewGetterCalls+=observed.getters;out.getterCalls+=observed.getters;return observed;};
        // Only the LoadedDiagnostic stack path supplies this native scalar in
        // production. Three independent typed snapshots, no cached capability.
        if(nativeEngineCandidate){
            out.viewBefore=observeView();
            if(out.viewBefore.status==camera_view::Status::Observed){
                out.viewConfirm=observeView();
                if(out.viewConfirm.status==camera_view::Status::Observed&&!camera_view::same(out.viewBefore.snapshot,out.viewConfirm.snapshot))
                    out.viewConfirm.status=camera_view::Status::Changed;
            }
        }
        // One bounded acquisition per function in either explicit mode.
        // Strict mode uses independent fixed literals and immutable masks.
        const auto add = acquire(context, cp::Kind::Add);
        out.addStatus = add.status; out.addTrace = add.trace; out.getterCalls += add.getterCalls;
        if (!complete(add)) return finish(postStatus(Status::ProviderRejected));
        const auto remove = acquire(context, cp::Kind::Remove);
        out.removeStatus = remove.status; out.removeTrace = remove.trace; out.getterCalls += remove.getterCalls;
        if (!complete(remove)) return finish(postStatus(Status::ProviderRejected));
        if (add.function.ownerClass != remove.function.ownerClass ||
            add.trace.ownerPackage != remove.trace.ownerPackage || add.trace.constructor != remove.trace.constructor ||
            add.cameraScope.classCount != remove.cameraScope.classCount ||
            add.cameraScope.classCount > out.cameraClasses.size()) return finish(Status::PairChanged);
        for (std::size_t i = 0; i < add.cameraScope.classCount; ++i)
            if (add.cameraScope.cameraClasses[i] != remove.cameraScope.cameraClasses[i]) return finish(Status::PairChanged);
        for (std::size_t i = 0; i < addresses.size(); ++i) {
            Observation final{};
            if (!capture(addresses[i], final)) return finish(fault_);
            if (!(first[i] == final)) return finish(Status::IdentityChanged);
        }
        if (!passive() || epoch_.load(std::memory_order_acquire) != out.queryEpoch) return finish(postStatus(Status::Cancelled));
        if(nativeEngineCandidate&&out.viewBefore.status==camera_view::Status::Observed&&out.viewConfirm.status==camera_view::Status::Observed){
            out.viewAfter=observeView();
            out.viewChainConsistent=out.viewAfter.status==camera_view::Status::Observed&&camera_view::same(out.viewBefore.snapshot,out.viewAfter.snapshot);
            if(out.viewAfter.status==camera_view::Status::Observed&&!out.viewChainConsistent)out.viewAfter.status=camera_view::Status::Changed;
        }
        if(!passive()||epoch_.load(std::memory_order_acquire)!=out.queryEpoch)return finish(postStatus(Status::Cancelled));
        out.add = add.function; out.remove = remove.function;
        out.cameraClasses = add.cameraScope.cameraClasses; out.classCount = add.cameraScope.classCount;
        out.metadataComplete = true;
        out.strictSignatureValidated = mode_ == MetadataMode::StrictLiteralSignature;
        return finish(Status::MetadataObserved);
    }
private:
    static constexpr std::size_t maximumMemoryReads = 140000;
    cr::Bindings bindings_{}; cr::Memory memory_{}; Clock clock_{}; Session nonce_{};
    std::uint64_t thread_ = 0, started_ = 0, deadline_ = 0, lastSequence_ = 0;
    std::atomic<bool> open_{false}; std::atomic<std::uint64_t> epoch_{1};
    std::atomic_flag busy_ = ATOMIC_FLAG_INIT;
    Status fault_ = Status::MetadataObserved; std::size_t reads_ = 0;
    cr::Provider provider_;
    MetadataMode mode_ = MetadataMode::RawObserved;
    camera_view::Provider viewProvider_;
    cr::Acquisition acquire(const cr::Context& context, cp::Kind kind) {
        return mode_ == MetadataMode::StrictLiteralSignature ? provider_.acquireStrictMetadata(context,kind) : provider_.acquire(context,kind);
    }
    bool passive() {
        if (!open()) { if (fault_ == Status::MetadataObserved) fault_ = Status::Cancelled; return false; }
        try {
            if (memory_.thread(memory_.user) != thread_) { fault_ = Status::WrongThread; return false; }
            const auto now = clock_.milliseconds(clock_.user);
            if (now < started_ || now >= deadline_) { fault_ = Status::Expired; close(); return false; }
        } catch (...) { fault_ = Status::MemoryUnavailable; close(); return false; }
        return true;
    }
    Status postStatus(Status fallback) { return passive() ? (fault_ == Status::MetadataObserved ? fallback : fault_) : fault_; }
    static bool guardedRead(void* user, Address at, void* out, std::size_t size) {
        auto& self = *static_cast<CandidateHost*>(user);
        if (!self.passive()) return false;
        if (++self.reads_ > maximumMemoryReads) { self.fault_ = Status::Budget; return false; }
        if (!cr::rawRead(self.memory_, at, out, size)) { self.fault_ = Status::MemoryUnavailable; return false; }
        return self.passive();
    }
    static std::uint64_t guardedThread(void* user) {
        auto& self = *static_cast<CandidateHost*>(user); return self.passive() ? self.thread_ : 0;
    }
    template<class T> bool read(Address at, T& value) { return guardedRead(this, at, &value, sizeof(value)); }
    bool capture(Address address, Observation& out) {
        out = {}; auto& id = out.identity; id.address = address;
        std::int32_t count = 0; Address chunks = 0, chunk = 0, actual = 0;
        if (!cp::pointer(address) || !read(address, id.vtable) || !read(address + 8, out.objectFlags) ||
            !read(address + 0xc, id.index) || !read(address + 0x10, id.klass) || !read(address + 0x18, id.name) ||
            !read(bindings_.objectCount(), count) || count < 1 || count > 32000000 || id.index < 0 || id.index >= count ||
            !read(bindings_.objectChunks(), chunks) || !cp::pointer(chunks) ||
            !read(chunks + static_cast<Address>(id.index / 65536) * 8, chunk) || !cp::pointer(chunk)) {
            if (fault_ == Status::MetadataObserved) fault_ = Status::CandidateRejected; return false;
        }
        const Address slot = chunk + static_cast<Address>(id.index % 65536) * 24;
        if (!read(slot, actual) || actual != address || !read(slot + 8, out.slotFlags) || !read(slot + 16, id.serial) ||
            !cp::identity(id) || (out.objectFlags & 0x18030u) || (out.slotFlags & 0x10200000u)) {
            if (fault_ == Status::MetadataObserved) fault_ = Status::CandidateRejected; return false;
        }
        return true;
    }
    bool complete(const cr::Acquisition& value) const {
        return value.metadataComplete && (mode_ == MetadataMode::StrictLiteralSignature ?
            value.status == cr::Status::ReadyReflectionOnly && value.validated.has_value() :
            value.status == cr::Status::SignaturePolicyUnavailable && !value.validated);
    }
};

inline void jsonIdentity(std::ostream& out, const cp::Identity& id) {
    out << "{\"address\":\"" << std::hex << id.address << "\",\"vtable\":\"" << id.vtable << "\",\"class\":\"" << id.klass
        << "\",\"fname_word\":\"" << id.name << "\",\"index\":" << std::dec << id.index << ",\"serial\":" << id.serial << '}';
}
inline void jsonFunction(std::ostream& out, const cp::FunctionSnapshot& f) {
    out << "{\"object\":"; jsonIdentity(out, f.object); out << ",\"owner_class\":"; jsonIdentity(out, f.ownerClass);
    out << ",\"native_entry\":\"" << std::hex << f.nativeEntry << "\",\"first_property\":\"" << f.firstProperty
        << "\",\"flags\":\"" << f.flags << "\",\"num_parms\":" << std::dec << f.numParms << ",\"parms_size\":" << f.parmsSize
        << ",\"return_offset\":" << f.returnOffset << ",\"fields\":[";
    for (std::size_t i = 0; i < f.fieldCount && i < f.fields.size(); ++i) {
        if (i) out << ',';
        const auto& p = f.fields[i];
        out << "{\"address\":\"" << std::hex << p.address << "\",\"next\":\"" << p.next << "\",\"owner_function\":\"" << p.ownerFunction
            << "\",\"fname_word\":\"" << p.name << "\",\"flags\":\"" << p.flags << "\",\"field_class\":\"" << p.type.address
            << "\",\"type_name_word\":\"" << p.type.name << "\",\"cast_flags\":\"" << p.type.castFlags
            << "\",\"offset\":" << std::dec << p.offset << ",\"size\":" << p.size << ",\"array_dim\":" << p.arrayDim << ",\"interface_class\":";
        jsonIdentity(out, p.interfaceClass); out << '}';
    }
    out << "]}";
}
inline void jsonAcquisitionTrace(std::ostream& out, const cr::AcquisitionTrace& trace) {
    out << "{\"stage\":\"" << cr::stageName(trace.stage) << "\",\"uclass\":\"" << std::hex << trace.uclass
        << "\",\"ufunction\":\"" << trace.ufunction << "\",\"camera_class\":\"" << trace.cameraClass
        << "\",\"blendable_class\":\"" << trace.blendableClass << "\",\"package_class\":\"" << trace.packageClass
        << "\",\"constructor\":\"" << trace.constructor << "\",\"function_address\":\"" << trace.functionAddress
        << "\",\"function_outer\":\"" << trace.functionOuter << "\",\"early_native_entry\":\"" << trace.earlyNativeEntry
        << "\",\"package_outer\":\"" << trace.packageOuter << "\",\"validated\":false,\"constructor_ready\":"
        << (trace.constructorReady?"true":"false") << ",\"owner_qualified\":" << (trace.ownerQualified?"true":"false")
        << ",\"cold_callbacks_may_have_occurred\":" << (trace.coldCallbacksMayHaveOccurred?"true":"false")
        << ",\"cold_calls\":" << std::dec << trace.coldCalls << ",\"expected_literal_words\":[";
    for(std::size_t i=0;i<trace.literalWords.size();++i){if(i)out<<',';out<<'"'<<std::hex<<trace.literalWords[i]<<'"';}
    out << "],\"function_identity\":";jsonIdentity(out,trace.functionIdentity);
    out << ",\"owner_identity\":";jsonIdentity(out,trace.ownerIdentity);
    out << ",\"owner_package\":";jsonIdentity(out,trace.ownerPackage);
    out << ",\"interface_package\":";jsonIdentity(out,trace.interfacePackage);
    out << ",\"observed_class_chain\":[";
    for(std::size_t i=0;i<trace.classCount&&i<trace.classChain.size();++i){if(i)out<<',';jsonIdentity(out,trace.classChain[i]);}
    out << "],\"descriptor_observations\":[";
    const std::array<const cr::FunctionObservation*,2> observations{{&trace.first,&trace.second}};
    for(std::size_t pass=0;pass<observations.size();++pass){
        if(pass)out<<',';const auto& observation=*observations[pass];
        out<<"{\"validated\":false,\"attempted\":"<<(observation.attempted?"true":"false")
            <<",\"complete\":"<<(observation.complete?"true":"false")<<",\"read_mask\":"<<std::dec<<observation.mask
            <<",\"function\":";jsonFunction(out,observation.value);out<<",\"attempted_fields\":[";
        for(std::size_t i=0;i<observation.attemptedFields&&i<observation.fields.size();++i){
            if(i)out<<',';const auto& field=observation.fields[i];const auto& p=field.value;
            out<<"{\"validated\":false,\"complete\":"<<(field.complete?"true":"false")<<",\"read_mask\":"<<std::dec<<field.mask
                <<",\"raw_array_dim\":"<<field.rawArrayDim<<",\"raw_element_size\":"<<field.rawElementSize<<",\"raw_offset\":"<<field.rawOffset
                <<",\"owner_is_object\":"<<(field.ownerIsObject?"true":"false")<<",\"address\":\""<<std::hex<<p.address
                <<"\",\"owner_variant\":\""<<field.ownerVariant<<"\",\"owner_function\":\""<<p.ownerFunction
                <<"\",\"field_class\":\""<<field.fieldClass<<"\",\"type_name_word\":\""<<p.type.name
                <<"\",\"type_cast_flags\":\""<<p.type.castFlags<<"\",\"fname_word\":\""<<p.name
                <<"\",\"flags\":\""<<p.flags<<"\",\"next\":\""<<p.next<<"\",\"interface_class_address\":\""<<field.interfaceClassAddress
                <<"\",\"interface_class\":";jsonIdentity(out,p.interfaceClass);out<<'}';
        }
        out<<"]}";
    }
    out<<"]}"<<std::dec;
}
inline std::string encodeReport(const Report& report) {
    std::ostringstream out;
    out.imbue(std::locale::classic());
    out << "{\"schema\":\"ZFPVCD1\",\"status\":\"" << statusName(report.status)
        << "\",\"current_camera_authority\":\"unavailable\",\"engine_tick_attestation\":\""
        << (report.nativeTickStackVerified?"verified_native_tick_stack_at_query":"unavailable_calling_thread_only") << '"'
        << ",\"mutation_allowed\":false,\"query_epoch_is_world_epoch\":false,\"session_hi\":\"" << std::hex << report.session.high
        << "\",\"session_lo\":\"" << report.session.low << "\",\"sequence\":" << std::dec << report.sequence
        << ",\"native_query_epoch\":" << report.queryEpoch << ",\"calling_thread\":" << report.callingThread
        << ",\"candidates_complete\":" << (report.candidatesComplete ? "true" : "false")
        << ",\"metadata_complete\":" << (report.metadataComplete ? "true" : "false")
        << ",\"strict_signature_validated\":" << (report.strictSignatureValidated ? "true" : "false")
        << ",\"native_tick_stack_verified\":" << (report.nativeTickStackVerified ? "true" : "false")
        << ",\"native_tick_stack_before\":";
    const auto stack=[&](const camera_stack::Observation& value){
        out<<"{\"status\":\""<<camera_stack::statusName(value.status)<<"\",\"frames\":"<<std::dec<<value.frames
            <<",\"modules\":"<<value.modules<<",\"reads\":"<<value.reads<<",\"os_unwinds\":"<<value.unwinds<<",\"leaf_steps\":"<<value.leaves
            <<",\"thread\":"<<value.thread<<",\"stack_low\":\""<<std::hex<<value.low<<"\",\"stack_high\":\""<<value.high
            <<"\",\"dispatcher_sp\":\""<<value.tickSP<<"\",\"dispatcher_pc\":\""<<value.tickPC
            <<"\",\"native_engine_candidate\":\""<<value.nativeEngineCandidate<<"\",\"failure_pc\":\""<<value.failurePC<<"\",\"failure_module\":\""<<value.failureModule<<"\"}"<<std::dec;
    };
    stack(report.stackBefore);out<<",\"native_tick_stack_after\":";stack(report.stackAfter);
    out<<",\"current_view_observed\":"<<(report.currentViewObserved?"true":"false")
        <<",\"view_chain_consistent\":"<<(report.viewChainConsistent?"true":"false")
        <<",\"view_observation_scope\":\"synchronous_read_only_no_lease\""
        <<",\"view_getter_calls\":"<<report.viewGetterCalls<<",\"view_memory_reads\":"<<report.viewMemoryReads
        <<",\"view_observations\":[";
    const std::array<const camera_view::Observation*,3> views{{&report.viewBefore,&report.viewConfirm,&report.viewAfter}};
    for(std::size_t i=0;i<views.size();++i){if(i)out<<',';const auto& v=*views[i];const auto& s=v.snapshot;
        const auto pc=s.objects[static_cast<std::size_t>(camera_view::Object::PlayerController)].address;
        out<<"{\"validated\":false,\"status\":\""<<camera_view::statusName(v.status)<<"\",\"field_index\":"<<static_cast<unsigned>(v.field)
            <<",\"class_trace_validated\":false,\"expected_class_index\":"<<static_cast<unsigned>(v.expectedClass)
            <<",\"class_depth\":"<<v.classDepth<<",\"last_class_object\":";jsonIdentity(out,v.classObject);
        out<<",\"last_metaclass_proof\":";jsonIdentity(out,v.metaclass);
        out
            <<",\"native_engine_candidate\":\""<<std::hex<<s.objects[static_cast<std::size_t>(camera_view::Object::Engine)].address
            <<"\",\"pc_view_slot\":\""<<(pc?s.objects[static_cast<std::size_t>(camera_view::Object::PlayerController)].vtable+0x7e8:0)
            <<"\",\"pc_view_implementation\":\""<<s.viewImplementation<<"\",\"selected_target\":\""<<s.selectedTarget
            <<"\",\"current_target\":\""<<s.currentTarget<<"\",\"pending_target\":\""<<s.pendingTarget<<"\",\"objects\":[";
        for(std::size_t j=0;j<s.objects.size();++j){if(j)out<<',';jsonIdentity(out,s.objects[j]);}
        out<<"],\"properties\":[";
        for(std::size_t j=0;j<s.properties.size();++j){if(j)out<<',';const auto& p=s.properties[j];
            out<<"{\"validated\":false,\"address\":\""<<std::hex<<p.address<<"\",\"owner\":\""<<p.owner
                <<"\",\"fname_word\":\""<<p.name<<"\",\"type\":\""<<p.type.address<<"\",\"type_name\":\""<<p.type.name
                <<"\",\"type_cast_flags\":\""<<p.type.castFlags<<"\",\"flags\":\""<<p.flags<<"\",\"declared\":\""<<p.declared
                <<"\",\"inner\":\""<<p.inner<<"\",\"offset\":"<<std::dec<<p.offset<<",\"size\":"<<p.size<<",\"dimension\":"<<p.dim<<",\"owner_size\":"<<p.ownerSize<<'}';
        }
        out<<"],\"getters\":"<<std::dec<<v.getters<<",\"read_attempts\":"<<v.reads<<'}';
    }out<<']';
    out
        << ",\"add_provider_status\":" << static_cast<unsigned>(report.addStatus)
        << ",\"remove_provider_status\":" << static_cast<unsigned>(report.removeStatus)
        << ",\"add_acquisition\":";
    jsonAcquisitionTrace(out, report.addTrace);
    out << ",\"remove_acquisition\":"; jsonAcquisitionTrace(out, report.removeTrace);
    out << ",\"getter_calls\":" << report.getterCalls << ",\"memory_reads\":" << report.memoryReads
        << ",\"memory_reads_include_stack\":" << (report.memoryReadsIncludeStack?"true":"false")
        << ",\"metadata_memory_reads\":" << report.metadataMemoryReads << ",\"candidates\":[";
    if (report.candidatesComplete) for (std::size_t i = 0; i < report.candidates.size(); ++i) {
        if (i) out << ',';
        out << "{\"identity\":"; jsonIdentity(out, report.candidates[i].identity);
        out << ",\"object_flags\":\"" << std::hex << report.candidates[i].objectFlags << "\",\"slot_flags\":\""
            << report.candidates[i].slotFlags << "\"}" << std::dec;
    }
    out << "]";
    if (report.metadataComplete && report.status == Status::MetadataObserved) {
        out << ",\"camera_classes\":[";
        for (std::size_t i = 0; i < report.classCount && i < report.cameraClasses.size(); ++i) {
            if (i) out << ','; jsonIdentity(out, report.cameraClasses[i]);
        }
        out << "],\"add\":"; jsonFunction(out, report.add); out << ",\"remove\":"; jsonFunction(out, report.remove);
    }
    out << "}\n"; return out.str();
}

// Only an owning GetModuleHandleEx reference is acceptable for production.
// It never loads a target module, and is released after Provider destruction.
struct ModuleApi {
    void* user = nullptr;
    bool (*retainLoaded)(void*, const wchar_t*, Address&) = nullptr;
    void (*release)(void*, Address) = nullptr;
};
class RetainedModules {
public:
    explicit RetainedModules(ModuleApi api) : api_(api) {}
    ~RetainedModules() { reset(); }
    RetainedModules(const RetainedModules&) = delete;
    RetainedModules& operator=(const RetainedModules&) = delete;
    bool acquire() {
        if (game_ || runtime_ || !api_.retainLoaded || !api_.release) return false;
        if (!api_.retainLoaded(api_.user, L"Stalker2-Win64-Shipping.exe", game_) || !game_) { reset(); return false; }
        if (!api_.retainLoaded(api_.user, L"UE4SS.dll", runtime_) || !runtime_) { reset(); return false; }
        return true;
    }
    Address game() const { return game_; }
    Address runtime() const { return runtime_; }
private:
    ModuleApi api_{}; Address game_ = 0, runtime_ = 0;
    void reset() noexcept {
        if (runtime_) { api_.release(api_.user, runtime_); runtime_ = 0; }
        if (game_) { api_.release(api_.user, game_); game_ = 0; }
    }
};
} // namespace zonefpv::camera_diagnostic
