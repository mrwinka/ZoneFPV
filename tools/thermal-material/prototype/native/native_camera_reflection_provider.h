#pragma once
// Source-only reflection acquisition. Production bindings are made only for
// already-loaded, fingerprinted modules. This file contains no dispatch,
// LoadLibrary, GC/root setter, UObject writer or interface-value marshaller.
#include "native_camera_descriptor.h"
#include "ue4ss_camera_getter_profile.h"
#include "native_updated_game_profile.h"
#include "native_camera_owner_proof.h"
#include <atomic>
#include <utility>
#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#define ZFPV_GETTER_CALL __fastcall
#else
#define ZFPV_GETTER_CALL
#endif

namespace zonefpv::camera_reflection {
static_assert(sizeof(std::uintptr_t) == 8, "Only the profiled x64 ABI is supported");
namespace cp = camera_prototype;
using Address = std::uintptr_t;
using Resolver = Address(*)(void*, Address, const char*);
struct Memory {
    void* user = nullptr;
    bool (*read)(void*, Address, void*, std::size_t) = nullptr;
    std::uint64_t (*thread)(void*) = nullptr;
};
enum class Status {
    ReadyReflectionOnly, Unbound, BadModule, MissingExport, WrongExport,
    WrongBytes, MissingContext, WrongThreadOrEpoch, MemoryUnavailable,
    ObjectUnavailable, IdentityChanged, GetterUnavailable, Reentry, Budget,
    WrongClass, WrongOwner, WrongNativeEntry, BadChain, BadType,
    BadShape, DescriptorChanged, SignaturePolicyUnavailable, SignatureRejected,
    OwnerBindingUnavailable, ConstructorUnavailable, LiteralUnavailable, WrongQualifiedOwner
};
inline bool rawRead(Memory m, Address at, void* out, std::size_t size) {
    if (!m.read || !out || !size || size > 512 || at < 0x10000 || at >= 0x800000000000ull ||
        size > 0x800000000000ull - at) return false;
    try { return m.read(m.user, at, out, size); } catch (...) { return false; }
}
template<class T> bool rawRead(Memory m, Address at, T& out) { return rawRead(m, at, &out, sizeof(out)); }
struct BindingResult;
class Bindings {
public:
    bool ready() const { return ready_; }
    Address game() const { return game_; }
    Address runtime() const { return runtime_; }
    bool updated() const { return updated_; }
    Address objectArray() const { return game_+(updated_?thermal_updated::objectArray:0xa0e68c0); }
    Address objectChunks() const { return game_+(updated_?thermal_updated::objectChunks:0xa0e68d0); }
    Address objectCount() const { return game_+(updated_?thermal_updated::objectCount:0xa0e68e4); }
    Address serialCounter() const { return game_+(updated_?thermal_updated::serialCounter:0xa0e6970); }
    Address cameraEntry(bool add) const { return game_+(updated_?(add?thermal_updated::cameraAdd:thermal_updated::cameraRemove):(add?0x5585f5c:0x5586212)); }
    Address viewImplementation() const { return game_+(updated_?thermal_updated::viewImplementation:0x11e846); }
    Address getter(Role role) const {
        const auto index = static_cast<std::size_t>(role);
        return index < functions_.size() ? functions_[index] : 0;
    }
    Address ownerGetter(camera_owner::Role role) const {const auto i=static_cast<std::size_t>(role);return i<ownerFunctions_.size()?ownerFunctions_[i]:0;}
    bool ownerReady() const {return ownerFunctions_[0]!=0 && ownerFunctions_[1]!=0;}
#ifdef ZFPV_CAMERA_REFLECTION_TEST
    // Deliberately test-only: these point to our fake C++ getters, never a DLL.
    static Bindings fixture(Address game, const std::array<Address, static_cast<std::size_t>(Role::Count)>& functions,
        std::array<Address,2> ownerFunctions={}, bool updated=false) {
        Bindings b; b.updated_=updated; b.game_ = game; b.runtime_ = 0x180000000; b.functions_ = functions;b.ownerFunctions_=ownerFunctions; b.ready_ = true; return b;
    }
#endif
private:
    bool ready_ = false, updated_ = false;
    Address game_ = 0, runtime_ = 0;
    std::array<Address, static_cast<std::size_t>(Role::Count)> functions_{};
    std::array<Address,2> ownerFunctions_{};
    friend BindingResult bindModules(Memory, Address, Address, Resolver, void*);
};
struct BindingResult { Status status = Status::Unbound; Bindings bindings{}; };
inline bool peIdentity(Memory m, Address base, std::uint32_t timestamp, std::uint32_t imageSize) {
    std::uint16_t mz = 0, machine = 0, magic = 0; std::uint32_t pe = 0, stamp = 0, size = 0;
    std::int32_t offset = 0;
    return cp::pointer(base) && rawRead(m, base, mz) && mz == 0x5a4d && rawRead(m, base + 0x3c, offset) &&
        offset > 0 && offset <= 4096 && rawRead(m, base + offset, pe) && pe == 0x4550 &&
        rawRead(m, base + offset + 4, machine) && machine == 0x8664 &&
        rawRead(m, base + offset + 8, stamp) && stamp == timestamp &&
        rawRead(m, base + offset + 24, magic) && magic == 0x20b &&
        rawRead(m, base + offset + 80, size) && size == imageSize;
}
inline BindingResult bindModules(Memory memory, Address game, Address runtime, Resolver resolve, void* user) {
    BindingResult out;
    const bool updated=peIdentity(memory,game,0x2b1aeebf,0xb954000);
    if (!resolve || (!updated&&!peIdentity(memory, game, 0xcd15cbee, 0xb963000)) ||
        !peIdentity(memory, runtime, 0x6a880a94, 0xfca000)) { out.status = Status::BadModule; return out; }
    for (const auto& p : (updated?thermal_updated::cameraThunks:gameByteProfiles)) {
        std::array<unsigned char, 32> bytes{};
        if (!rawRead(memory, game + p.rva, bytes.data(), bytes.size()) || bytes != p.bytes) {
            out.status = Status::WrongBytes; return out;
        }
    }
    for (const auto& p : exportProfiles) {
        Address found = 0;
        try { found = resolve(user, runtime, p.name); } catch (...) { out.status = Status::MissingExport; return out; }
        if (!found) { out.status = Status::MissingExport; return out; }
        if (found != runtime + p.rva) { out.status = Status::WrongExport; return out; }
        std::array<unsigned char, 32> bytes{};
        if (!rawRead(memory, found, bytes.data(), bytes.size()) || bytes != p.bytes) { out.status = Status::WrongBytes; return out; }
        out.bindings.functions_[static_cast<std::size_t>(p.role)] = found;
    }
    // Separate optional binding: legacy/shared consumers retain their exact
    // thirty-role ABI. Camera acquisition explicitly requires BOTH extras.
    std::array<Address,2> ownerFunctions{};bool ownersAvailable=true;
    for(const auto& p:camera_owner::profiles) {
        Address found=0;try{found=resolve(user,runtime,p.name);}catch(...){ownersAvailable=false;break;}
        std::array<unsigned char,32> bytes{};
        if(found!=runtime+p.rva || !rawRead(memory,found,bytes.data(),bytes.size()) || bytes!=p.bytes){ownersAvailable=false;break;}
        ownerFunctions[static_cast<std::size_t>(p.role)]=found;
    }
    if(ownersAvailable)out.bindings.ownerFunctions_=ownerFunctions;
    out.bindings.updated_=updated; out.bindings.game_ = game; out.bindings.runtime_ = runtime; out.bindings.ready_ = true;
    out.status = Status::ReadyReflectionOnly; return out;
}

// These calls have pointer/scalar returns only. Reference getters return the
// address in RAX; readReference subsequently reads its correctly sized value.
// No aggregate-return getter (notably GetComparisonIndex) is cast to a scalar.
using NativeExec = void(ZFPV_GETTER_CALL*)(void*, void*, void*);
#ifdef _WIN32
inline int getterExceptionFilter(unsigned code) { return code == 0xe06d7363u ? EXCEPTION_CONTINUE_SEARCH : EXCEPTION_EXECUTE_HANDLER; }
template<class R, class... A> bool callSeh(Address address, R& result, A... args) {
    using Fn = R(ZFPV_GETTER_CALL*)(A...);
    __try { result = reinterpret_cast<Fn>(address)(args...); return true; }
    __except(getterExceptionFilter(GetExceptionCode())) { return false; }
}
#else
template<class R, class... A> bool callSeh(Address address, R& result, A... args) {
    using Fn = R(*)(A...); result = reinterpret_cast<Fn>(address)(args...); return true;
}
#endif
template<class R, class... A> bool callGetter(Address address, R& result, A... args) {
    if (!address) return false;
    try { return callSeh(address, result, args...); } catch (...) { return false; }
}

struct Context {
    cp::Identity camera{}, cameraActor{}, world{};
    const std::atomic<std::uint64_t>* epoch = nullptr; // owned native host state, never a Lua-supplied pointer
    std::uint64_t expectedEpoch = 0, expectedThread = 0;
};
struct SignaturePolicy {
    bool present = false;
    std::uint64_t blendableName = 0, weightName = 0;
    cp::FlagPolicy functionFlags{}, interfaceFlags{}, weightFlags{};
};
enum class AcquisitionStage {
    NotStarted, Context, UClassLookup, UFunctionLookup, CameraClassLookup, BlendableClassLookup,
    UClassCapture, UFunctionCapture, CameraClassCapture, BlendableClassCapture, ClassTypes,
    CameraClassChain, CameraBinding, FunctionLookup, FunctionCapture, FunctionOwner,
    FieldTypes, FirstDescriptor, SecondDescriptor, DescriptorRenewal, SignaturePolicy, SignatureValidation, Complete,
    Constructor, LiteralNames, PackageClass, QualifiedInterface, NativeEntry, QualifiedOwner
};
inline const char* stageName(AcquisitionStage stage) {
    switch (stage) {
    case AcquisitionStage::NotStarted: return "not_started";
    case AcquisitionStage::Context: return "context";
    case AcquisitionStage::UClassLookup: return "uclass_lookup";
    case AcquisitionStage::UFunctionLookup: return "ufunction_lookup";
    case AcquisitionStage::CameraClassLookup: return "camera_class_lookup";
    case AcquisitionStage::BlendableClassLookup: return "blendable_class_lookup";
    case AcquisitionStage::UClassCapture: return "uclass_capture";
    case AcquisitionStage::UFunctionCapture: return "ufunction_capture";
    case AcquisitionStage::CameraClassCapture: return "camera_class_capture";
    case AcquisitionStage::BlendableClassCapture: return "blendable_class_capture";
    case AcquisitionStage::ClassTypes: return "class_types";
    case AcquisitionStage::CameraClassChain: return "camera_class_chain";
    case AcquisitionStage::CameraBinding: return "camera_binding";
    case AcquisitionStage::FunctionLookup: return "function_lookup";
    case AcquisitionStage::FunctionCapture: return "function_capture";
    case AcquisitionStage::FunctionOwner: return "function_owner";
    case AcquisitionStage::FieldTypes: return "field_types";
    case AcquisitionStage::FirstDescriptor: return "first_descriptor";
    case AcquisitionStage::SecondDescriptor: return "second_descriptor";
    case AcquisitionStage::DescriptorRenewal: return "descriptor_renewal";
    case AcquisitionStage::SignaturePolicy: return "signature_policy";
    case AcquisitionStage::SignatureValidation: return "signature_validation";
    case AcquisitionStage::Complete: return "complete";
    case AcquisitionStage::Constructor:return "constructor";
    case AcquisitionStage::LiteralNames:return "literal_names";
    case AcquisitionStage::PackageClass:return "package_class";
    case AcquisitionStage::QualifiedInterface:return "qualified_interface";
    case AcquisitionStage::NativeEntry:return "native_entry";
    case AcquisitionStage::QualifiedOwner:return "qualified_owner";
    }
    return "unknown_rejected";
}
struct FieldObservation {
    cp::PropertySnapshot value{};
    Address ownerVariant=0,fieldClass=0,interfaceClassAddress=0;
    std::int32_t rawArrayDim=0,rawElementSize=0,rawOffset=0;
    std::uint32_t mask=0;bool ownerIsObject=false,complete=false;
};
struct FunctionObservation {
    cp::FunctionSnapshot value{};
    std::array<FieldObservation,cp::maxParameters> fields{};
    std::uint32_t mask=0;std::size_t attemptedFields=0;
    bool attempted=false,complete=false;
};
struct AcquisitionTrace {
    AcquisitionStage stage = AcquisitionStage::NotStarted;
    // Getter return values only, NOT validated identities or mutation authority.
    // No extra native getter/read is performed to populate these four values.
    Address uclass = 0, ufunction = 0, cameraClass = 0, blendableClass = 0;
    Address packageClass=0,constructor=0,functionAddress=0,functionOuter=0,earlyNativeEntry=0,packageOuter=0;
    std::array<std::uint64_t,static_cast<std::size_t>(camera_owner::Literal::Count)> literalWords{};
    std::array<cp::Identity,16> classChain{};std::size_t classCount=0;
    cp::Identity functionIdentity{},ownerIdentity{},ownerPackage{},interfacePackage{};
    FunctionObservation first{},second{};
    std::size_t coldCalls=0;
    bool constructorReady=false,coldCallbacksMayHaveOccurred=false,ownerQualified=false;
};
struct Acquisition {
    Status status = Status::Unbound;
    cp::FunctionSnapshot function{};
    cp::Contract contract{};
    cp::ScopeSnapshot cameraScope{};
    std::optional<cp::ValidatedFunction> validated{};
    std::size_t getterCalls = 0, memoryReads = 0;
    bool metadataComplete = false;
    AcquisitionTrace trace{};
    // ReadyReflectionOnly is not camera-mutation readiness. There is no
    // InterfaceValue, GC pin, complete material scope or dispatch method here.
};

class Provider {
public:
    Provider(Bindings bindings, Memory memory) : bindings_(bindings), memory_(memory) {}
    Acquisition acquire(Context context, cp::Kind kind, SignaturePolicy policy = {}) {
        return acquireImpl(context, kind, policy, false);
    }
    // Diagnostic metadata only: expected parameter words come independently
    // from the finite Find0 vocabulary, never from observed fields or a file.
    // This does not supply EngineTick/current-camera/material authority.
    Acquisition acquireStrictMetadata(Context context, cp::Kind kind) {
        return acquireImpl(context, kind, {}, true);
    }
private:
    // Cold, large bounded snapshots: avoid MSVC /O2 whole-caller expansion
    // (C1001 with the diagnostic fixture's enlarged observation records).
#ifdef _MSC_VER
    __declspec(noinline)
#endif
    Acquisition acquireImpl(Context suppliedContext, cp::Kind kind, SignaturePolicy suppliedPolicy, bool strictMetadata) {
        Acquisition out;
        if (!bindings_.ready()) return out;
        if (busy_.test_and_set(std::memory_order_acquire)) { out.status = Status::Reentry; return out; }
        struct Guard { std::atomic_flag& flag; ~Guard() { flag.clear(std::memory_order_release); } } guard{busy_};
        context_ = suppliedContext; policy_ = suppliedPolicy; error_ = Status::ReadyReflectionOnly;
        getters_ = reads_ = anchorCount_ = 0;constructor_=0;trace_=&out.trace;
        const auto finish = [&]() { out.status = error_; out.getterCalls = getters_; out.memoryReads = reads_;trace_=nullptr; return out; };
        out.trace.stage = AcquisitionStage::Context;
        if ((kind != cp::Kind::Add && kind != cp::Kind::Remove) || !context_.epoch || !context_.expectedEpoch ||
            !context_.expectedThread || !cp::identity(context_.camera, true) || !cp::identity(context_.cameraActor, true) ||
            !cp::identity(context_.world, true)) { error_ = Status::MissingContext; return finish(); }
        if (!passive() || !anchor(context_.camera, true) || !anchor(context_.cameraActor, true) || !anchor(context_.world, true)) return finish();
        out.trace.stage=AcquisitionStage::Constructor;
        if(!bindings_.ownerReady()){error_=Status::OwnerBindingUnavailable;return finish();}
        if(!constructorState(constructor_)){error_=Status::ConstructorUnavailable;return finish();}
        out.trace.constructor=constructor_;out.trace.constructorReady=true;
        out.trace.stage=AcquisitionStage::LiteralNames;
        const auto literalCount = strictMetadata ? out.trace.literalWords.size() : camera_owner::ownerLiteralCount;
        for(std::size_t i=0;i<literalCount;++i)
            if(!literal(static_cast<camera_owner::Literal>(i),out.trace.literalWords[i]))return finish();
        if(strictMetadata) {
            const auto blendable = expected(camera_owner::Literal::BlendableParameter);
            const auto weight = expected(camera_owner::Literal::WeightParameter);
            if(blendable == weight) { error_=Status::LiteralUnavailable; return finish(); }
            // Frozen UHT construction-derived masks. Actual metadata must
            // match exactly; no observed flags can expand this candidate.
            policy_ = {true, blendable, weight,
                {0x04020401,0x04020401},
                {0x001c001040000280ull,0x001c001040000280ull},
                {0x0018001040000280ull,0x0018001040000280ull}};
        }
        auto& uclass = out.trace.uclass; auto& ufunction = out.trace.ufunction;
        auto& owner = out.trace.cameraClass; auto& interfaceClass = out.trace.blendableClass;
        out.trace.stage = AcquisitionStage::UClassLookup;
        if (!staticPointer(Role::UClassType, uclass)) return finish();
        out.trace.stage = AcquisitionStage::UFunctionLookup;
        if (!staticPointer(Role::UFunctionType, ufunction)) return finish();
        out.trace.stage=AcquisitionStage::PackageClass;
        const void* packageType=nullptr;
        if(!ownerGetter(camera_owner::Role::PackageClass,packageType))return finish();
        out.trace.packageClass=reinterpret_cast<Address>(packageType);
        out.trace.stage = AcquisitionStage::BlendableClassLookup;
        if (!findObject(L"/Script/Engine.BlendableInterface", interfaceClass)) return finish();
        cp::Identity classType{}, functionType{}, packageClassIdentity{}, interfaceIdentity{};
        out.trace.stage = AcquisitionStage::UClassCapture;
        if (!capture(uclass, classType) || !anchor(classType)) return finish();
        out.trace.stage = AcquisitionStage::UFunctionCapture;
        if (!capture(ufunction, functionType) || !anchor(functionType)) return finish();
        out.trace.stage=AcquisitionStage::PackageClass;
        if(!capture(out.trace.packageClass,packageClassIdentity)||!anchor(packageClassIdentity))return finish();
        out.trace.stage = AcquisitionStage::BlendableClassCapture;
        if (!capture(interfaceClass, interfaceIdentity) || !anchor(interfaceIdentity)) return finish();
        out.trace.stage = AcquisitionStage::ClassTypes;
        if (classType.klass != uclass || functionType.klass != uclass || packageClassIdentity.klass != uclass || interfaceIdentity.klass != uclass) {
            error_ = Status::WrongClass; return finish();
        }
        out.trace.stage=AcquisitionStage::QualifiedInterface;
        if(!qualifiedClass(interfaceIdentity,camera_owner::Literal::BlendableInterface,out.trace.interfacePackage))return finish();
        out.cameraScope.camera = context_.camera; out.cameraScope.cameraActor = context_.cameraActor;
        out.cameraScope.world = context_.world;
        out.trace.stage = AcquisitionStage::CameraClassChain;
        Address klass = context_.camera.klass;
        while (klass && out.cameraScope.classCount < out.cameraScope.cameraClasses.size()) {
            for (std::size_t i = 0; i < out.cameraScope.classCount; ++i)
                if (out.cameraScope.cameraClasses[i].address == klass) { error_ = Status::BadChain; return finish(); }
            cp::Identity currentClass{};
            if (!capture(klass, currentClass) || !anchor(currentClass)) return finish();
            // This conservative first provider supports native UClass chains.
            // BlueprintGeneratedClass metadata needs a separate validated path.
            if (currentClass.klass != uclass) { error_ = Status::WrongClass; return finish(); }
            out.cameraScope.cameraClasses[out.cameraScope.classCount++] = currentClass;
            out.trace.classChain[out.trace.classCount++]=currentClass;
            if (!readReference(Role::SuperStruct, klass, klass)) return finish();
        }
        if (klass) { error_ = Status::BadChain; return finish(); }
        Address outer = 0;
        out.trace.stage = AcquisitionStage::CameraBinding;
        if (!cameraBinding()) return finish();
        Address function = 0;
        out.trace.stage = AcquisitionStage::FunctionLookup;
        if (!wideMember(Role::FunctionByName, context_.camera.address,
            kind == cp::Kind::Add ? L"AddOrUpdateBlendable" : L"RemoveBlendable", function)) return finish();
        out.trace.functionAddress=function;
        cp::Identity functionIdentity{};
        out.trace.stage = AcquisitionStage::FunctionCapture;
        if (!capture(function, functionIdentity) || !anchor(functionIdentity)) return finish();
        out.trace.functionIdentity=functionIdentity;
        if (functionIdentity.klass != ufunction) { error_ = Status::WrongClass; return finish(); }
        if(functionIdentity.name!=expected(kind==cp::Kind::Add?camera_owner::Literal::AddFunction:camera_owner::Literal::RemoveFunction)){
            error_=Status::WrongQualifiedOwner;return finish();}
        out.trace.stage=AcquisitionStage::NativeEntry;
        NativeExec earlyNative=nullptr;
        if(!getter(Role::NativeEntry,Abi::NativeFunction,earlyNative,reinterpret_cast<const void*>(function)))return finish();
        out.trace.earlyNativeEntry=reinterpret_cast<Address>(earlyNative);
        if(out.trace.earlyNativeEntry!=bindings_.cameraEntry(kind==cp::Kind::Add)){
            error_=Status::WrongNativeEntry;return finish();}
        out.trace.stage = AcquisitionStage::FunctionOwner;
        if (!readReference(Role::Outer, function, outer)) return finish();
        out.trace.functionOuter=outer;owner=outer;
        cp::Identity ownerIdentity{};
        if(!capture(owner,ownerIdentity)||!anchor(ownerIdentity))return finish();
        out.trace.ownerIdentity=ownerIdentity;
        bool ownerFound=false;
        for(std::size_t i=0;i<out.cameraScope.classCount;++i)if(out.cameraScope.cameraClasses[i]==ownerIdentity)ownerFound=true;
        if(!ownerFound||ownerIdentity.klass!=uclass){error_=Status::WrongOwner;return finish();}
        out.trace.stage=AcquisitionStage::QualifiedOwner;
        if(!qualifiedClass(ownerIdentity,camera_owner::Literal::CameraComponent,out.trace.ownerPackage))return finish();
        if(out.trace.ownerPackage!=out.trace.interfacePackage){error_=Status::WrongQualifiedOwner;return finish();}
        out.trace.ownerQualified=true;
        cp::TypeIdentity interfaceType{}, floatType{};
        out.trace.stage = AcquisitionStage::FieldTypes;
        if (!catalogType(Role::InterfaceTypeStorage, interfaceType) || !catalogType(Role::FloatTypeStorage, floatType)) return finish();
        if (interfaceType == floatType) { error_ = Status::BadType; return finish(); }
        cp::FunctionSnapshot first{}, second{};
        out.trace.stage = AcquisitionStage::FirstDescriptor;
        if (!functionSnapshot(kind, functionIdentity, ownerIdentity, interfaceIdentity, interfaceType, floatType, first,out.trace.first)) return finish();
        out.trace.stage = AcquisitionStage::SecondDescriptor;
        if (!functionSnapshot(kind, functionIdentity, ownerIdentity, interfaceIdentity, interfaceType, floatType, second,out.trace.second)) return finish();
        if (!cp::sameDescriptor(first, second)) { error_ = Status::DescriptorChanged; return finish(); }
        out.trace.stage = AcquisitionStage::DescriptorRenewal;
        if (!cameraBinding() || !readReference(Role::Outer,function,outer))return finish();
        if(outer!=owner){error_=Status::WrongOwner;return finish();}
        if(!qualifiedClass(ownerIdentity,camera_owner::Literal::CameraComponent,out.trace.ownerPackage)||
            !qualifiedClass(interfaceIdentity,camera_owner::Literal::BlendableInterface,out.trace.interfacePackage)||!checkpoint())return finish();
        out.function = first; out.metadataComplete = true;
        out.trace.stage = AcquisitionStage::SignaturePolicy;
        if (!policy_.present) { error_ = Status::SignaturePolicyUnavailable; return finish(); }
        auto& contract = out.contract;
        contract.kind = kind; contract.function = functionIdentity; contract.ownerClass = ownerIdentity;
        contract.interfaceClass = interfaceIdentity; contract.nativeEntry = bindings_.cameraEntry(kind==cp::Kind::Add);
        contract.interfaceType = interfaceType; contract.floatType = floatType;
        contract.blendableName = policy_.blendableName; contract.weightName = policy_.weightName;
        contract.functionFlags = policy_.functionFlags; contract.interfaceFlags = policy_.interfaceFlags; contract.weightFlags = policy_.weightFlags;
        out.trace.stage = AcquisitionStage::SignatureValidation;
        auto validated = cp::validate(contract, out.function, out.cameraScope);
        if (!validated.function) { error_ = Status::SignatureRejected; return finish(); }
        out.validated = validated.function; out.trace.stage = AcquisitionStage::Complete; return finish();
    }
private:
    static constexpr std::size_t maxReads = 65536, maxGetters = 160;
    Bindings bindings_{}; Memory memory_{}; std::atomic_flag busy_ = ATOMIC_FLAG_INIT;
    Context context_{}; SignaturePolicy policy_{}; Status error_ = Status::Unbound;
    std::size_t reads_ = 0, getters_ = 0, anchorCount_ = 0;
    struct Anchor { cp::Identity identity{}; bool dynamic = false; };
    // Exact maximum: 3 dynamic +3 metaclasses +16 camera classes +interface
    // class +function +package. New owner-package proof adds two identities.
    std::array<Anchor, 25> anchors_{};
    Address constructor_=0;AcquisitionTrace* trace_=nullptr;
    bool passive() {
        if (error_ != Status::ReadyReflectionOnly) return false;
        if (!context_.epoch || !memory_.thread ||
            context_.epoch->load(std::memory_order_acquire) != context_.expectedEpoch) { error_ = Status::WrongThreadOrEpoch; return false; }
        std::uint64_t thread = 0;
        try { thread = memory_.thread(memory_.user); } catch (...) { error_ = Status::WrongThreadOrEpoch; return false; }
        if (thread != context_.expectedThread || context_.epoch->load(std::memory_order_acquire) != context_.expectedEpoch) {
            error_ = Status::WrongThreadOrEpoch; return false;
        }
        return true;
    }
    template<class T> bool read(Address at, T& value) {
        if (!passive()) return false;
        if (++reads_ > maxReads) { error_ = Status::Budget; return false; }
        if (!rawRead(memory_, at, value)) { error_ = Status::MemoryUnavailable; return false; }
        return passive();
    }
    bool capture(Address object, cp::Identity& id, bool dynamic = false) {
        id = {}; std::uint32_t flags = 0, slotFlags = 0; std::int32_t count = 0;
        Address chunks = 0, chunk = 0, actual = 0;
        if (!cp::pointer(object) || !read(object, id.vtable) || !read(object + 8, flags) ||
            (flags & (dynamic ? 0x18030u : 0x18000u)) || !read(object + 0xc, id.index) ||
            !read(object + 0x10, id.klass) || !read(object + 0x18, id.name) || id.index < 0 ||
            !read(bindings_.objectCount(), count) || count < 1 || count > 32000000 || id.index >= count ||
            !read(bindings_.objectChunks(), chunks) || !cp::pointer(chunks) ||
            !read(chunks + static_cast<Address>(id.index / 65536) * 8, chunk) || !cp::pointer(chunk)) {
            if (error_ == Status::ReadyReflectionOnly) error_ = Status::ObjectUnavailable; return false;
        }
        const Address slot = chunk + static_cast<Address>(id.index % 65536) * 24;
        if (!read(slot, actual) || actual != object || !read(slot + 8, slotFlags) || (slotFlags & 0x10200000u) ||
            !read(slot + 16, id.serial)) {
            if (error_ == Status::ReadyReflectionOnly) error_ = Status::ObjectUnavailable; return false;
        }
        id.address = object;
        if (!cp::identity(id, dynamic)) { error_ = Status::ObjectUnavailable; return false; }
        return true;
    }
    bool anchor(const cp::Identity& expected, bool dynamic = false) {
        cp::Identity actual{};
        if (!capture(expected.address, actual, dynamic)) return false;
        if (actual != expected) { error_ = Status::IdentityChanged; return false; }
        for (std::size_t i = 0; i < anchorCount_; ++i) if (anchors_[i].identity.address == expected.address) {
            if (anchors_[i].identity != expected) { error_ = Status::IdentityChanged; return false; }
            anchors_[i].dynamic = anchors_[i].dynamic || dynamic; return true;
        }
        if (anchorCount_ == anchors_.size()) { error_ = Status::Budget; return false; }
        anchors_[anchorCount_++] = {expected, dynamic}; return true;
    }
    bool checkpoint() {
        if (!passive()) return false;
        for (std::size_t i = 0; i < anchorCount_; ++i) {
            cp::Identity current{};
            if (!capture(anchors_[i].identity.address, current, anchors_[i].dynamic) || current != anchors_[i].identity) {
                if (error_ == Status::ReadyReflectionOnly) error_ = Status::IdentityChanged; return false;
            }
        }
        return true;
    }
    bool constructorState(Address& address) {
        std::uint8_t ready=0;
        return read(bindings_.runtime()+camera_owner::constructorReadyRva,ready)&&ready==1&&
            read(bindings_.runtime()+camera_owner::constructorPointerRva,address)&&cp::codePointer(address);
    }
    bool constructorCurrent() {
        Address current=0;
        if(!constructor_||!constructorState(current)||current!=constructor_){
            if(error_==Status::ReadyReflectionOnly)error_=Status::ConstructorUnavailable;return false;}
        return true;
    }
    std::uint64_t expected(camera_owner::Literal literal) const {
        return trace_->literalWords[static_cast<std::size_t>(literal)];
    }
    template<class R,class... A> bool ownerGetter(camera_owner::Role role,R& value,A... args) {
        if(!checkpoint()||!constructorCurrent())return false;
        if(++getters_>maxGetters){error_=Status::Budget;return false;}
        trace_->coldCallbacksMayHaveOccurred=true;++trace_->coldCalls;
        if(!callGetter(bindings_.ownerGetter(role),value,args...)){error_=Status::GetterUnavailable;return false;}
        return constructorCurrent()&&checkpoint();
    }
    bool literal(camera_owner::Literal id,std::uint64_t& word) {
        camera_owner::NameStorage storage{};void* returned=nullptr;
        const bool ok=ownerGetter(camera_owner::Role::NameFindConstructor,returned,&storage,camera_owner::text(id),
            std::int32_t{0},static_cast<void*>(nullptr));
        word=camera_owner::word(storage); // private local bytes, no target read
        if(!ok)return false;
        if(returned!=&storage||!camera_owner::plain(word)){error_=Status::LiteralUnavailable;return false;}
        return true;
    }
    bool qualifiedClass(const cp::Identity& klass,camera_owner::Literal name,cp::Identity& package) {
        if(klass.klass!=trace_->uclass||klass.name!=expected(name)||!camera_owner::plain(klass.name)){
            error_=Status::WrongQualifiedOwner;return false;}
        Address outer=0;
        if(!readReference(Role::Outer,klass.address,outer))return false;
        cp::Identity actual{};
        if(!capture(outer,actual)||!anchor(actual))return false;
        if(package.address&&actual!=package){error_=Status::IdentityChanged;return false;}
        package=actual;
        if(actual.klass!=trace_->packageClass||actual.name!=expected(camera_owner::Literal::EnginePackage)||
            !camera_owner::plain(actual.name)){error_=Status::WrongQualifiedOwner;return false;}
        if(!readReference(Role::Outer,outer,trace_->packageOuter))return false;
        if(trace_->packageOuter){error_=Status::WrongQualifiedOwner;return false;}
        return checkpoint();
    }
    template<class R, class... A> bool getter(Role role, Abi abi, R& value, A... args) {
        if (!checkpoint()||!constructorCurrent()) return false;
        if (++getters_ > maxGetters) { error_ = Status::Budget; return false; }
        const auto index = static_cast<std::size_t>(role);
        if(role==Role::UClassType||role==Role::UFunctionType||role==Role::FunctionByName||role==Role::FindObject){
            trace_->coldCallbacksMayHaveOccurred=true;++trace_->coldCalls;}
        if (index >= exportProfiles.size() || exportProfiles[index].abi != abi ||
            !callGetter(bindings_.getter(role), value, args...)) { error_ = Status::GetterUnavailable; return false; }
        return constructorCurrent()&&checkpoint();
    }
    template<class T> bool readReference(Role role, Address object, T& value) {
        const void* reference = nullptr;
        return getter(role, Abi::Reference, reference, reinterpret_cast<const void*>(object)) &&
            read(reinterpret_cast<Address>(reference), value);
    }
    bool referenceAddress(Role role, Address object, Address& address) {
        const void* reference = nullptr;
        if (!getter(role, Abi::Reference, reference, reinterpret_cast<const void*>(object))) return false;
        address = reinterpret_cast<Address>(reference);
        // A reference may name a four-aligned FName inside native metadata.
        // It is not an eight-aligned UObject pointer; the pinned scalar getter
        // performs an ordinary unaligned-safe x64 qword load.
        if (!cp::codePointer(address)) { error_ = Status::MemoryUnavailable; return false; } return true;
    }
    bool pointerResult(Role role, Address object, Address& address) {
        const void* result = nullptr;
        if (!getter(role, Abi::Pointer, result, reinterpret_cast<const void*>(object))) return false;
        address = reinterpret_cast<Address>(result); return true;
    }
    bool staticPointer(Role role, Address& address) {
        const void* result = nullptr;
        if (!getter(role, Abi::StaticPointer, result)) return false;
        address = reinterpret_cast<Address>(result); return true;
    }
    bool wideMember(Role role, Address object, const wchar_t* text, Address& address) {
        const void* result = nullptr;
        if (!getter(role, Abi::WideMember, result, reinterpret_cast<const void*>(object), text)) return false;
        address = reinterpret_cast<Address>(result); return true;
    }
    bool findObject(const wchar_t* text, Address& address) {
        const void* result = nullptr;
        // Exact pinned scalar export + real target callsite use FIVE arguments.
        // Null class/outer, fully qualified literal, false, null ObjectSearcher.
        // Its cold path may intern FNames/update native lookup caches. It never
        // supplies camera/material mutation authority. This provider makes no
        // direct dispatch; internal configured search/constructor callbacks
        // have not been proven free of side effects or reflection calls.
        if (!getter(Role::FindObject, Abi::FindObject5, result, static_cast<const void*>(nullptr),
            static_cast<const void*>(nullptr), text, false, static_cast<const void*>(nullptr))) return false;
        address = reinterpret_cast<Address>(result); return true;
    }
    bool cameraBinding() {
        Address outer = 0, world = 0;
        if (!readReference(Role::Outer, context_.camera.address, outer)) return false;
        if (outer != context_.cameraActor.address) { error_ = Status::WrongOwner; return false; }
        if (!pointerResult(Role::World, context_.camera.address, world)) return false;
        if (world != context_.world.address) { error_ = Status::WrongOwner; return false; }
        return true;
    }
    bool name(Role role, Address object, std::uint64_t& word) {
        Address reference = 0;
        return referenceAddress(role, object, reference) &&
            getter(Role::NameWord, Abi::Scalar64, word, reinterpret_cast<const void*>(reference));
    }
    bool type(Address address, cp::TypeIdentity& out) {
        if (!cp::pointer(address)) { error_ = Status::BadType; return false; }
        out.address = address;
        return name(Role::TypeName, address, out.name) &&
            getter(Role::TypeCastFlags, Abi::Scalar64, out.castFlags, reinterpret_cast<const void*>(address)) &&
            (cp::typeIdentity(out) || ((error_ = Status::BadType), false));
    }
    bool catalogType(Role role, cp::TypeIdentity& out) {
        Address storage = 0, klass = 0;
        if (!staticPointer(role, storage)) return false;
        if (storage != bindings_.runtime() + (role == Role::InterfaceTypeStorage ? 0xf69e40 : 0xf67de8)) {
            error_ = Status::BadType; return false;
        }
        return pointerResult(Role::ToFieldClass, storage, klass) && type(klass, out);
    }
    bool field(Address fieldAddress, const cp::Identity& function, const cp::Identity& interfaceClass,
        const cp::TypeIdentity& interfaceType, const cp::TypeIdentity& floatType, cp::PropertySnapshot& out,FieldObservation& observed) {
        out={};out.address=fieldAddress;observed={};
        const auto stop=[&](){observed.value=out;return false;};
        if (!cp::pointer(fieldAddress)) { error_ = Status::BadChain; return stop(); }
        Address variant = 0, owner = 0, fieldClass = 0; bool isObject = false;
        const bool variantOK=referenceAddress(Role::FieldOwner,fieldAddress,variant);observed.ownerVariant=variant;
        if(!variantOK)return stop();observed.mask|=1;
        if(!getter(Role::OwnerIsObject,Abi::Boolean,isObject,reinterpret_cast<const void*>(variant)))return stop();
        observed.ownerIsObject=isObject;observed.mask|=2;
        if (!isObject) { error_ = Status::WrongOwner; return stop(); }
        if (!pointerResult(Role::OwnerToObject, variant, owner)) return stop();
        out.ownerFunction=owner;observed.mask|=4;
        if (owner != function.address) { error_ = Status::WrongOwner; return stop(); }
        if(!readReference(Role::FieldClass,fieldAddress,fieldClass))return stop();observed.fieldClass=fieldClass;observed.mask|=8;
        if(!type(fieldClass,out.type))return stop();observed.mask|=16;
        if (!(out.type == interfaceType) && !(out.type == floatType)) { error_ = Status::BadType; return stop(); }
        if(!name(Role::FieldName,fieldAddress,out.name))return stop();observed.mask|=32;
        if(!readReference(Role::ArrayDim,fieldAddress,observed.rawArrayDim))return stop();observed.mask|=64;
        out.arrayDim=static_cast<std::uint32_t>(observed.rawArrayDim);
        if(!readReference(Role::ElementSize,fieldAddress,observed.rawElementSize))return stop();observed.mask|=128;
        out.size=static_cast<std::uint32_t>(observed.rawElementSize);
        if(!readReference(Role::PropertyOffset,fieldAddress,observed.rawOffset))return stop();observed.mask|=256;
        out.offset=static_cast<std::uint32_t>(observed.rawOffset);
        if(!readReference(Role::PropertyFlags,fieldAddress,out.flags))return stop();observed.mask|=512;
        if(!readReference(Role::FieldNext,fieldAddress,out.next))return stop();observed.mask|=1024;
        if (observed.rawArrayDim != 1 || observed.rawElementSize <= 0 || observed.rawOffset < 0) { error_ = Status::BadShape; return stop(); }
        if (out.type == interfaceType) {
            Address klass = 0;
            // This exact getter's consumer/setter ABI proves a qword UClass*
            // at its returned reference. No generic TObjectPtr decode is used.
            if(!readReference(Role::InterfaceClass,fieldAddress,klass))return stop();
            observed.interfaceClassAddress=klass;observed.mask|=2048;
            if(!capture(klass,out.interfaceClass)||!anchor(out.interfaceClass))return stop();observed.mask|=4096;
            if (out.interfaceClass != interfaceClass) { error_ = Status::WrongClass; return stop(); }
        }
        observed.value=out;observed.complete=true;
        return true;
    }
    bool functionSnapshot(cp::Kind kind, const cp::Identity& function, const cp::Identity& owner,
        const cp::Identity& interfaceClass, const cp::TypeIdentity& interfaceType, const cp::TypeIdentity& floatType,
        cp::FunctionSnapshot& out,FunctionObservation& observed) {
        out = {}; out.object = function; out.ownerClass = owner;
        observed={};observed.attempted=true;
        const auto stop=[&](){observed.value=out;return false;};
        std::uint8_t count = 0; std::uint16_t size = 0, returns = 0; NativeExec native = nullptr;
        if(!readReference(Role::FunctionFlags,function.address,out.flags))return stop();observed.mask|=1;
        if(!readReference(Role::NumParms,function.address,count))return stop();out.numParms=count;observed.mask|=2;
        if(!readReference(Role::ParmsSize,function.address,size))return stop();out.parmsSize=size;observed.mask|=4;
        if(!readReference(Role::ReturnOffset,function.address,returns))return stop();out.returnOffset=returns;observed.mask|=8;
        if(!getter(Role::NativeEntry,Abi::NativeFunction,native,reinterpret_cast<const void*>(function.address)))return stop();
        out.nativeEntry=reinterpret_cast<Address>(native);observed.mask|=16;
        if(!readReference(Role::ChildProperties,function.address,out.firstProperty))return stop();observed.mask|=32;
        if (out.nativeEntry != bindings_.cameraEntry(kind==cp::Kind::Add)) { error_ = Status::WrongNativeEntry; return stop(); }
        const std::size_t expected = kind == cp::Kind::Add ? 2u : 1u;
        if (count != expected || returns != 0xffff || !size || size > cp::maxParameterBytes || !(out.flags & cp::nativeFlag) || (out.flags & 0x2000u)) {
            error_ = Status::BadShape; return stop();
        }
        Address next = out.firstProperty;
        for (std::size_t i = 0; i < expected; ++i) {
            for (std::size_t j = 0; j < i; ++j) if (out.fields[j].address == next) { error_ = Status::BadChain; return stop(); }
            observed.attemptedFields=i+1;
            if (!field(next, function, interfaceClass, interfaceType, floatType, out.fields[i],observed.fields[i])) return stop();
            ++out.fieldCount; next = out.fields[i].next;
        }
        if (next) { error_ = Status::BadChain; return stop(); }
        observed.value=out;observed.complete=true;
        return true;
    }
};

#ifdef _WIN32
inline bool windowsReadSeh(Address at, void* out, std::size_t size) {
    __try { std::memcpy(out, reinterpret_cast<const void*>(at), size); return true; }
    __except(getterExceptionFilter(GetExceptionCode())) { return false; }
}
inline bool windowsRead(void*, Address at, void* out, std::size_t size) { return windowsReadSeh(at, out, size); }
inline std::uint64_t windowsThread(void*) { return GetCurrentThreadId(); }
inline Address windowsResolve(void*, Address module, const char* name) {
    return reinterpret_cast<Address>(GetProcAddress(reinterpret_cast<HMODULE>(module), name));
}
// Callers must provide existing module handles. No module is loaded here.
inline BindingResult bindAlreadyLoaded(HMODULE game, HMODULE runtime) {
    return bindModules({nullptr, &windowsRead, &windowsThread}, reinterpret_cast<Address>(game),
        reinterpret_cast<Address>(runtime), &windowsResolve, nullptr);
}
#endif
} // namespace zonefpv::camera_reflection
#undef ZFPV_GETTER_CALL
