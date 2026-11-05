#include "native_thermal_anchors.h"
#include <memory>
namespace zonefpv::thermal_anchors {
namespace {
using Address=cr::Address;
struct Row {cp::Identity id{};std::uint32_t flags=0,itemFlags=0;Address slot=0;};
bool same(const Row&a,const Row&b,bool serial=true){auto x=a.id,y=b.id;if(!serial)x.serial=y.serial=0;return x==y&&a.flags==b.flags&&a.itemFlags==b.itemFlags&&a.slot==b.slot;}
struct Mark {Address at=0;std::uint64_t value=0;std::uint8_t size=0;};
constexpr std::size_t objectCount=static_cast<std::size_t>(cv::Object::Manager)+1;
}
struct Provider::Impl {
    cr::Bindings base;hn::Bindings entries;cr::Memory memory{};cr::Context context{};
    std::atomic_flag busy=ATOMIC_FLAG_INIT;std::atomic<bool> reentered{false};
    Result out{};std::array<cp::Identity,32> attempted{};std::size_t attemptCount=0;
    std::array<Row,objectCount> before{};std::array<Row,36> metadata{};std::size_t metadataCount=0;
    std::array<Mark,128> marks{};std::size_t markCount=0;Address constructor=0;
    explicit Impl(cr::Bindings b,hn::Bindings e):base(b),entries(e){}
    bool fail(Status s){out.status=s;return false;}
    bool passive(){
        if(reentered.load(std::memory_order_acquire))return fail(Status::Reentry);
        if(!context.epoch||!context.expectedEpoch||!context.expectedThread||!memory.thread)return fail(Status::Context);
        std::uint64_t thread=0;try{thread=memory.thread(memory.user);}catch(...){return fail(Status::Context);}
        return context.epoch->load(std::memory_order_acquire)==context.expectedEpoch&&thread==context.expectedThread?true:fail(Status::Context);
    }
    template<class T>bool read(Address at,T& value){if(!passive())return false;if(++out.reads>2048)return fail(Status::Budget);if(!cr::rawRead(memory,at,value))return fail(Status::ReadFault);return passive();}
    template<class R,class...A>bool call(Address at,R& value,A...args){if(!passive())return false;if(++out.calls>128)return fail(Status::Budget);if(!cr::callGetter(at,value,args...))return fail(Status::GetterFault);return passive();}
    template<class R,class...A>bool get(cr::Role role,R& value,A...args){return call(base.getter(role),value,args...);}
    template<class T>bool remember(Address at,const T& value){static_assert(sizeof(T)<=8);if(markCount==marks.size())return fail(Status::Budget);Mark m;m.at=at;m.size=sizeof(T);std::memcpy(&m.value,&value,sizeof(T));marks[markCount++]=m;return true;}
    template<class T>bool reference(cr::Role role,Address object,T& value){Address at=0;return get(role,at,object)&&read(at,value)&&remember(at,value);}
    template<class T>bool reference(hn::Entry role,Address object,T& value){Address at=0;return call(entries.get(role),at,object)&&read(at,value)&&remember(at,value);}
    bool capture(Address at,Row& row,bool dynamic=false){
        row={};row.id.address=at;Address chunks=0,chunk=0,actual=0;std::int32_t count=0;
        if(!cp::pointer(at)||!read(at,row.id.vtable)||!read(at+8,row.flags)||(row.flags&0x40018030u)||!read(at+0xc,row.id.index)||row.id.index<0||!read(at+0x10,row.id.klass)||!read(at+0x18,row.id.name)||!read(base.objectCount(),count)||count<1||count>32000000||row.id.index>=count||!read(base.objectChunks(),chunks)||!cp::pointer(chunks)||!read(chunks+static_cast<Address>(row.id.index/65536)*8,chunk)||!cp::pointer(chunk))return fail(Status::Changed);
        row.slot=chunk+static_cast<Address>(row.id.index%65536)*24;
        if(!read(row.slot,actual)||actual!=at||!read(row.slot+8,row.itemFlags)||(row.itemFlags&0x10200000u)||!read(row.slot+16,row.id.serial)||!cp::identity(row.id,dynamic))return fail(Status::Changed);
        return true;
    }
    bool anchor(const cp::Identity& id){Row row;if(!capture(id.address,row)||row.id!=id)return fail(Status::Changed);for(std::size_t i=0;i<metadataCount;++i)if(metadata[i].id.address==id.address)return same(metadata[i],row)?true:fail(Status::Changed);if(metadataCount==metadata.size())return fail(Status::Budget);metadata[metadataCount++]=row;return true;}
    bool literal(const wchar_t* text,std::uint64_t& value){
        std::uint8_t initialized=0;Address actual=0;if(!read(base.runtime()+camera_owner::constructorReadyRva,initialized)||initialized!=1||!read(base.runtime()+camera_owner::constructorPointerRva,actual)||!cp::codePointer(actual)||(constructor&&constructor!=actual))return fail(Status::Schema);
        constructor=actual;camera_owner::NameStorage word{};void* returned=nullptr;
        if(!call(base.ownerGetter(camera_owner::Role::NameFindConstructor),returned,&word,text,std::int32_t{0},static_cast<void*>(nullptr))||returned!=&word)return fail(Status::GetterFault);
        value=camera_owner::word(word);return camera_owner::plain(value)?true:fail(Status::Schema);
    }
    bool qualified(const cp::Identity& id,const wchar_t* text,const cv::Snapshot& s){
        std::uint64_t name=0;Address outer=0,root=0;
        return id.klass==s.coreTypes[0].address&&literal(text,name)&&id.name==name&&anchor(id)&&reference(cr::Role::Outer,id.address,outer)&&outer==s.package.address&&reference(cr::Role::Outer,outer,root)&&!root?true:fail(Status::Schema);
    }
    bool classChain(const cp::Identity& object,const cp::Identity& wanted,const cv::Snapshot& s){
        Address at=object.klass;std::array<Address,16> seen{};
        for(std::size_t i=0;i<seen.size()&&at;++i){for(std::size_t j=0;j<i;++j)if(seen[j]==at)return fail(Status::Schema);seen[i]=at;Row row;if(!capture(at,row)||!anchor(row.id))return false;
            if(row.id.klass!=s.coreTypes[0].address){
                if(!s.blueprintMetaclass.address||row.id.klass!=s.blueprintMetaclass.address||!qualified(s.blueprintMetaclass,L"BlueprintGeneratedClass",s))return fail(Status::Schema);
                Address super=0;if(!reference(cr::Role::SuperStruct,s.blueprintMetaclass.address,super)||super!=s.coreTypes[0].address)return fail(Status::Schema);
            }
            if(row.id==wanted)return true;if(!reference(cr::Role::SuperStruct,at,at))return false;
        }return fail(Status::Schema);
    }
    bool managerProperty(const cv::Observation& observation){
        const auto& s=observation.snapshot;const auto& p=s.properties[static_cast<std::size_t>(cv::Field::ControllerManager)];
        const auto& pc=s.classes[static_cast<std::size_t>(cv::Class::PlayerController)];const auto& manager=s.classes[static_cast<std::size_t>(cv::Class::Manager)];
        if(p.owner!=pc.address||p.declared!=manager.address||p.offset!=0x368||p.size!=8||p.dim!=1||p.ownerSize<0x370||p.ownerSize>65536||p.inner||!cp::pointer(p.address)||!qualified(pc,L"PlayerController",s)||!qualified(manager,L"PlayerCameraManager",s))return fail(Status::Schema);
        Address variant=0,owner=0,klass=0,declared=0;bool isObject=false;std::uint64_t name=0,expected=0,flags=0;std::int32_t offset=0,size=0,dim=0;
        if(!get(cr::Role::FieldOwner,variant,p.address)||!get(cr::Role::OwnerIsObject,isObject,variant)||!isObject||!get(cr::Role::OwnerToObject,owner,variant)||owner!=pc.address)return fail(Status::Schema);
        std::uint64_t ownerWord=0;if(!read(variant,ownerWord)||!remember(variant,ownerWord)||!reference(cr::Role::FieldName,p.address,name)||!literal(L"PlayerCameraManager",expected)||name!=expected||name!=p.name||!reference(cr::Role::ArrayDim,p.address,dim)||dim!=1||!reference(cr::Role::ElementSize,p.address,size)||size!=8||!reference(cr::Role::PropertyOffset,p.address,offset)||offset!=0x368||!reference(cr::Role::PropertyFlags,p.address,flags)||flags!=p.flags||!reference(hn::Entry::PropertyClass,p.address,declared)||declared!=manager.address||!reference(cr::Role::FieldClass,p.address,klass))return fail(Status::Schema);
        Address storage=0,objectType=0;hn::Entry entry=hn::Entry::ObjectType;
        if(!call(entries.get(entry),storage)||storage!=base.runtime()+0xf67588||!get(cr::Role::ToFieldClass,objectType,storage))return fail(Status::Schema);
        if(klass!=objectType){entry=hn::Entry::ObjectPtrType;if(!call(entries.get(entry),storage)||storage!=base.runtime()+0xf67570||!get(cr::Role::ToFieldClass,objectType,storage)||klass!=objectType)return fail(Status::Schema);}
        return klass==p.type.address?true:fail(Status::Schema);
    }
    bool rawStrong(const cv::Snapshot& s,bool after=false,std::int32_t serial=0){
        if(!passive())return false;
        for(std::size_t i=0;i<before.size();++i){Row row;if(!capture(before[i].id.address,row,i!=static_cast<std::size_t>(cv::Object::Manager)))return false;
            const bool manager=i==static_cast<std::size_t>(cv::Object::Manager);if(!same(before[i],row,!manager||!after)||(manager&&row.id.serial!=(after?serial:0)))return fail(Status::Changed);}
        for(std::size_t i=0;i<metadataCount;++i){Row row;if(!capture(metadata[i].id.address,row)||!same(metadata[i],row))return fail(Status::Changed);}
        for(std::size_t i=0;i<markCount;++i){std::uint64_t value=0;if(!passive()||++out.reads>2048)return fail(Status::Budget);if(!cr::rawRead(memory,marks[i].at,&value,marks[i].size)||value!=marks[i].value)return fail(Status::Changed);}
        const auto object=[&](cv::Object object){return s.objects[static_cast<std::size_t>(object)].address;};Address value=0;
        const auto cell=[&](Address at,Address expected){return read(at,value)&&value==expected;};
        if(!cell(object(cv::Object::Engine)+0xbd0,object(cv::Object::Viewport))||!cell(object(cv::Object::Viewport)+0x78,object(cv::Object::World))||!cell(object(cv::Object::Viewport)+0x80,object(cv::Object::GameInstance))||!cell(object(cv::Object::World)+0x1d8,object(cv::Object::GameInstance))||!cell(object(cv::Object::LocalPlayer)+0x78,object(cv::Object::Viewport))||!cell(object(cv::Object::LocalPlayer)+0x30,object(cv::Object::PlayerController))||!cell(object(cv::Object::PlayerController)+0x350,object(cv::Object::LocalPlayer))||!cell(object(cv::Object::PlayerController)+0x368,object(cv::Object::Manager)))return fail(Status::Changed);
        cv::Array players;if(!read(object(cv::Object::GameInstance)+0x38,players)||players.data!=s.localPlayers.data||players.num!=s.localPlayers.num||players.max!=s.localPlayers.max||!cp::pointer(players.data)||players.num<1||players.num>4||players.max<players.num||players.max>4||!cell(players.data,object(cv::Object::LocalPlayer)))return fail(Status::Changed);
        for(const auto& expected:{context.camera,context.cameraActor,context.world}){Row row;if(!capture(expected.address,row,true)||row.id!=expected)return fail(Status::Changed);}
        return passive();
    }
};
Provider::Provider(cr::Bindings base,hn::Bindings entries):impl_(std::make_unique<Impl>(base,entries)){}
Provider::~Provider()=default;
Result Provider::acquireManager(cr::Memory memory,cr::Context actual,const cv::Observation& failed) noexcept {
    auto& p=*impl_;if(p.busy.test_and_set(std::memory_order_acquire)){p.reentered.store(true);Result out;out.status=Status::Reentry;return out;}
    struct Guard{std::atomic_flag& flag;~Guard(){flag.clear(std::memory_order_release);}}guard{p.busy};
    p.memory=memory;p.context=actual;p.out={};p.out.status=Status::Rejected;p.markCount=p.metadataCount=0;p.constructor=0;p.reentered.store(false);
    try{
        if(!p.base.ready()||!p.base.ownerReady()||!p.entries.ready()||p.base.game()!=p.entries.reflection().game()||p.base.runtime()!=p.entries.reflection().runtime()){p.out.status=Status::Unavailable;return p.out;}
        if(failed.status!=cv::Status::BadIdentity||failed.field!=cv::Field::ControllerManager)return p.out;
        const auto& s=failed.snapshot;const auto& manager=s.objects[static_cast<std::size_t>(cv::Object::Manager)];
        if(!cp::identity(manager)||manager.serial!=0||s.objects[static_cast<std::size_t>(cv::Object::World)]!=actual.world||s.objects[static_cast<std::size_t>(cv::Object::Actor)]!=actual.cameraActor||s.objects[static_cast<std::size_t>(cv::Object::Camera)]!=actual.camera)return p.out;
        for(std::size_t i=0;i<p.attemptCount;++i)if(p.attempted[i].address==manager.address&&p.attempted[i].index==manager.index){p.out.status=Status::AlreadyAttempted;return p.out;}
        if(p.attemptCount==p.attempted.size()){p.out.status=Status::Capacity;return p.out;}
        bool gt=false;if(!p.passive()||!p.call(p.entries.get(hn::Entry::GameThread),gt)||!gt){p.out.status=Status::Context;return p.out;}
        for(std::size_t i=0;i<p.before.size();++i)if(!p.capture(s.objects[i].address,p.before[i],i!=static_cast<std::size_t>(cv::Object::Manager))||p.before[i].id!=s.objects[i]){p.out.status=Status::Changed;return p.out;}
        if(!p.anchor(s.package)||!p.anchor(s.coreTypes[0])||!p.managerProperty(failed)||!p.classChain(manager,s.classes[static_cast<std::size_t>(cv::Class::Manager)],s)||!p.classChain(s.objects[static_cast<std::size_t>(cv::Object::PlayerController)],s.classes[static_cast<std::size_t>(cv::Class::PlayerController)],s))return p.out;
        Address world=0;if(!p.get(cr::Role::World,world,s.objects[static_cast<std::size_t>(cv::Object::PlayerController)].address)||world!=actual.world.address||!p.get(cr::Role::World,world,manager.address)||world!=actual.world.address){p.out.status=Status::Changed;return p.out;}
        // No getter, allocation, log, Lua call or foreign native callback occurs
        // between this raw strong-reference/identity closure and the allocator.
        if(!p.rawStrong(s))return p.out;
        p.attempted[p.attemptCount++]=manager;p.out.mutationAttempted=true;
        std::int32_t result=0;
        if(!p.call(p.entries.get(hn::Entry::Serial),result,manager.index)||result<=0){p.out.status=Status::Uncertain;return p.out;}
        p.out.returnedSerial=result;
        if(!p.rawStrong(s,true,result)){p.out.status=Status::Uncertain;return p.out;}
        p.out.identity=manager;p.out.identity.serial=result;p.out.status=Status::Allocated;
    }catch(...){p.out.status=p.out.mutationAttempted?Status::Uncertain:Status::GetterFault;}
    return p.out;
}
} // namespace zonefpv::thermal_anchors
