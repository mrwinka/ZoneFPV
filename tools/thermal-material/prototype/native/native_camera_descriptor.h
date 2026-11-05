#pragma once
// Tools-only, portable validation/packing kernel. Nothing here reads a UObject,
// resolves an export, acquires a GC pin or manufactures an interface pointer.
// Every snapshot and the two interface words must come from a trusted provider.
#include <array>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <cmath>
#include <limits>
#include <optional>

namespace zonefpv::camera_prototype {
static_assert(sizeof(float) == 4 && std::numeric_limits<float>::is_iec559, "Parameter fixture requires IEEE754 float32");
static_assert(sizeof(std::uint64_t) == 8, "Parameter fixture requires uint64 words");
constexpr std::size_t maxParameters = 4;
constexpr std::size_t maxParameterBytes = 256;
constexpr std::uint32_t nativeFlag = 0x400;
constexpr std::uint64_t parmFlag = 0x80;
constexpr std::uint64_t outParmFlag = 0x100;
constexpr std::uint64_t returnParmFlag = 0x400;
constexpr std::uint64_t referenceParmFlag = 0x8000000;

enum class Kind { Add, Remove };
enum class Action { Add, Quench, Remove };
enum class Outcome { Rejected, DispatchedUnverified, Verified };
enum class Error {
    None, BadContract, BadIdentity, BadFunction, BadOwner, BadFlags, BadArity,
    BadReturn, BadRegion, BadChain, BadType, BadInterface, BadParameterName,
    BadWeight, BadScope, WrongLease, MissingProvider, Reentry, Replay, NoCleanupDebt, UncertainPriorCall,
    CleanupLimit, Abandoned, DispatchException, PostcheckException,
    PostcheckFailed, BufferChanged
};

struct Identity {
    std::uint64_t address = 0, vtable = 0, klass = 0, name = 0;
    std::int32_t index = -1, serial = -1;
};
inline bool operator==(const Identity& a, const Identity& b) {
    return a.address == b.address && a.vtable == b.vtable && a.klass == b.klass &&
        a.name == b.name && a.index == b.index && a.serial == b.serial;
}
inline bool operator!=(const Identity& a, const Identity& b) { return !(a == b); }
inline bool pointer(std::uint64_t p) { return p >= 0x10000 && p < 0x800000000000ull && (p & 7) == 0; }
inline bool codePointer(std::uint64_t p) { return p >= 0x10000 && p < 0x800000000000ull; }
inline bool identity(const Identity& i, bool dynamic = false) {
    return pointer(i.address) && pointer(i.vtable) && pointer(i.klass) && i.name != 0 &&
        i.index >= 0 && (dynamic ? i.serial > 0 : i.serial >= 0);
}
// FFieldClass is not a UObject. These are supplied exact type identifiers,
// deliberately distinct from UObject identity and from a property's byte size.
struct TypeIdentity { std::uint64_t address = 0, name = 0, castFlags = 0; };
inline bool operator==(const TypeIdentity& a, const TypeIdentity& b) {
    return a.address == b.address && a.name == b.name && a.castFlags == b.castFlags;
}
inline bool typeIdentity(const TypeIdentity& t) { return pointer(t.address) && t.name != 0 && t.castFlags != 0; }
struct FlagPolicy { std::uint64_t required = 0, allowed = 0; };
inline bool flags(std::uint64_t value, FlagPolicy policy) {
    return (policy.required & ~policy.allowed) == 0 && (value & policy.required) == policy.required &&
        (value & ~policy.allowed) == 0;
}

struct PropertySnapshot {
    std::uint64_t address = 0, next = 0, ownerFunction = 0, name = 0;
    TypeIdentity type{};
    Identity interfaceClass{};
    std::uint64_t flags = 0;
    std::uint32_t offset = 0, size = 0, arrayDim = 0;
};
struct FunctionSnapshot {
    Identity object{}, ownerClass{};
    std::uint64_t nativeEntry = 0, firstProperty = 0;
    std::uint32_t flags = 0, numParms = 0, parmsSize = 0, returnOffset = 0;
    std::size_t fieldCount = 0;
    std::array<PropertySnapshot, maxParameters> fields{};
};
struct Contract {
    Kind kind = Kind::Add;
    Identity function{}, ownerClass{}, interfaceClass{};
    std::uint64_t nativeEntry = 0, blendableName = 0, weightName = 0;
    TypeIdentity interfaceType{}, floatType{};
    FlagPolicy functionFlags{}, interfaceFlags{}, weightFlags{};
};
struct ScopeSnapshot {
    Identity camera{}, mid{}, cameraActor{}, world{}, midOuter{};
    std::uint64_t cameraOwner = 0, cameraWorld = 0, materialOuter = 0;
    std::uint64_t leaseToken = 0, epoch = 0, generation = 0, thread = 0, now = 0;
    bool engineTick = false, worldTearingDown = true, cameraTemplate = true, midTemplate = true;
    std::size_t classCount = 0;
    std::array<Identity, 16> cameraClasses{};
};
struct Lease {
    ScopeSnapshot captured{};
    std::uint64_t expiresAt = 0;
};
inline bool sameLease(const Lease& a, const Lease& b) {
    const auto& x = a.captured; const auto& y = b.captured;
    if (a.expiresAt != b.expiresAt || x.leaseToken != y.leaseToken || x.epoch != y.epoch ||
        x.generation != y.generation || x.thread != y.thread || x.now != y.now ||
        x.camera != y.camera || x.mid != y.mid || x.cameraActor != y.cameraActor ||
        x.world != y.world || x.midOuter != y.midOuter || x.cameraOwner != y.cameraOwner ||
        x.cameraWorld != y.cameraWorld || x.materialOuter != y.materialOuter ||
        x.classCount != y.classCount || x.classCount > x.cameraClasses.size()) return false;
    for (std::size_t i = 0; i < x.classCount; ++i) if (x.cameraClasses[i] != y.cameraClasses[i]) return false;
    return true;
}
inline bool scopeCurrent(const Lease& lease, const ScopeSnapshot& s) {
    const auto& c = lease.captured;
    if (!s.engineTick || !c.engineTick || s.worldTearingDown || s.cameraTemplate || s.midTemplate ||
        !c.leaseToken || !c.epoch || !c.generation || !c.thread || s.now < c.now || s.now >= lease.expiresAt ||
        s.leaseToken != c.leaseToken || s.epoch != c.epoch || s.generation != c.generation || s.thread != c.thread ||
        !identity(c.camera, true) || !identity(c.mid, true) || !identity(c.cameraActor, true) ||
        !identity(c.world, true) || !identity(c.midOuter, true) ||
        s.camera != c.camera || s.mid != c.mid || s.cameraActor != c.cameraActor || s.world != c.world || s.midOuter != c.midOuter ||
        s.cameraOwner != c.cameraActor.address || s.cameraWorld != c.world.address || s.materialOuter != c.midOuter.address ||
        !s.classCount || s.classCount > s.cameraClasses.size() || s.classCount != c.classCount ||
        s.cameraClasses[0].address != s.camera.klass) return false;
    for (std::size_t i = 0; i < s.classCount; ++i) {
        if (!identity(s.cameraClasses[i]) || s.cameraClasses[i] != c.cameraClasses[i]) return false;
        for (std::size_t j = 0; j < i; ++j) if (s.cameraClasses[i].address == s.cameraClasses[j].address) return false;
    }
    return true;
}

struct Validation;
class ValidatedFunction {
public:
    ValidatedFunction(const ValidatedFunction&) = default;
    Kind kind() const { return kind_; }
    std::uint32_t size() const { return size_; }
    std::uint32_t interfaceOffset() const { return interfaceOffset_; }
    std::uint32_t weightOffset() const { return weightOffset_; }
    const Identity& object() const { return object_; }
    const Identity& interfaceClass() const { return interfaceClass_; }
private:
    ValidatedFunction() = default;
    Kind kind_ = Kind::Add;
    Identity object_{};
    Identity interfaceClass_{};
    std::uint32_t size_ = 0, interfaceOffset_ = 0, weightOffset_ = 0;
    friend struct Validation;
    friend Validation validate(const Contract&, const FunctionSnapshot&, const ScopeSnapshot&);
};
struct Validation { Error error = Error::None; std::optional<ValidatedFunction> function{}; };
inline Validation validate(const Contract& c, const FunctionSnapshot& f, const ScopeSnapshot& s) {
    const auto reject = [](Error e) { return Validation{e, std::nullopt}; };
    if ((c.kind != Kind::Add && c.kind != Kind::Remove) || !identity(c.function) || !identity(c.ownerClass) || !identity(c.interfaceClass) ||
        !codePointer(c.nativeEntry) || !c.blendableName || (c.kind == Kind::Add && (!c.weightName || c.weightName == c.blendableName)) ||
        !typeIdentity(c.interfaceType) || !typeIdentity(c.floatType) || c.interfaceType == c.floatType ||
        (c.functionFlags.required & nativeFlag) == 0 || (c.interfaceFlags.required & parmFlag) == 0 ||
        (c.weightFlags.required & parmFlag) == 0) return reject(Error::BadContract);
    if (!identity(f.object) || f.object != c.function) return reject(Error::BadIdentity);
    if (f.nativeEntry != c.nativeEntry) return reject(Error::BadFunction);
    if (f.ownerClass != c.ownerClass || !s.classCount || s.classCount > s.cameraClasses.size()) return reject(Error::BadOwner);
    bool ownerFound = false;
    for (std::size_t i = 0; i < s.classCount; ++i) if (s.cameraClasses[i] == c.ownerClass) ownerFound = true;
    if (!ownerFound) return reject(Error::BadOwner);
    if ((f.flags & 0x2000u) || !flags(f.flags, c.functionFlags)) return reject(Error::BadFlags);
    const std::size_t arity = c.kind == Kind::Add ? 2 : 1;
    if (f.numParms != arity || f.fieldCount != arity) return reject(Error::BadArity);
    if (f.returnOffset != 0xffff) return reject(Error::BadReturn);
    if (!f.parmsSize || f.parmsSize > maxParameterBytes) return reject(Error::BadRegion);
    std::array<std::uint64_t, maxParameters> seen{};
    std::array<const PropertySnapshot*, maxParameters> ordered{};
    std::uint64_t next = f.firstProperty;
    bool foundInterface = false, foundWeight = false;
    ValidatedFunction out;
    out.kind_ = c.kind; out.object_ = f.object; out.interfaceClass_ = c.interfaceClass; out.size_ = f.parmsSize;
    for (std::size_t i = 0; i < arity; ++i) {
        if (!pointer(next)) return reject(Error::BadChain);
        for (std::size_t j = 0; j < i; ++j) if (seen[j] == next) return reject(Error::BadChain);
        const PropertySnapshot* p = nullptr;
        for (std::size_t j = 0; j < f.fieldCount; ++j) if (f.fields[j].address == next) {
            if (p) return reject(Error::BadChain);
            p = &f.fields[j];
        }
        if (!p || p->ownerFunction != f.object.address) return reject(Error::BadChain);
        seen[i] = next; ordered[i] = p;
        if (p->arrayDim != 1 || !p->size || p->offset > f.parmsSize || p->size > f.parmsSize - p->offset) return reject(Error::BadRegion);
        if (p->flags & (outParmFlag | returnParmFlag | referenceParmFlag)) return reject(Error::BadFlags);
        if (p->name == c.blendableName) {
            if (foundInterface || !(p->type == c.interfaceType)) return reject(Error::BadType);
            if (p->size != 16 || p->offset % 8 || p->interfaceClass != c.interfaceClass) return reject(Error::BadInterface);
            if (!flags(p->flags, c.interfaceFlags)) return reject(Error::BadFlags);
            foundInterface = true; out.interfaceOffset_ = p->offset;
        } else if (c.kind == Kind::Add && p->name == c.weightName) {
            if (foundWeight || !(p->type == c.floatType) || p->size != 4 || p->offset % 4) return reject(Error::BadType);
            if (!flags(p->flags, c.weightFlags)) return reject(Error::BadFlags);
            foundWeight = true; out.weightOffset_ = p->offset;
        } else return reject(Error::BadParameterName);
        next = p->next;
    }
    if (next || !foundInterface || (c.kind == Kind::Add && !foundWeight)) return reject(Error::BadChain);
    for (std::size_t i = 0; i < arity; ++i) for (std::size_t j = i + 1; j < arity; ++j) {
        const auto& a = *ordered[i]; const auto& b = *ordered[j];
        if (a.offset < b.offset + b.size && b.offset < a.offset + a.size) return reject(Error::BadRegion);
    }
    return {Error::None, out};
}

inline bool sameDescriptor(const FunctionSnapshot& a, const FunctionSnapshot& b) {
    if (a.object != b.object || a.ownerClass != b.ownerClass || a.nativeEntry != b.nativeEntry ||
        a.firstProperty != b.firstProperty || a.flags != b.flags || a.numParms != b.numParms ||
        a.parmsSize != b.parmsSize || a.returnOffset != b.returnOffset || a.fieldCount != b.fieldCount || a.fieldCount > maxParameters) return false;
    for (std::size_t i = 0; i < a.fieldCount; ++i) {
        const auto& x = a.fields[i]; const auto& y = b.fields[i];
        if (x.address != y.address || x.next != y.next || x.ownerFunction != y.ownerFunction || x.name != y.name ||
            !(x.type == y.type) || x.interfaceClass != y.interfaceClass || x.flags != y.flags ||
            x.offset != y.offset || x.size != y.size || x.arrayDim != y.arrayDim) return false;
    }
    return true;
}
struct InterfaceValue {
    Identity object{};
    Identity interfaceClass{};
    std::array<std::uint64_t, 2> words{};
    bool providerVerified = false;
};
class Parameters {
public:
    Parameters() { bytes_.fill(0); for (std::size_t i = 0; i < guardSize; ++i) { bytes_[i] = 0xa5; bytes_[guardSize + maxParameterBytes + i] = 0x5a; } }
    unsigned char* data() { return bytes_.data() + guardSize; }
    const unsigned char* data() const { return bytes_.data() + guardSize; }
    bool unchanged(const Parameters& other) const { return bytes_ == other.bytes_; }
    bool guardsIntact() const {
        for (std::size_t i = 0; i < guardSize; ++i) if (bytes_[i] != 0xa5 || bytes_[guardSize + maxParameterBytes + i] != 0x5a) return false;
        return true;
    }
private:
    static constexpr std::size_t guardSize = 16;
    alignas(16) std::array<unsigned char, maxParameterBytes + guardSize * 2> bytes_{};
};
inline Error pack(const ValidatedFunction& f, const Identity& expectedMID, const InterfaceValue& v, float weight, Parameters& output) {
    if (!v.providerVerified || !identity(v.object, true) || v.object != expectedMID || v.interfaceClass != f.interfaceClass() ||
        v.words[0] != expectedMID.address || !pointer(v.words[1])) return Error::MissingProvider;
    if (f.kind() == Kind::Add && (!std::isfinite(weight) || weight < 0 || weight > 1)) return Error::BadWeight;
    output = Parameters{};
    std::memcpy(output.data() + f.interfaceOffset(), v.words.data(), 16);
    if (f.kind() == Kind::Add) std::memcpy(output.data() + f.weightOffset(), &weight, 4);
    return Error::None;
}

struct Request { Action action = Action::Add; std::uint64_t sequence = 0; float weight = 0; };
struct State {
    std::uint64_t lastSequence = 0, dispatchAttempts = 0;
    unsigned cleanupAttempts = 0;
    bool cleanupDebt = false, uncertain = false, inFlight = false, abandoned = false;
    bool leaseBound = false;
    Lease boundLease{};
};
struct Result { Outcome outcome = Outcome::Rejected; Error error = Error::None; bool cleanupDebt = false; };
struct DispatchCall { std::uint64_t camera = 0, function = 0; unsigned char* parameters = nullptr; std::uint32_t size = 0; };
struct PostSnapshot { ScopeSnapshot scope{}; FunctionSnapshot function{}; bool operationVerified = false; };
using Dispatcher = void(*)(void*, const DispatchCall&);
using Postcheck = PostSnapshot(*)(void*);
inline void abandon(State& state) { state.abandoned = true; }

inline Result invoke(const Contract& suppliedContract, const FunctionSnapshot& suppliedFunction, const Lease& suppliedLease,
    const ScopeSnapshot& suppliedCurrent, const InterfaceValue& value, const Request& suppliedRequest, State& state,
    Dispatcher dispatch, Postcheck postcheck, void* user) {
    // Caller-owned snapshots may be changed by reentrant engine callbacks.
    // Seal the transaction inputs by value before invoking either provider.
    const Contract contract = suppliedContract;
    const FunctionSnapshot function = suppliedFunction;
    const Lease lease = suppliedLease;
    const ScopeSnapshot current = suppliedCurrent;
    const Request request = suppliedRequest;
    const auto reject = [&](Error error) { return Result{Outcome::Rejected, error, state.cleanupDebt}; };
    if (state.abandoned) return reject(Error::Abandoned);
    if (state.inFlight) return reject(Error::Reentry);
    if (state.leaseBound && !sameLease(state.boundLease, lease)) return reject(Error::WrongLease);
    if (!request.sequence || request.sequence <= state.lastSequence) return reject(Error::Replay);
    if (!scopeCurrent(lease, current)) return reject(Error::BadScope);
    if ((request.action != Action::Add && request.action != Action::Quench && request.action != Action::Remove) ||
        (request.action == Action::Remove) != (contract.kind == Kind::Remove) ||
        (request.action != Action::Add && request.weight != 0)) return reject(Error::BadContract);
    if (request.action == Action::Add && state.uncertain) return reject(Error::UncertainPriorCall);
    const bool cleanup = request.action != Action::Add;
    if (cleanup && (!state.leaseBound || !state.cleanupDebt)) return reject(Error::NoCleanupDebt);
    if (cleanup && state.cleanupAttempts >= 2) return reject(Error::CleanupLimit);
    if (!dispatch || !postcheck) return reject(Error::MissingProvider);
    const auto validated = validate(contract, function, current);
    if (!validated.function) return reject(validated.error);
    Parameters parameters;
    const auto packed = pack(*validated.function, lease.captured.mid, value, request.weight, parameters);
    if (packed != Error::None) return reject(packed);
    const Parameters original = parameters;
    // Set all intent/debt before the callback. One invocation dispatches at most
    // once. An exception, failed postcheck or lost epoch never triggers a retry.
    state.inFlight = true; state.cleanupDebt = true; state.uncertain = true;
    if (!state.leaseBound) { state.boundLease = lease; state.leaseBound = true; }
    state.lastSequence = request.sequence; ++state.dispatchAttempts;
    if (cleanup) ++state.cleanupAttempts;
    struct FlightGuard { State& state; ~FlightGuard() { state.inFlight = false; } } guard{state};
    try { dispatch(user, {current.camera.address, function.object.address, parameters.data(), validated.function->size()}); }
    catch (...) { return {Outcome::DispatchedUnverified, Error::DispatchException, true}; }
    if (state.abandoned) return {Outcome::DispatchedUnverified, Error::Abandoned, true};
    if (!parameters.guardsIntact() || !parameters.unchanged(original)) return {Outcome::DispatchedUnverified, Error::BufferChanged, true};
    PostSnapshot after;
    try { after = postcheck(user); }
    catch (...) { return {Outcome::DispatchedUnverified, Error::PostcheckException, true}; }
    if (state.abandoned) return {Outcome::DispatchedUnverified, Error::Abandoned, true};
    if (!parameters.guardsIntact() || !parameters.unchanged(original)) return {Outcome::DispatchedUnverified, Error::BufferChanged, true};
    if (!scopeCurrent(lease, after.scope) || after.scope.now < current.now || !sameDescriptor(function, after.function) ||
        !validate(contract, after.function, after.scope).function || !after.operationVerified)
        return {Outcome::DispatchedUnverified, Error::PostcheckFailed, true};
    state.uncertain = false;
    if (request.action == Action::Remove) { state.cleanupDebt = false; state.cleanupAttempts = 0; }
    return {Outcome::Verified, Error::None, state.cleanupDebt};
}
} // namespace zonefpv::camera_prototype
