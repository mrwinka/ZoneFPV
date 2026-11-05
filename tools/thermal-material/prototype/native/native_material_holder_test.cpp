#define ZFPV_CAMERA_REFLECTION_TEST
#define ZFPV_HOLDER_TEST
#include "native_material_holder_provider.h"
#include "../../../../src/native_thermal_host.h"
#include <algorithm>
#include <functional>
#include <iostream>
#include <stdexcept>
#include <unordered_map>

namespace hn = zonefpv::holder_native;
namespace cr = zonefpv::camera_reflection;
namespace th = zonefpv::thermal_host;
using hn::Address;
using hn::Status;
static void require(bool value,const char* what) { if (!value) throw std::runtime_error(what); }
struct Fixture;
static Fixture* live = nullptr;
struct Fixture {
    static constexpr Address game=0x140000000, runtime=0x180000000, holder=0x600000, klass=0x510000,
        outer=0x520000, blueprint=0x530000, package=0x540000, materialClass=0x550000,
        parent=0x560000, midClass=0x570000, materialA=0x610000, materialB=0x620000,
        property=0x710000, inner=0x711000, arrayType=0x720000, objectType=0x721000,
        objectPtrType=0x722000, data=0x800000, chunks=0x900000, chunk=0xa00000;
    std::unordered_map<Address,unsigned char> memory{};
    std::atomic<std::uint64_t> epoch{1};
    std::uint64_t thread=17;
    bool gameThread=true,rooted=false,safeRoot=true,constructNull=false,wrongReturnedClass=false,
        missingAllocationRoot=false,constructBorrowed=false,throwRoot=false,throwSet=false,noOpSet=false,throwRead=false,throwClearRoot=false,throwConstruct=false,throwSerial=false;
    // rootSets counts actual rooting events, including the allocator's flag;
    // postRootSets separately detects any forbidden SetRootSet fallback call.
    std::size_t constructCalls=0,rootSets=0,postRootSets=0,safeRootCalls=0,rootQueries=0,metadataRootQueries=0,blueprintCalls=0,packageTypeCalls=0,rootClears=0,serialCalls=0,cellGets=0,cellSets=0,readsOfMaterialA=0,findCalls=0,maxReadBytes=0,totalReads=0;
    std::size_t oldSetterCalls=0,nativeSetterCalls=0,totalReadBytes=0;
    std::function<void(std::size_t)> onCellGet{};
    std::function<void(Address)> onSuper{};
    std::function<void(Address,std::size_t)> onReadAfter{};
    std::function<void()> onSet{},onRoot{},onConstruct{},onSerial{},onProperty{},onIsRoot{},onMetadataRoot{},onParameters{};
    bool executableCode=true,alternateExecutable=false;
    static constexpr Address trampoline=0x142500000,controller=0x730000,alternateController=0x740000,detour=0x750000;
    std::string missingExport{};
    bool wrongExport=false;
    std::int32_t holderSerial=41,serialReturn=42;
    std::int32_t arrayNum=2177,arrayMax=2177,innerSize=8,arraySize=16;
    Address returnOuter=outer,innerOwner=property,propertyOwner=klass,innerClass=materialClass;
    bool innerObjectOwner=false;
    bool useObjectPtr=false;
    Fixture() {
        hn::Provider::fixtureResetProcess(); live=this;
        hn::factoryExecutableFixture=&executable;
        put(game+0xa0e68e4,std::int32_t{64}); put(game+0xa0e68d0,chunks); put(chunks,chunk);
        put(runtime+0xee8150,std::int32_t{5}); put(runtime+0xee8154,std::int32_t{5});
        hn::FactoryTargetState factoryState{};factoryState.target=game+hn::factoryWindow.rva;put(runtime+0xf66860,factoryState);
        put(runtime+hn::factoryFlagRva,std::uint8_t{0});
        put(game+hn::factoryWindow.rva,hn::factoryWindow.bytes);
        object(klass,1,blueprint,101,1); object(outer,2,package,102,2);
        object(blueprint,3,package,103,3); object(materialClass,4,package,104,4);
        object(parent,5,package,105,5); object(midClass,6,package,106,6);
        object(package,10,package,110,10);put(game+hn::transientPackageRva,outer);
        put(klass+0x40,parent); put(midClass+0x40,materialClass); put(materialClass+0x40,Address{0});
        object(materialA,7,midClass,107,71); object(materialB,8,midClass,108,81);
        put(runtime+0xf676d8,arrayType); put(runtime+0xf67588,objectType); put(runtime+0xf67570,objectPtrType);
        for (Address t : {arrayType,objectType,objectPtrType}) { put(t+0x20,std::uint64_t{t/8}); put(t+0x28,std::uint64_t{t/16}); }
        for (std::size_t i=0;i<hn::capacity;++i) put(data+i*8,Address{0});
    }
    ~Fixture() { hn::Provider::fixtureResetProcess();hn::factoryExecutableFixture=nullptr;live=nullptr; }
    template<class T> void put(Address at,const T& value) {
        const auto* bytes=reinterpret_cast<const unsigned char*>(&value);
        for (std::size_t i=0;i<sizeof(T);++i) memory[at+i]=bytes[i];
    }
    template<class T> T get(Address at) const {
        T value{}; auto* bytes=reinterpret_cast<unsigned char*>(&value);
        for (std::size_t i=0;i<sizeof(T);++i) { auto it=memory.find(at+i); if(it==memory.end()) throw std::runtime_error("unmapped fake read"); bytes[i]=it->second; }
        return value;
    }
    void object(Address at,std::int32_t index,Address type,std::uint64_t name,std::int32_t serial) {
        put(at,Address{0x410000}); put(at+8,std::uint32_t{0}); put(at+0xc,index); put(at+0x10,type); put(at+0x18,name);
        put(at+0x20,Address{0}); put(chunk+static_cast<Address>(index)*24,at);
        put(chunk+static_cast<Address>(index)*24+8,std::uint32_t{0}); put(chunk+static_cast<Address>(index)*24+12,std::uint32_t{0xbadc0de});
        put(chunk+static_cast<Address>(index)*24+16,serial);put(chunk+static_cast<Address>(index)*24+20,std::uint32_t{0xfefefeff});
    }
    void shape() {
        put(property+8,arrayType); put(property+0x18,std::int32_t{1}); put(property+0x1c,arraySize); put(property+0x20,std::int32_t{0x80});
        put(property+0x50,propertyOwner); put(property+0x58,std::uint8_t{1});
        put(property+0x60,inner); put(inner+8,useObjectPtr?objectPtrType:objectType);
        put(inner+0x18,std::int32_t{1}); put(inner+0x1c,innerSize);
        put(inner+0x50,innerOwner); put(inner+0x58,static_cast<std::uint8_t>(innerObjectOwner)); put(inner+0x60,innerClass);
        put(holder+0x80,hn::ArrayRead{data,arrayNum,arrayMax});
    }
    static bool read(void* user,Address at,void* out,std::size_t size) {
        auto& f=*static_cast<Fixture*>(user);++f.totalReads;f.totalReadBytes+=size;
        if(size>f.maxReadBytes)f.maxReadBytes=size;
        if(at>=materialA&&at<materialA+0x40) ++f.readsOfMaterialA;
        auto* bytes=static_cast<unsigned char*>(out);
        for(std::size_t i=0;i<size;++i) { auto found=f.memory.find(at+i); if(found==f.memory.end()) return false; bytes[i]=found->second; }
        if(f.onReadAfter)f.onReadAfter(at,size);
        return true;
    }
    static std::uint64_t threadId(void* user) { return static_cast<Fixture*>(user)->thread; }
    cr::Memory port() { return {this,&read,&threadId}; }
    hn::Context context() { return {&epoch,1,17}; }
    static Address find(const void* klassArg,const void* outerArg,const wchar_t* path,bool exact,const void* searcher) {
        require(!klassArg&&!outerArg&&path&&!exact&&!searcher,"FindObject five-argument null-searcher contract");
        ++live->findCalls;
        if(!std::wcscmp(path,hn::holderPath)) return klass;
        require(std::wcscmp(path,L"/Engine/Transient")!=0,"package path incorrectly sent to dot-requiring object parser");
        if(!std::wcscmp(path,L"/Script/Engine.MaterialInterface")) return materialClass;
        if(!std::wcscmp(path,L"/Script/Engine.PrimaryDataAsset")) return parent;
        return 0;
    }
    static Address parameters(hn::ConstructParameters* p,Address k,Address o) { p->klass=k;p->outer=o;if(live->onParameters)live->onParameters();return reinterpret_cast<Address>(p); }
    static Address construct(const hn::ConstructParameters* p) {
        auto& f=*live; ++f.constructCalls;
        require(p->klass==klass&&p->outer==outer&&p->name==0&&p->flags==0x40&&p->internalFlags==0x40000000&&
            !p->copyTransients&&!p->assumeTemplate&&!p->objectTemplate&&!p->instanceGraph&&!p->externalPackage,"rooted constructor parameter ABI");
        for(auto byte:p->padding) require(byte==0,"parameter padding was not zero");
        if(f.constructNull) return 0;
        if(f.constructBorrowed) return materialA;
        f.object(holder,9,f.wrongReturnedClass?midClass:klass,199,f.holderSerial);
        f.put(holder+8,std::uint32_t{0x40}); f.put(holder+0x20,f.returnOuter);
        f.rooted=!f.missingAllocationRoot;if(f.rooted)++f.rootSets;f.shape();
        if(f.onConstruct)f.onConstruct();if(f.throwConstruct)throw std::runtime_error("constructor allocated then threw");return holder;
    }
    static void setRoot(Address object) {
        auto& f=*live;require(object==holder,"ROOTED BORROWED OBJECT");++f.postRootSets;++f.rootSets;f.rooted=true;
        if(f.onRoot) f.onRoot(); if(f.throwRoot) throw std::runtime_error("root wrote then threw");
    }
    static void clearRoot(Address object) {
        auto& f=*live;require(object==holder,"UNROOTED BORROWED OBJECT");++f.rootClears;f.rooted=false;
        if(f.throwClearRoot) throw std::runtime_error("clear root wrote then threw");
    }
    static bool isRoot(Address object) {require(object==holder||object==klass,"root query wrong object");if(object==klass){++live->metadataRootQueries;if(live->onMetadataRoot)live->onMetadataRoot();return false;}++live->rootQueries;if(live->onIsRoot)live->onIsRoot();return live->rooted;}
    static bool safe(Address object) { require(object==holder,"safe query wrong object");++live->safeRootCalls;return live->safeRoot; }
    static bool inGameThread() { return live->gameThread; }
    static std::int32_t allocateSerial(std::int32_t index) {
        auto& f=*live; require(index==9&&f.rooted,"serial allocator used borrowed/unrooted object");++f.serialCalls;
        f.put(chunk+9*24+16,std::int32_t{42});if(f.onSerial)f.onSerial();
        if(f.throwSerial)throw std::runtime_error("serial allocated then threw");return f.serialReturn;
    }
    static Address propertyGet(Address object,const wchar_t* name) { require(object==holder&&!std::wcscmp(name,hn::propertyName),"wrong property lookup");if(live->onProperty)live->onProperty();return property; }
    static Address valueGet(Address object,const wchar_t* name) { require(object==holder&&!std::wcscmp(name,hn::propertyName),"wrong value lookup");return holder+0x80; }
    static Address innerGet(Address object) { require(object==property,"wrong inner lookup");return property+0x60; }
    static Address propertyClassGet(Address object) { require(object==inner,"wrong class lookup");return inner+0x60; }
    static Address getCell(Address object,Address cell) {
        auto& f=*live;require(object==inner&&cell>=data&&cell<data+hn::capacity*8&&(cell-data)%8==0,"out-of-bounds get");
        ++f.cellGets;if(f.onCellGet)f.onCellGet(f.cellGets);if(f.throwRead)throw std::runtime_error("read threw");return f.get<Address>(cell);
    }
    static void setCell(Address object,Address cell,Address value) {
        auto& f=*live;require(object==inner&&cell>=data&&cell<data+hn::capacity*8&&(cell-data)%8==0,"out-of-bounds write");
        ++f.cellSets;if(!f.noOpSet)f.put(cell,value);if(f.onSet)f.onSet();if(f.throwSet)throw std::runtime_error("setter wrote then threw");
    }
    static void oldSetCell(Address object,Address cell,Address value){++live->oldSetterCalls;setCell(object,cell,value);}
    static void nativeSetCell(Address object,Address cell,Address value){++live->nativeSetterCalls;setCell(object,cell,value);}
    static constexpr Address setterVtable=0x760000;
    void nativeCellProfile(){
        // Independent projection of exact live Shipping43048c2, not a
        // mock writable-cell substitute for the production route proof.
        const char* hex="56574883ec284c89c64889d78a0535e4dc054d85c0740484c075134885f6740484c0751a4889374883c4285f5ec34889f1e8cacbb9fe8a050be4dc05ebdd4889f1e8bacbb9feebdc";
        const auto digit=[](char c){return c<='9'?c-'0':c-'a'+10;};
        for(std::size_t i=0;i<72;++i)put(game+0x43048c2+i,static_cast<unsigned char>(digit(hex[i*2])*16+digit(hex[i*2+1])));
        const std::array<unsigned char,5> barrier{{0xe9,0x03,0xb6,0x09,0x00}};put(game+0x2ea14c2,barrier);
        put(inner,setterVtable);put(setterVtable+0x1f0,game+0x43048c2);
    }
    static Address arrayTypeStorage() {return runtime+0xf676d8;}
    static Address objectTypeStorage() {return runtime+0xf67588;}
    static Address objectPtrTypeStorage() {return runtime+0xf67570;}
    static Address blueprintType() {++live->blueprintCalls;return blueprint;}
    static Address packageType() {++live->packageTypeCalls;return package;}
    static Address outerRef(Address at) {return at+0x20;}
    static Address superRef(Address at) {if(live->onSuper)live->onSuper(at);return at+0x40;}
    static Address classRef(Address at) {return at+8;}
    static Address arrayDimRef(Address at) {return at+0x18;}
    static Address sizeRef(Address at) {return at+0x1c;}
    static Address offsetRef(Address at) {return at+0x20;}
    static Address ownerRef(Address at) {return at+0x50;}
    static bool ownerIsObject(Address at) {return live->get<std::uint8_t>(at+8)!=0;}
    static Address toOwner(Address at) {return live->get<Address>(at);}
    static Address typeName(Address at) {return at+0x20;}
    static std::uint64_t typeFlags(Address at) {return live->get<std::uint64_t>(at+0x28);}
    static std::uint64_t nameWord(Address at) {return live->get<std::uint64_t>(at);}
    static Address toFieldClass(Address at) {return live->get<Address>(at);}
    hn::Bindings bindings(bool legacyCreateLookups=true,bool nativeSetter=false) {
        std::array<Address,static_cast<std::size_t>(cr::Role::Count)> common{};
        const auto c=[&](cr::Role role,auto fn){common[static_cast<std::size_t>(role)]=reinterpret_cast<Address>(fn);};
        c(cr::Role::FindObject,&find);c(cr::Role::Outer,&outerRef);c(cr::Role::SuperStruct,&superRef);c(cr::Role::FieldClass,&classRef);
        c(cr::Role::ArrayDim,&arrayDimRef);c(cr::Role::ElementSize,&sizeRef);c(cr::Role::PropertyOffset,&offsetRef);
        c(cr::Role::FieldOwner,&ownerRef);c(cr::Role::OwnerIsObject,&ownerIsObject);c(cr::Role::OwnerToObject,&toOwner);
        c(cr::Role::TypeName,&typeName);c(cr::Role::TypeCastFlags,&typeFlags);c(cr::Role::NameWord,&nameWord);c(cr::Role::ToFieldClass,&toFieldClass);
        std::array<Address,static_cast<std::size_t>(hn::Entry::Count)> own{};
        const auto n=[&](hn::Entry role,auto fn){own[static_cast<std::size_t>(role)]=reinterpret_cast<Address>(fn);};
        n(hn::Entry::Parameters,&parameters);n(hn::Entry::Construct,&construct);n(hn::Entry::SetRoot,&setRoot);n(hn::Entry::ClearRoot,&clearRoot);
        n(hn::Entry::IsRoot,&isRoot);n(hn::Entry::SafeRoot,&safe);n(hn::Entry::GameThread,&inGameThread);n(hn::Entry::Serial,&allocateSerial);
        n(hn::Entry::Property,&propertyGet);n(hn::Entry::Value,&valueGet);n(hn::Entry::Inner,&innerGet);n(hn::Entry::PropertyClass,&propertyClassGet);
        n(hn::Entry::GetCell,&getCell);n(hn::Entry::SetCell,&oldSetCell);n(hn::Entry::ArrayType,&arrayTypeStorage);n(hn::Entry::ObjectType,&objectTypeStorage);
        n(hn::Entry::ObjectPtrType,&objectPtrTypeStorage);n(hn::Entry::OwnerToField,&toOwner);n(hn::Entry::BlueprintType,&blueprintType);n(hn::Entry::PackageType,&packageType);
        return hn::Bindings::fixture(cr::Bindings::fixture(game,common),own,legacyCreateLookups,!nativeSetter,nativeSetter?reinterpret_cast<Address>(&nativeSetCell):0);
    }
    hn::Proof ready(hn::Provider& provider) {
        require(provider.create(context()).status==Status::Pending,"create did not prepare");
        require(rootSets==1&&rooted&&postRootSets==0&&safeRootCalls==0,"allocation root missing or postreturn fallback used");
        for(std::size_t i=0;i<hn::capacity;++i){
            const auto before=cellGets;const auto step=provider.prepareStep(context());
            require(cellGets==before+1,"cold step scanned multiple cells");
            require(step.status==(i+1==hn::capacity?Status::Ready:Status::Pending),"prepare status");
        }
        const auto snapshot=provider.snapshot(context());require(snapshot.proof.verified&&snapshot.proof.rootOwned,"fresh proof absent");return snapshot.proof;
    }
    hn::Material material(hn::Provider& provider,Address at=materialA){auto m=provider.captureMaterial(context(),at);require(m.has_value(),"capture failed");return *m;}
    void mappedProfiles() {
        const auto image=[&](Address base,std::uint32_t stamp,std::uint32_t size){
            put(base,std::uint16_t{0x5a4d});put(base+0x3c,std::int32_t{0x80});put(base+0x80,std::uint32_t{0x4550});
            put(base+0x84,std::uint16_t{0x8664});put(base+0x88,stamp);put(base+0x98,std::uint16_t{0x20b});put(base+0xd0,size);
        };
        image(game,0xcd15cbee,0xb963000);image(runtime,0x6a880a94,0xfca000);
        const auto bytes=[&](Address at,const auto& octets){for(std::size_t i=0;i<octets.size();++i)put(at+i,octets[i]);};
        for(const auto& p:cr::gameByteProfiles)bytes(game+p.rva,p.bytes);
        for(const auto& p:cr::exportProfiles)bytes(runtime+p.rva,p.bytes);
        for(const auto& p:hn::entries)bytes(runtime+p.rva,p.bytes);
        for(const auto& p:hn::readWindows)bytes(runtime+p.rva,p.bytes);
        bytes(game+hn::transientPackageWindow.rva,hn::transientPackageWindow.bytes);
        bytes(game+hn::factoryWindow.rva,hn::factoryWindow.bytes);
    }
    static bool executable(Address at,std::size_t size){return live&&live->executableCode&&
        ((at==game+hn::factoryWindow.rva+6&&size==26)||(at==runtime+hn::factoryCallback.rva&&size==32)||(at==trampoline&&size==hn::factoryTrampolineSize)||(live->alternateExecutable&&at==trampoline+0x1000&&size==hn::factoryTrampolineSize));}
    void hookedFactory(bool indirect=false){
        const Address entry=game+hn::factoryWindow.rva,slot=entry+0x1000;
        put(entry,hn::factoryWindow.bytes);put(entry,std::uint8_t{0xff});put(entry+1,std::uint8_t{0x25});
        put(entry+2,static_cast<std::int32_t>(slot-(entry+6)));put(slot,runtime+hn::factoryCallback.rva);
        put(runtime+hn::factoryFlagRva,std::uint8_t{1});put(runtime+hn::factoryCacheRva,entry);put(runtime+hn::factoryGuardRva,std::int32_t{-2});
        put(runtime+hn::factorySingletonRva,controller);put(controller+0x18,hn::FactoryControllerFields{detour,trampoline,runtime+hn::factoryFunctionRva});put(controller+0x108,std::uint32_t{1});
        put(runtime+hn::factoryCallback.rva,hn::factoryCallback.bytes);put(runtime+hn::factoryInstaller.rva,hn::factoryInstaller.bytes);
        put(runtime+hn::factorySingletonGetter.rva,hn::factorySingletonGetter.bytes);put(runtime+hn::factoryOriginalCall.rva,hn::factoryOriginalCall.bytes);
        std::array<unsigned char,hn::factoryTrampolineSize> bytes{};for(unsigned i=0;i<8;++i)bytes[i]=hn::factoryWindow.bytes[i];put(trampoline,bytes);
        if(indirect){put(trampoline+8,std::uint8_t{0xff});put(trampoline+9,std::uint8_t{0x25});
            put(trampoline+10,std::int32_t{0x4a});put(trampoline+0x58,entry+8);}
        else{put(trampoline+8,std::uint8_t{0xe9});put(trampoline+9,static_cast<std::int32_t>(static_cast<std::int64_t>(entry+8)-static_cast<std::int64_t>(trampoline+13)));}
    }
    bool route(hn::BindingObservation& observation,hn::FactoryProof& proof,bool directState=true){
        return hn::factoryRoute([&](Address at,auto& value){return read(this,at,&value,sizeof(value));},game,runtime,directState,proof,observation);
    }
    static Address resolve(void* user,Address module,const char* name) {
        auto& f=*static_cast<Fixture*>(user);if(f.missingExport==name)return 0;
        for(const auto& p:cr::exportProfiles)if(!std::strcmp(name,p.name))return module+p.rva+(f.wrongExport?8:0);
        for(const auto& p:hn::entries)if(!std::strcmp(name,p.name))return module+p.rva+(f.wrongExport?8:0);
        return 0;
    }
};

// Route the actual Provider through Host memory without synthetic charges.
struct HolderHostFixture {
    Fixture& target;
    cr::Memory active;
    std::uint64_t now=100,frame=0;
    th::Host host;
    th::Owner owner;
    static th::Limits limits() {
        // Existing processHost Windows quotas; retain the stricter default1ms
        // deadline. This test does not alter production limits or timers.
        th::Limits value;value.callCalls=1024;value.frameCalls=2048;
        value.callReads=16384;value.frameReads=32768;
        value.controlCallReads=69632;value.controlFrameReads=139264;
        value.controlCallBytes=557056;value.controlFrameBytes=1114112;return value;
    }
    static bool read(void* user,Address at,void* out,std::size_t size) {
        auto& f=*static_cast<HolderHostFixture*>(user);return f.active.read(f.active.user,at,out,size);
    }
    static std::uint64_t thread(void* user) {
        auto& f=*static_cast<HolderHostFixture*>(user);return f.active.thread(f.active.user);
    }
    cr::Memory memory(){return {this,&read,&thread};}
    explicit HolderHostFixture(Fixture& f):target(f),active(f.port()),
        host(th::Platform{this,
            [](void*,th::ResidentLease& lease){lease={0x10000,Fixture::runtime,Fixture::game,0x40000,{}};return th::Acquisition::Acquired;},
            [](void*,th::ResidentLease&)noexcept{},
            [](void* user)->std::uint64_t{return static_cast<HolderHostFixture*>(user)->target.thread;},
            [](void* user,std::uint64_t& value){value=static_cast<HolderHostFixture*>(user)->now;return true;}},
            th::FrameSource{nullptr,&th::sampleFrameCounter},limits()) {
        require(host.ensureResident()==th::Status::Ok,"holder Host residency");
        owner=host.attachOwner(reinterpret_cast<void*>(0x50000));require(static_cast<bool>(owner),"holder Host owner");
    }
    th::Call begin() {
        target.put(Fixture::game+th::frameCounterRva,++frame);
        return host.beginCall(owner,reinterpret_cast<void*>(0x50000),target.port());
    }
    hn::Context route(th::Phase& phase) {
        active=phase.memory();const auto epoch=phase.context();
        return {epoch.epoch,epoch.expectedEpoch,epoch.expectedThread};
    }
};

static int passed=0;
template<class F> static void test(const char* name,F body){body();++passed;std::cout<<"PASS "<<name<<'\n';}
int main(){try{
    test("bootstrap resume metadata is inert and commit ends preintent retry",[]{
        Fixture f;hn::Provider p(f.bindings(),f.port());const auto reads=f.totalReads;
        require(p.bootstrapResumeState()==hn::BootstrapResume::EmptyPreIntent&&p.canResumeBootstrap()&&p.bootstrapResumeCursor()==0,"new empty resume state");
        require(f.totalReads==reads&&f.constructCalls==0&&f.rootQueries==0,"resume metadata queried target");
        p.commitBootstrap();require(!p.canResumeBootstrap()&&p.bootstrapResumeState()==hn::BootstrapResume::None&&f.totalReads==reads,"commit retained retry or queried target");
    });
    test("known late constructor return resumes the same candidate without another construction",[]{
        Fixture f;hn::Provider p(f.bindings(),f.port());std::size_t closingReads=0;
        f.onConstruct=[&](){closingReads=f.totalReads;f.epoch.store(2);};const auto interrupted=p.create(f.context(),true);
        require(!interrupted.proof.verified&&p.bootstrapResumeState()==hn::BootstrapResume::ConstructorReturned&&p.canResumeBootstrap(),"known returned candidate was discarded or published");
        require(f.totalReads==closingReads&&f.constructCalls==1&&f.rooted&&f.rootQueries==0,"late constructor performed stale readback");
        f.onConstruct={};const hn::Context fresh{&f.epoch,2,17};
        require(p.create(fresh,true).status==Status::Pending&&p.bootstrapResumeState()==hn::BootstrapResume::RootDebt,"fresh candidate reconciliation failed");
        require(f.constructCalls==1&&f.rootSets==1&&f.postRootSets==0&&f.rootClears==0,"candidate reconciliation reconstructed or changed roots");
        require(p.reconcileRoot(fresh,true).status==Status::Pending&&p.bootstrapResumeState()==hn::BootstrapResume::SchemaPending,"fresh root phase did not defer schema");
        require(p.reconcileRoot(fresh,true).status==Status::Pending&&p.bootstrapResumeState()==hn::BootstrapResume::Preparing,"fresh schema phase failed");
        hn::Report ready;do{ready=p.prepareStep(fresh,32);}while(ready.status==Status::Pending);
        require(ready.status==Status::Ready&&ready.proof.verified&&f.constructCalls==1&&f.serialCalls==0,"same candidate did not finish");
    });
    test("unknown throwing null and borrowed constructor outcomes cannot resume",[]{for(unsigned fault=0;fault<3;++fault){
        Fixture f;f.throwConstruct=fault==0;f.constructNull=fault==1;f.constructBorrowed=fault==2;
        hn::Provider p(f.bindings(),f.port());const auto result=p.create(f.context(),true);
        require(!result.proof.verified&&!p.canResumeBootstrap()&&p.bootstrapResumeState()==hn::BootstrapResume::None,"unknown constructor outcome became resumable");
        f.throwConstruct=f.constructNull=f.constructBorrowed=false;f.epoch.store(2);
        require(p.create({&f.epoch,2,17},true).status!=Status::Pending&&f.constructCalls==1,"unknown constructor outcome reconstructed");
        hn::Provider other(f.bindings(),f.port());require(other.create({&f.epoch,2,17},true).status==Status::ProcessHolderExists,"unknown construction released process claim");
        require(f.postRootSets==0&&f.rootClears==0,"unknown constructor changed root authority");
    }});
    test("known positive serial return survives epoch loss without a second serial allocation",[]{
        Fixture f;f.holderSerial=0;hn::Provider p(f.bindings(),f.port());require(p.create(f.context(),true).status==Status::Pending,"serial resume create");
        std::size_t closingReads=0;f.onSerial=[&](){closingReads=f.totalReads;f.epoch.store(2);};const auto interrupted=p.reconcileRoot(f.context(),true);
        require(!interrupted.proof.verified&&p.bootstrapResumeState()==hn::BootstrapResume::SerialKnown&&p.canResumeBootstrap(),"known serial return was not retained");
        require(f.totalReads==closingReads&&f.serialCalls==1&&f.constructCalls==1,"serial epoch loss performed stale target work");
        f.onSerial={};const hn::Context fresh{&f.epoch,2,17};
        require(p.reconcileRoot(fresh,true).status==Status::Pending&&p.bootstrapResumeState()==hn::BootstrapResume::SchemaPending,"known serial did not reconcile");
        require(p.reconcileRoot(fresh,true).status==Status::Pending&&p.bootstrapResumeState()==hn::BootstrapResume::Preparing,"serial schema retry failed");
        hn::Report ready;do{ready=p.prepareStep(fresh,32);}while(ready.status==Status::Pending);
        require(ready.status==Status::Ready&&ready.proof.verified&&ready.proof.holder.serial==42&&f.serialCalls==1&&f.constructCalls==1,"known serial retried or changed");
    });
    test("actual Host postserial deadline resumes known serial under fresh frame without reallocation",[]{
        Fixture f;f.holderSerial=0;HolderHostFixture h(f);hn::Provider p(f.bindings(),h.memory());
        require(p.create(f.context(),true).status==Status::Pending,"Host serial deferred create");
        bool serialReturned=false;std::size_t laterObjectReads=0;
        f.onReadAfter=[&](Address at,std::size_t){if(serialReturned&&at!=Fixture::game+th::frameCounterRva)++laterObjectReads;};
        f.onSerial=[&](){serialReturned=true;h.now+=1000001;};
        auto expired=h.begin();require(static_cast<bool>(expired),"postserial deadline begin");
        {auto control=expired.reserve(1);require(static_cast<bool>(control),"postserial control unit");}
        hn::Report interrupted;
        {auto phase=expired.reserve(7);require(static_cast<bool>(phase),"postserial holder units");interrupted=p.reconcileRoot(h.route(phase),true);}
        h.active=f.port();f.onSerial={};f.onReadAfter={};
        require(expired.finish()==th::Status::Deadline&&serialReturned&&!interrupted.proof.verified,"postserial Host deadline was not rejected");
        require(laterObjectReads==0&&f.serialCalls==1&&f.constructCalls==1&&f.rooted,"expired serial performed stale object work");
        const auto reads=f.totalReads;
        require(p.bootstrapResumeState()==hn::BootstrapResume::SerialKnown&&p.canResumeBootstrap()&&f.totalReads==reads,"known serial retry state queried target");
        for(unsigned stage=0;stage<2;++stage){
            auto call=h.begin();require(static_cast<bool>(call),"fresh postserial Host begin");
            {auto control=call.reserve(1);require(static_cast<bool>(control),"fresh postserial control unit");}
            hn::Report result;
            {auto phase=call.reserve(7);require(static_cast<bool>(phase),"fresh postserial holder units");result=p.reconcileRoot(h.route(phase),true);}
            h.active=f.port();require(call.finish()==th::Status::Ok&&result.status==Status::Pending&&!result.proof.verified,"fresh postserial reconciliation failed");
            require(p.bootstrapResumeState()==(stage==0?hn::BootstrapResume::SchemaPending:hn::BootstrapResume::Preparing),"postserial split state");
        }
        hn::Report ready;std::size_t batches=0;
        do{
            auto call=h.begin();require(static_cast<bool>(call),"postserial prepare begin");
            {auto control=call.reserve(1);require(static_cast<bool>(control),"postserial prepare control unit");}
            {auto phase=call.reserve(7);require(static_cast<bool>(phase),"postserial prepare units");const auto context=h.route(phase);
                for(unsigned i=0;i<4;++i){ready=p.prepareStep(context,32);if(ready.status!=Status::Pending)break;}}
            h.active=f.port();require(call.finish()==th::Status::Ok,"postserial preparation Host closure");
            require(++batches<=18,"postserial bounded preparation");
        }while(ready.status==Status::Pending);
        require(ready.status==Status::Ready&&ready.proof.verified&&ready.proof.holder.serial==42&&batches==18,"postserial fresh proof absent");
        require(f.serialCalls==1&&f.constructCalls==1&&f.rootSets==1&&f.postRootSets==0&&f.rootClears==0&&f.cellSets==0,"postserial recovery repeated owned side effect");
        std::cout<<"BUDGET actual-Host postserial_deadline_ns=1000001 later_object_reads="<<laterObjectReads<<" constructors="<<f.constructCalls<<" serial_calls="<<f.serialCalls<<" recovery_batches="<<batches<<'\n';
    });
    test("throwing or nonpositive serial return never authorizes retry from observed memory",[]{for(bool throwing:{false,true}){
        Fixture f;f.holderSerial=0;f.throwSerial=throwing;f.serialReturn=throwing?42:0;hn::Provider p(f.bindings(),f.port());
        require(p.create(f.context(),true).status==Status::Pending,"unknown serial create");const auto result=p.reconcileRoot(f.context(),true);
        require(!result.proof.verified&&!p.canResumeBootstrap()&&p.bootstrapResumeState()==hn::BootstrapResume::None,"unknown serial result became resumable");
        require(f.serialCalls==1&&f.get<std::int32_t>(Fixture::chunk+9*24+16)==42,"unknown serial fixture did not apply");
        f.throwSerial=false;f.epoch.store(2);const auto retry=p.reconcileRoot({&f.epoch,2,17},true);
        require(!retry.proof.verified&&f.serialCalls==1&&f.constructCalls==1&&f.rooted&&f.rootClears==0,"unknown serial was reallocated or root discarded");
    }});
    test("known serial reconciliation rejects serial identity and foreign root changes",[]{for(unsigned fault=0;fault<3;++fault){
        Fixture f;f.holderSerial=0;hn::Provider p(f.bindings(),f.port());require(p.create(f.context(),true).status==Status::Pending,"serial drift create");
        f.onSerial=[&](){f.epoch.store(2);};p.reconcileRoot(f.context(),true);f.onSerial={};
        require(p.bootstrapResumeState()==hn::BootstrapResume::SerialKnown,"serial drift setup");
        if(fault==0)f.put(Fixture::chunk+9*24+16,std::int32_t{43});
        if(fault==1)f.put(Fixture::holder+0x18,std::uint64_t{999});
        if(fault==2)f.rooted=false;
        const auto result=p.reconcileRoot({&f.epoch,2,17},true);
        require(!result.proof.verified&&!p.canResumeBootstrap()&&f.serialCalls==1&&f.constructCalls==1,"changed serial candidate adopted");
        require(f.postRootSets==0&&f.rootClears==0,"foreign candidate root changed");
        f.rooted=true;require(!p.reconcileRoot({&f.epoch,2,17},true).proof.verified&&!p.canResumeBootstrap(),"foreign root restoration revived candidate");
    }});
    test("interrupted read-only schema retries fresh scratch and rejects changed schema",[]{for(bool changed:{false,true}){
        Fixture f;hn::Provider p(f.bindings(),f.port());require(p.create(f.context(),true).status==Status::Pending,"schema retry create");
        require(p.reconcileRoot(f.context(),true).status==Status::Pending&&p.bootstrapResumeState()==hn::BootstrapResume::SchemaPending,"schema split missing");
        f.onProperty=[&](){f.epoch.store(2);};const auto interrupted=p.reconcileRoot(f.context(),true);f.onProperty={};
        require(!interrupted.proof.verified&&p.bootstrapResumeState()==hn::BootstrapResume::SchemaPending&&p.canResumeBootstrap(),"read-only schema interruption quarantined or published");
        if(changed)f.put(Fixture::inner+0x1c,std::int32_t{4});
        const auto retried=p.reconcileRoot({&f.epoch,2,17},true);
        if(changed)require(retried.status!=Status::Pending&&!retried.proof.verified&&!p.canResumeBootstrap(),"schema retry reused stale scratch");
        else require(retried.status==Status::Pending&&p.bootstrapResumeState()==hn::BootstrapResume::Preparing,"unchanged schema could not retry");
        require(f.constructCalls==1&&f.serialCalls==0&&f.rootSets==1&&f.rootClears==0&&f.cellSets==0,"schema retry mutated holder lifetime");
    }});
    test("unpublished Ready rejects stale context then freshly recloses all2177 zero cells",[]{
        Fixture f;hn::Provider p(f.bindings(),f.port());f.ready(p);const auto reads=f.totalReads;
        require(p.bootstrapResumeState()==hn::BootstrapResume::ReadyUnpublished&&p.canResumeBootstrap()&&p.bootstrapResumeCursor()==hn::capacity&&f.totalReads==reads,"Ready resume metadata mutated or unavailable");
        f.epoch.store(2);const auto stale=p.prepareStep(f.context(),32);
        require(!stale.proof.verified&&stale.status!=Status::Ready&&f.totalReads==reads,"Ready proof escaped invalid scope");
        std::array<bool,hn::capacity> visited{};std::size_t bytes=0;
        f.onReadAfter=[&](Address at,std::size_t size){if(at>=Fixture::data&&at<Fixture::data+hn::capacity*8){
            require(size<=512,"Ready reclosure span bound");bytes+=size;for(std::size_t i=0;i<size;i+=8)visited[(at-Fixture::data+i)/8]=true;}};
        const auto ready=p.prepareStep({&f.epoch,2,17},32);
        require(ready.status==Status::Ready&&ready.proof.verified&&bytes>=hn::capacity*8,"Ready was reused without fullzero closure");
        for(bool cell:visited)require(cell,"Ready closure skipped a cell");
        const auto closingReads=f.totalReads;p.commitBootstrap();
        require(!p.canResumeBootstrap()&&p.bootstrapResumeState()==hn::BootstrapResume::None&&f.totalReads==closingReads,"commit did not end unpublished retry");
        require(f.constructCalls==1&&f.rootSets==1&&f.serialCalls==0&&f.cellSets==0&&f.rootClears==0,"Ready reclosure mutated holder");
    });
    test("unpublished Ready fullzero reclosure rejects foreign cell without touching its value",[]{
        Fixture f;hn::Provider p(f.bindings(),f.port());f.ready(p);f.put(Fixture::data+100*8,Fixture::materialA);
        const auto result=p.prepareStep(f.context(),32);
        require(result.status==Status::ForeignCell&&!result.proof.verified&&!p.canResumeBootstrap(),"Ready reclosure accepted foreign cell");
        require(f.get<Address>(Fixture::data+100*8)==Fixture::materialA&&f.constructCalls==1&&f.rootSets==1&&f.rootClears==0&&f.cellSets==0,"Ready reclosure changed foreign storage");
    });
    test("real Host meters four256cell steps with unchanged guards and final2177 sweep",[]{
        Fixture f;HolderHostFixture h(f);hn::Provider p(f.bindings(),h.memory());
        require(p.create(f.context()).status==Status::Pending,"host batch create");
        std::size_t batches=0,steps=0,zeroReads=0,zeroBytes=0;
        std::uint64_t maxCalls=0,maxReads=0,maxBytes=0,maxControlReads=0,maxControlBytes=0;
        f.onReadAfter=[&](Address at,std::size_t size){if(at>=Fixture::data&&at<Fixture::data+hn::capacity*8){
            require(size<=512,"zero sweep read exceeded512bytes");++zeroReads;zeroBytes+=size;}};
        hn::Report result;
        do{
            const auto beforeReads=f.totalReads,beforeBytes=f.totalReadBytes;
            auto call=h.begin();require(static_cast<bool>(call),"Host batch begin");
            {auto control=call.reserve(1);require(static_cast<bool>(control),"existing control unit");}
            std::uint64_t providerCalls=0,providerReads=0;const auto checked=result.checkedCells;
            {auto phase=call.reserve(7);require(static_cast<bool>(phase),"existing seven holder units");const auto context=h.route(phase);
                for(unsigned i=0;i<4;++i){result=p.prepareStep(context,hn::prepareBatchCells);++steps;
                    providerCalls+=result.calls;providerReads+=result.reads;
                    if(result.status!=Status::Pending)break;}
            }
            h.active=f.port();const auto counts=call.counts();
            require(counts.units==8&&counts.callsReserved==1024&&counts.readsReserved==16384,"reservation policy drift");
            require(providerCalls<=7*128&&providerReads==counts.reads,"actual Provider accounting mismatch");
            require(result.checkedCells>checked&&result.checkedCells-checked<=1024,"fourstep cursor bound");
            require(call.finish()==th::Status::Ok,"host batch budget/deadline refusal");
            const auto control=h.host.controlCounts(h.owner);
            require(f.totalReads-beforeReads==counts.reads+control.callReads,"control reads omitted or invented");
            require(f.totalReadBytes-beforeBytes==counts.bytes+control.callBytes,"control bytes omitted or invented");
            require(counts.reads<=16384&&counts.bytes<=1048576&&control.callReads<=69632&&control.callBytes<=557056,"existing Host quota exceeded");
            maxCalls=std::max(maxCalls,providerCalls);maxReads=std::max(maxReads,std::uint64_t{counts.reads});maxBytes=std::max(maxBytes,counts.bytes);
            maxControlReads=std::max(maxControlReads,control.callReads);maxControlBytes=std::max(maxControlBytes,control.callBytes);++batches;
            require(batches<=3,"bounded bootstrap calls");
        }while(result.status==Status::Pending);
        require(result.status==Status::Ready&&steps==9&&batches==3&&result.checkedCells==hn::capacity,"holder batching completion");
        require(zeroReads==105&&zeroBytes==52248&&zeroBytes==hn::capacity*8*3,"doublezero plus final2177 sweep changed");
        require(f.cellGets==0&&f.cellSets==0&&f.constructCalls==1&&f.rootSets==1&&f.rootClears==0&&f.rooted,"holder side effect contract");
        std::cout<<"BUDGET actual-holder steps="<<steps<<" batches="<<batches<<" max_calls="<<maxCalls<<" max_reads="<<maxReads<<" max_bytes="<<maxBytes
            <<" max_control_reads="<<maxControlReads<<" max_control_bytes="<<maxControlBytes<<" zero_reads="<<zeroReads<<" zero_bytes="<<zeroBytes<<'\n';
    });
    test("real Host1ms refusal stops actual holder batching before later256cell steps",[]{
        Fixture f;HolderHostFixture h(f);hn::Provider p(f.bindings(),h.memory());require(p.create(f.context()).status==Status::Pending,"deadline create");
        bool expired=false;f.onReadAfter=[&](Address at,std::size_t){if(!expired&&at>=Fixture::data&&at<Fixture::data+hn::capacity*8){expired=true;h.now+=1000001;}};
        auto call=h.begin();require(static_cast<bool>(call),"deadline begin");
        {auto control=call.reserve(1);require(static_cast<bool>(control),"deadline control unit");}
        unsigned steps=0;hn::Report result;
        {auto phase=call.reserve(7);require(static_cast<bool>(phase),"deadline holder units");const auto context=h.route(phase);
            for(unsigned i=0;i<4;++i){result=p.prepareStep(context,hn::prepareBatchCells);++steps;if(result.status!=Status::Pending)break;}}
        h.active=f.port();const auto reads=f.totalReads;
        require(expired&&steps==1&&result.status!=Status::Ready&&result.checkedCells==0,"deadline allowed later step or cursor advance");
        require(call.finish()==th::Status::Deadline&&f.totalReads==reads,"deadline changed into success or later target reads");
        require(f.rooted&&f.rootSets==1&&f.cellGets==0&&f.cellSets==0&&f.rootClears==0,"deadline lost exact holder debt");
        std::cout<<"BUDGET actual-holder deadline_ns=1000001 stopped_steps="<<steps<<" checked="<<result.checkedCells<<'\n';
    });
    test("production unchecked setter route retains typed Hold and Clear without old wrapper",[]{Fixture f;f.nativeCellProfile();hn::Provider p(f.bindings(true,true),f.port());
        auto proof=f.ready(p);auto material=f.material(p);auto held=p.transact(f.context(),proof,2177,hn::Operation::Hold,material.descriptor,&material);
        require(held.status==Status::Ready&&held.writeAttempted&&held.setterOK&&held.readback&&f.get<Address>(Fixture::data+2176*8)==Fixture::materialA,"native route Hold failed");
        auto cleared=p.transact(f.context(),proof,2177,hn::Operation::Clear,material.descriptor);
        require(cleared.status==Status::Ready&&cleared.setterOK&&cleared.readback&&!f.get<Address>(Fixture::data+2176*8)&&f.nativeSetterCalls==2&&!f.oldSetterCalls,"old wrapper fallback or Clear failed");
        require(f.rootSets==1&&!f.postRootSets&&!f.rootClears,"cell route changed root policy");});
    test("production setter route acquisition rejects altered slot body barrier version or inner",[]{for(unsigned mode=0;mode<8;++mode){Fixture f;f.nativeCellProfile();
        if(mode==0)f.put(Fixture::setterVtable+0x1f0,Fixture::game+0x2283788);
        if(mode==1)f.put(Fixture::game+0x43048c2,std::uint8_t{0xcc});if(mode==2)f.put(Fixture::game+0x4304909,std::uint8_t{0xcc});
        if(mode==3)f.put(Fixture::game+0x2ea14c2,std::uint8_t{0xcc});if(mode==4)f.put(Fixture::runtime+0xee8154,std::int32_t{4});
        if(mode==5)f.put(Fixture::runtime+0xee8150,std::int32_t{4});if(mode==6)f.put(Fixture::inner,Address{0});if(mode==7)f.innerSize=4;
        hn::Provider p(f.bindings(true,true),f.port());auto result=p.create(f.context());
        require(result.status!=Status::Pending&&!f.nativeSetterCalls&&!f.oldSetterCalls&&!f.cellSets&&f.rooted==(f.rootSets==1)&&!f.postRootSets&&!f.rootClears,"invalid route acquired or root repaired");}});
    test("production setter closes its exact route fresh before every mutation",[]{for(unsigned mode=0;mode<8;++mode){Fixture f;f.nativeCellProfile();hn::Provider p(f.bindings(true,true),f.port());
        auto proof=f.ready(p);auto material=f.material(p);
        if(mode==0)f.put(Fixture::setterVtable+0x1f0,Fixture::game+0x2283788);if(mode==1)f.put(Fixture::game+0x43048c2+36,std::uint8_t{0xcc});
        if(mode==2)f.put(Fixture::game+0x2ea14c2+4,std::uint8_t{0xcc});if(mode==3)f.put(Fixture::runtime+0xee8154,std::int32_t{6});
        if(mode==4)f.put(Fixture::property+0x60,Fixture::property);if(mode==5)f.put(Fixture::inner,Fixture::setterVtable+8);
        if(mode==6)f.put(Fixture::inner+8,Fixture::arrayType);if(mode==7)f.put(Fixture::inner+0x60,Fixture::parent);
        auto result=p.transact(f.context(),proof,1,hn::Operation::Hold,material.descriptor,&material);
        require(result.status!=Status::Ready&&!f.nativeSetterCalls&&!f.oldSetterCalls&&!f.cellSets&&!f.get<Address>(Fixture::data)&&f.rooted&&!f.rootClears,"drifted setter reached native call");}});
    test("last cell getter cannot alter native setter route before Hold",[]{Fixture f;f.nativeCellProfile();hn::Provider p(f.bindings(true,true),f.port());
        auto proof=f.ready(p);auto material=f.material(p);f.cellGets=0;
        f.onCellGet=[&](std::size_t count){if(count==2)f.put(Fixture::setterVtable+0x1f0,Fixture::game+0x2283788);};
        auto result=p.transact(f.context(),proof,1,hn::Operation::Hold,material.descriptor,&material);
        require(result.status!=Status::Ready&&result.writeAttempted&&!result.setterOK&&!f.nativeSetterCalls&&!f.oldSetterCalls&&!f.get<Address>(Fixture::data),"getter route mutation escaped");});
    test("native setter post-call code or version drift preserves uncertain readback and intent",[]{for(unsigned mode=0;mode<4;++mode){Fixture f;f.nativeCellProfile();hn::Provider p(f.bindings(true,true),f.port());
        auto proof=f.ready(p);auto material=f.material(p);f.onSet=[&]{
            if(mode==0)f.put(Fixture::game+0x4304909,std::uint8_t{0xcc});if(mode==1)f.put(Fixture::setterVtable+0x1f0,Fixture::game+0x2283788);
            if(mode==2)f.put(Fixture::runtime+0xee8154,std::int32_t{6});};f.throwSet=mode==3;
        auto result=p.transact(f.context(),proof,1,hn::Operation::Hold,material.descriptor,&material);
        require(result.status==Status::SetterUncertain&&result.writeAttempted&&!result.setterOK&&result.readback&&result.after&&f.nativeSetterCalls==1&&!f.oldSetterCalls&&f.get<Address>(Fixture::data)==Fixture::materialA,"post-call uncertainty lost");
        require(f.rooted&&!f.postRootSets&&!f.rootClears,"uncertain setter changed roots");}});
    test("deferred create holds one root and finalizes only that allocation",[]{Fixture f;hn::Provider p(f.bindings(false),f.port());
        require(p.preflight(f.context()).status==Status::Ready,"preflight");const auto created=p.create(f.context(),true);
        require(created.status==Status::Pending&&!created.proof.verified&&!created.proof.rootOwned&&f.rooted&&f.rootSets==1&&f.rootQueries==1&&f.constructCalls==1&&p.fixtureHolder()==Fixture::holder,"deferred create lacks private rooted pending state");
        require(p.create(f.context(),true).status==Status::Busy&&f.constructCalls==1,"pending root was reconstructed");
        require(p.prepareStep(f.context()).status==Status::Busy,"pending root skipped finalization");
        const auto final=p.reconcileRoot(f.context());require(final.status==Status::Pending&&!final.proof.verified&&f.constructCalls==1&&f.rootSets==1&&f.postRootSets==0,"finalization reconstructed or re-rooted");
        hn::Report ready;do{ready=p.prepareStep(f.context(),32);}while(ready.status==Status::Pending);
        require(ready.status==Status::Ready&&ready.proof.verified&&ready.proof.rootOwned,"deferred schema never became ready");});
    test("deferred zero serial allocates only during fresh root finalization",[]{Fixture f;f.holderSerial=0;hn::Provider p(f.bindings(),f.port());
        const auto created=p.create(f.context(),true);require(created.status==Status::Pending&&f.serialCalls==0&&f.rooted&&f.constructCalls==1,"deferred create allocated a serial");
        require(p.reconcileRoot(f.context()).status==Status::Pending&&f.serialCalls==1&&f.rooted&&f.constructCalls==1&&f.postRootSets==0,"finalization failed own rooted serial allocation");
        require(p.reconcileRoot(f.context()).status==Status::RootUncertain&&f.serialCalls==1&&f.constructCalls==1,"finished root was finalized twice");});
    test("deferred root keeps the process construction claim until finalization",[]{Fixture f;hn::Provider p(f.bindings(),f.port());
        require(p.create(f.context(),true).status==Status::Pending,"create");hn::Provider second(f.bindings(),f.port());
        require(second.create(f.context(),true).status==Status::ProcessHolderExists&&f.constructCalls==1&&f.rootSets==1,"pending debt released process cap");});
    test("deferred epoch rejection preserves root debt for a fresh native context",[]{Fixture f;hn::Provider p(f.bindings(),f.port());
        require(p.create(f.context(),true).status==Status::Pending,"create");f.epoch.store(2);const auto queries=f.rootQueries;
        require(p.reconcileRoot(f.context()).status==Status::WrongContext&&f.rootQueries==queries&&f.constructCalls==1&&f.rooted,"old epoch touched deferred root");
        require(p.reconcileRoot({&f.epoch,2,17}).status==Status::Pending&&f.rooted&&f.constructCalls==1&&f.rootSets==1,"fresh context could not finish unchanged root debt");});
    test("deferred identity drift quarantines without adopting a replacement",[]{Fixture f;hn::Provider p(f.bindings(),f.port());
        require(p.create(f.context(),true).status==Status::Pending,"create");f.put(Fixture::holder+0x18,std::uint64_t{999});
        const auto r=p.reconcileRoot(f.context());require(r.status==Status::IdentityChanged&&!r.proof.verified&&f.rooted&&f.constructCalls==1&&f.rootSets==1&&f.rootClears==0,"changed pending identity adopted or unrooted");
        hn::Provider second(f.bindings(),f.port());require(second.create(f.context()).status==Status::ProcessHolderExists&&f.constructCalls==1,"identity debt released process cap");});
    test("deferred root loss is rejected without a fallback or new allocation",[]{Fixture f;hn::Provider p(f.bindings(),f.port());
        require(p.create(f.context(),true).status==Status::Pending,"create");f.rooted=false;const auto r=p.reconcileRoot(f.context());
        require(r.status==Status::RootUncertain&&!r.proof.verified&&f.constructCalls==1&&f.rootSets==1&&f.postRootSets==0&&f.rootClears==0,"lost pending root repaired or adopted");
        f.rooted=true;require(p.reconcileRoot(f.context()).status==Status::RootUncertain&&f.constructCalls==1,"foreign replacement root resumed quarantine");});
    test("batched static captures retain five reads and charge both full spans",[]{Fixture f;std::size_t headers=0,items=0;
        f.onReadAfter=[&](Address at,std::size_t size){if(at==Fixture::klass&&size==32)++headers;if(at==Fixture::chunk+24&&size==24)++items;};
        hn::Provider p(f.bindings(false),f.port());const auto r=p.preflight(f.context());
        require(r.status==Status::Ready&&r.reads==76&&headers==2&&items==2&&f.constructCalls==0&&f.rootSets==0,"capture spans/cold read bound changed");});
    test("batched capture rejects every original identity and table gate before construction",[]{for(unsigned field=0;field<11;++field){Fixture f;
        if(field==0)f.put(Fixture::klass,Address{0});
        if(field==1)f.put(Fixture::klass+8,std::uint32_t{0x18000});
        if(field==2)f.put(Fixture::klass+12,std::int32_t{-1});
        if(field==3)f.put(Fixture::klass+16,Address{0});
        if(field==4)f.put(Fixture::klass+24,std::uint64_t{0});
        if(field==5)f.put(Fixture::game+0xa0e68e4,std::int32_t{1});
        if(field==6)f.put(Fixture::game+0xa0e68d0,Address{0});
        if(field==7)f.put(Fixture::chunks,Address{0});
        if(field==8)f.put(Fixture::chunk+24,Fixture::materialA);
        if(field==9)f.put(Fixture::chunk+24+8,std::uint32_t{0x10200000});
        if(field==10)f.put(Fixture::chunk+24+16,std::int32_t{-1});
        hn::Provider p(f.bindings(false),f.port());require(p.preflight(f.context()).status!=Status::Ready&&f.constructCalls==0&&f.rootSets==0&&f.serialCalls==0,"invalid batched field adopted");}});
    test("epoch loss after either batched span stops before later identity work",[]{for(bool item:{false,true}){Fixture f;bool fired=false;std::size_t later=0;
        f.onReadAfter=[&](Address at,std::size_t size){if(fired)++later;if(!fired&&at==(item?Fixture::chunk+24:Fixture::klass)&&size==(item?24u:32u)){fired=true;f.epoch.store(2);}};
        hn::Provider p(f.bindings(false),f.port());require(p.preflight(f.context()).status!=Status::Ready&&fired&&later==0&&f.constructCalls==0&&f.rootSets==0,"postspan stale work continued");}});
    test("batched item padding is ignored but read faults in either full span reject",[]{
        {Fixture f;f.onReadAfter=[&](Address at,std::size_t size){if(at==Fixture::chunk+24&&size==24){f.put(at+12,std::uint32_t{0xdeadbeef});f.put(at+20,std::uint32_t{0});}};
            hn::Provider p(f.bindings(false),f.port());require(p.preflight(f.context()).status==Status::Ready,"opaque item padding became identity");}
        for(const Address at:{Fixture::klass+31,Fixture::chunk+24+23}){Fixture f;f.memory.erase(at);hn::Provider p(f.bindings(false),f.port());
            require(p.preflight(f.context()).status!=Status::Ready&&f.constructCalls==0&&f.rootSets==0,"partial span read was accepted");}});
    test("batching rechecks slot identity and freshly captures a changed serial",[]{
        {Fixture f;f.onReadAfter=[&](Address at,std::size_t size){if(at==Fixture::klass&&size==32)f.put(Fixture::chunk+24,Fixture::materialA);};
            hn::Provider p(f.bindings(false),f.port());require(p.preflight(f.context()).status!=Status::Ready&&f.constructCalls==0,"postheader slot recycling adopted");}
        {Fixture f;hn::Provider p(f.bindings(false),f.port());require(p.preflight(f.context()).status==Status::Ready,"cold setup");f.put(Fixture::chunk+24+16,std::int32_t{2});
            require(p.create(f.context()).status==Status::IdentityChanged&&f.constructCalls==0&&f.rootSets==0,"cached preflight serial bypassed fresh batch");}});
    test("strict production create needs private preflight and performs no fixed lookup afterward",[]{Fixture f;hn::Provider p(f.bindings(false),f.port());
        require(p.create(f.context()).status==Status::PreflightUnavailable&&f.findCalls==0&&f.constructCalls==0,"missing preflight acquired or resolved objects");
        const auto cold=p.preflight(f.context());require(cold.status==Status::Ready&&!cold.proof.verified&&!cold.proof.rootOwned&&f.findCalls==3&&f.blueprintCalls==1&&f.packageTypeCalls==1,"cold metadata/proof contract");
        require(f.metadataRootQueries==1&&f.constructCalls==0&&f.rootSets==0&&f.rootClears==0&&f.serialCalls==0&&f.cellSets==0&&cold.calls<=128&&cold.reads<=2048,"preflight mutated objects or exceeded bound");
        require(p.create(f.context()).status==Status::Pending&&f.findCalls==3&&f.blueprintCalls==1&&f.packageTypeCalls==1&&f.metadataRootQueries==1&&f.constructCalls==1&&f.rootSets==1,"create repeated cold metadata lookup");});
    test("transient global is grounded by the native MID branch and cold binding window",[]{
        const auto& w=hn::transientPackageWindow;require(w.rva==0x8e4d5c&&w.bytes[8]==0x48&&w.bytes[9]==0x8b&&w.bytes[10]==0x3d,"wrong package load instruction");
        std::int32_t displacement=0;std::memcpy(&displacement,w.bytes.data()+11,sizeof(displacement));
        require(static_cast<std::int64_t>(w.rva)+15+displacement==hn::transientPackageRva,"package RIP target changed");
        Fixture f;f.mappedProfiles();require(hn::bindModules(f.port(),Fixture::game,Fixture::runtime,&Fixture::resolve,&f).bindings.ready(),"valid package window rejected");
        f.put(Fixture::game+w.rva+11,std::uint8_t{0});const auto bad=hn::bindModules(f.port(),Fixture::game,Fixture::runtime,&Fixture::resolve,&f);
        require(!bad.bindings.ready()&&bad.observation.family==hn::BindingFamily::ReadWindow&&bad.observation.index==hn::readWindows.size()&&bad.observation.reason==hn::BindingReason::WrongBytes,"changed global load was accepted");});
    test("transient package must already exist with exact package class and null Outer",[]{for(unsigned fault=0;fault<4;++fault){
        Fixture f;if(fault==0)f.put(Fixture::game+hn::transientPackageRva,Address{0});
        else if(fault==1)f.put(Fixture::outer+0x10,Fixture::midClass);
        else if(fault==2)f.put(Fixture::outer+0x20,Fixture::materialA);
        else f.memory.erase(Fixture::game+hn::transientPackageRva);
        hn::Provider p(f.bindings(false),f.port());require(p.preflight(f.context()).status!=Status::Ready&&f.constructCalls==0&&f.rootSets==0&&f.rootClears==0&&f.serialCalls==0,"invalid package source was adopted or repaired");
        require(p.create(f.context()).status==Status::PreflightUnavailable,"failed package preflight published cache");}});
    test("transient global changes before or in the last parameter getter cannot cross root intent",[]{for(bool late:{false,true}){
        Fixture f;hn::Provider p(f.bindings(false),f.port());require(p.preflight(f.context()).status==Status::Ready,"preflight");
        if(late)f.onParameters=[&](){f.put(Fixture::game+hn::transientPackageRva,Fixture::materialA);};
        else f.put(Fixture::game+hn::transientPackageRva,Fixture::materialA);
        require(p.create(f.context()).status==Status::IdentityChanged&&f.constructCalls==0&&f.rootSets==0&&f.packageTypeCalls==1&&f.findCalls==3,"stale package global constructed or rediscovered");}});
    test("preflight closing renewal rejects a global changed by its last metadata callback",[]{
        Fixture f;f.onMetadataRoot=[&](){f.put(Fixture::game+hn::transientPackageRva,Fixture::materialA);};hn::Provider p(f.bindings(false),f.port());
        require(p.preflight(f.context()).status==Status::IdentityChanged&&f.constructCalls==0&&f.rootSets==0&&f.cellSets==0,"late package change published a candidate");
        require(p.create(f.context()).status==Status::PreflightUnavailable,"late package cache survived");});
    test("preflight static metadata serialzero stays candidate only and never allocates borrowed serials",[]{Fixture f;
        for(const Address at:{Fixture::klass,Fixture::outer,Fixture::materialClass,Fixture::parent,Fixture::blueprint,Fixture::package}){const auto index=f.get<std::int32_t>(at+0xc);f.put(Fixture::chunk+static_cast<Address>(index)*24+16,std::int32_t{0});}
        hn::Provider p(f.bindings(false),f.port());const auto r=p.preflight(f.context());
        require(r.status==Status::Ready&&!r.proof.verified&&!r.proof.rootOwned&&f.serialCalls==0&&f.constructCalls==0&&f.rootSets==0,"metadata granted ownership or allocated serial");});
    test("each preflight identity is renewed before construction without a lookup fallback",[]{for(const Address at:{Fixture::klass,Fixture::outer,Fixture::materialClass,Fixture::parent,Fixture::blueprint,Fixture::package}){
        Fixture f;hn::Provider p(f.bindings(false),f.port());require(p.preflight(f.context()).status==Status::Ready,"preflight");
        const auto index=f.get<std::int32_t>(at+0xc),serial=f.get<std::int32_t>(Fixture::chunk+static_cast<Address>(index)*24+16);
        f.put(Fixture::chunk+static_cast<Address>(index)*24+16,serial+1);require(p.create(f.context()).status==Status::IdentityChanged&&f.findCalls==3&&f.constructCalls==0&&f.rootSets==0,"stale metadata constructed or rediscovered");
        require(p.create(f.context()).status==Status::PreflightUnavailable&&f.findCalls==3,"invalid metadata cache remained usable");}});
    test("preflight superclass and metadata Outer storage remain exact",[]{for(bool outer:{false,true}){
        Fixture f;hn::Provider p(f.bindings(false),f.port());require(p.preflight(f.context()).status==Status::Ready,"preflight");
        f.put(outer?Fixture::materialClass+0x20:Fixture::klass+0x40,Address{0x666000});
        require(p.create(f.context()).status==(outer?Status::WrongOuter:Status::WrongClass)&&f.findCalls==3&&f.constructCalls==0&&f.rootSets==0,"changed raw metadata constructed");}});
    test("last parameter callback cannot invalidate prepared identities or Outer before root intent",[]{for(bool outer:{false,true}){
        Fixture f;hn::Provider p(f.bindings(false),f.port());require(p.preflight(f.context()).status==Status::Ready,"preflight");
        f.onParameters=[&](){if(outer)f.put(Fixture::materialClass+0x20,Address{0x666000});else f.put(Fixture::parent+0x18,std::uint64_t{999});};
        require(p.create(f.context()).status!=(Status::Pending)&&f.constructCalls==0&&f.rootSets==0&&f.findCalls==3,"late prepared metadata crossed construction intent");}});
    test("preflight closing read rejects late getter mutation and epoch loss with no owned side effect",[]{for(bool epoch:{false,true}){
        Fixture f;hn::Provider p(f.bindings(false),f.port());f.onMetadataRoot=[&](){if(epoch)f.epoch.store(2);else f.put(Fixture::parent+0x18,std::uint64_t{999});};
        require(p.preflight(f.context()).status!=Status::Ready&&f.findCalls==3&&f.constructCalls==0&&f.rootSets==0&&f.rootClears==0&&f.serialCalls==0,"late cold mutation published cache");
        f.onMetadataRoot={};f.epoch.store(1);require(p.create(f.context()).status==Status::PreflightUnavailable,"failed cold cache was adopted");}});
    test("prepared static IDs can cross private epoch ports only with fresh current context",[]{Fixture f;hn::Provider p(f.bindings(false),f.port());require(p.preflight(f.context()).status==Status::Ready,"preflight");
        f.epoch.store(2);require(p.create(f.context()).status==Status::WrongContext&&f.constructCalls==0,"stale acquisition context used");
        std::atomic<std::uint64_t> writerEpoch{9};require(p.create({&writerEpoch,9,17}).status==Status::Pending&&f.findCalls==3&&f.constructCalls==1,"fresh writer context could not renew static cache");});
    test("metadata preflight does not take process construction claim",[]{Fixture f;hn::Provider first(f.bindings(false),f.port()),second(f.bindings(false),f.port());
        require(first.preflight(f.context()).status==Status::Ready&&second.preflight(f.context()).status==Status::Ready&&f.constructCalls==0&&f.rootSets==0,"read-only metadata claimed constructor");
        require(first.create(f.context()).status==Status::Pending&&second.create(f.context()).status==Status::ProcessHolderExists&&f.findCalls==6&&f.constructCalls==1,"process constructor cap changed");});
    test("owned factory parameters, one-cell initialization, raw full proof",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);require(proof.holder.serial>0&&proof.generation&&proof.rootLease,"bad identity");require(f.serialCalls==0,"unneeded serial mutation");require(f.findCalls==3,"exact three five-argument class lookups; package comes from engine global");});
    test("zero serial allocation is own-rooted cold stage only",[]{Fixture f;f.holderSerial=0;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);require(proof.holder.serial==42&&f.serialCalls==1,"serial not allocated");f.put(Fixture::chunk+7*24+16,std::int32_t{0});require(!p.captureMaterial(f.context(),Fixture::materialA)&&f.serialCalls==1,"borrowed serial allocated");});
    test("same-cell hold verify clear and bounded call counts",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);auto r=p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(r.matched&&r.writeAttempted&&r.setterOK&&r.readback&&r.after==m.descriptor&&r.proof.verified,"hold failed");std::cout<<"BUDGET hold calls="<<r.calls<<" reads="<<r.reads<<"\n";require(r.calls<=112&&r.reads<=800,"transaction budget");auto v=p.transact(f.context(),proof,1,hn::Operation::Verify,m.descriptor);require(v.matched&&!v.writeAttempted&&v.setterOK,"verify wrote");auto c=p.transact(f.context(),proof,1,hn::Operation::Clear,m.descriptor);require(c.matched&&c.writeAttempted&&!c.after&&c.proof.verified,"clear failed");require(f.rootSets==1&&f.rootClears==0,"borrowed roots toggled");});
    test("last boundary2177 accepted, zero2178 rejected before getters",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);auto n=f.cellGets;auto a=p.transact(f.context(),proof,0,hn::Operation::Hold,m.descriptor,&m);auto b=p.transact(f.context(),proof,2178,hn::Operation::Clear,m.descriptor);require(a.status==Status::BadIndex&&b.status==Status::BadIndex&&f.cellGets==n,"bad indices reached array");require(p.transact(f.context(),proof,2177,hn::Operation::Hold,m.descriptor,&m).after==m.descriptor,"last slot");});
    test("factory binding absent refuses construction",[]{Fixture f;f.put(Fixture::runtime+0xf66860,Address{0});hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::FactoryUnavailable&&f.constructCalls==0&&f.rootSets==0,"unready factory used");});
    test("factory cache mismatch refuses construction",[]{Fixture f;f.put(Fixture::runtime+hn::factoryFlagRva,std::uint8_t{1});f.put(Fixture::runtime+hn::factoryCacheRva,Address{0x666000});hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::FactoryUnavailable&&f.constructCalls==0,"wrong cache used");});
    test("wrong native thread cache refuses construction",[]{Fixture f;f.gameThread=false;hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::WrongContext&&f.constructCalls==0,"wrong thread");});
    test("wrong host epoch refuses native calls",[]{Fixture f;f.epoch.store(2);hn::Provider p(f.bindings(),f.port());p.create(f.context());require(f.constructCalls==0&&f.rootSets==0,"stale epoch");});
    test("wrong returned class never adopts allocation root",[]{Fixture f;f.wrongReturnedClass=true;hn::Provider p(f.bindings(),f.port());auto r=p.create(f.context());require(f.constructCalls==1&&f.rootSets==1&&f.postRootSets==0&&!r.proof.verified&&r.status==Status::WrongOuter,"wrong returned class adopted or rerooted");});
    test("wrong returned outer never adopts allocation root",[]{Fixture f;f.returnOuter=Fixture::materialA;hn::Provider p(f.bindings(),f.port());auto r=p.create(f.context());require(f.rootSets==1&&f.postRootSets==0&&!r.proof.verified&&r.status==Status::WrongOuter,"wrong outer adopted or rerooted");});
    test("missing allocation root quarantines without fallback",[]{Fixture f;f.missingAllocationRoot=true;hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::RootUncertain&&f.postRootSets==0&&f.safeRootCalls==0&&f.rootClears==0,"missing root repaired or adopted");hn::Provider second(f.bindings(),f.port());require(second.create(f.context()).status==Status::ProcessHolderExists&&f.constructCalls==1,"unrooted construction retried");});
    test("construction callback already sees own root without fallback",[]{Fixture f;f.safeRoot=false;f.throwRoot=true;f.onConstruct=[&](){require(f.rooted&&f.rootSets==1&&f.postRootSets==0,"constructor callback observed unrooted holder");};hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::Pending&&f.postRootSets==0&&f.safeRootCalls==0,"postreturn root path used");});
    test("array count mismatch never reaches cell getter",[]{Fixture f;f.arrayNum=2178;hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::WrongSchema&&f.cellGets==0,"wrong Num accessed");});
    test("unused sentinel ObjectPtr catalog does not reject real ObjectProperty",[]{Fixture f;f.put(Fixture::runtime+0xf67570,Address{UINT64_MAX});hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::Pending,"unused optional catalog rejected real inner");});
    test("selected sentinel ObjectPtr catalog remains rejected",[]{Fixture f;f.useObjectPtr=true;f.put(Fixture::runtime+0xf67570,Address{UINT64_MAX});hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::WrongSchema&&f.cellGets==0&&f.cellSets==0,"selected invalid catalog accepted");});
    test("32cell bootstrap completes2177 in69 phases with bounded reads and no cell callbacks",[]{Fixture f;hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::Pending,"create");std::size_t phases=0,checked=0;hn::Report r;do{r=p.prepareStep(f.context(),32);require(r.checkedCells>checked&&r.checkedCells-checked<=32,"unbounded or stalled batch");checked=r.checkedCells;++phases;}while(r.status==Status::Pending);require(r.status==Status::Ready&&phases==69&&checked==hn::capacity&&f.cellGets==0&&f.cellSets==0&&f.maxReadBytes<=512,"batch initialization contract");});
    test("nonnil middle cell quarantines without batch progress",[]{Fixture f;hn::Provider p(f.bindings(),f.port());p.create(f.context());f.put(Fixture::data+16*8,Fixture::materialA);auto r=p.prepareStep(f.context(),32);require(r.status==Status::ForeignCell&&r.checkedCells==0&&f.cellGets==0&&f.cellSets==0,"middle foreign cell skipped");});
    test("batch closing guard rejects changed array and count",[]{for(bool count:{false,true}){Fixture f;hn::Provider p(f.bindings(),f.port());p.create(f.context());unsigned visits=0;f.onProperty=[&](){if(++visits==2)f.put(Fixture::holder+0x80,hn::ArrayRead{count?Fixture::data:Fixture::data+8,count?2176:2177,2177});};auto r=p.prepareStep(f.context(),32);require(r.status==Status::WrongSchema&&r.checkedCells==0&&f.cellGets==0,"changed closing array accepted");}});
    test("batch read fault preserves cursor and actual root",[]{Fixture f;hn::Provider p(f.bindings(),f.port());p.create(f.context());f.memory.erase(Fixture::data+16*8);auto r=p.prepareStep(f.context(),32);require(r.status==Status::MemoryUnavailable&&r.checkedCells==0&&f.rooted&&f.cellGets==0&&f.cellSets==0,"fault advanced or mutated batch");});
    test("final bounded sweep rejects previously scanned cell drift",[]{Fixture f;hn::Provider p(f.bindings(),f.port());p.create(f.context());require(p.prepareStep(f.context(),32).checkedCells==32,"first batch");f.put(Fixture::data,Fixture::materialA);hn::Report r;do{r=p.prepareStep(f.context(),32);}while(r.status==Status::Pending);require(r.status==Status::ForeignCell&&r.checkedCells<hn::capacity&&!r.proof.verified&&f.maxReadBytes<=512&&f.cellSets==0,"old batch drift promoted Ready");});
    test("invalid batch limits refuse without cursor or native cell use",[]{Fixture f;hn::Provider p(f.bindings(),f.port());p.create(f.context());for(std::size_t n:{std::size_t{0},std::size_t{257},SIZE_MAX}){auto r=p.prepareStep(f.context(),n);require(r.status==Status::BadIndex&&r.checkedCells==0&&f.cellGets==0&&f.cellSets==0,"invalid batch reached cell");}require(p.prepareStep(f.context(),32).checkedCells==32,"invalid limit poisoned valid retry");});
    test("256cell zero unit rejects foreign values after the old32cell boundary",[]{
        for(std::size_t index:{32u,63u,64u,127u,128u,191u,255u}){
            Fixture f;hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::Pending,"wide create");
            f.put(Fixture::data+index*8,Fixture::materialA);const auto r=p.prepareStep(f.context(),hn::prepareBatchCells);
            require(r.status==Status::ForeignCell&&r.checkedCells==0&&!r.proof.verified&&f.cellGets==0&&f.cellSets==0&&f.rooted,
                "wide foreign cell was skipped or resolved");
            require(f.get<Address>(Fixture::data+index*8)==Fixture::materialA,"wide scan changed foreign value");
        }
        Fixture f;hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::Pending,"nextwide create");
        require(p.prepareStep(f.context(),hn::prepareBatchCells).checkedCells==256,"firstwide unit");
        f.put(Fixture::data+256*8,Fixture::materialA);const auto next=p.prepareStep(f.context(),hn::prepareBatchCells);
        require(next.status==Status::ForeignCell&&next.checkedCells==256&&f.cellGets==0&&f.cellSets==0,"nextwide window advanced over foreign cell");
    });
    test("256cell raw chunks recheck current epoch and native thread after every512B span",[]{
        for(bool changeThread:{false,true}){
            Fixture f;hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::Pending,"wide scope create");
            unsigned chunks=0;bool changed=false;
            f.onReadAfter=[&](Address at,std::size_t size){if(at>=Fixture::data&&at<Fixture::data+hn::capacity*8){
                require(size<=512,"wide raw span exceeded512B");++chunks;
                if(chunks==2){changed=true;if(changeThread)++f.thread;else f.epoch.fetch_add(1);}
            }};
            const auto r=p.prepareStep(f.context(),hn::prepareBatchCells);
            require(changed&&chunks==2&&r.status==Status::WrongContext&&r.checkedCells==0&&!r.proof.verified,
                "wide zero sweep continued beyond changed native scope");
            require(f.rooted&&f.constructCalls==1&&f.rootSets==1&&f.cellGets==0&&f.cellSets==0&&f.rootClears==0,"wide scope refusal changed private holder debt");
        }
    });
    test("256cell final sweep catches a foreign value behind the cursor",[]{
        Fixture f;hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::Pending,"wide closing create");
        require(p.prepareStep(f.context(),hn::prepareBatchCells).checkedCells==256,"firstwide unit");f.put(Fixture::data+63*8,Fixture::materialA);
        hn::Report r;do{r=p.prepareStep(f.context(),hn::prepareBatchCells);}while(r.status==Status::Pending);
        require(r.status==Status::ForeignCell&&r.checkedCells==2048&&!r.proof.verified&&f.maxReadBytes<=512&&f.cellGets==0&&f.cellSets==0,
            "wide final sweep omitted a prior window");
    });
    test("inner element size and class are exact",[]{Fixture f;f.innerSize=4;hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::WrongSchema&&f.cellGets==0,"wrong stride accepted");});
    test("inner FField owner is array, never UObject",[]{Fixture f;f.innerObjectOwner=true;hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::WrongSchema,"UObject inner owner accepted");});
    test("FObjectPtrProperty separately catalogued",[]{Fixture f;f.useObjectPtr=true;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);require(p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m).after==m.descriptor,"objectptr property rejected");});
    test("initial nonnull cell quarantines without clearing foreign",[]{Fixture f;f.put(Fixture::data,Fixture::materialB);hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::Pending,"create");require(p.prepareStep(f.context()).status==Status::ForeignCell&&f.cellSets==0&&f.get<Address>(Fixture::data)==Fixture::materialB,"foreign initial overwritten");});
    test("foreign cell hold and clear preserve exact field",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);f.put(Fixture::data,Fixture::materialB);auto a=p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);auto b=p.transact(f.context(),proof,1,hn::Operation::Clear,m.descriptor);require(!a.matched&&!b.matched&&a.proof.verified&&b.proof.verified&&f.cellSets==0&&f.get<Address>(Fixture::data)==Fixture::materialB,"foreign overwritten");});
    test("same-phase CAS catches mutation between compare and setter",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);const auto n=f.cellGets;f.onCellGet=[&](std::size_t c){if(c==n+2)f.put(Fixture::data,Fixture::materialB);};auto r=p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(!r.matched&&!r.writeAttempted&&f.cellSets==0&&f.get<Address>(Fixture::data)==Fixture::materialB,"CAS overwritten");});
    test("same-phase source serial recheck rejects recycled original",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);f.put(Fixture::chunk+7*24+16,std::int32_t{72});auto r=p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(!r.writeAttempted&&f.cellSets==0,"stale material written");});
    test("write then throw returns actual debt readback",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);f.throwSet=true;auto r=p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(r.writeAttempted&&!r.setterOK&&r.readback&&r.after==m.descriptor&&r.proof.verified,"uncertainty became success");f.throwSet=false;auto c=p.transact(f.context(),proof,1,hn::Operation::Clear,m.descriptor);require(c.setterOK&&!c.after,"debt not cleared");});
    test("detached or noop setter cannot report Ready",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);f.noOpSet=true;auto r=p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(r.setterOK&&r.readback&&!r.after&&r.status==Status::SetterUncertain,"noop became success");});
    test("readback throw preserves uncertainty and later clear",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);f.onSet=[&](){f.throwRead=true;};auto r=p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(r.writeAttempted&&!r.readback&&f.get<Address>(Fixture::data)==Fixture::materialA,"readback falsepass");f.onSet={};f.throwRead=false;require(!p.transact(f.context(),proof,1,hn::Operation::Clear,m.descriptor).after,"clear unresolved");});
    test("clear never reads saved original when current cell is different",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto a=f.material(p);f.put(Fixture::data,Fixture::materialB);f.readsOfMaterialA=0;p.transact(f.context(),proof,1,hn::Operation::Clear,a.descriptor);require(f.readsOfMaterialA==0&&f.cellSets==0,"saved original queried");});
    test("idempotent empty clear has no setter",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);auto r=p.transact(f.context(),proof,1,hn::Operation::Clear,m.descriptor);require(r.matched&&r.setterOK&&r.readback&&!r.writeAttempted&&!r.before&&!r.after&&f.cellSets==0,"empty clear wrote");});
    test("forged lease generation rejects before cell access",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);++proof.rootLease;auto n=f.cellGets;auto r=p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(r.status==Status::BadToken&&f.cellGets==n&&f.cellSets==0,"forged lease accepted");});
    test("replaced array header revokes before setter",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);f.put(Fixture::holder+0x80,hn::ArrayRead{Fixture::data+8,2177,2177});auto r=p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(!r.writeAttempted&&!r.proof.verified&&f.cellSets==0,"changed array accepted");});
    test("lost owned root blocks without re-rooting",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);f.rooted=false;auto r=p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(!r.writeAttempted&&f.rootSets==1&&f.cellSets==0,"lost root repaired without ownership");});
    test("process cap rejects second holder",[]{Fixture f;hn::Provider p(f.bindings(),f.port());f.ready(p);hn::Provider second(f.bindings(),f.port());require(second.create(f.context()).status==Status::ProcessHolderExists&&f.constructCalls==1,"multiple process holders");});
    test("null close scan never fabricates exclusive unroot authority",[]{Fixture f;hn::Provider p(f.bindings(),f.port());f.ready(p);for(std::size_t i=0;i<hn::capacity;++i){auto n=f.cellGets;auto r=p.closeStep(f.context());require(f.cellGets==n+1,"close scan not bounded");require(r.status==(i+1==hn::capacity?Status::UnrootUnavailable:Status::Pending),"close status");}require(f.rootClears==0&&f.rooted&&f.cellSets==0,"unsafe unroot");});
    test("foreign close cell quarantines and never clears field or root",[]{Fixture f;hn::Provider p(f.bindings(),f.port());f.ready(p);f.put(Fixture::data,Fixture::materialB);require(p.closeStep(f.context()).status==Status::ForeignCell&&f.rootClears==0&&f.cellSets==0,"foreign close overwritten");});
    test("100 reuse cycles remain one holder, no root or array growth",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);for(int i=0;i<100;++i){auto a=p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);auto b=p.transact(f.context(),proof,1,hn::Operation::Clear,m.descriptor);require(a.after==m.descriptor&&!b.after,"cycle failed");}require(f.constructCalls==1&&f.rootSets==1&&f.serialCalls==0&&f.get<hn::ArrayRead>(Fixture::holder+0x80).num==2177,"recycling grew holder/array");});
    test("late foreign write behind close cursor never permits unroot",[]{Fixture f;hn::Provider p(f.bindings(),f.port());f.ready(p);require(p.closeStep(f.context()).status==Status::Pending,"first close");f.put(Fixture::data,Fixture::materialB);hn::Report r;for(std::size_t i=1;i<hn::capacity;++i)r=p.closeStep(f.context());require(r.status==Status::UnrootUnavailable&&f.rooted&&f.rootClears==0&&f.get<Address>(Fixture::data)==Fixture::materialB,"late foreign unroot");});
    test("constructor allocated then throw keeps root and process cap",[]{Fixture f;f.throwConstruct=true;hn::Provider p(f.bindings(),f.port());p.create(f.context());hn::Provider q(f.bindings(),f.port());require(q.create(f.context()).status==Status::ProcessHolderExists&&f.constructCalls==1&&f.rootSets==1&&f.rooted&&f.postRootSets==0&&f.rootClears==0,"ambiguous rooted constructor retried or unrooted");});
    test("constructor epoch loss keeps root and cap without stale calls",[]{Fixture f;f.onConstruct=[&](){f.epoch.store(2);};hn::Provider p(f.bindings(),f.port());p.create(f.context());hn::Provider q(f.bindings(),f.port());require(q.create({&f.epoch,2,17}).status==Status::ProcessHolderExists&&f.constructCalls==1&&f.rootSets==1&&f.rooted&&f.postRootSets==0&&f.rootQueries==0,"stale constructor retried or queried");});
    test("serial allocation may change serial only",[]{Fixture f;f.holderSerial=0;f.onSerial=[&](){f.put(Fixture::holder,Address{0x410008});};hn::Provider p(f.bindings(),f.port());auto r=p.create(f.context());require(r.status!=Status::Pending&&!r.proof.verified&&f.rootSets==1,"vtable identity change adopted");});
    test("metadata inner replacement blocked before cell access",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);f.put(Fixture::property+0x60,Fixture::inner+8);auto n=f.cellGets;auto r=p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(!r.writeAttempted&&!r.proof.verified&&f.cellGets==n&&f.cellSets==0,"stale inner used");});
    test("metadata stride mutation blocked before native cell access",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);f.put(Fixture::inner+0x1c,std::int32_t{4});auto n=f.cellGets;p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(f.cellGets==n&&f.cellSets==0,"changed inner stride used");});
    test("metadata MaterialInterface mutation blocked",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);f.put(Fixture::inner+0x60,Fixture::package);auto n=f.cellGets;p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(f.cellGets==n&&f.cellSets==0,"wrong PropertyClass used");});
    test("metadata owner mutation blocked",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);f.put(Fixture::inner+0x50,Fixture::property+8);auto n=f.cellGets;p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(f.cellGets==n&&f.cellSets==0,"foreign inner owner used");});
    test("reentrant getter permanently revokes outer write",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);f.onCellGet=[&](std::size_t){require(p.snapshot(f.context()).status==Status::Reentry,"nested phase not rejected");};auto r=p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(!r.writeAttempted&&f.cellSets==0&&r.status==Status::Reentry,"reentrant write continued");});
    test("post-set epoch loss returns debt and later current-holder clear",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);f.onSet=[&](){f.epoch.store(2);};auto r=p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(r.writeAttempted&&!r.readback&&!r.proof.verified,"stale readback passed");f.onSet={};auto c=p.transact({&f.epoch,2,17},proof,1,hn::Operation::Clear,m.descriptor);require(c.readback&&!c.after&&c.proof.verified,"current process-holder debt not cleared");});
    test("binding validates actual exported RVAs and pinned prefixes without calls",[]{Fixture f;f.mappedProfiles();auto b=hn::bindModules(f.port(),Fixture::game,Fixture::runtime,&Fixture::resolve,&f);require(b.bindings.ready()&&f.constructCalls==0&&f.cellSets==0,"binding failed or executed target");});
    test("binding refuses missing native setter",[]{Fixture f;f.mappedProfiles();f.missingExport=hn::entries[static_cast<std::size_t>(hn::Entry::SetCell)].name;require(!hn::bindModules(f.port(),Fixture::game,Fixture::runtime,&Fixture::resolve,&f).bindings.ready(),"missing setter accepted");});
    test("binding refuses wrong exported address",[]{Fixture f;f.mappedProfiles();f.wrongExport=true;require(!hn::bindModules(f.port(),Fixture::game,Fixture::runtime,&Fixture::resolve,&f).bindings.ready(),"wrong address accepted");});
    test("binding refuses wrong target factory prefix",[]{Fixture f;f.mappedProfiles();f.put(Fixture::game+hn::factoryWindow.rva,std::uint8_t{0xcc});require(!hn::bindModules(f.port(),Fixture::game,Fixture::runtime,&Fixture::resolve,&f).bindings.ready(),"wrong factory bytes accepted");});
    test("binding refuses wrong image timestamp",[]{Fixture f;f.mappedProfiles();f.put(Fixture::runtime+0x88,std::uint32_t{0});require(!hn::bindModules(f.port(),Fixture::game,Fixture::runtime,&Fixture::resolve,&f).bindings.ready(),"wrong image accepted");});
    test("modern factory native cache and controller E9 or FF25 original construct within15reads",[]{for(bool indirect:{false,true}){
        Fixture f;f.mappedProfiles();f.hookedFactory(indirect);hn::BindingObservation observation{};hn::FactoryProof proof{};const auto before=f.totalReads;
        require(f.route(observation,proof)&&proof.hooked&&proof.cached==Fixture::game+hn::factoryWindow.rva&&proof.controller==Fixture::controller&&proof.original==Fixture::trampoline&&f.totalReads-before==(indirect?15u:14u),"supported controller route/read bound");
        require(((Fixture::game+hn::factoryWindow.rva+8)&7u)!=0,"positive fixture must use actual unaligned native return address");
        require(hn::bindModules(f.port(),Fixture::game,Fixture::runtime,&Fixture::resolve,&f).bindings.ready(),"supported cold hook binding rejected");
        hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::Pending&&f.constructCalls==1&&f.rootSets==1,"renewed hook did not construct exactly once");}});
    test("observed four PUSH FF25 layout returns through slot58 to nativeplus8",[]{Fixture f;f.hookedFactory(true);
        const std::array<unsigned char,14> observed={0x41,0x57,0x41,0x56,0x41,0x55,0x41,0x54,0xff,0x25,0x4a,0,0,0};
        require(f.get<std::array<unsigned char,14>>(Fixture::trampoline)==observed,"fixture does not reproduce observed trampoline");
        hn::BindingObservation o{};hn::FactoryProof p{};const auto before=f.totalReads;
        require(f.route(o,p)&&p.originalBytes==observed&&p.jumpSlot==Fixture::trampoline+0x58&&f.get<Address>(p.jumpSlot)==Fixture::game+hn::factoryWindow.rva+8&&f.totalReads-before==15,"observed layout/proof/read bound rejected");});
    test("factory accepts neither old six byte nor other stolen lengths or changed fourth PUSH",[]{for(unsigned kind=0;kind<3;++kind){Fixture f;f.hookedFactory();
        if(kind==0){f.put(Fixture::trampoline+6,std::uint8_t{0xe9});f.put(Fixture::trampoline+7,std::int32_t{0});}
        if(kind==1){f.put(Fixture::trampoline+8,std::uint8_t{0x56});f.put(Fixture::trampoline+9,std::uint8_t{0x57});f.put(Fixture::trampoline+10,std::uint8_t{0xe9});}
        if(kind==2)f.put(Fixture::trampoline+7,std::uint8_t{0x55});
        hn::BindingObservation o{};hn::FactoryProof p{};require(!f.route(o,p)&&o.reason==hn::BindingReason::WrongBytes&&f.constructCalls==0,"unsupported stolen prefix/length accepted");}});
    test("closing factory proof fingerprints all first14 original bytes",[]{Fixture f;f.hookedFactory();
        f.onParameters=[&](){f.put(Fixture::trampoline+13,std::uint8_t{0xcc});};hn::Provider p(f.bindings(),f.port());
        require(p.create(f.context()).status==Status::FactoryUnavailable&&f.constructCalls==0&&f.rootSets==0,"late original byte drift adopted");
        hn::BindingObservation o{};hn::FactoryProof candidate{};require(f.route(o,candidate)&&candidate.originalBytes[13]==0xcc,"changed padding must remain independently valid for fingerprint regression");});
    test("fresh CRT guard permits PE default ready NULL only after complete hooked proof without warming calls",[]{for(bool indirect:{false,true}){
        Fixture f;f.mappedProfiles();f.hookedFactory(indirect);f.put(Fixture::runtime+hn::factoryGuardRva,std::int32_t{0});f.put(Fixture::runtime+hn::factoryCacheRva,Address{0});
        hn::BindingObservation o{};hn::FactoryProof proof{};const auto before=f.totalReads;
        require(f.route(o,proof)&&proof.hooked&&proof.guard==0&&proof.cached==0&&proof.original==Fixture::trampoline&&f.totalReads-before==(indirect?15u:14u),"fresh cache lacks full bounded hook proof");
        require(hn::bindModules(f.port(),Fixture::game,Fixture::runtime,&Fixture::resolve,&f).bindings.ready()&&f.constructCalls==0&&f.rootSets==0&&f.findCalls==0,"cold validation warmed or constructed target");
        require(f.get<Address>(Fixture::runtime+hn::factoryCacheRva)==0&&f.get<std::int32_t>(Fixture::runtime+hn::factoryGuardRva)==0,"validator changed foreign static state");
        hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::Pending&&f.constructCalls==1&&f.rootSets==1,"fresh public constructor not dispatched exactly once");}});
    test("guard distinguishes initialized NULL busy invalid epoch and inconsistent fresh cache",[]{for(unsigned kind=0;kind<5;++kind){Fixture f;f.hookedFactory();
        if(kind==0)f.put(Fixture::runtime+hn::factoryCacheRva,Address{0});
        if(kind==1)f.put(Fixture::runtime+hn::factoryGuardRva,std::int32_t{-1});
        if(kind==2)f.put(Fixture::runtime+hn::factoryGuardRva,std::int32_t{1});
        if(kind==3)f.put(Fixture::runtime+hn::factoryGuardRva,std::int32_t{0});
        if(kind==4){f.put(Fixture::runtime+hn::factoryGuardRva,std::int32_t{0});f.put(Fixture::runtime+hn::factoryCacheRva,Address{0});f.put(Fixture::trampoline+7,std::uint8_t{0xcc});}
        hn::BindingObservation o{};hn::FactoryProof proof{};require(!f.route(o,proof),"invalid guard/cache state accepted");
        require(o.index==static_cast<unsigned>((kind==1||kind==2)?hn::FactoryCheck::Guard:(kind==4?hn::FactoryCheck::Trampoline:hn::FactoryCheck::Cache)),"guard failure discriminator changed");
        hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::FactoryUnavailable&&f.constructCalls==0&&f.rootSets==0&&f.findCalls==0,"invalid state reached constructor/getters");}});
    test("closing proof rejects late CRT epoch or fresh to initialized publication even when final route is valid",[]{for(bool fresh:{false,true}){
        Fixture f;f.hookedFactory();if(fresh){f.put(Fixture::runtime+hn::factoryGuardRva,std::int32_t{0});f.put(Fixture::runtime+hn::factoryCacheRva,Address{0});}
        f.onParameters=[&](){f.put(Fixture::runtime+hn::factoryGuardRva,std::int32_t{-3});f.put(Fixture::runtime+hn::factoryCacheRva,Fixture::game+hn::factoryWindow.rva);};
        hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::FactoryUnavailable&&f.constructCalls==0&&f.rootSets==0,"late guard publication adopted");
        hn::BindingObservation o{};hn::FactoryProof proof{};require(f.route(o,proof)&&proof.guard==-3,"closing candidate must remain independently valid");}});
    test("target and CRT guard are one fault bounded read and old direct live variant stays explicit",[]{
        {Fixture f;f.hookedFactory();f.memory.erase(Fixture::runtime+hn::factoryGuardRva);hn::BindingObservation o{};hn::FactoryProof proof{};const auto before=f.totalReads;
            require(!f.route(o,proof)&&o.index==static_cast<unsigned>(hn::FactoryCheck::Target)&&o.reason==hn::BindingReason::ReadFailure&&f.totalReads-before==3&&f.constructCalls==0,"guard fault bypassed combined read");}
        {Fixture f;f.put(Fixture::runtime+hn::factoryGuardRva,std::int32_t{-2});f.put(Fixture::runtime+hn::factoryFlagRva,std::uint8_t{1});f.put(Fixture::runtime+hn::factoryCacheRva,Fixture::game+hn::factoryWindow.rva);
            hn::BindingObservation o{};hn::FactoryProof proof{};const auto before=f.totalReads;require(f.route(o,proof)&&!proof.hooked&&proof.guard==-2&&f.totalReads-before==5,"initialized exact native live route changed");}
        {Fixture f;f.put(Fixture::runtime+hn::factoryFlagRva,std::uint8_t{1});f.put(Fixture::runtime+hn::factoryCacheRva,Address{0});hn::BindingObservation o{};hn::FactoryProof proof{};
            require(!f.route(o,proof)&&f.constructCalls==0,"fresh NULL accepted without complete hook proof");}});
    test("cold binding pins CRT guard branch header footer and exact RIP relation",[]{
        const hn::ReadWindow* branch=nullptr;for(const auto& w:hn::readWindows)if(w.rva==0x3771d1)branch=&w;
        require(branch&&hn::factoryGuardRva==0xf66878,"missing CRT guard profile");std::int32_t displacement=0;Address resolved=0;
        std::memcpy(&displacement,branch->bytes.data()+25,4);require(hn::factoryRelative(branch->rva+29,displacement,resolved)&&resolved==hn::factoryGuardRva,"wrapper uses a different CRT guard");
        for(const Address rva:{Address{0x3771d1},Address{0x96aa86},Address{0x96aa1a}}){Fixture f;f.mappedProfiles();f.put(Fixture::runtime+rva,std::uint8_t{0xcc});
            const auto result=hn::bindModules(f.port(),Fixture::game,Fixture::runtime,&Fixture::resolve,&f);require(!result.bindings.ready()&&result.observation.family==hn::BindingFamily::ReadWindow&&f.constructCalls==0,"changed CRT semantics accepted");}});
    test("hooked factory cache accepts only three fully proven identities with either original jumpback",[]{for(bool indirect:{false,true})for(unsigned kind=0;kind<3;++kind){
        Fixture f;f.mappedProfiles();f.hookedFactory(indirect);
        const Address cached=kind==0?Fixture::game+hn::factoryWindow.rva:(kind==1?Fixture::trampoline:Fixture::runtime+hn::factoryCallback.rva);
        f.put(Fixture::runtime+hn::factoryCacheRva,cached);hn::BindingObservation o{};hn::FactoryProof proof{};const auto before=f.totalReads;
        require(f.route(o,proof)&&proof.cached==cached&&proof.original==Fixture::trampoline&&f.totalReads-before==(indirect?15u:14u),"known cache identity rejected or proof/read bound changed");
        require(hn::bindModules(f.port(),Fixture::game,Fixture::runtime,&Fixture::resolve,&f).bindings.ready(),"known cache cold binding rejected");
        hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::Pending&&f.constructCalls==1&&f.rootSets==1,"known cache did not construct exactly once");}});
    test("hooked factory unknown null and noncanonical cache never construct",[]{for(const Address cached:{Address{0},Address{1},Address{0x800000000000ull},Fixture::trampoline+0x2000}){
        Fixture f;f.hookedFactory(true);f.put(Fixture::runtime+hn::factoryCacheRva,cached);hn::BindingObservation o{};hn::FactoryProof proof{};const auto before=f.totalReads;
        require(!f.route(o,proof)&&o.index==static_cast<unsigned>(hn::FactoryCheck::Cache)&&f.totalReads-before==15,"unknown cache accepted or full route skipped");
        hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::FactoryUnavailable&&f.constructCalls==0&&f.rootSets==0,"unknown cache constructed");}});
    test("original cache identity cannot bypass original bytes or exact jumpback proof",[]{for(bool changedBytes:{false,true}){
        Fixture f;f.hookedFactory();f.put(Fixture::runtime+hn::factoryCacheRva,Fixture::trampoline);
        if(changedBytes)f.put(Fixture::trampoline,std::uint8_t{0xcc});else f.put(Fixture::trampoline+9,std::int32_t{0});
        hn::BindingObservation o{};hn::FactoryProof proof{};require(!f.route(o,proof)&&o.index==static_cast<unsigned>(changedBytes?hn::FactoryCheck::Trampoline:hn::FactoryCheck::Jumpback),"cache identity bypassed invalid original");
        hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::FactoryUnavailable&&f.constructCalls==0,"invalid cached original constructed");}});
    test("last Parameters getter cannot switch cache even between independently valid identities",[]{for(bool callback:{false,true}){
        Fixture f;f.hookedFactory();const Address cached=callback?Fixture::runtime+hn::factoryCallback.rva:Fixture::trampoline;
        f.onParameters=[&](){f.put(Fixture::runtime+hn::factoryCacheRva,cached);};hn::Provider p(f.bindings(),f.port());
        require(p.create(f.context()).status==Status::FactoryUnavailable&&f.constructCalls==0&&f.rootSets==0,"late known cache change adopted");
        hn::BindingObservation o{};hn::FactoryProof proof{};require(f.route(o,proof)&&proof.cached==cached,"changed cache must remain independently valid");}});
    test("exact direct cold route remains one read and old no-cache state remains valid",[]{Fixture f;hn::BindingObservation observation{};hn::FactoryProof proof{};const auto before=f.totalReads;
        require(f.route(observation,proof,false)&&!proof.hooked&&f.totalReads==before+1,"direct cold binding expanded");
        const auto liveBefore=f.totalReads;require(f.route(observation,proof,true)&&f.totalReads==liveBefore+4,"old direct live read count/state changed");});
    test("pinned wrapper version predicate and5.5 CALL resolve to correct distinct cache",[]{
        const hn::ReadWindow* call=nullptr;const hn::ReadWindow* predicate=nullptr;const hn::ReadWindow* branch=nullptr;
        for(const auto& w:hn::readWindows){if(w.rva==0x377234)call=&w;if(w.rva==0x377150)predicate=&w;if(w.rva==0x377170)branch=&w;}
        require(call&&predicate&&branch&&hn::factoryCacheRva==0xee8020&&hn::factoryFlagRva==0xee8038,"wrong version profile/constants");
        std::int32_t displacement=0;Address resolved=0;std::memcpy(&displacement,call->bytes.data()+2,4);
        require(hn::factoryRelative(call->rva+7,displacement,resolved)&&resolved==hn::factoryFlagRva,"5.5 flag RIP mismatch");
        std::memcpy(&displacement,call->bytes.data()+20,4);require(hn::factoryRelative(call->rva+24,displacement,resolved)&&resolved==hn::factoryCacheRva,"5.5 CALL cache RIP mismatch");
        require(predicate->bytes[0]==0x83&&predicate->bytes[2]==5&&predicate->bytes[9]==6&&predicate->bytes[16]==0xb0&&predicate->bytes[17]==1,"5.5 less-than5.6 predicate changed");
        std::memcpy(&displacement,branch->bytes.data()+4,4);require(branch->bytes[0]==0x84&&branch->bytes[2]==0x0f&&branch->bytes[3]==0x84&&hn::factoryRelative(branch->rva+8,displacement,resolved)&&resolved==0x37727b,"false predicate no longer selects5.6 branch");});
    test("5.5 factory ignores stale5.6 cache and never uses it as fallback",[]{
        {Fixture f;f.hookedFactory();f.put(Fixture::runtime+0xee8040,Address{0});f.put(Fixture::runtime+0xee8058,std::uint8_t{1});
            hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::Pending&&f.constructCalls==1,"unused5.6 cache blocked valid5.5 construction");}
        {Fixture f;f.hookedFactory();f.put(Fixture::runtime+hn::factoryCacheRva,Address{0});f.put(Fixture::runtime+0xee8040,Fixture::trampoline);f.put(Fixture::runtime+0xee8058,std::uint8_t{1});
            hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::FactoryUnavailable&&f.constructCalls==0,"wrong5.6 cache rescued invalid5.5 cache");}
        {Fixture f;f.hookedFactory();f.put(Fixture::runtime+0xee8154,std::int32_t{6});hn::BindingObservation o{};hn::FactoryProof p{};
            require(!f.route(o,p)&&o.index==static_cast<unsigned>(hn::FactoryCheck::Version),"5.6 silently accepted through5.5 ABI");}});
    test("cold binding renews both version selector windows",[]{for(const Address rva:{Address{0x377150},Address{0x377170}}){Fixture f;f.mappedProfiles();f.put(Fixture::runtime+rva,std::uint8_t{0xcc});
        const auto result=hn::bindModules(f.port(),Fixture::game,Fixture::runtime,&Fixture::resolve,&f);require(!result.bindings.ready()&&result.observation.family==hn::BindingFamily::ReadWindow&&f.constructCalls==0,"version selector drift accepted");}});
    test("factory detour never accepts changed native tail or copied prologue",[]{for(bool tail:{false,true}){Fixture f;f.hookedFactory();
        f.put(tail?Fixture::game+hn::factoryWindow.rva+6:Fixture::trampoline,std::uint8_t{0xcc});hn::BindingObservation o{};hn::FactoryProof p{};
        require(!f.route(o,p)&&o.reason==hn::BindingReason::WrongBytes&&f.constructCalls==0,"changed instruction accepted");}});
    test("factory callback installer and dispatch destination are exact",[]{for(unsigned kind=0;kind<3;++kind){Fixture f;f.hookedFactory();
        if(kind==0)f.put(Fixture::runtime+hn::factoryCallback.rva,std::uint8_t{0xcc});
        if(kind==1)f.put(Fixture::runtime+hn::factoryInstaller.rva,std::uint8_t{0xcc});
        if(kind==2)f.put(Fixture::game+hn::factoryWindow.rva+0x1000,Fixture::runtime+hn::factoryCallback.rva+8);
        hn::BindingObservation o{};hn::FactoryProof p{};require(!f.route(o,p)&&o.family==hn::BindingFamily::Factory&&f.constructCalls==0,"foreign callback route accepted");}});
    test("factory jumpback forms require exact nativeentryplus8",[]{for(bool indirect:{false,true}){Fixture f;f.hookedFactory(indirect);
        if(indirect)f.put(Fixture::trampoline+0x58,Fixture::game+hn::factoryWindow.rva+6);
        else f.put(Fixture::trampoline+9,std::int32_t{0});hn::BindingObservation o{};hn::FactoryProof p{};
        require(!f.route(o,p)&&o.index==static_cast<unsigned>(hn::FactoryCheck::Jumpback),"wrong jumpback accepted");}});
    test("factory rejects uninitialized cache wrong target and unsupported jump opcode",[]{for(unsigned kind=0;kind<3;++kind){Fixture f;f.hookedFactory();
        if(kind==0)f.put(Fixture::runtime+hn::factoryFlagRva,std::uint8_t{0});
        if(kind==1)f.put(Fixture::runtime+0xf66860,Fixture::game+hn::factoryWindow.rva+8);
        if(kind==2)f.put(Fixture::trampoline+8,std::uint8_t{0xc3});hn::BindingObservation o{};hn::FactoryProof p{};
        require(!f.route(o,p)&&f.constructCalls==0,"unsupported factory state adopted");}});
    test("factory route read faults cannot grant construction",[]{for(unsigned kind=0;kind<3;++kind){Fixture f;f.hookedFactory(true);
        const Address at=kind==0?Fixture::trampoline+7:(kind==1?Fixture::trampoline+0x58:Fixture::game+hn::factoryWindow.rva+0x1000);f.memory.erase(at);
        hn::BindingObservation o{};hn::FactoryProof p{};const auto before=f.totalReads;
        require(!f.route(o,p)&&o.reason==hn::BindingReason::ReadFailure&&f.totalReads-before<=15&&f.constructCalls==0,"fault bypass or unbounded reads");}});
    test("factory range signed arithmetic and overlapping slots fail closed",[]{Address target=0;
        require(!hn::factoryRelative(0x10000,INT32_MIN,target)&&!hn::factoryRelative(0x7fffffffffffull,1,target),"signed displacement overflow accepted");
        for(unsigned kind=0;kind<4;++kind){Fixture f;f.hookedFactory(true);
            if(kind==0)f.put(Fixture::controller+0x20,Address{0x7ffffffffff8ull});
            if(kind==1)f.put(Fixture::controller+0x20,Fixture::game+hn::factoryWindow.rva+6);
            if(kind==2)f.put(Fixture::game+hn::factoryWindow.rva+2,std::int32_t{-4});
            if(kind==3)f.put(Fixture::trampoline+10,std::int32_t{-4});hn::BindingObservation o{};hn::FactoryProof p{};
            require(!f.route(o,p)&&(o.index==static_cast<unsigned>(hn::FactoryCheck::Range)||o.index==static_cast<unsigned>(hn::FactoryCheck::Overlap)),"overlap/range accepted");}});
    test("factory trampoline must occupy executable committed code",[]{Fixture f;f.hookedFactory();f.executableCode=false;hn::BindingObservation o{};hn::FactoryProof p{};
        require(!f.route(o,p)&&o.index==static_cast<unsigned>(hn::FactoryCheck::Executable)&&f.constructCalls==0,"non-executable trampoline accepted");});
    test("last Parameters getter cannot redirect even to another valid original trampoline",[]{Fixture f;f.hookedFactory();f.alternateExecutable=true;
        auto bytes=f.get<std::array<unsigned char,hn::factoryTrampolineSize>>(Fixture::trampoline);f.put(Fixture::trampoline+0x1000,bytes);
        f.put(Fixture::trampoline+0x1009,static_cast<std::int32_t>(static_cast<std::int64_t>(Fixture::game+hn::factoryWindow.rva+8)-static_cast<std::int64_t>(Fixture::trampoline+0x100d)));
        f.onParameters=[&](){f.put(Fixture::controller+0x20,Fixture::trampoline+0x1000);};hn::Provider p(f.bindings(),f.port());
        require(p.create(f.context()).status==Status::FactoryUnavailable&&f.constructCalls==0&&f.rootSets==0,"late original redirection preceded unsafe construct");
        hn::BindingObservation o{};hn::FactoryProof candidate{};require(f.route(o,candidate)&&candidate.original==Fixture::trampoline+0x1000,"redirected original must remain independently valid for this regression");});
    test("last Parameters getter callback and original-call code are renewed before constructor",[]{for(const Address rva:{Address{hn::factoryCallback.rva},Address{hn::factoryOriginalCall.rva},Address{hn::factorySingletonGetter.rva}}){Fixture f;f.hookedFactory();
        f.onParameters=[&](){f.put(Fixture::runtime+rva,std::uint8_t{0xcc});};hn::Provider p(f.bindings(),f.port());
        require(p.create(f.context()).status==Status::FactoryUnavailable&&f.constructCalls==0&&f.rootSets==0,"late callback/original-getter profile drift used");}});
    test("controller original route rejects null singleton selector field detour original and unknown cache",[]{for(unsigned kind=0;kind<6;++kind){Fixture f;f.hookedFactory();
        if(kind==0)f.put(Fixture::runtime+hn::factorySingletonRva,Address{0});
        if(kind==1)f.put(Fixture::controller+0x108,std::uint32_t{2});
        if(kind==2)f.put(Fixture::controller+0x28,Fixture::runtime+hn::factoryFunctionRva+8);
        if(kind==3)f.put(Fixture::controller+0x18,Address{0});
        if(kind==4)f.put(Fixture::controller+0x20,Address{0});
        if(kind==5)f.put(Fixture::runtime+hn::factoryCacheRva,Fixture::trampoline+0x2000);
        hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::FactoryUnavailable&&f.constructCalls==0&&f.rootSets==0,"invalid controller route constructed");}});
    test("last Parameters getter cannot swap even another valid current singleton",[]{Fixture f;f.hookedFactory();
        f.put(Fixture::alternateController+0x18,hn::FactoryControllerFields{Fixture::detour,Fixture::trampoline,Fixture::runtime+hn::factoryFunctionRva});f.put(Fixture::alternateController+0x108,std::uint32_t{1});
        f.onParameters=[&](){f.put(Fixture::runtime+hn::factorySingletonRva,Fixture::alternateController);};hn::Provider p(f.bindings(),f.port());
        require(p.create(f.context()).status==Status::FactoryUnavailable&&f.constructCalls==0&&f.rootSets==0,"late valid controller swap adopted");});
    test("type name mutation with same type pointer revokes schema",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);f.put(Fixture::arrayType+0x20,std::uint64_t{999});auto n=f.cellGets;p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(f.cellGets==n&&f.cellSets==0,"changed type identity used");});
    test("type castflags mutation with same type pointer revokes schema",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);f.put(Fixture::objectType+0x28,std::uint64_t{999});auto n=f.cellGets;p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(f.cellGets==n&&f.cellSets==0,"changed type flags used");});
    test("material interface class identity mutation revokes schema",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);f.put(Fixture::materialClass+0x18,std::uint64_t{999});auto n=f.cellGets;p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(f.cellGets==n&&f.cellSets==0,"changed class identity used");});
    test("second compare getter source recycling cannot precede unsafe write",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);const auto n=f.cellGets;f.onCellGet=[&](std::size_t i){if(i==n+2)f.put(Fixture::chunk+7*24+16,std::int32_t{72});};auto r=p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(!r.writeAttempted&&f.cellSets==0,"late source recycle written");});
    test("second compare getter root loss cannot precede unsafe write",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);const auto n=f.cellGets;f.onCellGet=[&](std::size_t i){if(i==n+2)f.rooted=false;};auto r=p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(!r.writeAttempted&&f.cellSets==0&&f.rootSets==1,"late root loss ignored");});
    test("final metadata getter cell change is caught by opaque byte comparison",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);int count=0;f.onProperty=[&](){if(++count==3)f.put(Fixture::data,Fixture::materialB);};auto r=p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m);require(!r.writeAttempted&&f.cellSets==0&&f.get<Address>(Fixture::data)==Fixture::materialB,"final getter foreign write overwritten");});
    test("resolved-cell descriptor cannot authorize clearing a later foreign value",[]{Fixture f;hn::Provider p(f.bindings(),f.port());auto proof=f.ready(p);auto m=f.material(p);require(p.transact(f.context(),proof,1,hn::Operation::Hold,m.descriptor,&m).status==Status::Ready,"hold");const auto n=f.cellGets;f.onSuper=[&](Address at){if(at==Fixture::midClass&&f.cellGets==n+2)f.put(Fixture::data,Fixture::materialB);};auto r=p.transact(f.context(),proof,1,hn::Operation::Clear,m.descriptor);require(!r.writeAttempted&&f.cellSets==1&&f.get<Address>(Fixture::data)==Fixture::materialB,"foreign clear from stale descriptor");});
    test("observed lost root permanently revokes lease even if later rooted",[]{Fixture f;hn::Provider p(f.bindings(),f.port());f.ready(p);f.rooted=false;require(!p.snapshot(f.context()).proof.verified,"lost root");f.rooted=true;auto n=f.cellGets;require(!p.snapshot(f.context()).proof.verified&&f.cellGets==n&&f.rootSets==1,"borrowed replacement root adopted");});
    test("metadata-phase epoch loss defers without stale callbacks or false identity fault",[]{Fixture f;hn::Provider p(f.bindings(),f.port());f.ready(p);f.onProperty=[&](){f.epoch.store(2);};require(!p.snapshot(f.context()).proof.verified,"epoch loss returned proof");f.onProperty={};require(p.snapshot({&f.epoch,2,17}).proof.verified,"unchanged current process holder falsely poisoned");});
    test("null constructor outcome permanently consumes attempt without fallback",[]{Fixture f;f.constructNull=true;hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status!=Status::Pending,"null constructor prepared");f.constructNull=false;require(p.create(f.context()).status==Status::Busy,"same provider retried null outcome");hn::Provider second(f.bindings(),f.port());require(second.create(f.context()).status==Status::ProcessHolderExists&&f.constructCalls==1&&f.postRootSets==0&&f.rootClears==0,"null outcome released cap");});
    test("borrowed material return cannot become an owned holder",[]{Fixture f;f.constructBorrowed=true;hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::WrongOuter&&f.rootQueries==0&&f.postRootSets==0&&f.serialCalls==0,"borrowed return queried rooted or adopted");hn::Provider second(f.bindings(),f.port());require(second.create(f.context()).status==Status::ProcessHolderExists,"borrowed result released construction cap");});
    test("construction callback root removal never causes a fallback",[]{Fixture f;f.onConstruct=[&](){require(f.rooted,"root absent before callback");f.rooted=false;};hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::RootUncertain&&f.postRootSets==0&&f.rootClears==0,"removed construction root was repaired");});
    test("construction callback reentry revokes outer initialization",[]{Fixture f;hn::Provider p(f.bindings(),f.port());f.onConstruct=[&](){require(f.rooted&&p.snapshot(f.context()).status==Status::Reentry,"nested constructor phase admitted");};require(p.create(f.context()).status==Status::Reentry&&f.rooted&&f.postRootSets==0&&f.rootQueries==0,"reentrant construction proceeded");});
    test("construction callback thread loss keeps root without stale readback",[]{Fixture f;f.onConstruct=[&](){f.thread=18;};hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::WrongContext&&f.rooted&&f.rootQueries==0&&f.postRootSets==0,"wrong-thread constructor readback");f.thread=17;hn::Provider second(f.bindings(),f.port());require(second.create(f.context()).status==Status::ProcessHolderExists,"wrong-thread outcome released cap");});
    test("root readback identity mutation cannot promote fresh result",[]{Fixture f;f.onIsRoot=[&](){f.put(Fixture::holder+0x18,std::uint64_t{999});};hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::RootUncertain&&f.rooted&&f.serialCalls==0&&f.postRootSets==0,"readback-changed identity adopted");});
    test("root readback outer mutation is caught without another getter",[]{Fixture f;f.onIsRoot=[&](){f.put(Fixture::holder+0x20,Fixture::materialA);};hn::Provider p(f.bindings(),f.port());require(p.create(f.context()).status==Status::RootUncertain&&f.rootQueries==1&&f.postRootSets==0,"readback-changed outer adopted");});
    test("root readback epoch loss leaves no verified root lease",[]{Fixture f;f.onIsRoot=[&](){f.epoch.store(2);};hn::Provider p(f.bindings(),f.port());auto r=p.create(f.context());require(!r.proof.verified&&r.status==Status::RootUncertain&&f.rooted&&f.rootQueries==1&&f.postRootSets==0,"readback epoch loss promoted");});
    std::cout<<"PASS all "<<passed<<" native holder contracts (mock target; no runtime/GC proof)\n";return 0;
}catch(const std::exception& e){std::cerr<<"FAIL after "<<passed<<": "<<e.what()<<'\n';return 1;}}
