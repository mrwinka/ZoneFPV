#pragma once
// Read-only extension of the existing diagnostic query. A native stack scalar
// is an INPUT CANDIDATE, never a capability. No GetViewTarget/CheckViewTarget,
// object setter, aggregate marshalling, guessed GWorld or serial allocation.
#include "native_camera_reflection_provider.h"
#include <algorithm>

namespace zonefpv::camera_view {
namespace cr=camera_reflection;namespace cp=camera_prototype;
using Address=cr::Address;
enum class Extra { Struct, Size, Alignment, ScriptStructClass, ObjectValue, PropertyClass, Inner,
    ArrayType, ObjectType, ObjectPtrType, StructType, OwnerToField, Count };
struct Profile {Extra role;const char* name;std::uint32_t rva;std::array<unsigned char,32> bytes;};
// Profiles generated from the pinned export table. Complete getter-body and
// codegen evidence is recorded in build/rc3-native-current-view, not a file
// accepted as live authority by this provider.
inline constexpr std::array<Profile,static_cast<std::size_t>(Extra::Count)> profiles={{
    {Extra::Struct,"?GetStruct@FStructProperty@Unreal@RC@@QEBAAEBV?$TObjectPtr@VUScriptStruct@Unreal@RC@@@23@XZ",0x3a24e0,{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0xc5,0x06,0xbd,0x00,0x65,0x48,0x8b,0x04,0x25,0x58,0x00,0x00,0x00,0xb9,0x70,0x01,0x00,0x00,0x48,0x8b,0x04}},
    {Extra::Size,"?GetPropertiesSize@UStruct@Unreal@RC@@QEAAAEAHXZ",0x37db50,{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0x55,0x50,0xbf,0x00,0x65,0x48,0x8b,0x04,0x25,0x58,0x00,0x00,0x00,0xb9,0x70,0x01,0x00,0x00,0x48,0x8b,0x04}},
    {Extra::Alignment,"?GetMinAlignment@UStruct@Unreal@RC@@QEBAAEBFXZ",0x37d8a0,{0xe9,0x6b,0xff,0xff,0xff,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0xf5,0x52,0xbf,0x00,0x65}},
    {Extra::ScriptStructClass,"?StaticClass@UScriptStruct@Unreal@RC@@SAPEAVUClass@23@XZ",0x3e8140,{0x48,0x89,0x5c,0x24,0x08,0x48,0x89,0x7c,0x24,0x10,0x55,0x48,0x8d,0xac,0x24,0x10,0xfc,0xff,0xff,0x48,0x81,0xec,0xf0,0x04,0x00,0x00,0x48,0x8b,0x05,0xdf,0x27,0xb0}},
    {Extra::ObjectValue,"?GetObjectPropertyValue@FObjectPropertyBase@Unreal@RC@@QEBAPEAVUObject@23@PEBX@Z",0x394410,{0x48,0x89,0x5c,0x24,0x10,0x57,0x48,0x83,0xec,0x40,0x48,0x8b,0xfa,0x48,0x8b,0xd9,0x44,0x8b,0x05,0x8d,0xe7,0xbd,0x00,0x65,0x48,0x8b,0x04,0x25,0x58,0x00,0x00,0x00}},
    {Extra::PropertyClass,"?GetPropertyClass@FObjectPropertyBase@Unreal@RC@@QEAAAEAV?$TObjectPtr@VUClass@Unreal@RC@@@23@XZ",0x3944c0,{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0xe5,0xe6,0xbd,0x00,0x65,0x48,0x8b,0x04,0x25,0x58,0x00,0x00,0x00,0xb9,0x70,0x01,0x00,0x00,0x48,0x8b,0x04}},
    {Extra::Inner,"?GetInner@FArrayProperty@Unreal@RC@@QEAAAEAPEAVFProperty@23@XZ",0x3955a0,{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0x05,0xd6,0xbd,0x00,0x65,0x48,0x8b,0x04,0x25,0x58,0x00,0x00,0x00,0xb9,0x70,0x01,0x00,0x00,0x48,0x8b,0x04}},
    {Extra::ArrayType,"?StaticClassPtr@FArrayProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ",0x366860,{0x48,0x8d,0x05,0x71,0x0e,0xc0,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x8d,0x05,0xe9,0x0c,0xc0,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc}},
    {Extra::ObjectType,"?StaticClassPtr@FObjectProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ",0x3669d0,{0x48,0x8d,0x05,0xb1,0x0b,0xc0,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x8d,0x05,0xb1,0x0b,0xc0,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc}},
    {Extra::ObjectPtrType,"?StaticClassPtr@FObjectPtrProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ",0x3669f0,{0x48,0x8d,0x05,0x79,0x0b,0xc0,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x8d,0x05,0xe1,0xfa,0xbf,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc}},
    {Extra::StructType,"?StaticClassPtr@FStructProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ",0x366a40,{0x48,0x8d,0x05,0xd1,0x0e,0xc0,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x8d,0x05,0x71,0x13,0xc0,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc}},
    {Extra::OwnerToField,"?ToField@FFieldVariant@Unreal@RC@@QEAAPEAVFField@23@XZ",0x24b610,{0x83,0x3d,0x39,0xcb,0xc9,0x00,0x05,0x7f,0x11,0x75,0x09,0x83,0x3d,0x32,0xcb,0xc9,0x00,0x03,0x7d,0x06,0x0f,0xb6,0x41,0x08,0xeb,0x05,0x0f,0xb6,0x01,0x24,0x01,0x84}}
}};
using GameProfile=thermal_updated::Body;
// Pinned reference provenance and complete5.5 FFieldVariant read dependencies.
// The raw closure compares opaque observed words; only these native getters
// interpret the owner tag during full renewal.
inline constexpr Address ownerOffsetRva=0xf66d18,ownerVersionRva=0xee8150;
inline constexpr std::array<GameProfile,2> ownerRawProfiles{{
    {0x384000,"40534883ec20488bd98b15a5ebbe0065488b042558000000b970010000488b04d08b04013905f22cbe007f10486305e52cbe004803c34883c4205bc3488d0dd92cbe00e8286a5e00833dcd2cbe00ff75db488d4c2430e845ccffff8905b72cbe00488d0db42cbe00e897695e00486305a42cbe004803c34883c4205bc3cccccc"},
    {0x24b5f0,"833d59cbc900057f107509833d52cbc900037d050fb64108c30fb6012401c3cc833d39cbc900057f117509833d32cbc900037d060fb64108eb050fb601240184c07504488b01c333c0c3cccccccccccc8b050acbc900448b0507cbc90083f8057f0e75064183f8037d060fb65108eb060fb61180e20184d2741983f8057f0c75064183f8037d04488b01c3488b014883e0fec333c0c3"}
}};
inline constexpr std::array<GameProfile,3> gameProfiles={{
    {0x11e846,"564883ec204889ce488b89680300004885c97415e8150000004885c0480f45f04889f04883c4205ec331c0ebec"},
    {0x11e874,"564883ec204889ce4883b9600d0000007520488d8e40030000488b96b0020000e82f000000488b86400300004883c4205ec3488d8e600d0000488b96b0020000e80f000000488b86600d00004885c075dbebbf"},
    {0x11e8c8,"41565657534881ecb80000004889d74889ce488b05dfd1d7094831e048898424b0000000488b014885c00f84240200004839f80f8485010000e89c0400004c8b364d85f60f84740100004885c07424498b4e104885c9741b486350383b51387f124883c030488b4930483904d10f8419040000488b05e6a8130a4885c00f84eb0100004885c00f84fc000000498b4e104885c90f84ef000000486350383b51380f8fe20000004883c030488b4930483904d10f85d0000000498b9ed00200004885db740d803d7643fb09000f85e803000048899e100a00004885db0f84e80000008b43080fbae01e0f82db000000488b0e4885c90f84dd0200008b41080fbae01e0f82d0020000488b0552a8130a4885c00f840a0200004885c00f84b0020000488b51104885d20f84a30200004c634038443b42380f8f950200004883c030488b5230488b9e100a00004a3904c20f8583020000483b99d00200000f85760200008b41080fbae01e7267488b8c24b00000004831e1e8ee727102904881c4b80000005b5f5e415ec3e867060000488b1e4885db74294885c07424488b4b104885c9741b486350383b51387f124883c030488b4930483904d10f848a00000048c786100a000000000000488b0e4885c97590488b97f00200004885d27437f6425d0175318b42080fbae01e7228488b8f680300004c8d8c248800000041c7010000000041c641040149c7410800000040488b01eb26488b8f680300004c8d4c247841c7010000000041c641040149c7410800000040488b014889fa4989f0ff90c8070000e922ffffff48899e100a0000e98dfeffff4885ff740d803de141fb09000f856702000048893ee950ffffff488d0551fb5c00488d8c24a8000000488901488d052364eeff4889442468488d0541d7f301488944246048894c2458488d05b4dddd024889442450488d052825cd034889442448488d05cea67109488944244048b800000000400000004889442438c744243004000010c744242808000000c744242030030000488d0de9757009488d157a125f094c8d0563a6130a4c8d0db224cd03e8ba5feeff4c8b364d85f60f84a9feffff488b0544a6130ae962fdffff488d059efa5c00488d8c24a8000000488901488d057063eeff4889442468488d058ed6f301488944246048894c2458488d0501dddd024889442450488d057524cd034889442448488d051ba67109488944244048b800000000400000004889442438c744243004000010c744242808000000c744242030030000488d0d36757009488d15c7115f094c8d05b0a5130a4c8d0dff23cd03e8075feeff488b0e4885c9740c488b0595a5130ae947fdffff488b9e100a000048c70600000000488b9b580100004885db0f84d0fdffffe8e7000000488b4b10486350383b51380f8fbafdffff4883c030488b4930483904d10f85a8fdffff488b93f00200004885d2743d8b42080fbae01e7234488b8f680300004c8d8c249800000041c7010000000041c641040149c7410800000040488b014989f0ff90c8070000e96afdffff803ddb3ffb0900488b8e100a000074114885c97414e88127d802488b8e100a000048890ee944fdffff31c9ebf4803dae3ffb0900498b9eb80200000f8431fcffff4885db74214889d9e84d27d802498b9eb8020000e918fcffff4889d9e83927d802e90bfcffff31dbe904fcffff4889f9e82527d802e98cfdffff"}
}};
template<class Reader>bool selectionProfiles(Address game,Reader reader,bool updated=false){
        for(const auto& p:(updated?thermal_updated::viewBodies:gameProfiles)){const auto length=std::strlen(p.hex);if(!length||(length&1)||length>8192)return false;
            const auto digit=[](char c)->int{return c>='0'&&c<='9'?c-'0':c>='a'&&c<='f'?c-'a'+10:-1;};
            for(std::size_t offset=0;offset<length/2;offset+=32){std::array<unsigned char,32> bytes{};const auto count=(length/2-offset)<32?(length/2-offset):32;
                if(!reader(game+p.rva+offset,bytes.data(),count))return false;
                for(std::size_t i=0;i<count;++i){const auto a=digit(p.hex[(offset+i)*2]),b=digit(p.hex[(offset+i)*2+1]);
                    if(a<0||b<0||bytes[i]!=static_cast<unsigned char>(a*16+b))return false;}
            }
        }
    return true;
}
class Bindings {
public:
    bool ready()const{return ready_;}
    Address get(Extra role)const{return entries_[static_cast<std::size_t>(role)];}
    static Bindings bind(const cr::Bindings& base,cr::Memory memory,cr::Resolver resolver,void* user){
        Bindings out;if(!base.ready()||!base.ownerReady()||!resolver)return out;
        if(!selectionProfiles(base.game(),[&](Address at,void*out,std::size_t size){return cr::rawRead(memory,at,out,size);},base.updated()))return {};
        for(const auto& p:profiles){Address address=0;std::array<unsigned char,32> bytes{};
            try{address=resolver(user,base.runtime(),p.name);}catch(...){return {};}
            if(address!=base.runtime()+p.rva||!cr::rawRead(memory,address,bytes.data(),bytes.size())||bytes!=p.bytes)return {};
            out.entries_[static_cast<std::size_t>(p.role)]=address;
        }out.ready_=true;return out;
    }
#ifdef ZFPV_CAMERA_REFLECTION_TEST
    static Bindings fixture(std::array<Address,static_cast<std::size_t>(Extra::Count)> entries){Bindings b;b.entries_=entries;b.ready_=true;return b;}
#endif
private:
    bool ready_=false;std::array<Address,static_cast<std::size_t>(Extra::Count)> entries_{};
};
enum class Status { Unavailable, Observed, BindingUnavailable, WrongContext, Budget, ReadFault, GetterFault,
    BadIdentity, Changed, MissingLiteral, WrongClass, WrongOwner, MissingField, BadSchema,
    BadArray, ForeignWorld, WrongViewTarget, UnsupportedViewImplementation };
inline const char* statusName(Status s){switch(s){
    case Status::Unavailable:return "unavailable";case Status::Observed:return "observed_read_only";
    case Status::BindingUnavailable:return "binding_unavailable";case Status::WrongContext:return "wrong_context";
    case Status::Budget:return "budget";case Status::ReadFault:return "read_fault";case Status::GetterFault:return "getter_fault";
    case Status::BadIdentity:return "bad_identity";case Status::Changed:return "changed";case Status::MissingLiteral:return "missing_literal";
    case Status::WrongClass:return "wrong_class";case Status::WrongOwner:return "wrong_owner";case Status::MissingField:return "missing_field";
    case Status::BadSchema:return "bad_schema";case Status::BadArray:return "bad_array";case Status::ForeignWorld:return "foreign_world";
    case Status::WrongViewTarget:return "wrong_view_target";case Status::UnsupportedViewImplementation:return "unsupported_view_implementation";
    }return "unavailable";
}
enum class Class { Engine, GameEngine, Viewport, World, GameInstance, Player, LocalPlayer, PlayerController,
    Manager, Actor, CameraActor, CameraComponent, PlayerState, Count };
enum class Object { Engine, Viewport, World, GameInstance, LocalPlayer, PlayerController, Manager, Actor, Camera, Count };
enum class Field { EngineViewport, ViewportWorld, ViewportInstance, WorldInstance, LocalPlayers,
    PlayerController, LocalViewport, ControllerPlayer, ControllerManager, ManagerOwner,
    ViewTarget, PendingViewTarget, Target, CameraComponent, TargetPlayerState, Count };
struct Spec {Class owner;const wchar_t* name;std::int32_t offset,size;Class declared;};
inline constexpr std::array<Spec,static_cast<std::size_t>(Field::Count)> specs={{
    {Class::Engine,L"GameViewport",0xbd0,8,Class::Viewport},
    {Class::Viewport,L"World",0x78,8,Class::World},{Class::Viewport,L"GameInstance",0x80,8,Class::GameInstance},
    {Class::World,L"OwningGameInstance",0x1d8,8,Class::GameInstance},
    {Class::GameInstance,L"LocalPlayers",0x38,16,Class::LocalPlayer},
    {Class::Player,L"PlayerController",0x30,8,Class::PlayerController},
    {Class::LocalPlayer,L"ViewportClient",0x78,8,Class::Viewport},
    {Class::PlayerController,L"Player",0x350,8,Class::Player},
    {Class::PlayerController,L"PlayerCameraManager",0x368,8,Class::Manager},
    {Class::Manager,L"PCOwner",0x2b0,8,Class::PlayerController},
    {Class::Manager,L"ViewTarget",0x340,0xa20,Class::Actor},
    {Class::Manager,L"PendingViewTarget",0xd60,0xa20,Class::Actor},
    {Class::Actor,L"Target",0,8,Class::Actor}, // owner is TViewTarget UScriptStruct, handled separately
    {Class::CameraActor,L"CameraComponent",0x2b8,8,Class::CameraComponent},
    {Class::Actor,L"PlayerState",0xa10,8,Class::PlayerState}
}};
inline const wchar_t* classText(Class c){switch(c){
    case Class::Engine:return L"Engine";case Class::GameEngine:return L"GameEngine";
    case Class::Viewport:return L"GameViewportClient";case Class::World:return L"World";
    case Class::GameInstance:return L"GameInstance";case Class::Player:return L"Player";
    case Class::LocalPlayer:return L"LocalPlayer";case Class::PlayerController:return L"PlayerController";
    case Class::Manager:return L"PlayerCameraManager";case Class::Actor:return L"Actor";
    case Class::CameraActor:return L"CameraActor";case Class::CameraComponent:return L"CameraComponent";
    case Class::PlayerState:return L"PlayerState";case Class::Count:return nullptr;}return nullptr;
}
struct Array {Address data=0;std::int32_t num=0,max=0;};static_assert(sizeof(Array)==16);
struct Property {
    Address address=0,owner=0,inner=0,declared=0;cp::TypeIdentity type{},innerType{};
    std::uint64_t name=0,flags=0;std::int32_t offset=0,size=0,dim=0,ownerSize=0;
};
inline bool operator==(const Property&a,const Property&b){return a.address==b.address&&a.owner==b.owner&&a.inner==b.inner&&
    a.declared==b.declared&&a.type==b.type&&a.innerType==b.innerType&&a.name==b.name&&a.flags==b.flags&&
    a.offset==b.offset&&a.size==b.size&&a.dim==b.dim&&a.ownerSize==b.ownerSize;}
struct Snapshot {
    std::array<cp::Identity,static_cast<std::size_t>(Object::Count)> objects{};
    std::array<cp::Identity,static_cast<std::size_t>(Class::Count)> classes{};
    std::array<Property,static_cast<std::size_t>(Field::Count)> properties{};
    cp::Identity package{},viewStruct{},blueprintMetaclass{};std::array<cp::Identity,3> coreTypes{};std::array<cp::TypeIdentity,4> catalogs{};Array localPlayers{};
    Address selectedTarget=0,pendingTarget=0,currentTarget=0,viewImplementation=0,currentPlayerState=0,pendingPlayerState=0;
};
inline bool same(const Snapshot&a,const Snapshot&b){return a.objects==b.objects&&a.classes==b.classes&&a.properties==b.properties&&
    a.package==b.package&&a.viewStruct==b.viewStruct&&a.blueprintMetaclass==b.blueprintMetaclass&&a.coreTypes==b.coreTypes&&a.catalogs==b.catalogs&&a.localPlayers.data==b.localPlayers.data&&a.localPlayers.num==b.localPlayers.num&&
    a.localPlayers.max==b.localPlayers.max&&a.selectedTarget==b.selectedTarget&&a.pendingTarget==b.pendingTarget&&
    a.currentTarget==b.currentTarget&&a.viewImplementation==b.viewImplementation&&a.currentPlayerState==b.currentPlayerState&&a.pendingPlayerState==b.pendingPlayerState;}
struct Observation {Status status=Status::Unavailable;Snapshot snapshot{};std::size_t reads=0,getters=0;Field field=Field::EngineViewport;
    // Data-only trace from necessary proof reads, never a capability or a
    // request for additional discovery reads after a failed observation.
    cp::Identity classObject{},metaclass{};Class expectedClass=Class::Count;std::size_t classDepth=0;};
class Provider {
public:
    Provider(cr::Bindings base,Bindings extra,cr::Memory memory):base_(base),extra_(extra),memory_(memory){}
    Observation observe(cr::Context context,Address nativeEngine){
        Observation out;if(busy_.test_and_set()){invalidatePreparedRaw();out.status=Status::WrongContext;return out;}
        struct Guard{std::atomic_flag& b;~Guard(){b.clear();}}guard{busy_};
        rawArmed_.store(false);rawRevoked_.store(false);
        context_=context;error_=Status::Observed;reads_=getters_=0;constructor_=0;snapshot_={};field_=Field::EngineViewport;
        cacheValid_=false;recording_=true;markCount_=0;markConflicted_=false;
        classObserved_={};metaclassObserved_={};expectedClass_=Class::Count;classDepth_=0;blueprintName_=0;
        const auto finish=[&](){out.status=error_;out.snapshot=snapshot_;out.reads=reads_;out.getters=getters_;out.field=field_;
            out.classObject=classObserved_;out.metaclass=metaclassObserved_;out.expectedClass=expectedClass_;out.classDepth=classDepth_;return out;};
        if(!base_.ready()||!base_.ownerReady()||!extra_.ready()){error_=Status::BindingUnavailable;return finish();}
        if(!passive()||!cp::pointer(nativeEngine)||!constructorState(constructor_)){fail(Status::WrongContext);return finish();}
        if(!capture(context.camera.address,obj(Object::Camera),true)||obj(Object::Camera)!=context.camera||
            !capture(context.cameraActor.address,obj(Object::Actor),true)||obj(Object::Actor)!=context.cameraActor||
            !capture(context.world.address,obj(Object::World),true)||obj(Object::World)!=context.world||
            !capture(nativeEngine,obj(Object::Engine),true)){fail(Status::Changed);return finish();}
        if(!selectionCurrent())return finish();
        if(!coreTypes()||!literals()||!catalogs()||!objectClass(Object::Engine,Class::GameEngine)||
            !objectClass(Object::Engine,Class::Engine)||!objectClass(Object::World,Class::World)||
            !objectClass(Object::Actor,Class::CameraActor)||!objectClass(Object::Actor,Class::Actor)||
            !objectClass(Object::Camera,Class::CameraComponent))return finish();
        Address value=0;
        if(!objectField(Field::EngineViewport,obj(Object::Engine).address,value)||!dynamicObject(Object::Viewport,value,Class::Viewport)||
            !objectField(Field::ViewportWorld,value,value)||value!=context.world.address){fail(Status::ForeignWorld);return finish();}
        if(!objectField(Field::ViewportInstance,obj(Object::Viewport).address,value)||!dynamicObject(Object::GameInstance,value,Class::GameInstance))return finish();
        if(!objectField(Field::WorldInstance,context.world.address,value)||value!=obj(Object::GameInstance).address){fail(Status::ForeignWorld);return finish();}
        if(!localPlayer()||!objectField(Field::LocalViewport,obj(Object::LocalPlayer).address,value)||value!=obj(Object::Viewport).address){fail(Status::ForeignWorld);return finish();}
        if(!objectField(Field::PlayerController,obj(Object::LocalPlayer).address,value)||!dynamicObject(Object::PlayerController,value,Class::PlayerController))return finish();
        if(!objectField(Field::ControllerPlayer,value,value)||value!=obj(Object::LocalPlayer).address){fail(Status::WrongOwner);return finish();}
        if(!objectField(Field::ControllerManager,obj(Object::PlayerController).address,value)||!dynamicObject(Object::Manager,value,Class::Manager)||
            !objectField(Field::ManagerOwner,value,value)||value!=obj(Object::PlayerController).address){fail(Status::WrongOwner);return finish();}
        for(auto which:{Object::PlayerController,Object::Manager,Object::Actor,Object::Camera}){
            if(!pointer(cr::Role::World,obj(which).address,value)||value!=context.world.address){fail(Status::ForeignWorld);return finish();}
        }
        if(!reference(cr::Role::Outer,context.camera.address,value)||value!=context.cameraActor.address||
            !objectField(Field::CameraComponent,context.cameraActor.address,value)||value!=context.camera.address){fail(Status::WrongOwner);return finish();}
        if(!viewTargets())return finish();
        // The exact profiled base PC implementation has the pending/current
        // selection established offline. Unknown overrides are unavailable.
        if(!read(obj(Object::PlayerController).vtable+0x7e8,snapshot_.viewImplementation)||
            snapshot_.viewImplementation!=base_.viewImplementation()){fail(Status::UnsupportedViewImplementation);return finish();}
        for(const auto& id:snapshot_.objects){cp::Identity fresh{};if(!capture(id.address,fresh,true)||fresh!=id){fail(Status::Changed);return finish();}}
        for(const auto& id:snapshot_.coreTypes){cp::Identity fresh{};if(!capture(id.address,fresh)||fresh!=id){fail(Status::Changed);return finish();}}
        for(const auto& id:snapshot_.classes){cp::Identity fresh{};if(!capture(id.address,fresh)||fresh!=id){fail(Status::Changed);return finish();}}
        for(const auto& id:{snapshot_.package,snapshot_.viewStruct}){cp::Identity fresh{};if(!capture(id.address,fresh)||fresh!=id){fail(Status::Changed);return finish();}}
        if(!renewCatalogs())return finish();
        // Re-read each selected metadata record at its proved owner and address
        // after all value getters. No second whole-class field-chain scan.
        for(std::size_t i=0;i<snapshot_.properties.size();++i){const auto which=static_cast<Field>(i);const auto expected=snapshot_.properties[i];Property fresh{};
            if(!propertyAt(which,expected.owner,expected.address,fresh)||!(fresh==expected)){fail(Status::Changed);return finish();}}
        for(std::size_t i=0;i<snapshot_.classes.size();++i)if(!qualified(snapshot_.classes[i],classNames_[i],uclass_))return finish();
        if(!objectClass(Object::Engine,Class::GameEngine)||!objectClass(Object::Engine,Class::Engine)||
            !objectClass(Object::Viewport,Class::Viewport)||!objectClass(Object::World,Class::World)||
            !objectClass(Object::GameInstance,Class::GameInstance)||!objectClass(Object::LocalPlayer,Class::LocalPlayer)||
            !objectClass(Object::LocalPlayer,Class::Player)||!objectClass(Object::PlayerController,Class::PlayerController)||
            !objectClass(Object::Manager,Class::Manager)||!objectClass(Object::Actor,Class::CameraActor)||
            !objectClass(Object::Actor,Class::Actor)||!objectClass(Object::Camera,Class::CameraComponent))return finish();
        if(!renewBlueprintMetaclass()||!selectionCurrent()||!passive()||!marksCurrent())return finish();
        // Cold uniqueness/discovery proof is complete. Hot renewal proves the
        // exact selected schema, not every unrelated field's name/list links.
        pruneDiscoveryMarks();
        cached_=snapshot_;cacheValid_=true;recording_=false;return finish();
    }
    // Private cache originates ONLY from a completed observe() in this exact
    // Provider. No serialized snapshot/boolean can install it. Native callers
    // must still supply the actual current Host epoch and thread every time.
    // The hot contract retains selected properties/type/name/offset/owner,
    // class ancestry and current selection. Whole-list name uniqueness was
    // proved cold; unrelated field-name/Next drift is not a hot invalidator.
    Observation renewCached(cr::Context context){
        Observation out;if(busy_.test_and_set()){invalidatePreparedRaw();out.status=Status::WrongContext;return out;}
        struct Guard{std::atomic_flag& b;~Guard(){b.clear();}}guard{busy_};
        rawArmed_.store(false);rawRevoked_.store(false);ownerWordCount_=0;
        context_=context;error_=Status::Observed;reads_=getters_=0;recording_=false;
        const auto finish=[&](){out.status=error_;out.snapshot=snapshot_;out.reads=reads_;out.getters=getters_;return out;};
        if(!cacheValid_){error_=Status::Unavailable;return finish();}
        snapshot_=cached_;
        if(context.camera!=obj(Object::Camera)||context.cameraActor!=obj(Object::Actor)||context.world!=obj(Object::World)||!passive()){
            fail(Status::WrongContext);return finish();
        }
        Address constructor=0;
        if(!constructorState(constructor)||constructor!=constructor_||!selectionCurrent()||!marksCurrent()){
            fail(Status::Changed);return finish();
        }
        // Owner variants are deliberately rechecked through their supported
        // warmed getters; their internal representation is never guessed.
        if(!ownerDependencies(ownerDependencies_))return finish();
        for(const auto& p:snapshot_.properties)if(!prepareOwnerWord(p.address,p.owner,true)||(p.inner&&!prepareOwnerWord(p.inner,p.address,false)))return finish();
        if(!rawSelectedClosure()||!ownerWordsCurrent()||!passive())return finish();
        rawThread_=context.expectedThread;rawArmed_.store(true);
        if(rawRevoked_.load()||!passive()){rawArmed_.store(false);fail(Status::WrongContext);}
        return finish();
    }
    // Read-only replay of this Provider's own completed full-renewal closure.
    // Service binds its lifetime to one native entry/Host epoch. Context data
    // cannot prepare it, and every replay rereads the complete raw proof.
    Observation renewPreparedRaw(cr::Context context){
        Observation out;if(busy_.test_and_set()){invalidatePreparedRaw();out.status=Status::WrongContext;return out;}
        struct Guard{std::atomic_flag& b;~Guard(){b.clear();}}guard{busy_};
        context_=context;error_=Status::Observed;reads_=getters_=0;recording_=false;
        const auto finish=[&](){out.status=error_;out.snapshot=snapshot_;out.reads=reads_;out.getters=getters_;return out;};
        if(!rawArmed_.load()||rawRevoked_.load()||!cacheValid_){fail(Status::Unavailable);return finish();}
        snapshot_=cached_;
        if(context.expectedThread!=rawThread_||context.camera!=obj(Object::Camera)||context.cameraActor!=obj(Object::Actor)||context.world!=obj(Object::World)||!passive()){fail(Status::WrongContext);return finish();}
        Address constructor=0;
        if(!constructorState(constructor)||constructor!=constructor_||!selectionCurrent()||!marksCurrent()||!ownerWordsCurrent()||!rawSelectedClosure()||!ownerWordsCurrent()||!passive())fail(Status::Changed);
        return finish();
    }
    void invalidatePreparedRaw() noexcept {rawArmed_.store(false);rawRevoked_.store(true);}
private:
#ifdef ZFPV_CAMERA_REFLECTION_TEST
    friend struct ViewFixtureAccess;
#endif
    cr::Bindings base_;Bindings extra_;cr::Memory memory_;cr::Context context_{};Snapshot snapshot_{};
    std::atomic_flag busy_=ATOMIC_FLAG_INIT;Status error_=Status::Unavailable;std::size_t reads_=0,getters_=0;Field field_{};
    Address constructor_=0,uclass_=0,packageClass_=0,scriptClass_=0;
    std::array<std::uint64_t,static_cast<std::size_t>(Class::Count)> classNames_{};
    std::array<std::uint64_t,static_cast<std::size_t>(Field::Count)> fieldNames_{};
    std::uint64_t packageName_=0,structName_=0;cp::TypeIdentity arrayType_{},objectType_{},objectPtrType_{},structType_{};
    struct Mark {Address address=0;std::uint64_t bits=0;std::uint8_t size=0;bool discoveryOnly=false;};
    std::array<Mark,4096> marks_{};std::size_t markCount_=0;
    Snapshot cached_{};bool cacheValid_=false,recording_=false,markConflicted_=false;
    struct OwnerDependencies {std::array<std::int32_t,2> version{},reference{};};
    struct OwnerWord {Address field=0,variant=0;std::uint64_t bits=0;};
    OwnerDependencies ownerDependencies_{};std::array<OwnerWord,16> ownerWords_{};std::size_t ownerWordCount_=0;
    std::atomic<bool> rawArmed_{false},rawRevoked_{false};std::uint64_t rawThread_=0;
    cp::Identity classObserved_{},metaclassObserved_{};Class expectedClass_=Class::Count;std::size_t classDepth_=0;std::uint64_t blueprintName_=0;
    cp::Identity& obj(Object i){return snapshot_.objects[static_cast<std::size_t>(i)];}
    cp::Identity& klass(Class i){return snapshot_.classes[static_cast<std::size_t>(i)];}
    Property& prop(Field i){return snapshot_.properties[static_cast<std::size_t>(i)];}
    bool fail(Status s){rawArmed_.store(false);if(error_==Status::Observed)error_=s;return false;}
    bool passive(){
        if(error_!=Status::Observed)return false;
        if(rawRevoked_.load())return fail(Status::WrongContext);
        try{if(!context_.epoch||!context_.expectedEpoch||!context_.expectedThread||!memory_.thread||
            context_.epoch->load()!=context_.expectedEpoch||memory_.thread(memory_.user)!=context_.expectedThread)return fail(Status::WrongContext);}
        catch(...){return fail(Status::WrongContext);}return true;
    }
    bool readBytes(Address at,void* value,std::size_t size){if(!passive())return false;if(++reads_>65536)return fail(Status::Budget);
        if(!cr::rawRead(memory_,at,value,size))return fail(Status::ReadFault);return passive();}
    template<class T>bool read(Address at,T& value){return readBytes(at,&value,sizeof(value));}
    bool ownerSourcesCurrent(){const auto digit=[](char c){return c<='9'?c-'0':c-'a'+10;};
        for(const auto& p:ownerRawProfiles){std::array<unsigned char,256> bytes{};const auto count=std::strlen(p.hex)/2;if(!count||count>bytes.size()||!readBytes(base_.runtime()+p.rva,bytes.data(),count))return fail(Status::Changed);
            for(std::size_t i=0;i<count;++i)if(bytes[i]!=static_cast<unsigned char>(digit(p.hex[i*2])*16+digit(p.hex[i*2+1])))return fail(Status::Changed);}
        return true;
    }
    bool ownerDependencies(OwnerDependencies& out){
        return ownerSourcesCurrent()&&read(base_.runtime()+ownerVersionRva,out.version)&&out.version[0]==5&&out.version[1]==5&&read(base_.runtime()+ownerOffsetRva,out.reference)&&out.reference[0]>=0&&out.reference[0]<1024&&out.reference[1]<-1?true:fail(Status::Changed);
    }
    bool prepareOwnerWord(Address field,Address expected,bool isObject){Address variant=0,actual=0;bool object=!isObject;std::uint64_t before=0,after=0;
        if(ownerWordCount_==ownerWords_.size()||!get(cr::Role::FieldOwner,variant,field)||variant!=field+static_cast<Address>(ownerDependencies_.reference[0])||!read(variant,before)||!get(cr::Role::OwnerIsObject,object,variant)||object!=isObject||
            !(isObject?pointer(cr::Role::OwnerToObject,variant,actual):ext(Extra::OwnerToField,actual,variant))||actual!=expected||!read(variant,after)||after!=before)return fail(Status::WrongOwner);
        ownerWords_[ownerWordCount_++]={field,variant,before};return true;
    }
    bool ownerWordsCurrent(){OwnerDependencies fresh{};
        if(ownerWordCount_!=ownerWords_.size()||!ownerDependencies(fresh)||fresh.version!=ownerDependencies_.version||fresh.reference!=ownerDependencies_.reference)return fail(Status::Changed);
        for(std::size_t i=0;i<ownerWordCount_;++i){const auto& saved=ownerWords_[i];std::uint64_t bits=0;if(saved.variant!=saved.field+static_cast<Address>(fresh.reference[0])||!read(saved.variant,bits)||bits!=saved.bits)return fail(Status::Changed);}
        return true;
    }
    bool rawSelectedClosure(){
        // No getter follows these identity and selected-storage observations.
        for(const auto& id:snapshot_.objects){cp::Identity fresh{};if(!capture(id.address,fresh,true)||fresh!=id)return fail(Status::Changed);}
        for(const auto& id:snapshot_.classes){cp::Identity fresh{};if(!capture(id.address,fresh)||fresh!=id)return fail(Status::Changed);}
        for(const auto& id:snapshot_.coreTypes){cp::Identity fresh{};if(!capture(id.address,fresh)||fresh!=id)return fail(Status::Changed);}
        for(const auto& id:{snapshot_.package,snapshot_.viewStruct,snapshot_.blueprintMetaclass})if(id.address){cp::Identity fresh{};if(!capture(id.address,fresh)||fresh!=id)return fail(Status::Changed);}
        Array players{};Address implementation=0;
        return read(obj(Object::GameInstance).address+static_cast<Address>(prop(Field::LocalPlayers).offset),players)&&players.data==snapshot_.localPlayers.data&&players.num==snapshot_.localPlayers.num&&players.max==snapshot_.localPlayers.max&&
            read(obj(Object::PlayerController).vtable+0x7e8,implementation)&&implementation==snapshot_.viewImplementation&&marksCurrent()&&passive()?true:fail(Status::Changed);
    }
    bool selectionCurrent(){return selectionProfiles(base_.game(),[&](Address at,void* value,std::size_t size){return readBytes(at,value,size);},base_.updated())||fail(Status::Changed);}
    bool constructorState(Address& value){
        constexpr auto pointerRva=camera_owner::constructorPointerRva,readyRva=camera_owner::constructorReadyRva;
        static_assert(readyRva>pointerRva&&readyRva-pointerRva<256);
        std::array<unsigned char,readyRva-pointerRva+1> state{};
        if(!readBytes(base_.runtime()+pointerRva,state.data(),state.size()))return false;
        std::memcpy(&value,state.data(),sizeof(value));return state[readyRva-pointerRva]==1&&cp::codePointer(value);
    }
    template<class R,class...A>bool call(Address entry,R& result,A...args){
        Address fresh=0;if(!passive()||!constructorState(fresh)||fresh!=constructor_)return fail(Status::Changed);
        if(++getters_>6000)return fail(Status::Budget);
        if(!cr::callGetter(entry,result,args...))return fail(Status::GetterFault);
        if(!passive())return false;
        if(!constructorState(fresh)||fresh!=constructor_)return fail(Status::Changed);
        return true;
    }
    template<class R,class...A>bool get(cr::Role role,R& result,A...args){return call(base_.getter(role),result,args...);}
    template<class R,class...A>bool ext(Extra role,R& result,A...args){return call(extra_.get(role),result,args...);}
    template<class T>bool mark(Address at,const T& value,bool discoveryOnly=false){
        static_assert(sizeof(T)<=8);
        if(!recording_)return true;
        std::uint64_t bits=0;std::memcpy(&bits,&value,sizeof(T));
        for(std::size_t i=0;i<markCount_;++i)if(marks_[i].address==at&&marks_[i].size==sizeof(T)){
            if(marks_[i].bits!=bits)markConflicted_=true;
            if(!discoveryOnly)marks_[i].discoveryOnly=false; // selected metadata wins deduplication
            return true; // preserve the original cold schema failure reason
        }
        if(markCount_==marks_.size())return fail(Status::Budget);
        marks_[markCount_++]={at,bits,static_cast<std::uint8_t>(sizeof(T)),discoveryOnly};return true;
    }
    void pruneDiscoveryMarks(){std::size_t kept=0;for(std::size_t i=0;i<markCount_;++i)
        if(!marks_[i].discoveryOnly)marks_[kept++]=marks_[i];markCount_=kept;}
    bool marksCurrent(){
        if(markConflicted_)return fail(Status::Changed);
        std::array<const Mark*,4096> ordered{};
        for(std::size_t i=0;i<markCount_;++i)ordered[i]=&marks_[i];
        std::sort(ordered.begin(),ordered.begin()+markCount_,[](const Mark* a,const Mark* b){return a->address<b->address;});
        // Each invocation reads every saved cell afresh. Nearby reference
        // cells share one bounded page-local read; intervening bytes are never
        // interpreted or compared, and no span survives a getter interval.
        std::array<unsigned char,256> storage{};
        for(std::size_t first=0;first<markCount_;){const auto start=ordered[first]->address;auto end=start+ordered[first]->size;std::size_t next=first+1;
            while(next<markCount_){const auto& m=*ordered[next];const auto finish=m.address+m.size;
                if(finish-start>storage.size()||m.address>end+32||(start>>12)!=((finish-1)>>12))break;
                if(finish>end)end=finish;++next;}
            if(!readBytes(start,storage.data(),static_cast<std::size_t>(end-start)))return fail(Status::Changed);
            for(auto i=first;i<next;++i){const auto& m=*ordered[i];std::uint64_t bits=0;std::memcpy(&bits,storage.data()+static_cast<std::size_t>(m.address-start),m.size);if(bits!=m.bits)return fail(Status::Changed);}
            first=next;
        }return true;
    }
    template<class T>bool reference(cr::Role role,Address object,T& result,bool discoveryOnly=false){Address at=0;return get(role,at,object)&&read(at,result)&&mark(at,result,discoveryOnly);}
    template<class T>bool extraReference(Extra role,Address object,T& result){Address at=0;return ext(role,at,object)&&read(at,result)&&mark(at,result);}
    bool pointer(cr::Role role,Address object,Address& result){return get(role,result,object);}
    bool name(cr::Role role,Address object,std::uint64_t& result,bool discoveryOnly=false){Address at=0;return get(role,at,object)&&get(cr::Role::NameWord,result,at)&&mark(at,result,discoveryOnly);}
    bool objectValue(Address property,Address storage,Address& value){
        Address bits=0;return ext(Extra::ObjectValue,value,property,storage)&&read(storage,bits)&&mark(storage,bits);
    }
    bool literal(const wchar_t* text,std::uint64_t& word){camera_owner::NameStorage storage{};void* returned=nullptr;
        if(!call(base_.ownerGetter(camera_owner::Role::NameFindConstructor),returned,&storage,text,std::int32_t{0},static_cast<void*>(nullptr)))return false;
        word=camera_owner::word(storage);return (returned==&storage&&camera_owner::plain(word))||fail(Status::MissingLiteral);}
    bool literals(){for(std::size_t i=0;i<classNames_.size();++i)if(!literal(classText(static_cast<Class>(i)),classNames_[i]))return false;
        for(std::size_t i=0;i<fieldNames_.size();++i)if(!literal(specs[i].name,fieldNames_[i]))return false;
        return literal(L"/Script/Engine",packageName_)&&literal(L"TViewTarget",structName_);}
    bool capture(Address address,cp::Identity& id,bool dynamic=false){id={};id.address=address;
        struct Header {Address vtable=0;std::uint32_t flags=0;std::int32_t index=0;Address klass=0;std::uint64_t name=0;};
        struct Globals {Address chunks=0;std::array<unsigned char,12> reserved{};std::int32_t count=0;};
        struct Item {Address object=0;std::uint32_t flags=0,reserved=0;std::int32_t serial=0;std::uint32_t reserved2=0;};
        static_assert(sizeof(Header)==32&&offsetof(Header,flags)==8&&offsetof(Header,index)==0xc&&offsetof(Header,klass)==0x10&&offsetof(Header,name)==0x18);
        static_assert(sizeof(Globals)==24&&offsetof(Globals,count)==0x14);static_assert(sizeof(Item)==24&&offsetof(Item,flags)==8&&offsetof(Item,serial)==16);
        Header header{};Globals globals{};Item item{};Address chunk=0;
        if(!cp::pointer(address)||!read(address,header))return fail(Status::BadIdentity);
        id.vtable=header.vtable;id.index=header.index;id.klass=header.klass;id.name=header.name;
        if((header.flags&0x40018030u)||id.index<0||!read(base_.objectChunks(),globals)||globals.count<1||globals.count>32000000||id.index>=globals.count||
            !cp::pointer(globals.chunks)||!read(globals.chunks+static_cast<Address>(id.index/65536)*8,chunk)||!cp::pointer(chunk))return fail(Status::BadIdentity);
        const auto slot=chunk+static_cast<Address>(id.index%65536)*24;
        if(!read(slot,item))return fail(Status::BadIdentity);id.serial=item.serial;
        return (item.object==address&&!(item.flags&0x10200000u)&&cp::identity(id,dynamic))||fail(Status::BadIdentity);
    }
    bool coreTypes(){if(!get(cr::Role::UClassType,uclass_)||!call(base_.ownerGetter(camera_owner::Role::PackageClass),packageClass_)||
        !ext(Extra::ScriptStructClass,scriptClass_))return false;
        const std::array<Address,3> values{{uclass_,packageClass_,scriptClass_}};
        for(std::size_t i=0;i<values.size();++i)if(!capture(values[i],snapshot_.coreTypes[i])||snapshot_.coreTypes[i].klass!=uclass_)return fail(Status::WrongClass);
        return true;}
    bool qualified(const cp::Identity& id,std::uint64_t expected,Address classType,std::array<Address,2>* refs=nullptr){Address outer=0,root=0,outerAt=0,rootAt=0;cp::Identity package{};
        if(id.klass!=classType||id.name!=expected||!camera_owner::plain(id.name)||!get(cr::Role::Outer,outerAt,id.address)||!read(outerAt,outer)||
            !capture(outer,package)||package.klass!=packageClass_||package.name!=packageName_||!get(cr::Role::Outer,rootAt,outer)||!read(rootAt,root)||root)return fail(Status::WrongClass);
        if(snapshot_.package.address&&snapshot_.package!=package)return fail(Status::Changed);snapshot_.package=package;
        if(refs)*refs={{outerAt,rootAt}};return true;}
    bool blueprintMetaclass(Address address,cp::Identity& id){Address super=0,superAt=0;std::array<Address,2> refs{};
        const bool captured=capture(address,id);metaclassObserved_=id;if(!captured)return false;
        if(!qualified(id,blueprintName_,uclass_,&refs)||!get(cr::Role::SuperStruct,superAt,address)||!read(superAt,super)||super!=uclass_)return fail(Status::WrongClass);
        // After the LAST getter, renew exact identities AND reference values
        // through raw bounded reads only; a getter callback cannot leave us
        // accepting its preceding identity/package/SuperStruct observation.
        cp::Identity fresh{},package{};Address outer=0,root=0,closingSuper=0;
        const bool renewed=capture(address,fresh);metaclassObserved_=fresh;
        return (renewed&&fresh==id&&capture(snapshot_.package.address,package)&&package==snapshot_.package&&
            read(refs[0],outer)&&outer==snapshot_.package.address&&read(refs[1],root)&&!root&&
            read(superAt,closingSuper)&&closingSuper==uclass_)||fail(Status::Changed);}
    bool classMetadata(const cp::Identity& id){
        if(id.klass==uclass_)return true;
        // Exact additional form only: /Script/Engine.BlueprintGeneratedClass
        // is itself a native UClass whose DIRECT superclass is the separately
        // captured UClass anchor. No arbitrary UClass subclass/type fallback.
        if(snapshot_.blueprintMetaclass.address&&id.klass!=snapshot_.blueprintMetaclass.address)return fail(Status::WrongClass);
        if(!blueprintName_&&!literal(L"BlueprintGeneratedClass",blueprintName_))return false;cp::Identity meta{};
        if(!blueprintMetaclass(id.klass,meta))return false;
        if(snapshot_.blueprintMetaclass.address&&snapshot_.blueprintMetaclass!=meta)return fail(Status::Changed);
        snapshot_.blueprintMetaclass=meta;return true;
    }
    bool renewBlueprintMetaclass(){
        if(!snapshot_.blueprintMetaclass.address)return true;cp::Identity fresh{};
        return blueprintMetaclass(snapshot_.blueprintMetaclass.address,fresh)&&
            (fresh==snapshot_.blueprintMetaclass||fail(Status::Changed));
    }
    bool objectClass(Object which,Class expected){Address current=obj(which).klass;std::array<Address,16> seen{};expectedClass_=expected;
        for(std::size_t i=0;i<seen.size();++i){if(!cp::pointer(current))return fail(Status::WrongClass);
            for(std::size_t j=0;j<i;++j)if(seen[j]==current)return fail(Status::WrongClass);seen[i]=current;
            cp::Identity id{};const bool captured=capture(current,id);classObserved_=id;classDepth_=i;
            if(!captured||!classMetadata(id))return fail(Status::WrongClass);
            if(id.name==classNames_[static_cast<std::size_t>(expected)]){
                if(!qualified(id,id.name,uclass_))return false;
                if(klass(expected).address&&klass(expected)!=id)return fail(Status::Changed);klass(expected)=id;return true;}
            if(!reference(cr::Role::SuperStruct,current,current))return false;
        }return fail(Status::WrongClass);}
    bool dynamicObject(Object which,Address address,Class expected){return capture(address,obj(which),true)&&objectClass(which,expected);}
    bool type(Address at,cp::TypeIdentity& out){out.address=at;return cp::pointer(at)&&name(cr::Role::TypeName,at,out.name)&&
        get(cr::Role::TypeCastFlags,out.castFlags,at)&&cp::typeIdentity(out);}
    bool catalog(Extra role,Address rva,cp::TypeIdentity& out){Address storage=0,field=0;return ext(role,storage)&&storage==base_.runtime()+rva&&
        pointer(cr::Role::ToFieldClass,storage,field)&&type(field,out);}
    bool catalogs(){objectPtrType_={};
        // ObjectPtrProperty is an alternative, not a prerequisite for an exact
        // ObjectProperty chain. Its exported storage can retain an unavailable
        // sentinel on this target. Never accept/decode that sentinel or query
        // this unused catalog just to validate ordinary ObjectProperty fields.
        if(!catalog(Extra::ArrayType,0xf676d8,arrayType_)||!catalog(Extra::ObjectType,0xf67588,objectType_)||
        !catalog(Extra::StructType,0xf67918,structType_))return fail(Status::BadSchema);
        snapshot_.catalogs={{arrayType_,objectType_,objectPtrType_,structType_}};return true;}
    bool objectPropertyType(const cp::TypeIdentity& actual){
        if(actual==objectType_)return true;
        if(!objectPtrType_.address){
            if(!catalog(Extra::ObjectPtrType,0xf67570,objectPtrType_))return fail(Status::BadSchema);
            snapshot_.catalogs[2]=objectPtrType_;
        }
        return actual==objectPtrType_||fail(Status::BadSchema);
    }
    bool renewCatalogs(){
        const std::array<Extra,4> roles{{Extra::ArrayType,Extra::ObjectType,Extra::ObjectPtrType,Extra::StructType}};
        const std::array<Address,4> offsets{{0xf676d8,0xf67588,0xf67570,0xf67918}};
        for(std::size_t i=0;i<roles.size();++i){
            if(i==2&&!snapshot_.catalogs[i].address)continue; // no optional type was used
            cp::TypeIdentity fresh{};
            if(!catalog(roles[i],offsets[i],fresh)||!(fresh==snapshot_.catalogs[i]))return fail(Status::Changed);
        }
        return true;
    }
    bool owner(Address field,Address expected,bool isObject){Address variant=0,actual=0;bool object=!isObject;
        return get(cr::Role::FieldOwner,variant,field)&&get(cr::Role::OwnerIsObject,object,variant)&&(object==isObject||fail(Status::WrongOwner))&&
            (isObject?pointer(cr::Role::OwnerToObject,variant,actual):ext(Extra::OwnerToField,actual,variant))&&(actual==expected||fail(Status::WrongOwner));}
    bool findField(Address ownerAddress,Field which,Address& result){field_=which;Address current=0;result=0;
        if(!reference(cr::Role::ChildProperties,ownerAddress,current))return false;
        std::array<Address,512> seen{};
        for(std::size_t i=0;current&&i<seen.size();++i){if(!cp::pointer(current))return fail(Status::BadSchema);
            for(std::size_t j=0;j<i;++j)if(seen[j]==current)return fail(Status::BadSchema);seen[i]=current;
            std::uint64_t word=0;if(!name(cr::Role::FieldName,current,word,true))return false;
            if(word==fieldNames_[static_cast<std::size_t>(which)]){if(result)return fail(Status::BadSchema);result=current;}
            if(!reference(cr::Role::FieldNext,current,current,true))return false;
            if(i+1==seen.size()&&current)return fail(Status::Budget);
        }return result!=0||fail(Status::MissingField);}
    bool baseProperty(Address address,Address ownerAddress,Property& p){Address fieldClass=0;p.address=address;p.owner=ownerAddress;
        return owner(address,ownerAddress,true)&&reference(cr::Role::FieldClass,address,fieldClass)&&type(fieldClass,p.type)&&
            name(cr::Role::FieldName,address,p.name)&&reference(cr::Role::ArrayDim,address,p.dim)&&reference(cr::Role::ElementSize,address,p.size)&&
            reference(cr::Role::PropertyOffset,address,p.offset)&&reference(cr::Role::PropertyFlags,address,p.flags);}
    bool declared(Property& p,Class expected,Address field){Address value=0;cp::Identity id{};
        // Read only a canonical resolved qword. An encoded/unresolved handle is
        // rejected by capture; there is no invented generic TObjectPtr decode.
        if(!extraReference(Extra::PropertyClass,field,value))return false;p.declared=value;
        if(!capture(value,id)||!qualified(id,classNames_[static_cast<std::size_t>(expected)],uclass_))return fail(Status::BadSchema);
        if(klass(expected).address&&klass(expected)!=id)return fail(Status::Changed);klass(expected)=id;p.declared=value;return true;}
    bool property(Field which,Property& p){const auto& spec=specs[static_cast<std::size_t>(which)];Address ownerAddress=(which==Field::Target||which==Field::TargetPlayerState)?snapshot_.viewStruct.address:klass(spec.owner).address;
        Address address=0;
        return cp::pointer(ownerAddress)&&findField(ownerAddress,which,address)&&propertyAt(which,ownerAddress,address,p);}
    bool propertyAt(Field which,Address ownerAddress,Address address,Property& p){field_=which;const auto& spec=specs[static_cast<std::size_t>(which)];
        if(!baseProperty(address,ownerAddress,p)||p.name!=fieldNames_[static_cast<std::size_t>(which)]||p.dim!=1||p.offset!=spec.offset||p.size!=spec.size||
            !extraReference(Extra::Size,ownerAddress,p.ownerSize)||p.ownerSize<0||p.ownerSize>65536||p.offset<0||p.offset>p.ownerSize-p.size)return fail(Status::BadSchema);
        if(which==Field::LocalPlayers){if(!(p.type==arrayType_)||!extraReference(Extra::Inner,address,p.inner)||!cp::pointer(p.inner)||!owner(p.inner,address,false))return fail(Status::BadSchema);
            Address typeAddress=0;std::int32_t dim=0,size=0,offset=0;
            if(!reference(cr::Role::FieldClass,p.inner,typeAddress)||!type(typeAddress,p.innerType)||!objectPropertyType(p.innerType)||
                !reference(cr::Role::ArrayDim,p.inner,dim)||dim!=1||!reference(cr::Role::ElementSize,p.inner,size)||size!=8||
                !reference(cr::Role::PropertyOffset,p.inner,offset)||offset!=0||!declared(p,Class::LocalPlayer,p.inner))return fail(Status::BadSchema);
        }else if(which==Field::ViewTarget||which==Field::PendingViewTarget){
            Address script=0;cp::Identity id{};std::int32_t size=0;std::int16_t align=0;
            if(!(p.type==structType_)||!extraReference(Extra::Struct,address,script)||!capture(script,id)||!qualified(id,structName_,scriptClass_)||
                !extraReference(Extra::Size,script,size)||size!=0xa20||!extraReference(Extra::Alignment,script,align)||align!=16)return fail(Status::BadSchema);
            if(snapshot_.viewStruct.address&&snapshot_.viewStruct!=id)return fail(Status::Changed);snapshot_.viewStruct=id;p.declared=script;
        }else if(!objectPropertyType(p.type)||!declared(p,spec.declared,address))return fail(Status::BadSchema);
        return true;}
    bool objectField(Field which,Address object,Address& value){auto& p=prop(which);if(!property(which,p))return false;
        return objectValue(p.address,object+static_cast<Address>(p.offset),value)&&(value==0||cp::pointer(value)||fail(Status::BadIdentity));}
    bool localPlayer(){auto& p=prop(Field::LocalPlayers);Address value=0;
        if(!property(Field::LocalPlayers,p)||!read(obj(Object::GameInstance).address+static_cast<Address>(p.offset),snapshot_.localPlayers))return false;
        const auto& a=snapshot_.localPlayers;if(!cp::pointer(a.data)||a.num<1||a.num>4||a.max<a.num||a.max>4)return fail(Status::BadArray);
        return objectValue(p.inner,a.data,value)&&dynamicObject(Object::LocalPlayer,value,Class::LocalPlayer)&&objectClass(Object::LocalPlayer,Class::Player);}
    bool viewTargets(){auto& current=prop(Field::ViewTarget);auto& pending=prop(Field::PendingViewTarget);auto& target=prop(Field::Target);
        if(!property(Field::ViewTarget,current)||!property(Field::PendingViewTarget,pending)||!property(Field::Target,target)||!property(Field::TargetPlayerState,prop(Field::TargetPlayerState)))return false;
        const auto manager=obj(Object::Manager).address;
        if(!objectValue(target.address,manager+static_cast<Address>(current.offset),snapshot_.currentTarget)||
            !objectValue(target.address,manager+static_cast<Address>(pending.offset),snapshot_.pendingTarget))return false;
        const auto& state=prop(Field::TargetPlayerState);
        if(!objectValue(state.address,manager+static_cast<Address>(current.offset+state.offset),snapshot_.currentPlayerState)||
            !objectValue(state.address,manager+static_cast<Address>(pending.offset+state.offset),snapshot_.pendingPlayerState)||
            snapshot_.currentPlayerState||snapshot_.pendingPlayerState)return fail(Status::UnsupportedViewImplementation);
        snapshot_.selectedTarget=snapshot_.pendingTarget?snapshot_.pendingTarget:snapshot_.currentTarget;
        return snapshot_.selectedTarget==context_.cameraActor.address||fail(Status::WrongViewTarget);}
};
} // namespace zonefpv::camera_view
