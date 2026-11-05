#pragma once
// Cold metadata initialization ONLY. Fixed literal lookup can intern FNames.
// No material/camera mutation, ProcessEvent, GC/root call or interface packing.
// Final runtime flag masks are a strict constructor-derived candidate: any
// mismatch rejects. This is not an EngineTick/current-camera authority provider.
#include "native_camera_reflection_provider.h"

namespace zonefpv::camera_cold_signature {
namespace cr = camera_reflection;
namespace cp = camera_prototype;
using cr::Address;
enum class Status {
    ReadyStrictMetadataOnly, Unavailable, WrongExport, WrongBytes, Reentry,
    WrongContext, ConstructorUnavailable, RawMetadataUnavailable, LookupFailed, LiteralFieldMismatch,
    NumberedName, NameCollision, MetadataChanged, StrictFlagsRejected
};
constexpr char lookupExport[] = "?GetPropertyByName@UObject@Unreal@RC@@QEAAPEAVFProperty@23@PEB_W@Z";
constexpr Address lookupRva = 0x3605a0;
constexpr std::array<unsigned char, 32> lookupBytes{{
    0x40,0x53,0x48,0x83,0xec,0x20,0x33,0xc0,0x48,0x8b,0xd9,0x38,0x05,0x57,0x62,0xc0,
    0x00,0x48,0x89,0x44,0x24,0x40,0x74,0x11,0x41,0xb8,0x01,0x00,0x00,0x00,0x48,0x8d
}};
struct BindResult;
class LookupBinding {
public:
    bool ready() const { return function_ != 0 && runtime_ != 0; }
#ifdef ZFPV_CAMERA_REFLECTION_TEST
    static LookupBinding fixture(Address function, Address runtime) { LookupBinding b; b.function_ = function; b.runtime_ = runtime; return b; }
#endif
private:
    Address function_ = 0, runtime_ = 0;
    friend struct BindResult;
    friend BindResult bind(const cr::Bindings&, cr::Memory, cr::Resolver, void*);
    friend class Provider;
};
struct BindResult { Status status = Status::Unavailable; LookupBinding binding{}; };
inline BindResult bind(const cr::Bindings& base, cr::Memory memory, cr::Resolver resolver, void* user) {
    BindResult out;
    if (!base.ready() || !resolver) return out;
    Address found = 0;
    try { found = resolver(user, base.runtime(), lookupExport); } catch (...) { return out; }
    if (found != base.runtime() + lookupRva) { out.status = Status::WrongExport; return out; }
    std::array<unsigned char, 32> bytes{};
    if (!cr::rawRead(memory, found, bytes.data(), bytes.size()) || bytes != lookupBytes) {
        out.status = Status::WrongBytes; return out;
    }
    out.binding.function_ = found;
    out.binding.runtime_ = base.runtime();
    out.status = Status::ReadyStrictMetadataOnly;
    return out;
}
struct Result {
    Status status = Status::Unavailable;
    cr::SignaturePolicy policy{};
    cr::Acquisition metadata{};
    std::size_t lookupCalls = 0, acquisitionCalls = 0;
    // No reusable mutation lease; caller must renew context and metadata.
    bool coldNameInterningMayHaveOccurred = false;
    bool mutationAllowed = false;
};

class Provider {
public:
    Provider(cr::Bindings base, LookupBinding lookup, cr::Memory memory)
        : base_(base), lookup_(lookup), memory_(memory), reflection_(base, memory) {}
    Result acquire(cr::Context context, cp::Kind kind) {
        Result out;
        if (!base_.ready() || !lookup_.ready() || lookup_.runtime_ != base_.runtime()) return out;
        if (busy_.test_and_set(std::memory_order_acquire)) { out.status = Status::Reentry; return out; }
        struct Guard { std::atomic_flag& f; ~Guard() { f.clear(std::memory_order_release); } } guard{busy_};
        if (!current(context) || (kind != cp::Kind::Add && kind != cp::Kind::Remove)) {
            out.status = Status::WrongContext; return out;
        }
        Address constructor = 0;
        if (!constructorState(constructor)) { out.status = Status::ConstructorUnavailable; return out; }
        ++out.acquisitionCalls;
        // Frozen reflection acquisition itself uses a wchar function lookup.
        out.coldNameInterningMayHaveOccurred = true;
        const auto first = reflection_.acquire(context, kind);
        if (!rawComplete(first)) { out.status = Status::RawMetadataUnavailable; return out; }
        Address interfaceField = 0, weightField = 0;
        const auto lookup = [&](const wchar_t* text, Address& address) {
            // Renew exact function+dynamic context immediately BEFORE the only
            // name-interning call, not solely after it has touched metadata.
            if (!current(context) || !sameObject(first.function.object)) {
                out.status = Status::WrongContext; return false;
            }
            if (!constructorCurrent(constructor)) { out.status = Status::ConstructorUnavailable; return false; }
            const void* value = nullptr;
            ++out.lookupCalls;
            out.coldNameInterningMayHaveOccurred = true;
            if (!cr::callGetter(lookup_.function_, value,
                    reinterpret_cast<const void*>(first.function.object.address), text)) {
                out.status = Status::LookupFailed; return false;
            }
            address = reinterpret_cast<Address>(value);
            if (!current(context) || !sameObject(first.function.object)) {
                out.status = Status::WrongContext; return false;
            }
            if (!constructorCurrent(constructor)) { out.status = Status::ConstructorUnavailable; return false; }
            if (!cp::pointer(address)) { out.status = Status::LookupFailed; return false; }
            return true;
        };
        if (!lookup(L"InBlendableObject", interfaceField) ||
            (kind == cp::Kind::Add && !lookup(L"InWeight", weightField))) return out;
        if (kind == cp::Kind::Add && interfaceField == weightField) { out.status = Status::NameCollision; return out; }
        const auto* interface = field(first.function, interfaceField);
        const auto* weight = kind == cp::Kind::Add ? field(first.function, weightField) : nullptr;
        if (!interface || (kind == cp::Kind::Add && !weight) ||
            interface->ownerFunction != first.function.object.address || interface->size != 16 ||
            (weight && (weight->ownerFunction != first.function.object.address || weight->size != 4))) {
            out.status = Status::LiteralFieldMismatch; return out;
        }
        // GetPropertyByName compares comparison-index only. Independently
        // reject nonzero FName Number; never infer the expected word from an
        // unknown field or stringify through the unsafe target export.
        if (!plain(interface->name) || (weight && !plain(weight->name))) {
            out.status = Status::NumberedName; return out;
        }
        if (weight && interface->name == weight->name) { out.status = Status::NameCollision; return out; }
        cr::SignaturePolicy candidate{true, interface->name, weight ? weight->name : 0,
            {0x04020401, 0x04020401},
            {0x001c001040000280ull, 0x001c001040000280ull},
            {0x0018001040000280ull, 0x0018001040000280ull}};
        if (!constructorCurrent(constructor)) { out.status = Status::ConstructorUnavailable; return out; }
        ++out.acquisitionCalls;
        auto second = reflection_.acquire(context, kind, candidate);
        if (!constructorCurrent(constructor)) { out.status = Status::ConstructorUnavailable; return out; }
        if (!second.metadataComplete || !cp::sameDescriptor(first.function, second.function) || !current(context)) {
            out.status = Status::MetadataChanged; return out;
        }
        if (second.status != cr::Status::ReadyReflectionOnly || !second.validated) {
            out.status = Status::StrictFlagsRejected; return out;
        }
        out.policy = candidate;
        out.metadata = second;
        out.status = Status::ReadyStrictMetadataOnly;
        return out;
    }
private:
    cr::Bindings base_{}; LookupBinding lookup_{}; cr::Memory memory_{};
    cr::Provider reflection_;
    std::atomic_flag busy_ = ATOMIC_FLAG_INIT;
    bool constructorState(Address& pointer) const {
        std::uint8_t ready = 0;
        return cr::rawRead(memory_, base_.runtime() + 0xf66808, ready) && ready == 1 &&
            cr::rawRead(memory_, base_.runtime() + 0xf667f0, pointer) && cp::codePointer(pointer);
    }
    bool constructorCurrent(Address expected) const {
        Address pointer = 0;
        return constructorState(pointer) && pointer == expected;
    }
    static bool rawComplete(const cr::Acquisition& a) {
        return a.status == cr::Status::SignaturePolicyUnavailable && a.metadataComplete;
    }
    static bool plain(std::uint64_t name) { return (name >> 32) == 0 && static_cast<std::uint32_t>(name) != 0; }
    static const cp::PropertySnapshot* field(const cp::FunctionSnapshot& function, Address address) {
        if (function.fieldCount > function.fields.size()) return nullptr;
        for (std::size_t i = 0; i < function.fieldCount; ++i)
            if (function.fields[i].address == address) return &function.fields[i];
        return nullptr;
    }
    bool sameObject(const cp::Identity& identity, bool dynamic = false) const {
        if (!cp::identity(identity, dynamic)) return false;
        Address vtable = 0, klass = 0; std::uint64_t name = 0;
        std::int32_t index = -1, serial = -1, count = 0; std::uint32_t flags = 0, itemFlags = 0;
        Address chunks = 0, chunk = 0, slot = 0;
        const auto at = identity.address;
        if (!cr::rawRead(memory_, at, vtable) || !cr::rawRead(memory_, at + 8, flags) ||
            !cr::rawRead(memory_, at + 0xc, index) || !cr::rawRead(memory_, at + 0x10, klass) ||
            !cr::rawRead(memory_, at + 0x18, name) || index != identity.index ||
            !cr::rawRead(memory_, base_.objectCount(), count) || count < 1 || count > 32000000 || index < 0 || index >= count ||
            !cr::rawRead(memory_, base_.objectChunks(), chunks) || !cp::pointer(chunks) ||
            !cr::rawRead(memory_, chunks + (static_cast<Address>(index) / 65536) * 8, chunk) || !cp::pointer(chunk)) return false;
        const auto item = chunk + (static_cast<Address>(index) % 65536) * 24;
        if (!cr::rawRead(memory_, item, slot) || !cr::rawRead(memory_, item + 8, itemFlags) ||
            !cr::rawRead(memory_, item + 16, serial)) return false;
        // Same exact masks as frozen reflection provider; reject templates for
        // dynamic context and unavailable/pending/unreachable native objects.
        return vtable == identity.vtable && klass == identity.klass && name == identity.name &&
            serial == identity.serial && slot == at && !(flags & 0x18000u) &&
            !(itemFlags & 0x10200000u) && (!dynamic || !(flags & 0x30u));
    }
    bool current(const cr::Context& context) const {
        if (!context.epoch || !context.expectedEpoch || !context.expectedThread || !memory_.thread ||
            context.epoch->load(std::memory_order_acquire) != context.expectedEpoch) return false;
        std::uint64_t thread = 0;
        try { thread = memory_.thread(memory_.user); } catch (...) { return false; }
        return thread == context.expectedThread && sameObject(context.camera, true) &&
            sameObject(context.cameraActor, true) && sameObject(context.world, true) &&
            context.epoch->load(std::memory_order_acquire) == context.expectedEpoch;
    }
};
} // namespace zonefpv::camera_cold_signature
