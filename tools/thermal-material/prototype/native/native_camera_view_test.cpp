// Existing injected UE getter model only. No target DLL, game or SDK executes.
#define main inherited_reflection_fixture_main
#include "native_camera_reflection_test.cpp"
#undef main
#include "native_camera_view_provider.h"
#include "native_camera_diagnostic_glue.h"
#include "../../../../src/native_thermal_host.h"
#include <fstream>
namespace cv=zonefpv::camera_view;
namespace th=zonefpv::thermal_host;
namespace zonefpv::camera_view {
struct ViewFixtureAccess {
    struct Cell {Address address;std::uint64_t bits;std::uint8_t size;};
    static std::vector<Cell> cells(const Provider& p){std::vector<Cell> out;for(std::size_t i=0;i<p.markCount_;++i){const auto& m=p.marks_[i];out.push_back({m.address,m.bits,m.size});}return out;}
};
}
namespace {
struct ViewMemoryRouter {
    cr::Memory active{};
    static bool read(void* user,Address at,void* out,std::size_t size){return cr::rawRead(static_cast<ViewMemoryRouter*>(user)->active,at,out,size);}
    static std::uint64_t thread(void* user){const auto& m=static_cast<ViewMemoryRouter*>(user)->active;return m.thread?m.thread(m.user):0;}
    cr::Memory memory(){return {this,&read,&thread};}
};
struct ViewFixture;ViewFixture* view=nullptr;
template<cv::Extra R>Address extraGetter(Address object);
template<cv::Extra R>Address extraStatic();
Address objectValue(Address property,Address cell);
const void* catalogFieldClass(const void* storage);
bool ownerWordIsObject(const void* variant);
const void* ownerWordToObject(const void* variant);
struct ViewFixture:Fixture {
    std::array<Address,static_cast<std::size_t>(cv::Extra::Count)> extraFunctions{};
    std::map<std::pair<cv::Extra,Address>,Address> extraReferences;
    std::map<cv::Extra,Address> extraStatics;
    std::array<Address,static_cast<std::size_t>(cv::Class::Count)> classes{};
    std::array<Address,static_cast<std::size_t>(cv::Object::Count)> objects{};
    std::array<Address,static_cast<std::size_t>(cv::Field::Count)> fields{};
    std::map<Address,std::vector<Address>> ownerFields;
    std::map<Address,Address> fieldOwners;
    std::function<void(cv::Extra,Address)> onExtra;
    std::function<void(Address,std::size_t)> onSpan;
    // Explicit initialized allocations model readable native padding. Updates
    // stay in the inherited cell overlay; they never shrink these allocations.
    // An address outside both a mapped allocation and an actual cell still fails.
    std::map<Address,std::vector<unsigned char>> readable;
    unsigned extraCalls=0;Address engine=0,script=0,scriptClass=0;
    static constexpr Address arrayType=0x75000000,objectType=0x75001000,objectPtrType=0x75002000,structType=0x75003000;
    static constexpr Address arrayData=0x76000000;
    Address cls(cv::Class c)const{return classes[static_cast<std::size_t>(c)];}
    Address objectAt(cv::Object o)const{return objects[static_cast<std::size_t>(o)];}
    Address fieldAt(cv::Field f)const{return fields[static_cast<std::size_t>(f)];}
    void mapSpan(Address at,std::size_t size){auto& bytes=readable[at];if(bytes.size()<size)bytes.resize(size);
        for(const auto& cell:memory.cells){const auto start=(std::max)(at,cell.first),end=(std::min)(at+bytes.size(),cell.first+cell.second.size());if(start<end)std::memcpy(bytes.data()+static_cast<std::size_t>(start-at),cell.second.data()+static_cast<std::size_t>(start-cell.first),static_cast<std::size_t>(end-start));}}
    cp::Identity object(unsigned index,Address klass){const auto id=Fixture::object(index,klass);mapSpan(id.address,32);mapSpan(chunk+index*24,24);return id;}
    template<class T>void ref(Role role,Address at,T value){Fixture::ref(role,at,value);mapSpan(references.at({role,at}),32);}
    void type(Address at,std::uint64_t name,std::uint64_t flags){Fixture::type(at,name,flags);mapSpan(references.at({Role::TypeName,at}),32);}
    template<class T>void xref(cv::Extra e,Address a,T value){const auto key=std::make_pair(e,a);
        if(!extraReferences.count(key)){extraReferences[key]=nextReference;nextReference+=32;}mapSpan(extraReferences[key],32);memory.put(extraReferences[key],value);}
    static bool readSpans(void* user,Address at,void* out,std::size_t size){auto& f=*static_cast<ViewFixture*>(user);++f.reads;if(f.onRead)f.onRead(f,at);if(f.onSpan)f.onSpan(at,size);
        auto* bytes=static_cast<unsigned char*>(out);
        for(std::size_t i=0;i<size;++i){const auto a=at+i;auto cell=f.memory.cells.upper_bound(a);if(cell!=f.memory.cells.begin()){--cell;if(a-cell->first<cell->second.size()){bytes[i]=cell->second[static_cast<std::size_t>(a-cell->first)];continue;}}
            auto region=f.readable.upper_bound(a);if(region==f.readable.begin())return false;--region;if(a-region->first>=region->second.size())return false;bytes[i]=region->second[static_cast<std::size_t>(a-region->first)];
        }return true;
    }
    cr::Memory memoryApi(){return {this,&readSpans,&Fixture::currentThread};}
    std::uint64_t intern(const wchar_t* text){auto i=literalWords.find(text);if(i!=literalWords.end())return i->second;
        const auto value=9000+literalWords.size();literalWords[text]=value;return value;}
    void property(cv::Field f,Address owner,Address typeAddress){const auto i=static_cast<std::size_t>(f);const auto& s=cv::specs[i];
        const auto at=Address{0x78000000}+i*0x1000;fields[i]=at;fieldOwners[at]=owner;ownerFields[owner].push_back(at);
        const auto variant=at+0x100;references[{Role::FieldOwner,at}]=variant;scalars[{Role::OwnerIsObject,variant}]=1;pointers[{Role::OwnerToObject,variant}]=owner;
        ref(Role::FieldClass,at,typeAddress);ref(Role::FieldName,at,intern(s.name));ref(Role::ArrayDim,at,std::int32_t{1});
        ref(Role::ElementSize,at,s.size);ref(Role::PropertyOffset,at,s.offset);ref(Role::PropertyFlags,at,std::uint64_t{0x100000000000000});
        xref(cv::Extra::PropertyClass,at,cls(s.declared));
    }
    void value(cv::Field f,cv::Object o,Address v){memory.put(objectAt(o)+static_cast<Address>(cv::specs[static_cast<std::size_t>(f)].offset),v);}
    ViewFixture(){view=this;mapSpan(game+0xa0e68d0,24);mapSpan(runtime+zonefpv::camera_owner::constructorPointerRva,25);
        for(const auto& entry:references)mapSpan(entry.second,32);
        for(unsigned i=0;i<128;++i)if(memory.cells.count(obj(i))){mapSpan(obj(i),32);mapSpan(chunk+i*24,24);}
        memory.put(game+0xa0e68e4,std::int32_t{128});
        for(std::size_t i=0;i<classes.size();++i){const auto c=static_cast<cv::Class>(i);const auto index=c==cv::Class::CameraComponent?7u:20u+static_cast<unsigned>(i);
            auto id=object(index,obj(5));id.name=c==cv::Class::CameraComponent?1007:8000+i;memory.put(id.address+0x18,id.name);
            classes[i]=id.address;literalWords[cv::classText(c)]=id.name;ref(Role::Outer,id.address,obj(14));ref(Role::SuperStruct,id.address,Address{0});
            xref(cv::Extra::Size,id.address,std::int32_t{8192});ref(Role::ChildProperties,id.address,Address{0});}
        ref(Role::SuperStruct,cls(cv::Class::GameEngine),cls(cv::Class::Engine));
        ref(Role::SuperStruct,cls(cv::Class::LocalPlayer),cls(cv::Class::Player));
        ref(Role::SuperStruct,cls(cv::Class::CameraActor),cls(cv::Class::Actor));
        ref(Role::SuperStruct,obj(8),cls(cv::Class::CameraComponent));
        object(1,obj(8));object(2,cls(cv::Class::CameraActor));object(3,cls(cv::Class::World));
        context.camera=object(1,obj(8));context.cameraActor=object(2,cls(cv::Class::CameraActor));context.world=object(3,cls(cv::Class::World));
        objects[static_cast<std::size_t>(cv::Object::Camera)]=obj(1);objects[static_cast<std::size_t>(cv::Object::Actor)]=obj(2);objects[static_cast<std::size_t>(cv::Object::World)]=obj(3);
        for(const auto pair:{std::pair{cv::Object::Engine,cv::Class::GameEngine},{cv::Object::Viewport,cv::Class::Viewport},
            {cv::Object::GameInstance,cv::Class::GameInstance},{cv::Object::LocalPlayer,cv::Class::LocalPlayer},
            {cv::Object::PlayerController,cv::Class::PlayerController},{cv::Object::Manager,cv::Class::Manager}}){
            const auto index=40u+static_cast<unsigned>(pair.first);objects[static_cast<std::size_t>(pair.first)]=object(index,cls(pair.second)).address;}
        engine=objectAt(cv::Object::Engine);scriptClass=object(60,obj(5)).address;script=object(61,scriptClass).address;
        memory.put(script+0x18,intern(L"TViewTarget"));ref(Role::Outer,script,obj(14));xref(cv::Extra::Size,script,std::int32_t{0xa20});
        xref(cv::Extra::Alignment,script,std::int16_t{16});
        for(auto t:{arrayType,objectType,objectPtrType,structType})type(t,11000+(t-arrayType)/0x1000,0x10000+(t-arrayType));
        const std::array<std::pair<cv::Extra,Address>,4> cats{{{cv::Extra::ArrayType,0xf676d8},{cv::Extra::ObjectType,0xf67588},
            {cv::Extra::ObjectPtrType,0xf67570},{cv::Extra::StructType,0xf67918}}};
        const std::array<Address,4> types{{arrayType,objectType,objectPtrType,structType}};
        for(std::size_t i=0;i<cats.size();++i){extraStatics[cats[i].first]=runtime+cats[i].second;pointers[{Role::ToFieldClass,runtime+cats[i].second}]=types[i];}
        extraStatics[cv::Extra::ScriptStructClass]=scriptClass;
        for(std::size_t i=0;i<fields.size();++i){const auto f=static_cast<cv::Field>(i);const bool viewStruct=f==cv::Field::ViewTarget||f==cv::Field::PendingViewTarget;
            const bool inner=f==cv::Field::Target||f==cv::Field::TargetPlayerState;
            property(f,inner?script:cls(cv::specs[i].owner),viewStruct?structType:(f==cv::Field::LocalPlayers?arrayType:objectType));
            if(viewStruct)xref(cv::Extra::Struct,fields[i],script);
        }
        const auto array=fieldAt(cv::Field::LocalPlayers),inner=array+0x200,variant=inner+0x100;
        xref(cv::Extra::Inner,array,inner);references[{Role::FieldOwner,inner}]=variant;scalars[{Role::OwnerIsObject,variant}]=0;
        extraReferences[{cv::Extra::OwnerToField,variant}]=array;
        ref(Role::FieldClass,inner,objectPtrType);ref(Role::ArrayDim,inner,std::int32_t{1});ref(Role::ElementSize,inner,std::int32_t{8});
        ref(Role::PropertyOffset,inner,std::int32_t{0});xref(cv::Extra::PropertyClass,inner,cls(cv::Class::LocalPlayer));
        for(const auto& entry:ownerFields){ref(Role::ChildProperties,entry.first,entry.second.front());
            for(std::size_t i=0;i<entry.second.size();++i)ref(Role::FieldNext,entry.second[i],i+1<entry.second.size()?entry.second[i+1]:Address{0});}
        value(cv::Field::EngineViewport,cv::Object::Engine,objectAt(cv::Object::Viewport));
        value(cv::Field::ViewportWorld,cv::Object::Viewport,context.world.address);value(cv::Field::ViewportInstance,cv::Object::Viewport,objectAt(cv::Object::GameInstance));
        value(cv::Field::WorldInstance,cv::Object::World,objectAt(cv::Object::GameInstance));
        memory.put(objectAt(cv::Object::GameInstance)+0x38,cv::Array{arrayData,1,1});mapSpan(objectAt(cv::Object::GameInstance)+0x38,16);memory.put(arrayData,objectAt(cv::Object::LocalPlayer));
        value(cv::Field::LocalViewport,cv::Object::LocalPlayer,objectAt(cv::Object::Viewport));
        value(cv::Field::PlayerController,cv::Object::LocalPlayer,objectAt(cv::Object::PlayerController));
        value(cv::Field::ControllerPlayer,cv::Object::PlayerController,objectAt(cv::Object::LocalPlayer));
        value(cv::Field::ControllerManager,cv::Object::PlayerController,objectAt(cv::Object::Manager));value(cv::Field::ManagerOwner,cv::Object::Manager,objectAt(cv::Object::PlayerController));
        mapSpan(objectAt(cv::Object::PlayerController)+0x350,32);
        value(cv::Field::CameraComponent,cv::Object::Actor,context.camera.address);
        memory.put(objectAt(cv::Object::Manager)+0x340,context.cameraActor.address);memory.put(objectAt(cv::Object::Manager)+0xd60,Address{0});
        memory.put(objectAt(cv::Object::Manager)+0x340+0xa10,Address{0});memory.put(objectAt(cv::Object::Manager)+0xd60+0xa10,Address{0});
        mapSpan(objectAt(cv::Object::Manager)+0xd50,24);
        memory.put(Address{0x40000000}+0x7e8,game+0x11e846);
        for(auto o:{cv::Object::PlayerController,cv::Object::Manager,cv::Object::Actor,cv::Object::Camera})pointers[{Role::World,objectAt(o)}]=context.world.address;
#define XREF(role) extraFunctions[static_cast<std::size_t>(cv::Extra::role)]=reinterpret_cast<Address>(&extraGetter<cv::Extra::role>)
        XREF(Struct);XREF(Size);XREF(Alignment);XREF(PropertyClass);XREF(Inner);XREF(OwnerToField);
#undef XREF
#define XSTATIC(role) extraFunctions[static_cast<std::size_t>(cv::Extra::role)]=reinterpret_cast<Address>(&extraStatic<cv::Extra::role>)
        XSTATIC(ScriptStructClass);XSTATIC(ArrayType);XSTATIC(ObjectType);XSTATIC(ObjectPtrType);XSTATIC(StructType);
#undef XSTATIC
        extraFunctions[static_cast<std::size_t>(cv::Extra::ObjectValue)]=reinterpret_cast<Address>(&objectValue);profileBytes();
        functions[static_cast<std::size_t>(Role::ToFieldClass)]=reinterpret_cast<Address>(&catalogFieldClass);
        functions[static_cast<std::size_t>(Role::OwnerIsObject)]=reinterpret_cast<Address>(&ownerWordIsObject);
        functions[static_cast<std::size_t>(Role::OwnerToObject)]=reinterpret_cast<Address>(&ownerWordToObject);
        for(const auto& entry:references)if(entry.first.first==Role::FieldOwner){const auto rawVariant=entry.second;const bool object=scalars.at({Role::OwnerIsObject,rawVariant})!=0;const auto owner=object?pointers.at({Role::OwnerToObject,rawVariant}):extraReferences.at({cv::Extra::OwnerToField,rawVariant});memory.put(rawVariant,owner|(object?Address{1}:Address{0}));mapSpan(rawVariant,8);}
        for(const auto& entry:references)mapSpan(entry.second,32);
    }
    cv::Bindings extras()const{return cv::Bindings::fixture(extraFunctions);}
    cv::Observation run(){cv::Provider provider(bindings(),extras(),memoryApi());return provider.observe(context,engine);}
    void dummyEngineFields(std::size_t count,bool duplicate=false){const auto original=fieldAt(cv::Field::EngineViewport);
        for(std::size_t i=0;i<count;++i){const auto at=Address{0x79000000}+i*0x100;
            ref(Role::FieldName,at,duplicate&&i==0?intern(L"GameViewport"):std::uint64_t{100000+i});
            ref(Role::FieldNext,at,i+1<count?at+0x100:original);}
        if(count)ref(Role::ChildProperties,cls(cv::Class::Engine),Address{0x79000000});}
    void profileBytes(){for(const auto& p:cv::profiles)memory.putBytes(runtime+p.rva,p.bytes.data(),p.bytes.size());
        for(const auto& p:cv::ownerRawProfiles){std::vector<unsigned char> bytes;const std::string hex=p.hex;for(std::size_t i=0;i<hex.size();i+=2)bytes.push_back(static_cast<unsigned char>(std::stoul(hex.substr(i,2),nullptr,16)));memory.putBytes(runtime+p.rva,bytes.data(),bytes.size());mapSpan(runtime+p.rva,bytes.size());}
        memory.put(runtime+cv::ownerVersionRva,std::array<std::int32_t,2>{{5,5}});memory.put(runtime+cv::ownerOffsetRva,std::array<std::int32_t,2>{{0x100,-2}});
        for(const auto& p:cv::gameProfiles){std::vector<unsigned char> bytes;const std::string hex=p.hex;
            for(std::size_t i=0;i<hex.size();i+=2)bytes.push_back(static_cast<unsigned char>(std::stoul(hex.substr(i,2),nullptr,16)));
            memory.putBytes(game+p.rva,bytes.data(),bytes.size());}}
    Address blueprintMeta(){const auto at=object(90,obj(5)).address;memory.put(at+0x18,intern(L"BlueprintGeneratedClass"));
        ref(Role::Outer,at,obj(14));ref(Role::SuperStruct,at,obj(5));return at;}
    Address blueprintObject(cv::Object which,cv::Class nativeClass,unsigned index=91,Address meta=0){
        if(!meta)meta=blueprintMeta();const auto at=object(index,meta).address;memory.put(at+0x18,intern(L"BP_ObservedClass_C"));
        ref(Role::SuperStruct,at,cls(nativeClass));memory.put(objectAt(which)+0x10,at);return at;}
    static Address resolveExtra(void*,Address module,const char* name){CHECK(module==runtime);
        for(const auto& p:cv::profiles)if(std::string(name)==p.name)return runtime+p.rva;return 0;}
};
template<cv::Extra R>Address extraGetter(Address object){auto& f=*view;++f.extraCalls;if(f.onExtra)f.onExtra(R,object);if constexpr(R==cv::Extra::OwnerToField){const auto bits=f.memory.get<std::uint64_t>(object);return (bits&1)?Address{0}:bits;}else return f.extraReferences.at({R,object});}
template<cv::Extra R>Address extraStatic(){auto& f=*view;++f.extraCalls;if(f.onExtra)f.onExtra(R,0);return f.extraStatics.at(R);}
Address objectValue(Address property,Address cell){auto& f=*view;++f.extraCalls;if(f.onExtra)f.onExtra(cv::Extra::ObjectValue,property);return f.memory.get<Address>(cell);}
const void* catalogFieldClass(const void* storage){auto& f=*view;const auto at=reinterpret_cast<Address>(storage);f.hit(Role::ToFieldClass,at);
    const auto value=f.pointers.at({Role::ToFieldClass,at});
    // Exact target ToFieldClass throws for null storage values. Nonzero -2 is
    // returned unchanged by that getter and must never be treated as a class.
    if(!value)throw std::runtime_error("null FFieldClassVariant");return reinterpret_cast<const void*>(value);}
bool ownerWordIsObject(const void* variant){auto& f=*view;const auto at=reinterpret_cast<Address>(variant);f.hit(Role::OwnerIsObject,at);return (f.memory.get<std::uint64_t>(at)&1)!=0;}
const void* ownerWordToObject(const void* variant){auto& f=*view;const auto at=reinterpret_cast<Address>(variant);f.hit(Role::OwnerToObject,at);const auto bits=f.memory.get<std::uint64_t>(at);return reinterpret_cast<const void*>((bits&1)?bits&~Address{1}:Address{0});}
}
int main(){unsigned passed=0;
    const auto test=[&](const char* label,auto body){try{body();++passed;std::cout<<"PASS "<<label<<'\n';}catch(const std::exception&e){std::cerr<<"FAIL "<<label<<": "<<e.what()<<'\n';throw;}};
    try{
        test("cached view cannot start without a complete native observation",[]{
            ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());
            CHECK(provider.renewCached(f.context).status==cv::Status::Unavailable);
        });
        test("raw context cannot mint a closure before successful full renewal",[]{ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());CHECK(provider.renewPreparedRaw(f.context).status==cv::Status::Unavailable);CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);CHECK(provider.renewPreparedRaw(f.context).status==cv::Status::Unavailable);});
        test("private full renewal prepares a complete zero-getter raw closure across native epochs",[]{ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);CHECK(provider.renewCached(f.context).status==cv::Status::Observed);std::atomic<std::uint64_t> writerEpoch{9};auto context=f.context;context.epoch=&writerEpoch;context.expectedEpoch=9;
            f.onGetter=[](auto&,Role,Address){CHECK(false);};f.onExtra=[](auto,Address){CHECK(false);};const auto raw=provider.renewPreparedRaw(context);CHECK(raw.status==cv::Status::Observed&&raw.getters==0&&raw.reads<=320);CHECK(provider.renewPreparedRaw(context).status==cv::Status::Observed);std::cout<<"METRIC complete prepared raw reads="<<raw.reads<<" getters="<<raw.getters<<" (injected; not game timing)\n";provider.invalidatePreparedRaw();CHECK(provider.renewPreparedRaw(context).status==cv::Status::Unavailable);
        });
        for(unsigned kind=0;kind<3;++kind)test("prepared raw epoch thread and exact selected context remain mandatory",[=]{ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);CHECK(provider.renewCached(f.context).status==cv::Status::Observed);auto context=f.context;if(kind==0)f.epoch.fetch_add(1);if(kind==1)++context.expectedThread;if(kind==2)context.camera=context.cameraActor;const auto result=provider.renewPreparedRaw(context);CHECK(result.status==cv::Status::WrongContext&&result.getters==0);CHECK(provider.renewPreparedRaw(f.context).status==cv::Status::Unavailable);});
        for(unsigned kind=0;kind<20;++kind)test("prepared raw closure rejects changed owner source version metadata identity and selection",[=]{ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);CHECK(provider.renewCached(f.context).status==cv::Status::Observed);const auto variant=f.references.at({Role::FieldOwner,f.fieldAt(cv::Field::EngineViewport)});const auto slot=Fixture::chunk+static_cast<Address>(f.context.camera.index)*24;
            if(kind==0)f.memory.put(variant,f.cls(cv::Class::Engine));if(kind==1)f.memory.put(variant,f.cls(cv::Class::World)|Address{1});if(kind==2)f.memory.put(Fixture::runtime+cv::ownerVersionRva,std::array<std::int32_t,2>{{4,5}});if(kind==3)f.memory.put(Fixture::runtime+cv::ownerVersionRva,std::array<std::int32_t,2>{{5,4}});if(kind==4)f.memory.put(Fixture::runtime+cv::ownerOffsetRva,std::array<std::int32_t,2>{{0x108,-2}});if(kind==5)f.memory.put(Fixture::runtime+cv::ownerOffsetRva,std::array<std::int32_t,2>{{0x100,-1}});
            if(kind==6)f.memory.cells.at(Fixture::runtime+0x384000)[44]^=1;if(kind==7)f.memory.cells.at(Fixture::runtime+0x24b5f0)[25]^=1;if(kind==8)f.value(cv::Field::ViewportWorld,cv::Object::Viewport,f.engine);if(kind==9)f.memory.put(slot+16,std::int32_t{999});if(kind==10)f.memory.put(f.context.camera.address+8,std::uint32_t{0x40000000});if(kind==11)f.memory.put(f.context.camera.address,Address{0x40000100});if(kind==12)f.ref(Role::PropertyOffset,f.fieldAt(cv::Field::EngineViewport),std::int32_t{0x80});
            if(kind==13)f.memory.put(Fixture::runtime+zonefpv::camera_owner::constructorPointerRva,Address{Fixture::game+0x350018});if(kind==14)f.memory.put(Fixture::runtime+zonefpv::camera_owner::constructorReadyRva,std::uint8_t{0});if(kind==15)f.memory.cells.at(Fixture::game+cv::gameProfiles[0].rva)[0]^=1;if(kind==16)f.memory.put(Address{0x40000000}+0x7e8,Fixture::game+0x123456);if(kind==17)f.memory.put(f.objectAt(cv::Object::GameInstance)+0x38,cv::Array{ViewFixture::arrayData,1,2});if(kind==18)f.memory.put(Fixture::game+0xa0e68d0,Address{0});if(kind==19)f.memory.put(slot,Fixture::obj(2));
            const auto raw=provider.renewPreparedRaw(f.context);CHECK(raw.status!=cv::Status::Observed&&raw.getters==0);CHECK(provider.renewPreparedRaw(f.context).status==cv::Status::Unavailable);
        });
        for(unsigned kind=0;kind<4;++kind)test("final raw sweep closes owner word version offset and source after earlier reads",[=]{ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);CHECK(provider.renewCached(f.context).status==cv::Status::Observed);bool changed=false;f.onSpan=[&](Address at,std::size_t){if(changed||at!=f.context.camera.address)return;changed=true;if(kind==0)f.memory.put(f.fieldAt(cv::Field::EngineViewport)+0x100,f.cls(cv::Class::World)|Address{1});if(kind==1)f.memory.put(Fixture::runtime+cv::ownerVersionRva,std::array<std::int32_t,2>{{5,4}});if(kind==2)f.memory.put(Fixture::runtime+cv::ownerOffsetRva,std::array<std::int32_t,2>{{0x108,-2}});if(kind==3)f.memory.cells.at(Fixture::runtime+0x384000)[44]^=1;};CHECK(provider.renewPreparedRaw(f.context).status!=cv::Status::Observed&&changed);});
        test("last supported owner getter cannot arm an earlier stale owner word",[]{ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);bool changed=false;f.onGetter=[&](auto&,Role role,Address at){if(role==Role::OwnerToObject&&at==f.fieldAt(cv::Field::TargetPlayerState)+0x100){changed=true;f.memory.put(f.fieldAt(cv::Field::EngineViewport)+0x100,f.cls(cv::Class::World)|Address{1});}};CHECK(provider.renewCached(f.context).status!=cv::Status::Observed&&changed);CHECK(provider.renewPreparedRaw(f.context).status==cv::Status::Unavailable);});
        for(bool full:{false,true})test("provider reentry revokes a raw closure and its outer proof",[=]{ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);CHECK(provider.renewCached(f.context).status==cv::Status::Observed);bool nested=false;if(full)f.onGetter=[&](auto&,Role,Address){if(!nested){nested=true;CHECK(provider.renewPreparedRaw(f.context).status==cv::Status::WrongContext);}};else f.onSpan=[&](Address,std::size_t){if(!nested){nested=true;CHECK(provider.renewPreparedRaw(f.context).status==cv::Status::WrongContext);}};CHECK((full?provider.renewCached(f.context):provider.renewPreparedRaw(f.context)).status!=cv::Status::Observed&&nested);f.onSpan={};f.onGetter={};CHECK(provider.renewPreparedRaw(f.context).status==cv::Status::Unavailable);});
        test("real Host phase meters complete prepared raw closure with no native getter",[]{ViewFixture f;f.thread=17;f.context.expectedThread=17;ViewMemoryRouter router{f.memoryApi()};cv::Provider provider(f.bindings(),f.extras(),router.memory());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);CHECK(provider.renewCached(f.context).status==cv::Status::Observed);
            const th::Platform platform{nullptr,[](void*,th::ResidentLease& lease){lease={0x10000,Fixture::runtime,Fixture::game,0x40000,{}};return th::Acquisition::Acquired;},[](void*,th::ResidentLease&)noexcept{},[](void*)->std::uint64_t{return 17;},[](void*,std::uint64_t& now){now=100;return true;}};
            const th::FrameSource frames{nullptr,[](void*,Address,cr::Memory,th::NativeFrame& frame){frame={1,17};return true;}};th::Host host(platform,frames);CHECK(host.ensureResident()==th::Status::Ok);auto owner=host.attachOwner(reinterpret_cast<void*>(0x50000));CHECK(owner);auto call=host.beginCall(owner,reinterpret_cast<void*>(0x50000),f.memoryApi());CHECK(call);{auto phase=call.reserve(1);CHECK(phase);router.active=phase.memory();const auto epoch=phase.context();auto context=f.context;context.epoch=epoch.epoch;context.expectedEpoch=epoch.expectedEpoch;context.expectedThread=epoch.expectedThread;const auto raw=provider.renewPreparedRaw(context);CHECK(raw.status==cv::Status::Observed&&raw.getters==0&&call.counts().reads==raw.reads);f.value(cv::Field::ViewportWorld,cv::Object::Viewport,f.engine);CHECK(provider.renewPreparedRaw(context).status!=cv::Status::Observed);}CHECK(call.finish()==th::Status::Ok);
        });
        test("cached view renews selected values without class scans or object getters",[]{
            ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());
            CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);
            f.onExtra=[](cv::Extra role,Address){CHECK(role!=cv::Extra::ObjectValue);};
            auto r=provider.renewCached(f.context);
            CHECK(r.status==cv::Status::Observed&&r.getters==48&&r.reads<=400);
            std::cout<<"METRIC cached selected view reads="<<r.reads<<" getters="<<r.getters<<" (not game timing)\n";
        });
        for(unsigned kind=0;kind<3;++kind)test("coalesced sweep compares first and last masked cells but ignores padding",[=]{
            ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);
            std::vector<std::pair<Address,std::size_t>> spans;f.onSpan=[&](Address at,std::size_t size){spans.emplace_back(at,size);};CHECK(provider.renewCached(f.context).status==cv::Status::Observed);f.onSpan={};
            auto cells=cv::ViewFixtureAccess::cells(provider);std::sort(cells.begin(),cells.end(),[](const auto&a,const auto&b){return a.address<b.address;});
            Address first=0,last=0,padding=0;for(const auto& span:spans){if(span.first<0x72000000||span.first>=f.nextReference||span.second<=8||span.second>256)continue;
                std::vector<cv::ViewFixtureAccess::Cell> covered;for(const auto& cell:cells)if(cell.address>=span.first&&cell.address+cell.size<=span.first+span.second)covered.push_back(cell);
                if(covered.size()<2)continue;for(std::size_t i=1;i<covered.size();++i)if(covered[i-1].address+covered[i-1].size<covered[i].address){first=covered.front().address;last=covered.back().address;padding=covered[i-1].address+covered[i-1].size;break;}if(padding)break;
            }CHECK(first&&last&&padding&&first!=last);
            if(kind<2)f.memory.cells.at(kind?last:first)[0]^=1;else f.memory.put(padding,std::uint8_t{0xa5});
            const auto result=provider.renewCached(f.context);CHECK(kind==2?result.status==cv::Status::Observed:(result.status!=cv::Status::Observed&&result.getters==0));
        });
        for(unsigned kind=0;kind<14;++kind)test("batched header table globals and local-player array retain every identity guard",[=]{
            ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);const auto object=f.context.camera;const auto slot=Fixture::chunk+static_cast<Address>(object.index)*24;const auto players=f.objectAt(cv::Object::GameInstance)+0x38;
            if(kind==0)f.memory.put(object.address,Address{0x40000100});if(kind==1)f.memory.put(object.address+8,std::uint32_t{0x40000000});if(kind==2)f.memory.put(object.address+0xc,std::int32_t{-1});if(kind==3)f.memory.put(object.address+0x10,Fixture::obj(5));if(kind==4)f.memory.put(object.address+0x18,std::uint64_t{999});
            if(kind==5)f.memory.put(slot,Fixture::obj(2));if(kind==6)f.memory.put(slot+8,std::uint32_t{0x10200000});if(kind==7)f.memory.put(slot+16,std::int32_t{object.serial+1});if(kind==8)f.memory.put(Fixture::game+0xa0e68e4,std::int32_t{0});if(kind==9)f.memory.put(Fixture::game+0xa0e68d0,Address{0});if(kind==10)f.memory.put(Fixture::chunks,Address{0});
            if(kind==11)f.memory.put(players,cv::Array{ViewFixture::arrayData+8,1,1});if(kind==12)f.memory.put(players,cv::Array{ViewFixture::arrayData,2,2});if(kind==13)f.memory.put(players,cv::Array{ViewFixture::arrayData,1,2});CHECK(provider.renewCached(f.context).status!=cv::Status::Observed);
        });
        test("batched spans ignore reserved global and item bytes but never unmapped memory",[]{ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);const auto slot=Fixture::chunk+static_cast<Address>(f.context.camera.index)*24;f.memory.put(Fixture::game+0xa0e68d8,std::uint64_t{0xdeadbeef});f.memory.put(slot+12,std::uint32_t{0xaabbccdd});f.memory.put(slot+20,std::uint32_t{0x12345678});CHECK(provider.renewCached(f.context).status==cv::Status::Observed);std::uint64_t value=0;CHECK(!ViewFixture::readSpans(&f,0x7ffff000,&value,sizeof(value)));});
        test("second coalesced sweep catches a previously read masked cell changed by last owner getter",[]{ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);bool changed=false;f.onGetter=[&](auto&,Role role,Address){if(role==Role::OwnerToObject){changed=true;f.ref(Role::PropertyFlags,f.fieldAt(cv::Field::EngineViewport),std::uint64_t{1});}};CHECK(provider.renewCached(f.context).status!=cv::Status::Observed&&changed);});
        test("dense512 cold discovery retains full proof then hot selected renewal fits one2048 read unit",[]{
            ViewFixture f;f.dummyEngineFields(511);cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());
            const auto cold=provider.observe(f.context,f.engine);CHECK(cold.status==cv::Status::Observed&&cold.reads>2048&&cold.getters<6000);
            f.onGetter=[](auto&,Role role,Address){CHECK(role!=Role::FieldName&&role!=Role::FieldNext&&role!=Role::ChildProperties);};
            f.onSpan=[&](Address at,std::size_t size){if(at>=0x72000000&&at<f.nextReference&&size>8)CHECK(size<=256&&(at>>12)==((at+size-1)>>12));};
            const auto hot=provider.renewCached(f.context);CHECK(hot.status==cv::Status::Observed&&hot.reads<=400&&hot.getters==48);
            std::cout<<"METRIC dense512 cold_reads="<<cold.reads<<" hot_reads="<<hot.reads<<" hot_getters="<<hot.getters<<" (injected; not game timing)\n";
        });
        test("actual Host one-unit data port admits dense cached proof and still rejects changed selected schema",[]{for(bool changed:{false,true}){
            ViewFixture f;f.thread=17;f.context.expectedThread=17;f.dummyEngineFields(511);ViewMemoryRouter router{f.memoryApi()};
            cv::Provider provider(f.bindings(),f.extras(),router.memory());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);
            if(changed)f.ref(Role::PropertyOffset,f.fieldAt(cv::Field::EngineViewport),std::int32_t{0x80});
            const th::Platform platform{nullptr,
                [](void*,th::ResidentLease& lease){lease={0x10000,Fixture::runtime,Fixture::game,0x40000,{}};return th::Acquisition::Acquired;},
                [](void*,th::ResidentLease&)noexcept{},[](void*)->std::uint64_t{return 17;},
                [](void*,std::uint64_t& now){now=100;return true;}};
            const th::FrameSource frames{nullptr,[](void*,Address,cr::Memory,th::NativeFrame& frame){frame={1,17};return true;}};
            th::Host host(platform,frames);CHECK(host.ensureResident()==th::Status::Ok);
            auto owner=host.attachOwner(reinterpret_cast<void*>(0x50000));CHECK(owner);
            auto call=host.beginCall(owner,reinterpret_cast<void*>(0x50000),f.memoryApi());CHECK(call);
            cv::Observation hot{};
            {auto phase=call.reserve(1);CHECK(phase);router.active=phase.memory();const auto epoch=phase.context();
                auto context=f.context;context.epoch=epoch.epoch;context.expectedEpoch=epoch.expectedEpoch;context.expectedThread=epoch.expectedThread;
                hot=provider.renewCached(context);
                CHECK(changed?hot.status!=cv::Status::Observed:hot.status==cv::Status::Observed);
                const auto counts=call.counts();CHECK(counts.units==1&&counts.readsReserved==2048&&counts.reads==hot.reads&&counts.reads<2048&&call.status()==th::Status::Ok);
            }
            CHECK(call.finish()==th::Status::Ok);
        }});
        test("hot selected proof does not claim unrelated field-name uniqueness or Next membership after cold",[]{for(bool next:{false,true}){
            ViewFixture f;f.dummyEngineFields(2);cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);
            if(next)f.ref(Role::FieldNext,Address{0x79000000},Address{0});
            else f.ref(Role::FieldName,Address{0x79000000},f.intern(L"GameViewport"));
            CHECK(provider.renewCached(f.context).status==cv::Status::Observed);
            cv::Provider fresh(f.bindings(),f.extras(),f.memoryApi());CHECK(fresh.observe(f.context,f.engine).status!=cv::Status::Observed);
        }});
        test("selected name promotion type offset and class-chain marks survive discovery pruning",[]{for(unsigned kind=0;kind<4;++kind){
            ViewFixture f;f.dummyEngineFields(2);cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);
            const auto selected=f.fieldAt(cv::Field::EngineViewport);
            if(kind==0)f.ref(Role::FieldName,selected,std::uint64_t{999999});
            if(kind==1)f.ref(Role::FieldClass,selected,ViewFixture::objectPtrType);
            if(kind==2)f.ref(Role::PropertyOffset,selected,std::int32_t{0x80});
            if(kind==3)f.ref(Role::SuperStruct,f.cls(cv::Class::GameEngine),Address{0});
            const auto hot=provider.renewCached(f.context);CHECK(hot.status!=cv::Status::Observed&&hot.getters==0);
        }});
        test("selected property owner kind and exact owner fail closed after pruning",[]{for(bool kind:{false,true}){
            ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);
            const auto variant=f.references.at({Role::FieldOwner,f.fieldAt(cv::Field::EngineViewport)});
            if(kind)f.memory.put(variant,f.cls(cv::Class::Engine));
            else f.memory.put(variant,f.cls(cv::Class::World)|Address{1});
            CHECK(provider.renewCached(f.context).status==cv::Status::WrongOwner);
        }});
        test("unselected name and Next drift before final cold closing proof cannot be pruned away",[]{for(bool next:{false,true}){
            ViewFixture f;f.dummyEngineFields(2);bool changed=false;
            f.onExtra=[&](cv::Extra role,Address at){if(changed||role!=cv::Extra::ObjectValue||at!=f.fieldAt(cv::Field::TargetPlayerState))return;changed=true;
                if(next)f.ref(Role::FieldNext,Address{0x79000000},Address{0});
                else f.ref(Role::FieldName,Address{0x79000000},f.intern(L"GameViewport"));};
            cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Changed&&changed);
            CHECK(provider.renewCached(f.context).status==cv::Status::Unavailable);
        }});
        test("cached view catches changed world camera binding and reciprocal owner",[]{
            for(unsigned kind=0;kind<3;++kind){ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());
                CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);
                if(kind==0)f.value(cv::Field::ViewportWorld,cv::Object::Viewport,f.engine);
                if(kind==1)f.value(cv::Field::CameraComponent,cv::Object::Actor,f.engine);
                if(kind==2)f.value(cv::Field::ManagerOwner,cv::Object::Manager,f.engine);
                auto r=provider.renewCached(f.context);CHECK(r.status!=cv::Status::Observed&&r.getters==0);
            }
        });
        test("cached metadata offsets and Blueprint superclass drift revoke before getters",[]{
            for(unsigned kind=0;kind<2;++kind){ViewFixture f;auto generated=f.blueprintObject(cv::Object::GameInstance,cv::Class::GameInstance);
                cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);
                if(kind==0)f.ref(Role::PropertyOffset,f.fieldAt(cv::Field::ViewportWorld),std::int32_t{0x80});
                else f.ref(Role::SuperStruct,generated,Address{0});
                auto r=provider.renewCached(f.context);CHECK(r.status!=cv::Status::Observed&&r.getters==0);
            }
        });
        test("cached view checks serial reuse and mutation during last owner callback",[]{
            for(unsigned kind=0;kind<2;++kind){ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());
                CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);
                if(kind==0){const auto id=f.context.camera;f.memory.put(Fixture::chunk+static_cast<Address>(id.index)*24+16,std::int32_t{id.serial+1});}
                else f.onGetter=[&](auto&,Role role,Address){if(role==Role::OwnerToObject)f.value(cv::Field::ViewportWorld,cv::Object::Viewport,f.engine);};
                CHECK(provider.renewCached(f.context).status!=cv::Status::Observed);
            }
        });
        test("failed new cold observation cannot reuse a previous cached view",[]{
            ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);
            f.value(cv::Field::ViewportWorld,cv::Object::Viewport,f.engine);
            CHECK(provider.observe(f.context,f.engine).status!=cv::Status::Observed);
            CHECK(provider.renewCached(f.context).status==cv::Status::Unavailable);
        });
        test("cached context epoch and native thread remain mandatory",[]{
            for(unsigned kind=0;kind<2;++kind){ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());
                CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);
                if(kind==0)f.epoch.fetch_add(1);else ++f.thread;
                CHECK(provider.renewCached(f.context).status!=cv::Status::Observed);
            }
        });
        test("complete native engine viewport and reciprocal player camera chain",[]{ViewFixture f;const auto r=f.run();
            CHECK(r.status==cv::Status::Observed);CHECK(r.snapshot.selectedTarget==f.context.cameraActor.address);
            CHECK(r.snapshot.objects[static_cast<std::size_t>(cv::Object::Engine)].address==f.engine);
            CHECK(r.snapshot.viewImplementation==Fixture::game+0x11e846);CHECK(r.reads<40000&&r.getters<6000);
            std::cout<<"METRIC minimal injected typed chain reads="<<r.reads<<" getters="<<r.getters<<" (not native timing)\n";});
        test("Blueprint-generated GameInstance reproduces legitimate metaclass boundary",[]{ViewFixture f;
            f.blueprintObject(cv::Object::GameInstance,cv::Class::GameInstance);const auto r=f.run();
            std::cout<<"METRIC blueprint GameInstance status="<<cv::statusName(r.status)<<" field="<<static_cast<unsigned>(r.field)
                <<" property2="<<r.snapshot.properties[2].address<<" object3="<<r.snapshot.objects[3].address<<'\n';
            CHECK(r.status==cv::Status::Observed&&r.snapshot.selectedTarget==f.context.cameraActor.address);});
        test("exact Blueprint metaclass supports GameInstance and PC with preserved native bases",[]{ViewFixture f;
            const auto meta=f.blueprintMeta();f.blueprintObject(cv::Object::GameInstance,cv::Class::GameInstance,91,meta);
            f.blueprintObject(cv::Object::PlayerController,cv::Class::PlayerController,92,meta);const auto r=f.run();
            CHECK(r.status==cv::Status::Observed&&r.snapshot.blueprintMetaclass.address==meta&&r.snapshot.selectedTarget==f.context.cameraActor.address);});
        test("unknown metaclass cannot use Blueprint name or native UClass identity fallback",[]{for(unsigned kind=0;kind<5;++kind){ViewFixture f;
            const auto bp=f.blueprintObject(cv::Object::GameInstance,cv::Class::GameInstance);const auto meta=f.memory.get<Address>(bp+0x10);
            if(kind==0)f.memory.put(meta+0x18,std::uint64_t{999999});if(kind==1)f.ref(Role::Outer,meta,Fixture::obj(13));
            if(kind==2)f.memory.put(meta+0x10,f.cls(cv::Class::Actor));if(kind==3)f.ref(Role::SuperStruct,meta,f.cls(cv::Class::Actor));
            if(kind==4)f.ref(Role::SuperStruct,meta,meta);const auto r=f.run();
            CHECK(r.status!=cv::Status::Observed&&r.field==cv::Field::ViewportInstance&&r.classObject.address==bp&&r.classObject.klass==meta);
            CHECK(r.snapshot.properties[3].address==0);}});
        test("one additional generated metaclass level remains explicitly unsupported",[]{ViewFixture f;const auto base=f.blueprintMeta();
            const auto derived=f.object(93,Fixture::obj(5)).address;f.memory.put(derived+0x18,f.intern(L"AnimBlueprintGeneratedClass"));
            f.ref(Role::Outer,derived,Fixture::obj(14));f.ref(Role::SuperStruct,derived,base);
            f.blueprintObject(cv::Object::GameInstance,cv::Class::GameInstance,91,derived);CHECK(f.run().status==cv::Status::WrongClass);});
        test("generated class ancestry still requires native base and finite noncyclic chain",[]{for(unsigned kind=0;kind<2;++kind){ViewFixture f;
            const auto bp=f.blueprintObject(cv::Object::GameInstance,cv::Class::GameInstance);f.ref(Role::SuperStruct,bp,kind?bp:Address{0});
            CHECK(f.run().status==cv::Status::WrongClass);}});
        test("sixteen class nodes accept and seventeenth remains unavailable",[]{for(unsigned generated:{15u,16u}){ViewFixture f;const auto meta=f.blueprintMeta();
            auto last=f.blueprintObject(cv::Object::GameInstance,cv::Class::GameInstance,91,meta);
            for(unsigned i=1;i<generated;++i){const auto next=f.object(91+i,meta).address;f.memory.put(next+0x18,f.intern(L"BP_Intermediate_C"));
                f.ref(Role::SuperStruct,last,next);last=next;}
            f.ref(Role::SuperStruct,last,f.cls(cv::Class::GameInstance));const auto r=f.run();
            CHECK(r.status==(generated==15?cv::Status::Observed:cv::Status::WrongClass));}});
        test("late Blueprint metaclass identity package superclass and instance drift reject",[]{for(unsigned kind=0;kind<4;++kind){ViewFixture f;
            const auto bp=f.blueprintObject(cv::Object::GameInstance,cv::Class::GameInstance);const auto meta=f.memory.get<Address>(bp+0x10);bool changed=false;
            f.onExtra=[&](auto role,Address at){if(changed||role!=cv::Extra::ObjectValue||at!=f.fieldAt(cv::Field::TargetPlayerState))return;changed=true;
                if(kind==0)f.memory.put(meta+0x18,std::uint64_t{999999});if(kind==1)f.ref(Role::Outer,meta,Fixture::obj(13));
                if(kind==2)f.ref(Role::SuperStruct,meta,f.cls(cv::Class::Actor));if(kind==3)f.memory.put(bp+0x10,f.cls(cv::Class::Actor));};
            CHECK(f.run().status!=cv::Status::Observed&&changed);}});
        test("final metaclass getter cannot mutate its preceding identity or package proof",[]{for(unsigned kind=0;kind<4;++kind){ViewFixture f;
            const auto bp=f.blueprintObject(cv::Object::GameInstance,cv::Class::GameInstance);const auto meta=f.memory.get<Address>(bp+0x10);bool armed=false,changed=false;
            f.onExtra=[&](auto role,Address at){if(role==cv::Extra::ObjectValue&&at==f.fieldAt(cv::Field::TargetPlayerState))armed=true;};
            f.onGetter=[&](auto&,Role role,Address at){if(!armed||changed||role!=Role::SuperStruct||at!=meta)return;changed=true;
                if(kind==0)f.memory.put(meta+0x18,std::uint64_t{999999});if(kind==1)f.memory.put(meta,std::uint64_t{0x40000008});
                if(kind==2)f.ref(Role::Outer,meta,Fixture::obj(13));if(kind==3)f.memory.put(Fixture::obj(14)+0x18,std::uint64_t{999999});};
            CHECK(f.run().status!=cv::Status::Observed&&changed);}});
        test("Blueprint optional proof resets on reuse and participates in snapshot equality",[]{ViewFixture f;
            f.blueprintObject(cv::Object::GameInstance,cv::Class::GameInstance);cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());
            const auto first=provider.observe(f.context,f.engine);CHECK(first.status==cv::Status::Observed&&first.snapshot.blueprintMetaclass.address);
            auto changed=first.snapshot;changed.blueprintMetaclass.name+=1;CHECK(!cv::same(first.snapshot,changed));
            f.memory.put(f.objectAt(cv::Object::GameInstance)+0x10,f.cls(cv::Class::GameInstance));
            const auto second=provider.observe(f.context,f.engine);CHECK(second.status==cv::Status::Observed&&!second.snapshot.blueprintMetaclass.address);});
        test("existing report encodes already-read class trace without native reads and retains cap",[]{for(unsigned bad=0;bad<2;++bad){ViewFixture f;f.strictFlags();
            const auto bp=f.blueprintObject(cv::Object::GameInstance,cv::Class::GameInstance);const auto meta=f.memory.get<Address>(bp+0x10);
            if(bad)f.memory.put(meta+0x18,std::uint64_t{999999});
            zonefpv::camera_diagnostic::Clock clock{nullptr,[](void*)->std::uint64_t{return 500;}};const zonefpv::camera_diagnostic::Session nonce{123,456};
            zonefpv::camera_diagnostic::CandidateHost host(f.bindings(),f.memoryApi(),clock,nonce,zonefpv::camera_diagnostic::MetadataMode::StrictLiteralSignature,f.extras());
            const auto r=host.inspect({nonce,1,f.context.camera.address,f.context.cameraActor.address,f.context.world.address},f.engine);
            const auto calls=f.calls,reads=f.reads,extra=f.extraCalls;const auto json=zonefpv::camera_diagnostic::encodeReport(r);
            CHECK(f.calls==calls&&f.reads==reads&&f.extraCalls==extra&&r.metadataComplete&&r.memoryReads<=140000);
            CHECK(json.find("\"class_trace_validated\":false")!=json.npos&&json.find("\"last_class_object\":{")!=json.npos&&json.find("\"last_metaclass_proof\":{")!=json.npos);
            if(bad){CHECK(!r.viewChainConsistent&&r.viewBefore.field==cv::Field::ViewportInstance&&r.viewBefore.classObject.address==bp&&r.viewBefore.metaclass.address==meta);}
            else CHECK(r.viewChainConsistent&&r.viewBefore.snapshot.blueprintMetaclass.address==meta);
            zonefpv::camera_diagnostic::glue::Envelope env;env.operation=zonefpv::camera_diagnostic::glue::Operation::Query;env.status="query_complete";env.report=json;
            const auto envelope=zonefpv::camera_diagnostic::glue::encode(env);CHECK(envelope.size()<=65536);
            std::ofstream(bad?"metaclass-failure-envelope.json":"metaclass-success-envelope.json")<<envelope;
            std::cout<<"METRIC metaclass query bad="<<bad<<" reads="<<r.memoryReads<<" getters="<<r.getterCalls<<" envelope_bytes="<<envelope.size()<<'\n';}});
        test("unused ObjectPtr catalog sentinel never blocks an exact ObjectProperty chain",[]{ViewFixture f;
            const auto inner=f.fieldAt(cv::Field::LocalPlayers)+0x200;f.ref(Role::FieldClass,inner,ViewFixture::objectType);
            f.pointers[{Role::ToFieldClass,Fixture::runtime+0xf67570}]=~Address{1};unsigned optionalCalls=0;
            f.onExtra=[&](auto role,Address){if(role==cv::Extra::ObjectPtrType)++optionalCalls;};
            f.onGetter=[&](auto&,Role role,Address at){CHECK(role!=Role::ToFieldClass||at!=Fixture::runtime+0xf67570);};
            const auto r=f.run();CHECK(r.status==cv::Status::Observed&&optionalCalls==0&&!r.snapshot.catalogs[2].address);
            CHECK(r.snapshot.selectedTarget==f.context.cameraActor.address);});
        test("used ObjectPtr alternative resolves exact canonical catalog and renews it",[]{ViewFixture f;unsigned optionalCalls=0;
            f.onExtra=[&](auto role,Address){if(role==cv::Extra::ObjectPtrType)++optionalCalls;};
            const auto r=f.run();CHECK(r.status==cv::Status::Observed&&optionalCalls==2);
            CHECK(r.snapshot.catalogs[2].address==ViewFixture::objectPtrType);});
        test("needed alternative rejects null small and uninitialized catalog values",[]{for(auto bad:{Address{0},Address{1},~Address{1}}){ViewFixture f;
            f.pointers[{Role::ToFieldClass,Fixture::runtime+0xf67570}]=bad;const auto r=f.run();
            CHECK(r.status==(bad?cv::Status::BadSchema:cv::Status::GetterFault));CHECK(r.field==cv::Field::LocalPlayers);
            CHECK(r.snapshot.selectedTarget==0&&!r.snapshot.catalogs[2].address);}});
        test("required catalog failure is never made optional",[]{for(auto offset:{Address{0xf676d8},Address{0xf67588},Address{0xf67918}}){ViewFixture f;
            f.pointers[{Role::ToFieldClass,Fixture::runtime+offset}]=~Address{1};const auto r=f.run();
            CHECK(r.status==cv::Status::BadSchema&&r.snapshot.properties[0].address==0);}});
        test("unknown actual property class cannot borrow ObjectProperty authority",[]{ViewFixture f;const auto p=f.fieldAt(cv::Field::EngineViewport);
            f.ref(Role::FieldClass,p,Fixture::interfaceType);f.pointers[{Role::ToFieldClass,Fixture::runtime+0xf67570}]=~Address{1};
            bool valueRead=false;f.onExtra=[&](auto role,Address at){if(role==cv::Extra::ObjectValue&&at==p)valueRead=true;};
            CHECK(f.run().status==cv::Status::BadSchema&&!valueRead);});
        test("closing renewal rejects used catalog storage pointer and type drift",[]{for(unsigned kind=0;kind<3;++kind){ViewFixture f;bool changed=false;
            f.onExtra=[&](auto role,Address at){if(changed||role!=cv::Extra::ObjectValue||at!=f.fieldAt(cv::Field::TargetPlayerState))return;changed=true;
                if(kind==0)f.extraStatics[cv::Extra::ObjectPtrType]+=8;
                if(kind==1)f.pointers[{Role::ToFieldClass,Fixture::runtime+0xf67570}]=~Address{1};
                if(kind==2)f.scalars[{Role::TypeCastFlags,ViewFixture::objectPtrType}]=123;};
            CHECK(f.run().status!=cv::Status::Observed&&changed);}});
        test("reused provider clears optional catalog proof between observations",[]{ViewFixture f;cv::Provider provider(f.bindings(),f.extras(),f.memoryApi());
            CHECK(provider.observe(f.context,f.engine).status==cv::Status::Observed);const auto inner=f.fieldAt(cv::Field::LocalPlayers)+0x200;
            f.ref(Role::FieldClass,inner,ViewFixture::objectType);f.pointers[{Role::ToFieldClass,Fixture::runtime+0xf67570}]=~Address{1};unsigned optionalCalls=0;
            f.onExtra=[&](auto role,Address){if(role==cv::Extra::ObjectPtrType)++optionalCalls;};
            const auto plain=provider.observe(f.context,f.engine);CHECK(plain.status==cv::Status::Observed&&!plain.snapshot.catalogs[2].address&&optionalCalls==0);
            f.ref(Role::FieldClass,inner,ViewFixture::objectPtrType);CHECK(provider.observe(f.context,f.engine).status==cv::Status::BadSchema&&optionalCalls==1);});
        test("pending target takes precedence and foreign pending target rejects",[]{ViewFixture f;f.memory.put(f.objectAt(cv::Object::Manager)+0xd60,f.context.cameraActor.address);
            CHECK(f.run().status==cv::Status::Observed);f.memory.put(f.objectAt(cv::Object::Manager)+0xd60,f.objectAt(cv::Object::PlayerController));CHECK(f.run().status==cv::Status::WrongViewTarget);});
        test("missing native engine cannot borrow request world authority",[]{ViewFixture f;f.engine=0;CHECK(f.run().status!=cv::Status::Observed&&f.extraCalls==0);});
        test("native engine class must include actual qualified GameEngine and Engine",[]{ViewFixture f;f.ref(Role::SuperStruct,f.cls(cv::Class::GameEngine),Address{0});CHECK(f.run().status!=cv::Status::Observed);});
        test("same named foreign package cannot qualify native viewport",[]{ViewFixture f;f.ref(Role::Outer,f.cls(cv::Class::Viewport),Fixture::obj(13));CHECK(f.run().status!=cv::Status::Observed);});
        test("stale zero serial and native bit30 object flags reject",[]{for(unsigned kind=0;kind<2;++kind){ViewFixture f;const auto o=f.objectAt(cv::Object::LocalPlayer);
            const auto index=f.memory.get<std::int32_t>(o+0xc);if(!kind)f.memory.put(Fixture::chunk+static_cast<Address>(index)*24+16,std::int32_t{0});else f.memory.put(o+8,std::uint32_t{0x40000000});CHECK(f.run().status!=cv::Status::Observed);}});
        test("all reciprocal edges reject a foreign address",[]{for(auto field:{cv::Field::ViewportWorld,cv::Field::WorldInstance,cv::Field::LocalViewport,cv::Field::ControllerPlayer,cv::Field::ManagerOwner,cv::Field::CameraComponent}){
            ViewFixture f;const auto owner=field==cv::Field::ViewportWorld?cv::Object::Viewport:field==cv::Field::WorldInstance?cv::Object::World:field==cv::Field::LocalViewport?cv::Object::LocalPlayer:
                field==cv::Field::ControllerPlayer?cv::Object::PlayerController:field==cv::Field::ManagerOwner?cv::Object::Manager:cv::Object::Actor;
            f.value(field,owner,f.engine);CHECK(f.run().status!=cv::Status::Observed);}});
        test("every selected property requires fresh owner type offset size and dimension",[]{for(unsigned kind=0;kind<5;++kind){ViewFixture f;const auto p=f.fieldAt(cv::Field::EngineViewport);
            if(kind==0)f.memory.put(p+0x100,f.cls(cv::Class::Viewport)|Address{1});
            if(kind==1)f.ref(Role::FieldClass,p,ViewFixture::structType);if(kind==2)f.ref(Role::PropertyOffset,p,std::int32_t{0xbd8});
            if(kind==3)f.ref(Role::ElementSize,p,std::int32_t{16});if(kind==4)f.ref(Role::ArrayDim,p,std::int32_t{2});CHECK(f.run().status!=cv::Status::Observed);}});
        test("declared object class metadata cannot be replaced by live value class",[]{ViewFixture f;f.xref(cv::Extra::PropertyClass,f.fieldAt(cv::Field::EngineViewport),f.cls(cv::Class::World));CHECK(f.run().status!=cv::Status::Observed);});
        test("LocalPlayers header cap and zero player fail without scanning other cells",[]{for(auto a:{cv::Array{ViewFixture::arrayData,0,1},cv::Array{ViewFixture::arrayData,5,5},cv::Array{ViewFixture::arrayData,1,5},cv::Array{1,1,1}}){
            ViewFixture f;f.memory.put(f.objectAt(cv::Object::GameInstance)+0x38,a);CHECK(f.run().status==cv::Status::BadArray);}});
        test("array inner field owner stride class and exact offset are typed",[]{for(unsigned kind=0;kind<4;++kind){ViewFixture f;const auto array=f.fieldAt(cv::Field::LocalPlayers),inner=array+0x200;
            if(kind==0)f.memory.put(inner+0x100,array+8);
            if(kind==1)f.ref(Role::ElementSize,inner,std::int32_t{16});if(kind==2)f.xref(cv::Extra::PropertyClass,inner,f.cls(cv::Class::Player));
            if(kind==3)f.ref(Role::PropertyOffset,inner,std::int32_t{8});CHECK(f.run().status!=cv::Status::Observed);}});
        test("struct exact type size alignment and named UScriptStruct required",[]{for(unsigned kind=0;kind<4;++kind){ViewFixture f;
            if(kind==0)f.xref(cv::Extra::Size,f.script,std::int32_t{0xa18});if(kind==1)f.xref(cv::Extra::Alignment,f.script,std::int16_t{8});
            if(kind==2)f.memory.put(f.script+0x18,std::uint64_t{1});if(kind==3)f.memory.put(f.script+0x10,Fixture::obj(5));CHECK(f.run().status!=cv::Status::Observed);}});
        test("unknown actual PC virtual override is unavailable without calling it",[]{ViewFixture f;f.memory.put(Address{0x40000000}+0x7e8,Fixture::game+0x123456);CHECK(f.run().status==cv::Status::UnsupportedViewImplementation);});
        test("native selection code drift after cold binding rejects at closing profile renewal",[]{ViewFixture f;bool changed=false;
            f.onExtra=[&](auto role,Address at){if(changed||role!=cv::Extra::ObjectValue||at!=f.fieldAt(cv::Field::TargetPlayerState))return;
                changed=true;f.memory.cells.at(Fixture::game+cv::gameProfiles[0].rva)[0]^=1;};CHECK(f.run().status==cv::Status::Changed&&changed);});
        test("nonnull PlayerState branch is explicitly unsupported",[]{ViewFixture f;f.memory.put(f.objectAt(cv::Object::Manager)+0x340+0xa10,f.engine);CHECK(f.run().status==cv::Status::UnsupportedViewImplementation);});
        test("same schema and values compare independently and detect drift",[]{ViewFixture f;const auto a=f.run();CHECK(a.status==cv::Status::Observed);const auto b=f.run();CHECK(cv::same(a.snapshot,b.snapshot));
            f.value(cv::Field::ViewportWorld,cv::Object::Viewport,f.engine);CHECK(f.run().status!=cv::Status::Observed);auto changed=b.snapshot;changed.localPlayers.data+=8;CHECK(!cv::same(a.snapshot,changed));});
        test("cancellation inside extra getter prevents further calls",[]{ViewFixture f;unsigned observed=0;f.onExtra=[&](auto,Address){++observed;f.epoch.fetch_add(1);};
            CHECK(f.run().status==cv::Status::WrongContext&&observed==1);});
        test("constructor readiness loss inside native getter is explicitly non-Observed",[]{ViewFixture f;unsigned observed=0;
            f.onExtra=[&](auto,Address){++observed;f.memory.put(Fixture::runtime+0xf66808,std::uint8_t{0});};
            const auto r=f.run();CHECK(r.status==cv::Status::Changed&&observed==1&&r.snapshot.selectedTarget==0);});
        test("late owner package and required ancestry drift fail closing proof",[]{for(unsigned kind=0;kind<2;++kind){ViewFixture f;bool changed=false;
            f.onExtra=[&](auto role,Address at){if(changed||role!=cv::Extra::ObjectValue||at!=f.fieldAt(cv::Field::TargetPlayerState))return;changed=true;
                if(!kind)f.ref(Role::Outer,f.cls(cv::Class::Engine),Fixture::obj(13));
                else f.ref(Role::SuperStruct,f.cls(cv::Class::GameEngine),Address{0});};CHECK(f.run().status!=cv::Status::Observed&&changed);}});
        test("throwing native getter cannot complete observation",[]{ViewFixture f;f.onExtra=[](auto,Address){throw std::runtime_error("getter");};CHECK(f.run().status==cv::Status::GetterFault);});
        test("encoded property class representation is rejected without decoding",[]{ViewFixture f;f.xref(cv::Extra::PropertyClass,f.fieldAt(cv::Field::EngineViewport),f.cls(cv::Class::Viewport)|1);CHECK(f.run().status!=cv::Status::Observed);});
        test("fresh field name must equal independent literal after discovery",[]{ViewFixture f;bool changed=false;
            f.onGetter=[&](auto&,Role role,Address at){if(!changed&&role==Role::FieldOwner&&at==f.fieldAt(cv::Field::EngineViewport)){
                changed=true;f.ref(Role::FieldName,at,std::uint64_t{999999});}};CHECK(f.run().status==cv::Status::BadSchema&&changed);});
        test("late property flags class identity and type catalog drift fail renewal",[]{for(unsigned kind=0;kind<3;++kind){ViewFixture f;bool changed=false;
            f.onExtra=[&](auto role,Address at){if(changed||role!=cv::Extra::ObjectValue||at!=f.fieldAt(cv::Field::TargetPlayerState))return;changed=true;
                if(kind==0)f.ref(Role::PropertyFlags,f.fieldAt(cv::Field::EngineViewport),std::uint64_t{1});
                if(kind==1)f.memory.put(f.cls(cv::Class::Engine)+0x18,std::uint64_t{999999});
                if(kind==2)f.scalars[{Role::TypeCastFlags,ViewFixture::arrayType}]=123;};CHECK(f.run().status==cv::Status::Changed&&changed);}});
        test("exact512 class field cap accepts complete tail and refuses incomplete chain",[]{ViewFixture f;f.dummyEngineFields(511);
            const auto r=f.run();CHECK(r.status==cv::Status::Observed&&r.getters<6000&&r.reads<40000);
            std::cout<<"METRIC injected512-field owner reads="<<r.reads<<" getters="<<r.getters<<" (bounded callbacks, not FPS)\n";
            ViewFixture tooLong;tooLong.dummyEngineFields(512);CHECK(tooLong.run().status==cv::Status::Budget);});
        test("duplicate fixed property word rejects even when one candidate has valid layout",[]{ViewFixture f;f.dummyEngineFields(1,true);CHECK(f.run().status==cv::Status::BadSchema);});
        test("missing independent fixed name cannot be inferred from live field",[]{ViewFixture f;f.literalWords.erase(L"GameViewport");CHECK(f.run().status==cv::Status::MissingLiteral);});
        test("binding validates exact real exports and complete native selection bodies",[]{ViewFixture f;f.profileBytes();
            CHECK(cv::Bindings::bind(f.bindings(),f.memoryApi(),&ViewFixture::resolveExtra,nullptr).ready());
            for(const auto& p:cv::gameProfiles){f.profileBytes();f.memory.cells.at(Fixture::game+p.rva)[0]^=1;
                CHECK(!cv::Bindings::bind(f.bindings(),f.memoryApi(),&ViewFixture::resolveExtra,nullptr).ready());}
            for(const auto& p:cv::profiles){f.profileBytes();f.memory.cells.at(Fixture::runtime+p.rva)[0]^=1;
                CHECK(!cv::Bindings::bind(f.bindings(),f.memoryApi(),&ViewFixture::resolveExtra,nullptr).ready());}
            f.profileBytes();const auto wrong=[](void*,Address,const char*)->Address{return 0x180000001;};CHECK(!cv::Bindings::bind(f.bindings(),f.memoryApi(),wrong,nullptr).ready());});
        test("existing CandidateHost renews three snapshots with aggregate metrics and no authority",[]{ViewFixture f;f.strictFlags();
            zonefpv::camera_diagnostic::Clock clock{nullptr,[](void*)->std::uint64_t{return 500;}};
            const zonefpv::camera_diagnostic::Session nonce{123,456};
            zonefpv::camera_diagnostic::CandidateHost host(f.bindings(),f.memoryApi(),clock,nonce,zonefpv::camera_diagnostic::MetadataMode::StrictLiteralSignature,f.extras());
            const auto r=host.inspect({nonce,1,f.context.camera.address,f.context.cameraActor.address,f.context.world.address},f.engine);
            CHECK(r.metadataComplete&&r.viewChainConsistent&&!r.currentViewObserved&&r.viewGetterCalls>0&&r.getterCalls>r.viewGetterCalls&&r.viewMemoryReads>0&&r.memoryReads>r.viewMemoryReads);
            const auto json=zonefpv::camera_diagnostic::encodeReport(r);CHECK(json.find("\"current_camera_authority\":\"unavailable\"")!=json.npos);
            CHECK(json.find("\"mutation_allowed\":false")!=json.npos&&json.size()<65536);
            zonefpv::camera_diagnostic::glue::Envelope env;env.operation=zonefpv::camera_diagnostic::glue::Operation::Query;env.status="query_complete";env.report=json;
            const auto encoded=zonefpv::camera_diagnostic::glue::encode(env);CHECK(encoded.size()<=zonefpv::camera_diagnostic::glue::Server::maximumStatusBytes);
            std::ofstream("current-view-envelope-fixture.json")<<encoded;
            std::cout<<"METRIC existing strict+view query reads="<<r.memoryReads<<" getters="<<r.getterCalls<<" report_bytes="<<json.size()<<" (injected)\n";});
        test("unknown override retains already-read slot trace while strict metadata remains independent",[]{ViewFixture f;f.strictFlags();
            f.memory.put(Address{0x40000000}+0x7e8,Fixture::game+0x123456);
            zonefpv::camera_diagnostic::Clock clock{nullptr,[](void*)->std::uint64_t{return 500;}};const zonefpv::camera_diagnostic::Session nonce{123,456};
            zonefpv::camera_diagnostic::CandidateHost host(f.bindings(),f.memoryApi(),clock,nonce,zonefpv::camera_diagnostic::MetadataMode::StrictLiteralSignature,f.extras());
            const auto r=host.inspect({nonce,1,f.context.camera.address,f.context.cameraActor.address,f.context.world.address},f.engine);
            CHECK(r.metadataComplete&&!r.currentViewObserved&&r.viewBefore.status==cv::Status::UnsupportedViewImplementation);
            CHECK(r.viewBefore.snapshot.viewImplementation==Fixture::game+0x123456&&r.viewConfirm.getters==0&&r.viewAfter.getters==0);});
        test("post metadata reciprocal drift cannot survive earlier successful snapshots",[]{ViewFixture f;f.strictFlags();
            zonefpv::camera_diagnostic::Clock clock{nullptr,[](void*)->std::uint64_t{return 500;}};const zonefpv::camera_diagnostic::Session nonce{123,456};
            zonefpv::camera_diagnostic::CandidateHost host(f.bindings(),f.memoryApi(),clock,nonce,zonefpv::camera_diagnostic::MetadataMode::StrictLiteralSignature,f.extras());
            f.onGetter=[&](auto&,Role r,Address){if(r==Role::NativeEntry)f.value(cv::Field::LocalViewport,cv::Object::LocalPlayer,f.engine);};
            const auto r=host.inspect({nonce,1,f.context.camera.address,f.context.cameraActor.address,f.context.world.address},f.engine);
            CHECK(r.metadataComplete&&!r.currentViewObserved&&r.viewBefore.status==cv::Status::Observed&&r.viewConfirm.status==cv::Status::Observed&&r.viewAfter.status!=cv::Status::Observed);});
        test("outer shared cap denies view reads without a second allowance or later native getter",[]{ViewFixture f;f.strictFlags();
            struct Shared{zonefpv::camera_stack::ReadBudget budget;ViewFixture& f;
                static bool read(void* user,Address at,void*out,std::size_t size){return zonefpv::camera_stack::ReadBudget::read(&static_cast<Shared*>(user)->budget,at,out,size);}
                static std::uint64_t thread(void* user){return static_cast<Shared*>(user)->f.thread;}} shared{zonefpv::camera_stack::ReadBudget{f.memoryApi()},f};
            shared.budget.used=zonefpv::camera_stack::ReadBudget::limit-120;
            zonefpv::camera_diagnostic::Clock clock{nullptr,[](void*)->std::uint64_t{return 500;}};const zonefpv::camera_diagnostic::Session nonce{123,456};
            zonefpv::camera_diagnostic::CandidateHost host(f.bindings(),{&shared,&Shared::read,&Shared::thread},clock,nonce,zonefpv::camera_diagnostic::MetadataMode::StrictLiteralSignature,f.extras());
            const auto r=host.inspect({nonce,1,f.context.camera.address,f.context.cameraActor.address,f.context.world.address},f.engine);
            CHECK(!r.metadataComplete&&!r.currentViewObserved&&shared.budget.exhausted&&shared.budget.used==zonefpv::camera_stack::ReadBudget::limit);});
    }catch(...){return 1;}
    std::cout<<"PASS "<<passed<<" native current-view contracts with injected getters only; no target code or mutation.\n";return 0;
}
