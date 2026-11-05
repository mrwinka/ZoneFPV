#include "native_thermal_camera.h"
#include "../tools/thermal-material/prototype/native/native_camera_view_provider.h"
#include <cstring>
#include <utility>

namespace zonefpv::thermal_camera {
namespace cv=camera_view;
namespace {
#include "native_thermal_camera_profiles.inc"
enum class Extra {FindProperty=static_cast<int>(cv::Extra::Count),ProcessEvent,NativeRef,Count};
struct Export {const char* name;std::uint32_t rva;std::array<unsigned char,32> bytes;};
constexpr std::array<Export,3> exports{{
    {"?FindProperty@UStruct@Unreal@RC@@QEAAPEAVFProperty@23@VFName@23@@Z",0x37cca0,{{0x48,0x89,0x5c,0x24,0x08,0x48,0x89,0x74,0x24,0x10,0x55,0x57,0x41,0x56,0x48,0x8b,0xec,0x48,0x83,0xec,0x70,0x0f,0x29,0x74,0x24,0x60,0x48,0x8b,0xda,0x4c,0x8b,0xf1}}},
    {"?ProcessEvent@UObject@Unreal@RC@@QEAAXPEAVUFunction@23@PEAX@Z",0x3647c0,{{0x48,0x89,0x5c,0x24,0x10,0x48,0x89,0x74,0x24,0x18,0x57,0x48,0x83,0xec,0x40,0x49,0x8b,0xf8,0x48,0x8b,0xf2,0x48,0x8b,0xd9,0x44,0x8b,0x0d,0xd5,0xe3,0xc0,0x00,0x65}}},
    {"?GetFunc@UFunction@Unreal@RC@@QEAAAEAPEAV?$function@$$A6AXPEAVUObject@Unreal@RC@@AEAUFFrame@23@PEAX@Z@std@@XZ",0x27de20,{{0xe9,0x4b,0x83,0x13,0x00,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x89,0x5c,0x24,0x10,0x57,0x48,0x83,0xec,0x60,0x48,0x8b,0xd9,0x33,0xff,0x0f}}}
}};
enum class Name {Camera,MID,Interface,Settings,Blendables,Blendable,Engine,Core,Object,
    Array,Weight,Parameter,WeightParameter,Add,Remove,Count};
constexpr std::array<const wchar_t*,static_cast<std::size_t>(Name::Count)> names{{
    L"CameraComponent",L"MaterialInstanceDynamic",L"BlendableInterface",L"PostProcessSettings",
    L"WeightedBlendables",L"WeightedBlendable",L"/Script/Engine",L"/Script/CoreUObject",L"Object",
    L"Array",L"Weight",L"InBlendableObject",L"InWeight",L"AddOrUpdateBlendable",L"RemoveBlendable"}};
enum class Type {Struct,Array,Object,Float,Interface,Count};
struct Mark {Address at=0;std::uint64_t value=0;std::uint8_t size=0;};
struct Owner {Address field=0,owner=0;bool object=true;};
struct Array {Address data=0;std::int32_t num=0,max=0;};static_assert(sizeof(Array)==16);
struct Row {std::array<unsigned char,16> raw{};Address object()const{Address a=0;std::memcpy(&a,raw.data()+8,8);return a;}
    std::uint32_t weight()const{std::uint32_t v=0;std::memcpy(&v,raw.data(),4);return v;}};
struct Rows {Array header{};std::array<Row,64> rows{};std::size_t count=0,ownCount=0,ownIndex=0;};
bool modeSupported(unsigned m){return m==3||m==4||(m>=5&&m<=9)||m==11||(m>=13&&m<=15);}
std::uint32_t bits(float f){std::uint32_t v=0;std::memcpy(&v,&f,4);return v;}
#ifdef _WIN32
bool dispatch(Address at,Address object,Address function,void* params){using F=void(__fastcall*)(void*,void*,void*);
    __try{reinterpret_cast<F>(at)(reinterpret_cast<void*>(object),reinterpret_cast<void*>(function),params);return true;}
    __except(cr::getterExceptionFilter(GetExceptionCode())){return false;}}
#else
bool dispatch(Address at,Address object,Address function,void* params){reinterpret_cast<void(*)(void*,void*,void*)>(at)(reinterpret_cast<void*>(object),reinterpret_cast<void*>(function),params);return true;}
#endif
}
struct Bindings::Data {cr::Bindings base{};std::array<Address,static_cast<std::size_t>(Extra::Count)> extra{};};
BindingResult bindModules(cr::Memory m,Address game,Address runtime,cr::Resolver resolver,void* user) noexcept {
    BindingResult out;
    try{auto b=cr::bindModules(m,game,runtime,resolver,user);if(!b.bindings.ready()||!b.bindings.ownerReady()||!resolver){out.status=Status::Binding;return out;}
        auto d=std::make_shared<Bindings::Data>();d->base=b.bindings;
        const auto bind=[&](const auto& p,std::size_t i){Address at=resolver(user,runtime,p.name);std::array<unsigned char,32> bytes{};
            if(at!=runtime+p.rva||!cr::rawRead(m,at,bytes.data(),bytes.size())||bytes!=p.bytes)return false;d->extra[i]=at;return true;};
        for(const auto&p:cv::profiles)if(!bind(p,static_cast<std::size_t>(p.role))){out.status=Status::Binding;return out;}
        for(std::size_t i=0;i<exports.size();++i)if(!bind(exports[i],static_cast<std::size_t>(cv::Extra::Count)+i)){out.status=Status::Binding;return out;}
        d->base=b.bindings;out.bindings.data_=std::move(d);out.status=Status::Pending;
    }catch(...){out.status=Status::Binding;}return out;
}
struct Provider::Impl {
    Bindings bindings;Ports ports;Context context{};cr::Memory memory{};Status status=Status::Unavailable;
    std::atomic_flag busy=ATOMIC_FLAG_INIT;std::atomic<bool> reentered{false};std::size_t reads=0,calls=0,stage=0;
    std::array<std::uint64_t,static_cast<std::size_t>(Name::Count)> words{};
    std::array<cp::TypeIdentity,static_cast<std::size_t>(Type::Count)> types{};
    std::array<Mark,192> marks{};std::size_t markCount=0;std::array<Owner,16> owners{};std::size_t ownerCount=0;
    std::array<cp::Identity,20> anchors{};std::size_t anchorCount=0;Address constructor=0;
    cp::Identity uclass{},ufunction{},packageClass{},scriptClass{},cameraClass{},midClass{},interfaceClass{},settings{},blendables{},blendable{},objectClass{};
    std::array<std::optional<cp::ValidatedFunction>,2> functions{};
    Address rowOffset=0;bool ready=false,poisoned=false;std::uint64_t abandonedGeneration=0;
    enum class State {Empty,Intent,Owned,Debt,Removed,Abandoned};State state=State::Empty;
    Context ownedContext{};cp::Identity ownedMaterial{};std::uint64_t ownedTicket=0;unsigned cleanupAttempts=0;std::uint32_t ownedWeight=0;
    Impl(Bindings b,Ports p):bindings(std::move(b)),ports(p){}
    Address get(cr::Role r)const{return bindings.data_->base.getter(r);}Address extra(cv::Extra r)const{return bindings.data_->extra[static_cast<std::size_t>(r)];}
    Address extra(Extra r)const{return bindings.data_->extra[static_cast<std::size_t>(r)];}
    bool fail(Status s){status=s;return false;}
    bool passive(){if(reentered.load(std::memory_order_acquire))return fail(Status::Reentry);
        const auto&c=context.objects;if(!c.epoch||!c.expectedEpoch||!c.expectedThread||!context.generation||!memory.thread)return fail(Status::Context);
        std::uint64_t thread=0;try{thread=memory.thread(memory.user);}catch(...){return fail(Status::Context);}
        return c.epoch->load(std::memory_order_acquire)==c.expectedEpoch&&thread==c.expectedThread?true:fail(Status::Context);}
    bool scope(){if(!passive()||!ports.current)return fail(Status::Context);bool ok=false;try{ok=ports.current(ports.user,context);}catch(...){return fail(Status::Context);}return ok&&passive()?true:fail(Status::Context);}
    bool start(const Context& c,cr::Memory m){context=c;memory=m;reads=calls=0;status=ready?Status::Ready:Status::Pending;reentered=false;
        return bindings.ready()&&scope()&&live(c.objects.camera,true)&&live(c.objects.cameraActor,true)&&live(c.objects.world,true)&&live(c.controller,true)&&live(c.manager,true)?true:fail(Status::Context);}
    bool bytes(Address a,void* out,std::size_t n){if(!passive()||++reads>4096)return fail(Status::Budget);return cr::rawRead(memory,a,out,n)&&passive()?true:fail(Status::Read);}
    template<class T>bool read(Address a,T&v){return bytes(a,&v,sizeof(v));}
    // Profiled metadata getters are bracketed by the private epoch/thread, not
    // the expensive whole selected-view renewal. Critical operations below
    // renew that full proof before/after mutation and finish with raw guards.
    template<class R,class...A>bool native(Address at,R&v,A...a){if(!passive()||++calls>128)return fail(Status::Budget);if(!cr::callGetter(at,v,a...))return fail(Status::Getter);return passive();}
    template<class R,class...A>bool call(cr::Role r,R&v,A...a){return native(get(r),v,a...);}
    template<class T>bool mark(Address a,const T&v){static_assert(sizeof(T)<=8);for(std::size_t i=0;i<markCount;++i)if(marks[i].at==a&&marks[i].size==sizeof(T)){T old{};std::memcpy(&old,&marks[i].value,sizeof(T));return old==v?true:fail(Status::Changed);}
        if(markCount==marks.size())return fail(Status::Capacity);Mark m;m.at=a;m.size=sizeof(T);std::memcpy(&m.value,&v,sizeof(T));marks[markCount++]=m;return true;}
    template<class T>bool ref(cr::Role r,Address object,T&v,bool save=true){Address at=0;return call(r,at,object)&&read(at,v)&&(!save||mark(at,v));}
    template<class T,class E>bool refExtra(E r,Address object,T&v,bool save=true){Address at=0;return native(extra(r),at,object)&&read(at,v)&&(!save||mark(at,v));}
    bool capture(Address a,cp::Identity&v,bool dynamic=false){v={};std::uint32_t flags=0,sflags=0;Address chunks=0,chunk=0,actual=0;std::int32_t n=0;
        if(!cp::pointer(a)||!read(a,v.vtable)||!read(a+8,flags)||(flags&(dynamic?0x18030u:0x18000u))||!read(a+0xc,v.index)||v.index<0||!read(a+0x10,v.klass)||!read(a+0x18,v.name)||
            !read(bindings.data_->base.objectCount(),n)||n<1||n>32000000||v.index>=n||!read(bindings.data_->base.objectChunks(),chunks)||!cp::pointer(chunks)||!read(chunks+static_cast<Address>(v.index/65536)*8,chunk)||!cp::pointer(chunk))return fail(Status::Identity);
        const auto cell=chunk+static_cast<Address>(v.index%65536)*24;
        if(!read(cell,actual)||actual!=a||!read(cell+8,sflags)||(sflags&0x10200000u)||!read(cell+16,v.serial))return fail(Status::Identity);v.address=a;return cp::identity(v,dynamic)?true:fail(Status::Identity);}
    bool live(const cp::Identity&i,bool dynamic=false){cp::Identity v{};return capture(i.address,v,dynamic)&&v==i?true:fail(Status::Changed);}
    bool liveContext(){return live(context.objects.camera,true)&&live(context.objects.cameraActor,true)&&live(context.objects.world,true)&&live(context.controller,true)&&live(context.manager,true);}
    bool anchor(const cp::Identity&i){for(std::size_t n=0;n<anchorCount;++n)if(anchors[n].address==i.address)return anchors[n]==i?true:fail(Status::Changed);if(anchorCount==anchors.size())return fail(Status::Capacity);anchors[anchorCount++]=i;return true;}
    bool constructorState(){std::uint8_t readyByte=0;Address p=0;return read(bindings.data_->base.runtime()+camera_owner::constructorReadyRva,readyByte)&&readyByte==1&&read(bindings.data_->base.runtime()+camera_owner::constructorPointerRva,p)&&cp::codePointer(p)&&(!constructor||constructor==p)&&(constructor=p,true);}
    bool literal(const wchar_t*text,std::uint64_t&v){if(!constructorState())return fail(Status::Binding);camera_owner::NameStorage storage{};void*out=nullptr;
        if(!native(bindings.data_->base.ownerGetter(camera_owner::Role::NameFindConstructor),out,&storage,text,std::int32_t{0},static_cast<void*>(nullptr))||out!=&storage||!constructorState())return fail(Status::Schema);
        v=camera_owner::word(storage);return camera_owner::plain(v)?true:fail(Status::Schema);}
    std::uint64_t word(Name n)const{return words[static_cast<std::size_t>(n)];}
    bool qualified(cp::Identity&i,Name n,Name package,const cp::Identity&type,const cp::Identity* expectedPackage=nullptr){Address at=0,outer=0;cp::Identity pkg{};
        return i.name==word(n)&&i.klass==type.address&&ref(cr::Role::Outer,i.address,at)&&capture(at,pkg)&&(!expectedPackage||pkg==*expectedPackage)&&pkg.klass==packageClass.address&&pkg.name==word(package)&&ref(cr::Role::Outer,pkg.address,outer)&&outer==0&&anchor(i)&&anchor(pkg)?true:fail(Status::Schema);}
    bool package(Name name,cp::Identity& out){
        if(name!=Name::Engine&&name!=Name::Core)return fail(Status::Schema);
        const auto& member=name==Name::Engine?cameraClass:uclass;Address at=0,outer=0;cp::Identity value{};
        if(!live(member)||!live(packageClass)||!ref(cr::Role::Outer,member.address,at)||!capture(at,value)||value.klass!=packageClass.address||value.name!=word(name)||!ref(cr::Role::Outer,value.address,outer)||outer!=0||!anchor(value)||!live(member)||!live(value)||!live(packageClass))return fail(Status::Schema);
        out=value;return true;
    }
    bool find(const wchar_t*,cp::Identity&i,Name n,Name pkg,const cp::Identity&type){
        // The pinned visitor treats null Outer differently from an explicit
        // package. Derive only the two fixed packages from native anchors and
        // retain their actual Outer cells before and after the candidate query.
        Address at=0;cp::Identity owner{},after{};return package(pkg,owner)&&live(type)&&
            call(cr::Role::FindObject,at,reinterpret_cast<const void*>(type.address),reinterpret_cast<const void*>(owner.address),
                names[static_cast<std::size_t>(n)],true,static_cast<const void*>(nullptr))&&
            live(type)&&package(pkg,after)&&after==owner&&capture(at,i)&&qualified(i,n,pkg,type,&owner);
    }
    bool type(Address at,cp::TypeIdentity&t,bool save=true){t.address=at;return cp::pointer(at)&&ref(cr::Role::TypeName,at,t.name,save)&&call(cr::Role::TypeCastFlags,t.castFlags,at)&&cp::typeIdentity(t)?true:fail(Status::Schema);}
    bool catalog(Type t,Address storage){Address at=0;cp::TypeIdentity v{};if(!call(cr::Role::ToFieldClass,at,storage)||!type(at,v)||!mark(storage,at))return fail(Status::Schema);types[static_cast<std::size_t>(t)]=v;return true;}
    bool owner(Address field,Address expected,bool object,bool save=true){Address variant=0,at=0;bool isObject=false;
        if(!call(cr::Role::FieldOwner,variant,field)||!call(cr::Role::OwnerIsObject,isObject,variant)||isObject!=object)return fail(Status::Schema);
        if(object){if(!call(cr::Role::OwnerToObject,at,variant))return false;}else if(!native(extra(cv::Extra::OwnerToField),at,variant))return false;
        if(at!=expected)return fail(Status::Schema);if(save){for(std::size_t i=0;i<ownerCount;++i)if(owners[i].field==field)return owners[i].owner==expected&&owners[i].object==object?true:fail(Status::Changed);
            if(ownerCount==owners.size())return fail(Status::Capacity);owners[ownerCount++]={field,expected,object};}return true;}
    bool baseProperty(Address field,Address parent,bool object,Name name,Type expected,std::int32_t offset,std::int32_t size){
        Address cls=0;std::uint64_t n=0,flags=0;std::int32_t dim=0,off=0,sz=0;cp::TypeIdentity t{};
        return cp::pointer(field)&&owner(field,parent,object)&&ref(cr::Role::FieldClass,field,cls)&&type(cls,t)&&t==types[static_cast<std::size_t>(expected)]&&
            ref(cr::Role::FieldName,field,n)&&n==word(name)&&ref(cr::Role::ArrayDim,field,dim)&&dim==1&&ref(cr::Role::ElementSize,field,sz)&&sz==size&&
            ref(cr::Role::PropertyOffset,field,off)&&off==offset&&ref(cr::Role::PropertyFlags,field,flags)?true:fail(Status::Schema);}
    bool property(Address parent,Name name,Type t,std::int32_t offset,std::int32_t size,Address&field){
        return native(extra(Extra::FindProperty),field,parent,word(name))&&baseProperty(field,parent,true,name,t,offset,size);}
    bool structField(Address parent,Name name,std::int32_t offset,std::int32_t size,cp::Identity&declared){Address f=0,at=0;std::int32_t actualSize=0;
        return property(parent,name,Type::Struct,offset,size,f)&&refExtra(cv::Extra::Struct,f,at)&&capture(at,declared)&&qualified(declared,name,Name::Engine,scriptClass)&&refExtra(cv::Extra::Size,at,actualSize)&&actualSize==size?true:fail(Status::Schema);}
    bool cameraChain(cp::ScopeSnapshot&s){s={};Address next=context.objects.camera.klass;std::array<Address,16> seen{};
        for(std::size_t i=0;next&&i<seen.size();++i){for(std::size_t j=0;j<i;++j)if(seen[j]==next)return fail(Status::Schema);seen[i]=next;cp::Identity id{};
            if(!capture(next,id)||id.klass!=uclass.address)return fail(Status::Schema);s.cameraClasses[s.classCount++]=id;
            if(id==cameraClass)return true;if(!ref(cr::Role::SuperStruct,next,next,false))return false;}
        return fail(Status::Schema);}
    bool function(cp::Kind kind){const auto ix=kind==cp::Kind::Add?0u:1u;Address at=0,ownerValue=0,entry=0;cp::FunctionSnapshot f;cp::Contract c;cp::ScopeSnapshot s;
        if(!cameraChain(s)||!live(context.objects.camera,true)||!call(cr::Role::FunctionByName,at,context.objects.camera.address,names[static_cast<std::size_t>(kind==cp::Kind::Add?Name::Add:Name::Remove)])||!capture(at,f.object)||f.object.klass!=ufunction.address||f.object.name!=word(kind==cp::Kind::Add?Name::Add:Name::Remove)||
            !ref(cr::Role::Outer,at,ownerValue)||ownerValue!=cameraClass.address||!anchor(f.object)||!refExtra(Extra::NativeRef,at,entry)||entry!=bindings.data_->base.cameraEntry(ix==0))return fail(Status::Schema);
        f.ownerClass=cameraClass;f.nativeEntry=entry;std::uint8_t num=0;std::uint16_t size=0,ret=0;
        if(!ref(cr::Role::FunctionFlags,at,f.flags)||f.flags!=0x04020401||!ref(cr::Role::NumParms,at,num)||!ref(cr::Role::ParmsSize,at,size)||size!=(ix?16:20)||!ref(cr::Role::ReturnOffset,at,ret)||!ref(cr::Role::ChildProperties,at,f.firstProperty))return fail(Status::Schema);
        f.numParms=num;f.parmsSize=size;f.returnOffset=ret;f.fieldCount=num;if(num!=(ix?1:2))return fail(Status::Schema);Address field=f.firstProperty;
        for(std::size_t i=0;i<f.fieldCount;++i){auto&p=f.fields[i];p.address=field;p.ownerFunction=at;Address cls=0;std::int32_t offset=0,sz=0,dim=0;
            if(!owner(field,at,true)||!ref(cr::Role::FieldClass,field,cls)||!type(cls,p.type)||!ref(cr::Role::FieldName,field,p.name)||!ref(cr::Role::ArrayDim,field,dim)||!ref(cr::Role::ElementSize,field,sz)||!ref(cr::Role::PropertyOffset,field,offset)||!ref(cr::Role::PropertyFlags,field,p.flags)||!ref(cr::Role::FieldNext,field,p.next)||offset<0||sz<1||dim!=1)return fail(Status::Schema);
            p.offset=static_cast<std::uint32_t>(offset);p.size=static_cast<std::uint32_t>(sz);p.arrayDim=1;
            if(p.name==word(Name::Parameter)){Address iface=0;if(!ref(cr::Role::InterfaceClass,field,iface)||iface!=interfaceClass.address)return fail(Status::Schema);p.interfaceClass=interfaceClass;}
            field=p.next;}
        c.kind=kind;c.function=f.object;c.ownerClass=cameraClass;c.interfaceClass=interfaceClass;c.nativeEntry=f.nativeEntry;c.blendableName=word(Name::Parameter);c.weightName=word(Name::WeightParameter);
        c.interfaceType=types[static_cast<std::size_t>(Type::Interface)];c.floatType=types[static_cast<std::size_t>(Type::Float)];c.functionFlags={0x04020401,0x04020401};c.interfaceFlags={0x001c001040000280ull,0x001c001040000280ull};c.weightFlags={0x0018001040000280ull,0x0018001040000280ull};
        auto valid=cp::validate(c,f,s);if(!valid.function||valid.error!=cp::Error::None)return fail(Status::Schema);functions[ix]=valid.function;return true;}
    bool profiles(){const auto digit=[](char c){return c>='0'&&c<='9'?c-'0':c>='a'&&c<='f'?c-'a'+10:-1;};
        for(const auto&b:(bindings.data_->base.updated()?thermal_updated::cameraBodies:bodies)){const auto n=std::strlen(b.hex);if(n&1)return fail(Status::Binding);for(std::size_t off=0;off<n/2;off+=32){std::array<unsigned char,32> bytes{};const auto count=(n/2-off)<32?n/2-off:32;
                if(!this->bytes(bindings.data_->base.game()+b.rva+off,bytes.data(),count))return false;for(std::size_t j=0;j<count;++j)if(bytes[j]!=digit(b.hex[(off+j)*2])*16+digit(b.hex[(off+j)*2+1]))return fail(Status::Changed);}}
        return true;}
    bool rawRenew(){if(!profiles())return false;
        for(std::size_t i=0;i<markCount;++i){std::uint64_t v=0;if(!bytes(marks[i].at,&v,marks[i].size)||v!=marks[i].value)return fail(Status::Changed);}
        for(std::size_t i=0;i<anchorCount;++i)if(!live(anchors[i]))return false;
        return passive();}
    bool renew(){if(!constructorState()||!profiles())return false;
        for(std::size_t i=0;i<anchorCount;++i)if(!live(anchors[i]))return false;
        for(std::size_t i=0;i<ownerCount;++i)if(!owner(owners[i].field,owners[i].owner,owners[i].object,false))return false;
        for(const auto&t:types){cp::TypeIdentity now{};if(!type(t.address,now,false)||!(now==t))return fail(Status::Changed);}
        for(std::size_t i=0;i<markCount;++i){std::uint64_t v=0;if(!bytes(marks[i].at,&v,marks[i].size)||v!=marks[i].value)return fail(Status::Changed);}
        // Closing raw identity pass after the final getter. No UE callback is
        // allowed between these observations and the final pre-dispatch gate.
        for(std::size_t i=0;i<anchorCount;++i)if(!live(anchors[i]))return false;
        return passive();}
    bool rowSnapshot(const cp::Identity&material,Rows&out){out={};if(!live(context.objects.camera,true)||!read(context.objects.camera.address+rowOffset,out.header))return false;const auto&a=out.header;
        if(a.num<0||a.num>64||a.max<a.num||a.max>64||(a.num&&!cp::pointer(a.data))||(!a.data&&a.max))return fail(Status::Capacity);
        out.count=static_cast<std::size_t>(a.num);
        // At most two bounded512-byte reads, rather than64 tiny reads. These
        // are raw foreign row bytes: no foreign UObject/getter is touched.
        for(std::size_t i=0;i<out.count;i+=32){const auto count=(out.count-i)<32?out.count-i:32;if(!bytes(a.data+i*16,out.rows.data()+i,count*16))return false;}
        for(std::size_t i=0;i<out.count;++i)if(out.rows[i].object()==material.address){++out.ownCount;out.ownIndex=i;}
        Array again{};return read(context.objects.camera.address+rowOffset,again)&&std::memcmp(&a,&again,sizeof(a))==0&&live(context.objects.camera,true)?true:fail(Status::Changed);}
    bool material(const Material&m){if(m.generation_!=context.generation||!m.ticket_||!cp::identity(m.identity_,true)||m.identity_.klass!=midClass.address||!ports.verifyPP||!live(m.identity_,true))return fail(Status::Ticket);
        bool ok=false;try{ok=ports.verifyPP(ports.user,context,m.identity_,m.ticket_);}catch(...){return fail(Status::Ticket);}return ok&&passive()&&live(m.identity_,true)?true:fail(Status::Ticket);}
    bool mode(const Material&m,unsigned value){if(!ports.mode||!material(m))return fail(Status::Mode);bool ok=false;try{ok=ports.mode(ports.user,context,m.identity_,m.ticket_,value);}catch(...){return fail(Status::Mode);}return ok&&material(m)?true:fail(Status::Mode);}
    bool owned(const Material&m){return ownedContext.generation==context.generation&&ownedContext.objects.camera==context.objects.camera&&ownedContext.objects.cameraActor==context.objects.cameraActor&&ownedContext.objects.world==context.objects.world&&ownedContext.controller==context.controller&&ownedContext.manager==context.manager&&ownedMaterial==m.identity_&&ownedTicket==m.ticket_;}
    bool expectedRows(const Rows&before,const Rows&after,Action action,std::uint32_t weight){
        if(after.ownCount!=(action==Action::Remove?0u:1u)||before.ownCount>1)return false;
        if(action==Action::Stage){if(before.ownCount||after.count!=before.count+1||after.ownIndex!=before.count)return false;}
        else if(action==Action::Remove){if(before.ownCount!=1||after.count+1!=before.count)return false;}
        else if(before.ownCount!=1||after.count!=before.count||before.ownIndex!=after.ownIndex)return false;
        std::size_t a=0,b=0;while(a<before.count||b<after.count){if(a<before.count&&before.ownCount&&a==before.ownIndex){++a;continue;}if(b<after.count&&after.ownCount&&b==after.ownIndex){++b;continue;}
            if(a==before.count||b==after.count||before.rows[a].raw!=after.rows[b].raw)return false;++a;++b;}
        return action==Action::Remove||after.rows[after.ownIndex].weight()==weight;
    }
    Result result(bool dispatched=false)const{return {status,reads,calls,dispatched,state==State::Owned,state==State::Debt||state==State::Intent||state==State::Abandoned};}
};
Provider::Provider(Bindings b,Ports p):impl_(std::make_unique<Impl>(std::move(b),p)){}
Provider::~Provider()=default;
std::size_t Provider::preparationStage()const noexcept{return impl_->stage;}
Result Provider::prepareStep(const Context&c,cr::Memory m) noexcept {
    auto&v=*impl_;if(v.busy.test_and_set()){v.reentered=true;return {Status::Reentry};}struct Guard{std::atomic_flag&b;~Guard(){b.clear();}}g{v.busy};
    const auto initialStage=v.stage;
    const auto finish=[&](){if(v.status==Status::Pending&&v.stage==initialStage)v.fail(Status::Schema);return v.result();};
    try{if(v.poisoned){v.fail(Status::Quarantined);return finish();}if(!v.start(c,m))return finish();if(v.ready)return finish();bool ok=false;
        switch(v.stage){case 0:{for(std::size_t i=0;i<names.size();++i)if(!v.literal(names[i],v.words[i]))return finish();Address a=0;
            if(!v.call(cr::Role::UClassType,a)||!v.capture(a,v.uclass)||!v.anchor(v.uclass)||!v.call(cr::Role::UFunctionType,a)||!v.capture(a,v.ufunction)||!v.anchor(v.ufunction)||
                !v.native(v.bindings.data_->base.ownerGetter(camera_owner::Role::PackageClass),a)||!v.capture(a,v.packageClass)||!v.anchor(v.packageClass)||
                !v.native(v.extra(cv::Extra::ScriptStructClass),a)||!v.capture(a,v.scriptClass)||!v.anchor(v.scriptClass))return finish();
            // The native owner is harvested from the exact UFunction, not a
            // global CameraComponent lookup that collided in the real game.
            cp::Identity addFunction{};Address nativeEntry=0;
            if(!v.call(cr::Role::FunctionByName,a,c.objects.camera.address,L"AddOrUpdateBlendable")||!v.capture(a,addFunction)||addFunction.klass!=v.ufunction.address||addFunction.name!=v.word(Name::Add)||
                !v.call(cr::Role::NativeEntry,nativeEntry,a)||nativeEntry!=v.bindings.data_->base.cameraEntry(true)||!v.live(addFunction))return finish();Address owner=0;
            if(!v.ref(cr::Role::Outer,a,owner)||!v.capture(owner,v.cameraClass)||!v.qualified(v.cameraClass,Name::Camera,Name::Engine,v.uclass))return finish();
            if(!v.find(L"/Script/Engine.MaterialInstanceDynamic",v.midClass,Name::MID,Name::Engine,v.uclass)||!v.find(L"/Script/Engine.BlendableInterface",v.interfaceClass,Name::Interface,Name::Engine,v.uclass))return finish();
            if(!v.find(L"/Script/CoreUObject.Object",v.objectClass,Name::Object,Name::Core,v.uclass))return finish();ok=true;break;}
        case 1:ok=v.catalog(Type::Struct,v.bindings.data_->base.runtime()+0xf67918)&&v.catalog(Type::Array,v.bindings.data_->base.runtime()+0xf676d8)&&v.catalog(Type::Object,v.bindings.data_->base.runtime()+0xf67588)&&v.catalog(Type::Float,v.bindings.data_->base.runtime()+0xf67de8)&&v.catalog(Type::Interface,v.bindings.data_->base.runtime()+0xf69e40);break;
        case 2:ok=v.function(cp::Kind::Add);break;case 3:ok=v.function(cp::Kind::Remove);break;
        case 4:{Address f=0,a=0;std::int32_t size=0;ok=v.native(v.extra(Extra::FindProperty),f,v.cameraClass.address,v.word(Name::Settings))&&v.refExtra(cv::Extra::Struct,f,a)&&v.capture(a,v.settings)&&v.qualified(v.settings,Name::Settings,Name::Engine,v.scriptClass)&&v.refExtra(cv::Extra::Size,a,size)&&size>=0x8c8&&size<=65536&&v.baseProperty(f,v.cameraClass.address,true,Name::Settings,Type::Struct,0x300,size);break;}
        case 5:ok=v.structField(v.settings.address,Name::Blendables,0x8b8,16,v.blendables);break;
        case 6:{Address f=0,inner=0,a=0;std::int32_t size=0;ok=v.property(v.blendables.address,Name::Array,Type::Array,0,16,f)&&v.refExtra(cv::Extra::Inner,f,inner)&&v.baseProperty(inner,f,false,Name::Array,Type::Struct,0,16)&&v.refExtra(cv::Extra::Struct,inner,a)&&v.capture(a,v.blendable)&&v.qualified(v.blendable,Name::Blendable,Name::Engine,v.scriptClass)&&v.refExtra(cv::Extra::Size,a,size)&&size==16;break;}
        case 7:{Address f=0;ok=v.property(v.blendable.address,Name::Weight,Type::Float,0,4,f);break;}
        case 8:{Address f=0,declared=0;ok=v.property(v.blendable.address,Name::Object,Type::Object,8,8,f)&&v.refExtra(cv::Extra::PropertyClass,f,declared)&&declared==v.objectClass.address;break;}
        case 9:ok=v.renew();if(ok){v.rowOffset=0x300+0x8b8;v.ready=true;v.status=Status::Ready;}break;
        default:ok=false;v.fail(Status::Schema);break;}
        if(ok){++v.stage;if(!v.ready)v.status=Status::Pending;}else if(v.status==Status::Pending)v.fail(Status::Schema);
    }catch(...){v.fail(Status::Getter);}return finish();
}
Result Provider::operate(const Context&c,cr::Memory memory,const Material&m,Action action,unsigned requestedMode) noexcept {
    auto&v=*impl_;if(v.busy.test_and_set()){v.reentered=true;return {Status::Reentry};}struct Guard{std::atomic_flag&b;~Guard(){b.clear();}}g{v.busy};bool attempted=false;
    try{if(v.poisoned||v.state==Impl::State::Abandoned||(c.generation&&c.generation==v.abandonedGeneration))return {Status::Quarantined,0,0,false,false,true};
        if(!v.start(c,memory)||!v.ready)return v.result();
        if(action==Action::Stage&&v.state==Impl::State::Removed&&c.generation!=v.ownedContext.generation){v.state=Impl::State::Empty;v.cleanupAttempts=0;}
        cp::ScopeSnapshot cameraScope;
        if(!v.material(m)||!v.cameraChain(cameraScope)||!v.rawRenew())return v.result();
        // A pre-dispatch Stage failure owns no row. Cleanup still proves that
        // exact held MID is absent rather than inventing a successful Remove.
        if(action==Action::Remove&&(v.state==Impl::State::Empty||v.state==Impl::State::Removed)){
            Rows before{};if(!v.rowSnapshot(m.identity_,before))return v.result();
            if(before.ownCount){v.fail(Status::ForeignRow);return v.result();}
            if(!v.scope()||!v.mode(m,0)||!v.renew()||!v.material(m)||!v.scope()||
                !v.live(c.objects.camera,true)||!v.live(c.objects.cameraActor,true)||!v.live(c.objects.world,true)||
                !v.live(c.controller,true)||!v.live(c.manager,true)||!v.rawRenew())return v.result();
            Rows after{};if(!v.rowSnapshot(m.identity_,after)||after.ownCount||after.header.data!=before.header.data||after.header.num!=before.header.num||after.header.max!=before.header.max){v.fail(Status::Changed);return v.result();}
            for(std::size_t i=0;i<before.count;++i)if(before.rows[i].raw!=after.rows[i].raw){v.fail(Status::Changed);return v.result();}
            v.status=Status::Verified;return v.result(); // no Add/Remove dispatch
        }
        if(action!=Action::Stage&&!v.owned(m)){v.fail(Status::Ticket);return v.result();}
        if((action==Action::Stage&&v.state!=Impl::State::Empty)||(action!=Action::Stage&&v.state!=Impl::State::Owned&&v.state!=Impl::State::Debt)){v.fail(Status::Quarantined);return v.result();}
        const bool cleanup=action==Action::Quench||action==Action::Remove;
        if(v.state==Impl::State::Debt&&(!cleanup||v.cleanupAttempts>=2)){v.fail(Status::Quarantined);return v.result();}
        Rows before{};if(!v.rowSnapshot(m.identity_,before))return v.result();
        if(before.ownCount>1||(action==Action::Stage&&before.ownCount)||(action!=Action::Stage&&before.ownCount!=1)){v.fail(Status::ForeignRow);return v.result();}
        if(action==Action::Audit){if(before.rows[before.ownIndex].weight()!=v.ownedWeight){v.fail(Status::Changed);v.state=Impl::State::Debt;}else v.status=Status::Verified;return v.result();}
        if(action==Action::Stage&&before.count==64){v.fail(Status::Capacity);return v.result();}
        if(action==Action::Activate&&!modeSupported(requestedMode)){v.fail(Status::Mode);return v.result();}
        if(!v.scope()||!v.mode(m,action==Action::Activate?requestedMode:0)||!v.renew())return v.result();
        if(!v.material(m)||!v.scope()||!v.live(c.objects.camera,true)||!v.live(c.objects.cameraActor,true)||!v.live(c.objects.world,true)||!v.live(c.controller,true)||!v.live(c.manager,true)||!v.rawRenew())return v.result();
        // Re-capture AFTER ALL mode/current-view/ticket/getter callbacks, compare full bytes and array
        // header. No cached slot/foreign row is accepted across those callbacks.
        Rows finalBefore{};if(!v.rowSnapshot(m.identity_,finalBefore)||finalBefore.header.data!=before.header.data||finalBefore.header.num!=before.header.num||finalBefore.header.max!=before.header.max){v.fail(Status::Changed);return v.result();}
        for(std::size_t i=0;i<before.count;++i)if(before.rows[i].raw!=finalBefore.rows[i].raw){v.fail(Status::Changed);return v.result();}
        const auto ix=action==Action::Remove?1u:0u;const auto&fn=*v.functions[ix];cp::Parameters params;
        const Address object=m.identity_.address;std::memcpy(params.data()+fn.interfaceOffset(),&object,8);
        // Second word stays ZERO intentionally. Only these exact full-profiled
        // implementations ignore it. This is NOT cp::InterfaceValue/pack.
        const float weight=action==Action::Activate?1.f:0.f;if(!ix)std::memcpy(params.data()+fn.weightOffset(),&weight,4);
        if(!v.passive()||v.calls>=128){v.fail(Status::Budget);return v.result();}
        const auto expectedParameters=params;
        if(action==Action::Stage){v.ownedContext=c;v.ownedMaterial=m.identity_;v.ownedTicket=m.ticket_;v.state=Impl::State::Intent;}
        else {v.state=Impl::State::Debt;if(cleanup)++v.cleanupAttempts;}
        attempted=true;bool ok=false;++v.calls;try{ok=dispatch(v.extra(Extra::ProcessEvent),c.objects.camera.address,fn.object().address,params.data());}catch(...){ok=false;}
        if(!ok||!params.guardsIntact()||!params.unchanged(expectedParameters)||!v.passive()||!v.material(m)||!v.renew()||!v.scope()||!v.rawRenew()||!v.liveContext()){v.state=Impl::State::Debt;v.fail(Status::DispatchUncertain);return v.result(true);}
        Rows after{};if(!v.rowSnapshot(m.identity_,after)||!v.expectedRows(before,after,action,bits(weight))){v.state=Impl::State::Debt;v.fail(Status::Postcheck);return v.result(true);}
        v.state=action==Action::Remove?Impl::State::Removed:Impl::State::Owned;v.ownedWeight=bits(weight);v.status=Status::Verified;
    }catch(...){v.fail(attempted?Status::DispatchUncertain:Status::Getter);if(attempted)v.state=Impl::State::Debt;}return v.result(attempted);
}
void Provider::abandon(std::uint64_t generation) noexcept {impl_->abandonedGeneration=generation;if(impl_->ownedContext.generation==generation){impl_->state=Impl::State::Abandoned;impl_->poisoned=true;}}
} // namespace zonefpv::thermal_camera
