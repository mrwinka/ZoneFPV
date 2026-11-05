#define ZFPV_CAMERA_REFLECTION_TEST
#include "native_camera_reflection_provider.h"
#include <functional>
#include <iostream>
#include <map>
#include <stdexcept>
#include <string>
#include <vector>
#include <thread>
#include <mutex>
#include <condition_variable>
#include <chrono>

namespace cr = zonefpv::camera_reflection;
namespace cp = zonefpv::camera_prototype;
using cr::Address; using cr::Role; using cr::Status;
#define CHECK(x) do { if (!(x)) throw std::runtime_error(std::string("line ") + std::to_string(__LINE__) + ": " #x); } while (false)
namespace {
struct Bytes {
    std::map<Address, std::vector<unsigned char>> cells;
    template<class T> void put(Address at, T value) { auto& c = cells[at]; c.resize(sizeof(value)); std::memcpy(c.data(), &value, sizeof(value)); }
    void putBytes(Address at, const void* data, std::size_t size) { auto& c = cells[at]; c.resize(size); std::memcpy(c.data(), data, size); }
    bool read(Address at, void* out, std::size_t size) const {
        auto it = cells.upper_bound(at); if (it == cells.begin()) return false; --it;
        if (at - it->first > it->second.size() || size > it->second.size() - static_cast<std::size_t>(at - it->first)) return false;
        std::memcpy(out, it->second.data() + (at - it->first), size); return true;
    }
    template<class T> T get(Address at) const { T value{}; CHECK(read(at, &value, sizeof(value))); return value; }
};
struct Fixture;
Fixture* active = nullptr;
template<Role R> const void* referenceGetter(const void* object);
template<Role R> const void* pointerGetter(const void* object);
template<Role R> const void* staticGetter();
template<Role R> std::uint64_t scalarGetter(const void* object);
const void* findObject(const void*, const void*, const wchar_t*, bool, const void*);
const void* findFunction(const void*, const wchar_t*);
bool ownerIsObject(const void*);
cr::NativeExec nativeFunction(const void*);
void* findName(zonefpv::camera_owner::NameStorage*,const wchar_t*,std::int32_t,void*);
const void* packageClass();

struct Fixture {
    static constexpr Address game = 0x140000000, runtime = 0x180000000;
    static constexpr Address chunk = 0x61000000, chunks = 0x60000000;
    static constexpr Address interfaceType = 0x70000000, floatType = 0x70001000;
    static constexpr Address interfaceField = 0x71000100, weightField = 0x71000200, removeField = 0x71000300;
    Bytes memory;
    std::map<std::pair<Role, Address>, Address> references, pointers;
    std::map<std::pair<Role, Address>, std::uint64_t> scalars;
    std::map<Role, Address> statics;
    // Different objects deliberately share leaf names. Only a fully qualified
    // lookup can select the native class without adopting the live component.
    std::map<std::wstring, Address> qualifiedObjects;
    std::vector<std::wstring> lookupRequests;
    std::array<Address, static_cast<std::size_t>(Role::Count)> functions{};
    std::array<Address,2> ownerFunctions{};
    std::map<std::wstring,std::uint64_t> literalWords;
    std::function<void(Fixture&,zonefpv::camera_owner::Role)> onOwnerGetter{};
    unsigned ownerCalls=0;
    std::array<unsigned, static_cast<std::size_t>(Role::Count)> roleCalls{};
    std::atomic<std::uint64_t> epoch{4};
    std::uint64_t thread = 800;
    cr::Context context{};
    cr::SignaturePolicy policy{true, 501, 502, {0x04020401, 0x04020401}, {cp::parmFlag, cp::parmFlag}, {cp::parmFlag, cp::parmFlag}};
    unsigned calls = 0, reads = 0;
    Address nextReference = 0x72000000;
    std::function<void(Fixture&, Role, Address)> onGetter{};
    std::function<void(Fixture&, Address)> onRead{};
    std::string missingExport;
    bool wrongExport = false;
    cr::Provider* reentrantProvider = nullptr;

    cp::Identity object(unsigned index, Address klass) {
        cp::Identity id{0x10000000ull + index * 0x1000ull, 0x40000000, klass, 1000ull + index,
            static_cast<std::int32_t>(index), static_cast<std::int32_t>(100 + index)};
        memory.put(id.address, id.vtable); memory.put(id.address + 8, std::uint32_t{0});
        memory.put(id.address + 0xc, id.index); memory.put(id.address + 0x10, id.klass); memory.put(id.address + 0x18, id.name);
        memory.put(chunk + index * 24, id.address); memory.put(chunk + index * 24 + 8, std::uint32_t{0}); memory.put(chunk + index * 24 + 16, id.serial);
        return id;
    }
    static Address obj(unsigned i) { return 0x10000000ull + i * 0x1000ull; }
    template<class T> void ref(Role role, Address objectAddress, T value) {
        auto key = std::make_pair(role, objectAddress);
        auto it = references.find(key);
        if (it == references.end()) { references[key] = nextReference; nextReference += 32; }
        memory.put(references[key], value);
    }
    void type(Address address, std::uint64_t name, std::uint64_t flags) {
        references[{Role::TypeName, address}] = nextReference;
        memory.put(nextReference, name); nextReference += 32;
        scalars[{Role::TypeCastFlags, address}] = flags;
    }
    void field(Address address, Address owner, bool isInterface, std::uint32_t offset, Address next) {
        const Address variant = address + 0x800;
        references[{Role::FieldOwner, address}] = variant;
        scalars[{Role::OwnerIsObject, variant}] = 1;
        pointers[{Role::OwnerToObject, variant}] = owner;
        ref(Role::FieldClass, address, isInterface ? interfaceType : floatType);
        references[{Role::FieldName, address}] = nextReference;
        memory.put(nextReference, std::uint64_t{isInterface ? 501u : 502u}); nextReference += 32;
        ref(Role::ArrayDim, address, std::int32_t{1});
        ref(Role::ElementSize, address, std::int32_t{isInterface ? 16 : 4});
        ref(Role::PropertyOffset, address, static_cast<std::int32_t>(offset));
        ref(Role::PropertyFlags, address, cp::parmFlag); ref(Role::FieldNext, address, next);
        if (isInterface) ref(Role::InterfaceClass, address, obj(9));
    }
    void function(Address address, bool add) {
        ref(Role::Outer, address, obj(7)); ref(Role::FunctionFlags, address, std::uint32_t{0x04020401});
        ref(Role::NumParms, address, static_cast<std::uint8_t>(add ? 2 : 1));
        ref(Role::ParmsSize, address, std::uint16_t{96}); ref(Role::ReturnOffset, address, std::uint16_t{0xffff});
        pointers[{Role::NativeEntry, address}] = game + (add ? 0x5585f5c : 0x5586212);
        ref(Role::ChildProperties, address, add ? weightField : removeField);
    }
    void headers(Address base, std::uint32_t stamp, std::uint32_t size) {
        memory.put(base, std::uint16_t{0x5a4d}); memory.put(base + 0x3c, std::int32_t{128});
        memory.put(base + 128, std::uint32_t{0x4550}); memory.put(base + 132, std::uint16_t{0x8664});
        memory.put(base + 136, stamp); memory.put(base + 152, std::uint16_t{0x20b}); memory.put(base + 208, size);
    }
    Fixture() {
        active = this;
        memory.put(game + 0xa0e68d0, chunks); memory.put(chunks, chunk); memory.put(game + 0xa0e68e4, std::int32_t{32});
        object(5, obj(5)); object(6, obj(5)); object(7, obj(5)); object(8, obj(5)); object(9, obj(5));
        const auto camera = object(1, obj(8)); const auto actor = object(2, obj(5)); const auto world = object(3, obj(5));
        object(10, obj(6)); object(11, obj(6));
        object(13,obj(5));object(14,obj(13));
        ref(Role::Outer,obj(7),obj(14));ref(Role::Outer,obj(9),obj(14));ref(Role::Outer,obj(14),Address{0});
        literalWords={{L"CameraComponent",1007},{L"/Script/Engine",1014},{L"BlendableInterface",1009},{L"AddOrUpdateBlendable",1010},{L"RemoveBlendable",1011},
            {L"InBlendableObject",501},{L"InWeight",502}};
        memory.put(runtime+0xf66808,std::uint8_t{1});memory.put(runtime+0xf667f0,Address{game+0x350010});
        ownerFunctions={reinterpret_cast<Address>(&findName),reinterpret_cast<Address>(&packageClass)};
        context = {camera, actor, world, &epoch, 4, thread};
        qualifiedObjects = {{L"/Script/Engine.CameraComponent", obj(7)}, {L"/Script/Engine.BlendableInterface", obj(9)},
            {L"/Game/World.CameraActor:CameraComponent", camera.address}, {L"/Script/Foreign.CameraComponent", obj(8)}};
        ref(Role::Outer, camera.address, actor.address); pointers[{Role::World, camera.address}] = world.address;
        ref(Role::SuperStruct, obj(8), obj(7)); ref(Role::SuperStruct, obj(7), Address{0});
        statics[Role::UClassType] = obj(5); statics[Role::UFunctionType] = obj(6);
        statics[Role::InterfaceTypeStorage] = runtime + 0xf69e40; statics[Role::FloatTypeStorage] = runtime + 0xf67de8;
        pointers[{Role::ToFieldClass, runtime + 0xf69e40}] = interfaceType;
        pointers[{Role::ToFieldClass, runtime + 0xf67de8}] = floatType;
        type(interfaceType, 2001, 0x10000); type(floatType, 2002, 0x20000);
        function(obj(10), true); function(obj(11), false);
        field(interfaceField, obj(10), true, 24, 0); field(weightField, obj(10), false, 4, interfaceField);
        field(removeField, obj(11), true, 48, 0);
#define REF(role) functions[static_cast<std::size_t>(Role::role)] = reinterpret_cast<Address>(&referenceGetter<Role::role>)
        REF(FunctionFlags); REF(NumParms); REF(ParmsSize); REF(ReturnOffset); REF(ChildProperties); REF(Outer); REF(SuperStruct);
        REF(ArrayDim); REF(ElementSize); REF(PropertyOffset); REF(PropertyFlags); REF(FieldClass); REF(FieldNext); REF(FieldName); REF(FieldOwner); REF(TypeName); REF(InterfaceClass);
#undef REF
#define PTR(role) functions[static_cast<std::size_t>(Role::role)] = reinterpret_cast<Address>(&pointerGetter<Role::role>)
        PTR(World); PTR(OwnerToObject); PTR(ToFieldClass);
#undef PTR
#define STATIC(role) functions[static_cast<std::size_t>(Role::role)] = reinterpret_cast<Address>(&staticGetter<Role::role>)
        STATIC(InterfaceTypeStorage); STATIC(FloatTypeStorage); STATIC(UClassType); STATIC(UFunctionType);
#undef STATIC
        functions[static_cast<std::size_t>(Role::TypeCastFlags)] = reinterpret_cast<Address>(&scalarGetter<Role::TypeCastFlags>);
        functions[static_cast<std::size_t>(Role::NameWord)] = reinterpret_cast<Address>(&scalarGetter<Role::NameWord>);
        functions[static_cast<std::size_t>(Role::FindObject)] = reinterpret_cast<Address>(&findObject);
        functions[static_cast<std::size_t>(Role::FunctionByName)] = reinterpret_cast<Address>(&findFunction);
        functions[static_cast<std::size_t>(Role::OwnerIsObject)] = reinterpret_cast<Address>(&ownerIsObject);
        functions[static_cast<std::size_t>(Role::NativeEntry)] = reinterpret_cast<Address>(&nativeFunction);
        headers(game, 0xcd15cbee, 0xb963000); headers(runtime, 0x6a880a94, 0xfca000);
        for (const auto& p : cr::exportProfiles) memory.putBytes(runtime + p.rva, p.bytes.data(), p.bytes.size());
        for(const auto& p:zonefpv::camera_owner::profiles)memory.putBytes(runtime+p.rva,p.bytes.data(),p.bytes.size());
        for (const auto& p : cr::gameByteProfiles) memory.putBytes(game + p.rva, p.bytes.data(), p.bytes.size());
    }
    void hit(Role role, Address objectAddress) { ++calls; ++roleCalls[static_cast<std::size_t>(role)]; if (onGetter) onGetter(*this, role, objectAddress); }
    static bool read(void* opaque, Address at, void* out, std::size_t size) {
        auto& f = *static_cast<Fixture*>(opaque); ++f.reads; if (f.onRead) f.onRead(f, at); return f.memory.read(at, out, size);
    }
    static std::uint64_t currentThread(void* opaque) { return static_cast<Fixture*>(opaque)->thread; }
    static Address resolve(void* opaque, Address module, const char* name) {
        auto& f = *static_cast<Fixture*>(opaque); CHECK(module == runtime);
        if (f.missingExport == name) return 0;
        for (const auto& p : cr::exportProfiles) if (std::string(name) == p.name) return runtime + p.rva + (f.wrongExport ? 1u : 0u);
        for(const auto& p:zonefpv::camera_owner::profiles)if(std::string(name)==p.name)return runtime+p.rva+(f.wrongExport?1u:0u);
        return 0;
    }
    cr::Memory memoryApi() { return {this, &read, &currentThread}; }
    cr::Bindings bindings() const { return cr::Bindings::fixture(game, functions,ownerFunctions); }
    cr::Acquisition run(cp::Kind kind = cp::Kind::Add, bool withPolicy = true) {
        cr::Provider p(bindings(), memoryApi()); return p.acquire(context, kind, withPolicy ? policy : cr::SignaturePolicy{});
    }
    void strictFlags() {
        ref(Role::PropertyFlags,interfaceField,std::uint64_t{0x001c001040000280});
        ref(Role::PropertyFlags,removeField,std::uint64_t{0x001c001040000280});
        ref(Role::PropertyFlags,weightField,std::uint64_t{0x0018001040000280});
    }
    cr::Acquisition runStrict(cp::Kind kind = cp::Kind::Add) {
        cr::Provider p(bindings(),memoryApi());return p.acquireStrictMetadata(context,kind);
    }
};
template<Role R> const void* referenceGetter(const void* object) {
    auto& f = *active; const auto a = reinterpret_cast<Address>(object); f.hit(R, a); return reinterpret_cast<const void*>(f.references.at({R, a}));
}
template<Role R> const void* pointerGetter(const void* object) {
    auto& f = *active; const auto a = reinterpret_cast<Address>(object); f.hit(R, a); return reinterpret_cast<const void*>(f.pointers.at({R, a}));
}
template<Role R> const void* staticGetter() { auto& f = *active; f.hit(R, 0); return reinterpret_cast<const void*>(f.statics.at(R)); }
template<Role R> std::uint64_t scalarGetter(const void* object) {
    auto& f = *active; const auto a = reinterpret_cast<Address>(object); f.hit(R, a);
    if constexpr (R == Role::NameWord) return f.memory.get<std::uint64_t>(a);
    else return f.scalars.at({R, a});
}
const void* findObject(const void* klass, const void* outer, const wchar_t* text, bool exact, const void* searcher) {
    auto& f = *active; f.hit(Role::FindObject, 0); CHECK(!klass && !outer && !exact && !searcher && text);
    f.lookupRequests.emplace_back(text);
    const auto found = f.qualifiedObjects.find(text);
    return found == f.qualifiedObjects.end() ? nullptr : reinterpret_cast<const void*>(found->second);
}
const void* findFunction(const void* camera, const wchar_t* text) {
    auto& f = *active; f.hit(Role::FunctionByName, reinterpret_cast<Address>(camera)); CHECK(reinterpret_cast<Address>(camera) == f.context.camera.address);
    if (std::wstring(text) == L"AddOrUpdateBlendable") return reinterpret_cast<const void*>(Fixture::obj(10));
    CHECK(std::wstring(text) == L"RemoveBlendable"); return reinterpret_cast<const void*>(Fixture::obj(11));
}
bool ownerIsObject(const void* variant) { auto& f = *active; const auto a = reinterpret_cast<Address>(variant); f.hit(Role::OwnerIsObject, a); return f.scalars.at({Role::OwnerIsObject, a}) != 0; }
cr::NativeExec nativeFunction(const void* object) { auto& f = *active; const auto a = reinterpret_cast<Address>(object); f.hit(Role::NativeEntry, a); return reinterpret_cast<cr::NativeExec>(f.pointers.at({Role::NativeEntry, a})); }
void* findName(zonefpv::camera_owner::NameStorage* output,const wchar_t* text,std::int32_t mode,void* overrideFunction) {
    auto& f=*active;++f.calls;++f.ownerCalls;CHECK(output&&text&&mode==0&&!overrideFunction);
    if(f.onOwnerGetter)f.onOwnerGetter(f,zonefpv::camera_owner::Role::NameFindConstructor);
    const auto it=f.literalWords.find(text);const std::uint64_t value=it==f.literalWords.end()?0:it->second;
    std::memcpy(output,&value,8);return output;
}
const void* packageClass(){auto& f=*active;++f.calls;++f.ownerCalls;
    if(f.onOwnerGetter)f.onOwnerGetter(f,zonefpv::camera_owner::Role::PackageClass);
    return reinterpret_cast<const void*>(Fixture::obj(13));}
void unavailable(Fixture& f, Status expected) { const auto r = f.run(); CHECK(r.status == expected && !r.validated); }
}

int main() {
    using Test = std::pair<const char*, std::function<void()>>;
    const std::vector<Test> tests = {
        {"bind exact fake PE identities all30 export RVAs and byte windows without executing image", [] { Fixture f; const auto b = cr::bindModules(f.memoryApi(), Fixture::game, Fixture::runtime, &Fixture::resolve, &f); CHECK(b.bindings.ready() && b.status == Status::ReadyReflectionOnly && f.calls == 0); }},
        {"unknown runtime or game PE identities fail closed", [] { Fixture a; a.memory.put(Fixture::runtime + 136, std::uint32_t{1}); CHECK(cr::bindModules(a.memoryApi(), Fixture::game, Fixture::runtime, &Fixture::resolve, &a).status == Status::BadModule); Fixture b; b.memory.put(Fixture::game + 208, std::uint32_t{1}); CHECK(cr::bindModules(b.memoryApi(), Fixture::game, Fixture::runtime, &Fixture::resolve, &b).status == Status::BadModule); }},
        {"missing forwarded or relocated export cannot bind", [] { Fixture a; a.missingExport = cr::exportProfiles[4].name; CHECK(cr::bindModules(a.memoryApi(), Fixture::game, Fixture::runtime, &Fixture::resolve, &a).status == Status::MissingExport); Fixture b; b.wrongExport = true; CHECK(cr::bindModules(b.memoryApi(), Fixture::game, Fixture::runtime, &Fixture::resolve, &b).status == Status::WrongExport); }},
        {"one altered runtime or native camera byte rejects binding", [] { Fixture a; a.memory.cells.at(Fixture::runtime + cr::exportProfiles[0].rva)[0] ^= 1; CHECK(cr::bindModules(a.memoryApi(), Fixture::game, Fixture::runtime, &Fixture::resolve, &a).status == Status::WrongBytes); Fixture b; b.memory.cells.at(Fixture::game + cr::gameByteProfiles[0].rva)[0] ^= 1; CHECK(cr::bindModules(b.memoryApi(), Fixture::game, Fixture::runtime, &Fixture::resolve, &b).status == Status::WrongBytes); }},
        {"unreadable export byte window separately rejects binding", [] { Fixture f; f.memory.cells.erase(Fixture::runtime + cr::exportProfiles[0].rva); CHECK(cr::bindModules(f.memoryApi(), Fixture::game, Fixture::runtime, &Fixture::resolve, &f).status == Status::WrongBytes); }},
        {"actual getter-shaped references acquire reordered Add snapshot and kernel validation", [] { Fixture f; const auto r = f.run(); CHECK(r.status == Status::ReadyReflectionOnly && r.metadataComplete && r.validated); CHECK(r.function.fields[0].offset == 4 && r.function.fields[1].offset == 24 && r.function.nativeEntry == Fixture::game + 0x5585f5c); CHECK(r.getterCalls == f.calls && r.getterCalls <= 160 && r.memoryReads <= 65536); cp::Parameters packed; cp::InterfaceValue value{f.context.camera, r.contract.interfaceClass, {f.context.camera.address, 0x76543210}, true}; CHECK(cp::pack(*r.validated, f.context.camera, value, .25f, packed) == cp::Error::None); std::uint64_t word = 0; std::memcpy(&word, packed.data() + 24, 8); CHECK(word == f.context.camera.address); std::cout << "METRIC injected Add acquisition getters=" << r.getterCalls << " memoryReads=" << r.memoryReads << " (not native timings)\n"; }},
        {"Remove acquires independent gapped InterfaceProperty without float", [] { Fixture f; const auto r = f.run(cp::Kind::Remove); CHECK(r.status == Status::ReadyReflectionOnly && r.validated && r.function.fieldCount == 1 && r.function.fields[0].offset == 48); }},
        {"missing signature policy reports observed metadata unavailable for use", [] { Fixture f; const auto r = f.run(cp::Kind::Add, false); CHECK(r.metadataComplete && !r.validated && r.status == Status::SignaturePolicyUnavailable); }},
        {"strict metadata uses independent7 literals one acquisition and two snapshots", [] {
            Fixture f;f.strictFlags();const auto r=f.runStrict();
            CHECK(r.status==Status::ReadyReflectionOnly&&r.metadataComplete&&r.validated);
            CHECK(r.contract.blendableName==501&&r.contract.weightName==502&&r.trace.literalWords[5]==501&&r.trace.literalWords[6]==502);
            CHECK(r.validated->interfaceOffset()==24&&r.validated->weightOffset()==4&&r.trace.first.complete&&r.trace.second.complete);
            CHECK(f.roleCalls[static_cast<std::size_t>(Role::FunctionByName)]==1&&f.roleCalls[static_cast<std::size_t>(Role::FunctionFlags)]==2);
            CHECK(f.roleCalls[static_cast<std::size_t>(Role::FieldName)]==4&&r.getterCalls==f.calls&&r.getterCalls<=160&&r.memoryReads<=65536);
            std::cout<<"METRIC injected strict Add getters="<<r.getterCalls<<" memoryReads="<<r.memoryReads<<" (not native timings)\n";
        }},
        {"strict metadata derives reflected live20byte Add and16byte Remove sizes", [] {
            Fixture f;f.strictFlags();f.ref(Role::ParmsSize,Fixture::obj(10),std::uint16_t{20});
            f.ref(Role::ChildProperties,Fixture::obj(10),Fixture::interfaceField);
            f.ref(Role::PropertyOffset,Fixture::interfaceField,std::int32_t{0});f.ref(Role::FieldNext,Fixture::interfaceField,Fixture::weightField);
            f.ref(Role::PropertyOffset,Fixture::weightField,std::int32_t{16});f.ref(Role::FieldNext,Fixture::weightField,Address{0});
            const auto add=f.runStrict();CHECK(add.validated&&add.validated->size()==20&&add.validated->weightOffset()==16);
            f.ref(Role::ParmsSize,Fixture::obj(11),std::uint16_t{16});f.ref(Role::PropertyOffset,Fixture::removeField,std::int32_t{0});
            const auto remove=f.runStrict(cp::Kind::Remove);CHECK(remove.validated&&remove.validated->size()==16&&remove.function.fieldCount==1);
        }},
        {"strict expected names never self-authorize observed comparison-index collisions", [] {
            for(unsigned kind=0;kind<3;++kind){Fixture f;f.strictFlags();
                f.ref(Role::FieldName,Fixture::interfaceField,kind==0?std::uint64_t{999}:kind==1?(1ull<<32)|501:std::uint64_t{502});
                const auto r=f.runStrict();CHECK(r.status==Status::SignatureRejected&&r.metadataComplete&&!r.validated);
                CHECK(r.contract.blendableName==501&&r.trace.literalWords[5]==501&&r.trace.first.complete&&r.trace.second.complete);
            }
        }},
        {"strict absent numbered or colliding independent literals reject before object lookup", [] {
            for(unsigned kind=0;kind<3;++kind){Fixture f;f.strictFlags();
                f.literalWords[L"InBlendableObject"]=kind==0?0:kind==1?(1ull<<32)|501:502;
                const auto r=f.runStrict();CHECK(r.status==Status::LiteralUnavailable&&!r.metadataComplete&&!r.validated);
                CHECK(f.lookupRequests.empty()&&f.roleCalls[static_cast<std::size_t>(Role::FunctionByName)]==0);
            }
        }},
        {"strict immutable flags reject extra or missing runtime bits without widening", [] {
            for(unsigned kind=0;kind<3;++kind){Fixture f;f.strictFlags();
                if(kind==0)f.ref(Role::FunctionFlags,Fixture::obj(10),std::uint32_t{0x04020409});
                if(kind==1)f.ref(Role::PropertyFlags,Fixture::interfaceField,std::uint64_t{0x001c001040000280}|(1ull<<63));
                if(kind==2)f.ref(Role::PropertyFlags,Fixture::weightField,std::uint64_t{0x0018001040000280}&~0x200ull);
                const auto r=f.runStrict();CHECK(r.status==Status::SignatureRejected&&r.metadataComplete&&!r.validated);
            }
        }},
        {"strict Find0 parameter callbacks retain thread epoch and constructor guards", [] {
            for(unsigned kind=0;kind<3;++kind){Fixture f;f.strictFlags();unsigned stop=0;
                f.onOwnerGetter=[kind,&stop](Fixture& g,zonefpv::camera_owner::Role){if(g.ownerCalls!=6)return;stop=g.calls;
                    if(kind==0)g.epoch++;if(kind==1)g.thread++;if(kind==2)g.memory.put(Fixture::runtime+0xf667f0,Address{Fixture::game+0x350018});};
                const auto r=f.runStrict();CHECK(!r.metadataComplete&&!r.validated&&stop&&f.calls==stop);
                CHECK(r.status==(kind==2?Status::ConstructorUnavailable:Status::WrongThreadOrEpoch));
            }
        }},
        {"ordinary raw acquisition retains5 calls and leaves new expected-name slots empty", [] {
            Fixture f;const auto r=f.run(cp::Kind::Add,false);
            CHECK(r.status==Status::SignaturePolicyUnavailable&&!r.validated&&r.trace.literalWords[5]==0&&r.trace.literalWords[6]==0);
            CHECK(r.getterCalls==107&&r.memoryReads==25417);
        }},
        {"strict16-class chain fits unchanged budgets and17 remains rejected", [] {
            for(unsigned extra:{14u,15u}){Fixture f;f.strictFlags();f.memory.put(Fixture::game+0xa0e68e4,std::int32_t{64});
                f.ref(Role::SuperStruct,Fixture::obj(8),Fixture::obj(16));
                for(unsigned i=0;i<extra;++i){f.object(16+i,Fixture::obj(5));f.ref(Role::SuperStruct,Fixture::obj(16+i),i+1==extra?Fixture::obj(7):Fixture::obj(17+i));}
                const auto r=f.runStrict();if(extra==14){CHECK(r.validated&&r.trace.classCount==16&&r.getterCalls<=160&&r.memoryReads<=65536);}
                else CHECK(r.status==Status::BadChain&&!r.metadataComplete&&!r.validated);
            }
        }},
        {"current chain owner succeeds when duplicate-name global CameraComponent lookup is absent or foreign", [] {
            Fixture f; f.qualifiedObjects.erase(L"/Script/Engine.CameraComponent"); const auto r=f.run();
            CHECK(r.status==Status::ReadyReflectionOnly&&r.validated&&r.trace.ownerQualified);
            CHECK(f.lookupRequests==std::vector<std::wstring>({L"/Script/Engine.BlendableInterface"}));
            CHECK(r.trace.cameraClass==Fixture::obj(7)&&r.trace.ownerPackage.address==Fixture::obj(14));
            CHECK(r.trace.ownerPackage==r.trace.interfacePackage&&r.trace.packageClass==Fixture::obj(13));
            CHECK(r.trace.functionIdentity.name==r.trace.literalWords[3]&&r.trace.coldCallbacksMayHaveOccurred);
            CHECK(r.getterCalls<=160&&r.memoryReads<=65536);
        }},
        {"remaining qualified interface lookup failures never use short-name or first-match fallback", [] {
            Fixture a;a.qualifiedObjects.erase(L"/Script/Engine.BlendableInterface");const auto ra=a.run();
            CHECK(ra.status==Status::ObjectUnavailable&&ra.trace.stage==cr::AcquisitionStage::BlendableClassCapture&&!ra.metadataComplete);
            Fixture b;b.qualifiedObjects[L"/Script/Engine.BlendableInterface"]=3;const auto rb=b.run();
            CHECK(rb.status==Status::ObjectUnavailable&&rb.trace.blendableClass==3);
            CHECK(b.lookupRequests==std::vector<std::wstring>({L"/Script/Engine.BlendableInterface"}));
        }},
        {"lookup exception reports interface stage and no function getter follows", [] {
            Fixture f;f.onGetter=[](Fixture&,Role role,Address){if(role==Role::FindObject)throw std::runtime_error("lookup unavailable");};
            const auto r=f.run();CHECK(r.status==Status::GetterUnavailable&&r.trace.stage==cr::AcquisitionStage::BlendableClassLookup);
            CHECK(f.roleCalls[static_cast<std::size_t>(Role::FunctionByName)]==0&&!r.metadataComplete);
        }},
        {"owner binding is independently profiled and unavailable extras cannot invoke a constructor", [] {
            Fixture f;auto bound=cr::bindModules(f.memoryApi(),Fixture::game,Fixture::runtime,&Fixture::resolve,&f);
            CHECK(bound.bindings.ready()&&bound.bindings.ownerReady());
            f.missingExport=zonefpv::camera_owner::profiles[0].name;
            bound=cr::bindModules(f.memoryApi(),Fixture::game,Fixture::runtime,&Fixture::resolve,&f);
            CHECK(bound.bindings.ready()&&!bound.bindings.ownerReady());
            cr::Provider p(bound.bindings,f.memoryApi());const auto r=p.acquire(f.context,cp::Kind::Add,f.policy);
            CHECK(r.status==Status::OwnerBindingUnavailable&&f.calls==0);
            f.ownerFunctions[0]=0;CHECK(f.run().status==Status::OwnerBindingUnavailable&&f.calls==0);
        }},
        {"literal Find0 uses only private8byte storage and never a nonnull override", [] {
            Fixture f;struct Storage{std::uint64_t before=0x12345678;zonefpv::camera_owner::NameStorage name{};std::uint64_t after=0x87654321;} value;
            CHECK(findName(&value.name,L"CameraComponent",0,nullptr)==&value.name);
            CHECK(value.before==0x12345678&&value.after==0x87654321&&zonefpv::camera_owner::word(value.name)==1007);
            CHECK(findName(&value.name,L"not_present",0,nullptr)==&value.name&&zonefpv::camera_owner::word(value.name)==0);
        }},
        {"unready absent or changed constructor rejects before further native calls", [] {
            Fixture a;a.memory.put(Fixture::runtime+0xf66808,std::uint8_t{0});CHECK(a.run().status==Status::ConstructorUnavailable&&a.calls==0);
            Fixture b;b.memory.put(Fixture::runtime+0xf667f0,Address{0});CHECK(b.run().status==Status::ConstructorUnavailable&&b.calls==0);
            Fixture c;c.onOwnerGetter=[](Fixture& g,zonefpv::camera_owner::Role role){if(role==zonefpv::camera_owner::Role::NameFindConstructor)g.memory.put(Fixture::runtime+0xf667f0,Address{Fixture::game+0x350020});};
            const auto r=c.run();CHECK(r.status==Status::ConstructorUnavailable&&r.getterCalls==1&&c.calls==1);
        }},
        {"missing numbered or wrong independent literal never becomes its own expected name", [] {
            Fixture a;a.literalWords[L"CameraComponent"]=0;CHECK(a.run().status==Status::LiteralUnavailable);
            Fixture b;b.literalWords[L"CameraComponent"]|=std::uint64_t{1}<<32;CHECK(b.run().status==Status::LiteralUnavailable);
            Fixture c;c.literalWords[L"CameraComponent"]=777;CHECK(c.run().status==Status::WrongQualifiedOwner);
            Fixture d;d.memory.put(Fixture::obj(10)+0x18,std::uint64_t{1010}|(std::uint64_t{1}<<32));CHECK(d.run().status==Status::WrongQualifiedOwner);
        }},
        {"derived owner still requires exact UClass membership and native thunk before property getters", [] {
            Fixture a;const auto foreign=a.object(12,Fixture::obj(5));a.ref(Role::Outer,Fixture::obj(10),foreign.address);
            CHECK(a.run().status==Status::WrongOwner&&a.roleCalls[static_cast<std::size_t>(Role::FieldOwner)]==0);
            Fixture b;b.pointers[{Role::NativeEntry,Fixture::obj(10)}]++;CHECK(b.run().status==Status::WrongNativeEntry&&b.roleCalls[static_cast<std::size_t>(Role::FieldOwner)]==0);
        }},
        {"qualified owner and interface require exact package identity type name and null outer", [] {
            Fixture a;a.memory.put(Fixture::obj(14)+0x18,std::uint64_t{999});CHECK(a.run().status==Status::WrongQualifiedOwner);
            Fixture b;b.memory.put(Fixture::obj(14)+0x10,Fixture::obj(5));CHECK(b.run().status==Status::WrongQualifiedOwner);
            Fixture c;c.ref(Role::Outer,Fixture::obj(14),Fixture::obj(3));CHECK(c.run().status==Status::WrongQualifiedOwner);
            Fixture d;auto other=d.object(12,Fixture::obj(13));d.memory.put(other.address+0x18,std::uint64_t{1014});d.ref(Role::Outer,other.address,Address{0});d.ref(Role::Outer,Fixture::obj(7),other.address);
            CHECK(d.run().status==Status::WrongQualifiedOwner);
        }},
        {"post-descriptor owner package replacement cannot reuse initially matching package proof", [] {
            Fixture f;auto other=f.object(12,Fixture::obj(13));f.memory.put(other.address+0x18,std::uint64_t{1014});f.ref(Role::Outer,other.address,Address{0});
            f.onGetter=[](Fixture& g,Role role,Address){if(role==Role::FunctionFlags)g.ref(Role::Outer,Fixture::obj(7),Fixture::obj(12));};
            const auto r=f.run();CHECK(r.status==Status::IdentityChanged&&!r.metadataComplete&&r.trace.first.complete&&r.trace.second.complete);
        }},
        {"sixteen native classes fit explicit25 anchors and one-more chain rejects", [] {
            for(unsigned extra: {14u,15u}){Fixture f;f.memory.put(Fixture::game+0xa0e68e4,std::int32_t{64});
                f.ref(Role::SuperStruct,Fixture::obj(8),Fixture::obj(16));
                for(unsigned i=0;i<extra;++i){f.object(16+i,Fixture::obj(5));f.ref(Role::SuperStruct,Fixture::obj(16+i),i+1==extra?Fixture::obj(7):Fixture::obj(17+i));}
                const auto r=f.run();if(extra==14){CHECK(r.status==Status::ReadyReflectionOnly&&r.validated&&r.trace.classCount==16);CHECK(r.getterCalls<=160&&r.memoryReads<=65536);}
                else CHECK(r.status==Status::BadChain&&!r.metadataComplete&&r.trace.classCount==16);
            }
        }},
        {"partial shape and field observations preserve available scalars without completed metadata", [] {
            Fixture a;a.ref(Role::NumParms,Fixture::obj(10),std::uint8_t{255});const auto ra=a.run();
            CHECK(ra.status==Status::BadShape&&!ra.metadataComplete&&ra.trace.first.attempted&&!ra.trace.first.complete);
            CHECK(ra.trace.first.mask==63&&ra.trace.first.value.numParms==255&&ra.trace.first.value.flags==0x04020401&&ra.trace.first.attemptedFields==0);
            Fixture b;b.ref(Role::PropertyOffset,Fixture::weightField,std::int32_t{-1});const auto rb=b.run();
            CHECK(rb.status==Status::BadShape&&!rb.metadataComplete&&rb.trace.first.attemptedFields==1&&rb.trace.first.value.fieldCount==0);
            const auto& field=rb.trace.first.fields[0];CHECK(!field.complete&&field.rawOffset==-1&&(field.mask&1024)&&field.value.flags==cp::parmFlag&&field.value.name==502);
            Fixture c;c.ref(Role::ChildProperties,Fixture::obj(10),Address{0x12345});const auto rc=c.run();
            CHECK(rc.status==Status::BadChain&&rc.trace.first.attemptedFields==1&&rc.trace.first.fields[0].value.address==0x12345);
            CHECK(rc.trace.first.fields[0].mask==0&&!rc.trace.first.fields[0].complete&&c.roleCalls[static_cast<std::size_t>(Role::FieldOwner)]==0);
        }},
        {"missing module binding or context does not call a getter", [] { Fixture f; cr::Provider p({}, f.memoryApi()); CHECK(p.acquire(f.context, cp::Kind::Add, f.policy).status == Status::Unbound && f.calls == 0); f.context.epoch = nullptr; unavailable(f, Status::MissingContext); CHECK(f.calls == 0); }},
        {"wrong initial thread or epoch gives zero getter calls", [] { Fixture a; a.thread++; unavailable(a, Status::WrongThreadOrEpoch); CHECK(a.calls == 0); Fixture b; b.epoch++; unavailable(b, Status::WrongThreadOrEpoch); CHECK(b.calls == 0); }},
        {"camera CDO dead slot zero serial stale name and recycled slot reject before getter", [] { Fixture a; a.memory.put(a.context.camera.address + 8, std::uint32_t{0x10}); unavailable(a, Status::ObjectUnavailable); CHECK(a.calls == 0); Fixture b; b.memory.put(Fixture::chunk + 24 + 16, std::int32_t{0}); unavailable(b, Status::ObjectUnavailable); CHECK(b.calls == 0); Fixture c; c.memory.put(c.context.camera.address + 0x18, std::uint64_t{99999}); unavailable(c, Status::IdentityChanged); CHECK(c.calls == 0); Fixture d; d.memory.put(Fixture::chunk + 24, Address{0x99999000}); unavailable(d, Status::ObjectUnavailable); CHECK(d.calls == 0); }},
        {"late getter recycling camera stops every subsequent getter", [] { Fixture f; unsigned stopped = 0; f.onGetter = [&](Fixture& g, Role r, Address) { if (r == Role::FunctionFlags) { g.memory.put(Fixture::chunk + 24 + 16, std::int32_t{999}); stopped = g.calls; } }; unavailable(f, Status::IdentityChanged); CHECK(stopped && f.calls == stopped); }},
        {"late template flag change preserves dynamic-context rejection", [] { Fixture f; unsigned stopped = 0; f.onGetter = [&](Fixture& g, Role r, Address) { if (r == Role::FunctionFlags) { g.memory.put(g.context.camera.address + 8, std::uint32_t{0x10}); stopped = g.calls; } }; unavailable(f, Status::ObjectUnavailable); CHECK(stopped && f.calls == stopped); }},
        {"camera ownership and world are renewed after descriptor getters", [] { Fixture a; a.onGetter = [](Fixture& g, Role r, Address) { if (r == Role::FunctionFlags) g.ref(Role::Outer, g.context.camera.address, Fixture::obj(9)); }; unavailable(a, Status::WrongOwner); Fixture b; b.onGetter = [](Fixture& g, Role r, Address) { if (r == Role::FunctionFlags) g.pointers[{Role::World, g.context.camera.address}] = Fixture::obj(9); }; unavailable(b, Status::WrongOwner); }},
        {"late getter loses epoch or thread and no native getter follows", [] { Fixture a; unsigned stop = 0; a.onGetter = [&](Fixture& g, Role r, Address) { if (r == Role::FieldOwner) { g.epoch++; stop = g.calls; } }; unavailable(a, Status::WrongThreadOrEpoch); CHECK(a.calls == stop); Fixture b; b.onGetter = [&](Fixture& g, Role r, Address) { if (r == Role::FieldOwner) { g.thread++; stop = g.calls; } }; unavailable(b, Status::WrongThreadOrEpoch); CHECK(b.calls == stop); }},
        {"reference return must point to readable correctly sized storage", [] { Fixture f; f.references[{Role::ParmsSize, Fixture::obj(10)}] = 1; unavailable(f, Status::MemoryUnavailable); }},
        {"FName reference need not have UObject eight-byte alignment", [] { Fixture f; const Address name = f.references.at({Role::FieldName, Fixture::interfaceField}) + 4; f.memory.put(name, std::uint64_t{501}); f.references[{Role::FieldName, Fixture::interfaceField}] = name; CHECK(f.run().status == Status::ReadyReflectionOnly); }},
        {"throwing and access-violating getter become unavailable without retry", [] { Fixture a; unsigned stop = 0; a.onGetter = [&](Fixture& g, Role r, Address) { if (r == Role::NativeEntry) { stop = g.calls; throw std::runtime_error("map absent"); } }; unavailable(a, Status::GetterUnavailable); CHECK(a.calls == stop); Fixture b; b.onGetter = [&](Fixture& g, Role r, Address) { if (r == Role::NativeEntry) { stop = g.calls; RaiseException(EXCEPTION_ACCESS_VIOLATION, 0, 0, nullptr); } }; unavailable(b, Status::GetterUnavailable); CHECK(b.calls == stop); }},
        {"invalid native entry rejects before any field getter", [] { Fixture f; f.pointers[{Role::NativeEntry, Fixture::obj(10)}]++; unavailable(f, Status::WrongNativeEntry); CHECK(f.roleCalls[static_cast<std::size_t>(Role::FieldOwner)] == 0); }},
        {"wrong camera outer world function owner and owner variant reject", [] { Fixture a; a.ref(Role::Outer, a.context.camera.address, Fixture::obj(9)); unavailable(a, Status::WrongOwner); Fixture b; b.pointers[{Role::World, b.context.camera.address}] = Fixture::obj(9); unavailable(b, Status::WrongOwner); Fixture c; c.ref(Role::Outer, Fixture::obj(10), Fixture::obj(9)); unavailable(c, Status::WrongOwner); Fixture d; d.scalars[{Role::OwnerIsObject, Fixture::weightField + 0x800}] = 0; unavailable(d, Status::WrongOwner); CHECK(d.roleCalls[static_cast<std::size_t>(Role::FieldClass)] == 0); }},
        {"actual UClass and UFunction identities required", [] { Fixture a; a.memory.put(Fixture::obj(10) + 0x10, Fixture::obj(5)); unavailable(a, Status::WrongClass); Fixture b; b.memory.put(Fixture::obj(7) + 0x10, Fixture::obj(6)); unavailable(b, Status::WrongClass); }},
        {"class-chain cycles unknown blueprint metadata and missing owner reject", [] { Fixture a; a.ref(Role::SuperStruct, Fixture::obj(7), Fixture::obj(8)); unavailable(a, Status::BadChain); Fixture b; b.memory.put(Fixture::obj(8) + 0x10, Fixture::obj(6)); unavailable(b, Status::WrongClass); Fixture c; c.ref(Role::SuperStruct, Fixture::obj(8), Address{0}); unavailable(c, Status::WrongOwner); }},
        {"wrong static type storage or unresolved native type fails closed", [] { Fixture a; a.statics[Role::InterfaceTypeStorage] += 8; unavailable(a, Status::BadType); Fixture b; b.pointers[{Role::ToFieldClass, Fixture::runtime + 0xf69e40}] = 0; unavailable(b, Status::BadType); }},
        {"unsupported property class never reaches InterfaceClass getter", [] { Fixture f; f.ref(Role::FieldClass, Fixture::weightField, Address{0x70002000}); f.type(0x70002000, 2003, 0x40000); unavailable(f, Status::BadType); CHECK(f.roleCalls[static_cast<std::size_t>(Role::InterfaceClass)] == 0); }},
        {"encoded or foreign InterfaceClass qword cannot be adopted", [] { Fixture a; a.ref(Role::InterfaceClass, Fixture::interfaceField, Address{0x12345}); unavailable(a, Status::ObjectUnavailable); Fixture b; b.ref(Role::InterfaceClass, Fixture::interfaceField, Fixture::obj(7)); unavailable(b, Status::WrongClass); }},
        {"property cycles and excessive arity terminate before unbounded enumeration", [] { Fixture a; a.ref(Role::FieldNext, Fixture::interfaceField, Fixture::weightField); unavailable(a, Status::BadChain); Fixture b; b.ref(Role::NumParms, Fixture::obj(10), std::uint8_t{255}); unavailable(b, Status::BadShape); CHECK(b.calls < 40); }},
        {"second acquisition pass catches descriptor changes with stable UObject identity", [] { Fixture f; unsigned tails = 0; f.onGetter = [&](Fixture& g, Role r, Address o) { if (r == Role::FieldNext && o == Fixture::interfaceField && ++tails == 1) g.ref(Role::PropertyOffset, Fixture::weightField, std::int32_t{8}); }; unavailable(f, Status::DescriptorChanged); }},
        {"kernel rejects overlapping regions and policy name or flags mismatch", [] { Fixture a; a.ref(Role::PropertyOffset, Fixture::weightField, std::int32_t{28}); unavailable(a, Status::SignatureRejected); Fixture b; b.policy.blendableName++; unavailable(b, Status::SignatureRejected); Fixture c; c.ref(Role::PropertyFlags, Fixture::weightField, cp::parmFlag | cp::outParmFlag); unavailable(c, Status::SignatureRejected); }},
        {"reentrant acquire cannot disturb active sealed provider context", [] { Fixture f; cr::Provider p(f.bindings(), f.memoryApi()); f.onGetter = [&](Fixture& g, Role r, Address) { if (r == Role::FunctionFlags) { CHECK(p.acquire(g.context, cp::Kind::Remove, g.policy).status == Status::Reentry); g.context.expectedEpoch = 999; g.policy.blendableName = 999; } }; const auto r = p.acquire(f.context, cp::Kind::Add, f.policy); CHECK(r.status == Status::ReadyReflectionOnly && r.validated); }},
        {"simultaneous entry is rejected before touching active acquisition state", [] {
            Fixture f; cr::Provider p(f.bindings(), f.memoryApi()); std::mutex mutex; std::condition_variable changed;
            bool entered = false, release = false; cr::Acquisition completed;
            f.onGetter = [&](Fixture&, Role role, Address) {
                if (role != Role::FunctionFlags) return;
                std::unique_lock<std::mutex> lock(mutex);
                if (entered) return;
                entered = true; changed.notify_all();
                CHECK(changed.wait_for(lock, std::chrono::seconds(3), [&] { return release; }));
            };
            std::thread worker([&] { completed = p.acquire(f.context, cp::Kind::Add, f.policy); });
            bool observed = false; cr::Acquisition rejected;
            { std::unique_lock<std::mutex> lock(mutex); observed = changed.wait_for(lock, std::chrono::seconds(3), [&] { return entered; }); }
            if (observed) rejected = p.acquire(f.context, cp::Kind::Remove, f.policy);
            { std::lock_guard<std::mutex> lock(mutex); release = true; }
            changed.notify_all(); worker.join();
            CHECK(observed && rejected.status == Status::Reentry && rejected.getterCalls == 0 && completed.status == Status::ReadyReflectionOnly);
        }},
        {"read fault or read-side epoch change stops without further getters", [] { Fixture a; a.onRead = [](Fixture&, Address at) { if (at == Fixture::obj(1)) throw std::runtime_error("unmapped"); }; unavailable(a, Status::MemoryUnavailable); CHECK(a.calls == 0); Fixture b; unsigned stop = 0; b.onRead = [&](Fixture& g, Address at) { if (at == g.references.at({Role::ParmsSize, Fixture::obj(10)})) { g.epoch++; stop = g.calls; } }; unavailable(b, Status::WrongThreadOrEpoch); CHECK(b.calls == stop); }},
        {"missing needed getter reports unavailable", [] { Fixture f; f.functions[static_cast<std::size_t>(Role::InterfaceClass)] = 0; unavailable(f, Status::GetterUnavailable); }}
    };
    unsigned passed = 0;
    for (const auto& t : tests) {
        try { t.second(); ++passed; std::cout << "PASS " << t.first << '\n'; }
        catch (const std::exception& e) { std::cerr << "FAIL " << t.first << ": " << e.what() << '\n'; return 1; }
    }
    std::cout << "PASS " << passed << " native reflection acquisition contracts with injected typed getters and byte memory only; no target DLL loaded/executed, no dispatch/GC/world mutation.\n";
    return 0;
}
