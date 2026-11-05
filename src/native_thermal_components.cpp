#include "native_thermal_components.h"
#include "../tools/thermal-material/prototype/native/ue4ss_holder_profile.h"
#include <bitset>
#include <cstring>
#include <utility>

namespace zonefpv::thermal_components {
namespace {
bool extinctSlot(Address acquired,Address observed,std::int32_t serial,const std::array<unsigned char,24>& item)noexcept{
    if(serial<0||serial>0x3fffffff)return false;
    // A free slot must also have invalidated the acquired positive weak
    // serial and cleared the entire item. A null pointer alone is insufficient
    // evidence of retirement, including any partially reset item.
    return observed?cp::pointer(observed)&&observed!=acquired:item==std::array<unsigned char,24>{};
}
enum class Extra { ProcessEvent, Property, BoolOffset, BoolMask, ObjectClass,
    BoolType, IntType, ByteType, ObjectType, EnumType, EnumClass, EnumUnderlying,
    EnumNames, StrType, GameThread, FunctionNativeRef, ArrayType, ArrayInner, ObjectPtrType, OwnerToField, Struct, StructSize, ScriptStructClass, StructType, ObjectValue, Count };
struct Export {Extra role;const char* name;std::uint32_t rva;std::array<unsigned char,32> bytes;};
// PROFILE_GENERATED_BEGIN
constexpr std::array<Export,16> exports{{
    {Extra::ProcessEvent,"?ProcessEvent@UObject@Unreal@RC@@QEAAXPEAVUFunction@23@PEAX@Z",0x3647c0,{{0x48,0x89,0x5c,0x24,0x10,0x48,0x89,0x74,0x24,0x18,0x57,0x48,0x83,0xec,0x40,0x49,0x8b,0xf8,0x48,0x8b,0xf2,0x48,0x8b,0xd9,0x44,0x8b,0x0d,0xd5,0xe3,0xc0,0x00,0x65}}},
    {Extra::Property,"?GetPropertyByNameInChain@UObject@Unreal@RC@@QEAAPEAVFProperty@23@PEB_W@Z",0x360760,{{0x40,0x53,0x48,0x83,0xec,0x20,0x33,0xc0,0x48,0x8b,0xd9,0x38,0x05,0x97,0x60,0xc0,0x00,0x48,0x89,0x44,0x24,0x40,0x74,0x11,0x41,0xb8,0x01,0x00,0x00,0x00,0x48,0x8d}}},
    {Extra::BoolOffset,"?GetByteOffset@FBoolProperty@Unreal@RC@@QEAAAEAEXZ",0x3ab290,{{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0x15,0x79,0xbc,0x00,0x65,0x48,0x8b,0x04,0x25,0x58,0x00,0x00,0x00,0xb9,0x70,0x01,0x00,0x00,0x48,0x8b,0x04}}},
    {Extra::BoolMask,"?GetFieldMask@FBoolProperty@Unreal@RC@@QEAAAEAEXZ",0x3ab390,{{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0x15,0x78,0xbc,0x00,0x65,0x48,0x8b,0x04,0x25,0x58,0x00,0x00,0x00,0xb9,0x70,0x01,0x00,0x00,0x48,0x8b,0x04}}},
    {Extra::ObjectClass,"?GetPropertyClass@FObjectPropertyBase@Unreal@RC@@QEAAAEAV?$TObjectPtr@VUClass@Unreal@RC@@@23@XZ",0x3944c0,{{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0xe5,0xe6,0xbd,0x00,0x65,0x48,0x8b,0x04,0x25,0x58,0x00,0x00,0x00,0xb9,0x70,0x01,0x00,0x00,0x48,0x8b,0x04}}},
    {Extra::BoolType,"?StaticClassPtr@FBoolProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ",0x366890,{{0x48,0x8d,0x05,0xf9,0x13,0xc0,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x8d,0x05,0xe1,0x14,0xc0,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc}}},
    {Extra::IntType,"?StaticClassPtr@FIntProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ",0x366940,{{0x48,0x8d,0x05,0x71,0x14,0xc0,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x8d,0x05,0xe9,0x34,0xc0,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc}}},
    {Extra::ByteType,"?StaticClassPtr@FByteProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ",0x3668a0,{{0x48,0x8d,0x05,0xe1,0x14,0xc0,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x8d,0x05,0x51,0x20,0xc0,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc}}},
    {Extra::ObjectType,"?StaticClassPtr@FObjectProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ",0x3669d0,{{0x48,0x8d,0x05,0xb1,0x0b,0xc0,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x8d,0x05,0xb1,0x0b,0xc0,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc}}},
    {Extra::EnumType,"?StaticClassPtr@FEnumProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ",0x3b3040,{{0x48,0x8d,0x05,0x31,0x52,0xbb,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x83,0xec,0x28,0x8b,0x0d,0x5a,0xfb,0xbb,0x00,0x65,0x48,0x8b,0x04,0x25,0x58}}},
    {Extra::EnumClass,"?GetEnum@FEnumProperty@Unreal@RC@@QEAAAEAV?$TObjectPtr@VUEnum@Unreal@RC@@@23@XZ",0x3b2d80,{{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0x25,0xfe,0xbb,0x00,0x65,0x48,0x8b,0x04,0x25,0x58,0x00,0x00,0x00,0xb9,0x70,0x01,0x00,0x00,0x48,0x8b,0x04}}},
    {Extra::EnumUnderlying,"?GetUnderlyingProp@FEnumProperty@Unreal@RC@@QEAAAEAPEAVFNumericProperty@23@XZ",0x3b2e80,{{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0x25,0xfd,0xbb,0x00,0x65,0x48,0x8b,0x04,0x25,0x58,0x00,0x00,0x00,0xb9,0x70,0x01,0x00,0x00,0x48,0x8b,0x04}}},
    {Extra::EnumNames,"?GetNames416@UEnum@Unreal@RC@@AEAAAEAV?$TArray@U?$TTuple@VFName@Unreal@RC@@_J@Unreal@RC@@V?$TSizedDefaultAllocator@$0CA@@23@@23@XZ",0x3a8fa0,{{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0x05,0x9c,0xbc,0x00,0x65,0x48,0x8b,0x04,0x25,0x58,0x00,0x00,0x00,0xb9,0x70,0x01,0x00,0x00,0x48,0x8b,0x04}}},
    {Extra::StrType,"?StaticClassPtr@FStrProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ",0x3a5c90,{{0x48,0x8d,0x05,0x89,0x42,0xbc,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x89,0x5c,0x24,0x10,0x48,0x89,0x6c,0x24,0x18,0x48,0x89,0x74,0x24,0x20,0x57}}},
    {Extra::GameThread,"?IsInGameThreadRaw@Unreal@RC@@YA_NXZ",0x39f860,{{0x40,0x53,0x48,0x83,0xec,0x20,0x80,0x3d,0x31,0x7f,0xbc,0x00,0x00,0x74,0x17,0x8b,0x1d,0x2b,0x7f,0xbc,0x00,0xe8,0x3f,0x80,0x5c,0x00,0x3b,0xc3,0x75,0x08,0xb0,0x01}}},
    {Extra::FunctionNativeRef,"?GetFunc@UFunction@Unreal@RC@@QEAAAEAPEAV?$function@$$A6AXPEAVUObject@Unreal@RC@@AEAUFFrame@23@PEAX@Z@std@@XZ",0x27de20,{{0xe9,0x4b,0x83,0x13,0x00,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x89,0x5c,0x24,0x10,0x57,0x48,0x83,0xec,0x60,0x48,0x8b,0xd9,0x33,0xff,0x0f}}},
}};
constexpr std::array<cr::GameByteProfile,10> thunks{{
    {0x549b734,{{0x56,0x48,0x83,0xec,0x20,0x4c,0x89,0xc6,0x48,0x8b,0x42,0x20,0x48,0x83,0xf8,0x01,0x48,0x83,0xd8,0xff,0x48,0x89,0x42,0x20,0x48,0x8b,0x01,0xff,0x90,0xd8,0x07,0x00}}},
    {0x11e66dc,{{0x56,0x57,0x53,0x48,0x83,0xec,0x30,0x4c,0x89,0xc6,0x48,0x89,0xd3,0x48,0x89,0xcf,0x48,0x8b,0x05,0xcd,0x53,0xcb,0x08,0x48,0x31,0xe0,0x48,0x89,0x44,0x24,0x28,0xc7}}},
    {0x11e6bd2,{{0x56,0x57,0x48,0x83,0xec,0x48,0x48,0x89,0xd7,0x48,0x89,0xce,0x48,0x8b,0x05,0xdb,0x4e,0xcb,0x08,0x48,0x31,0xe0,0x48,0x89,0x44,0x24,0x40,0xc7,0x44,0x24,0x3c,0x00}}},
    {0x11e6d46,{{0x56,0x57,0x48,0x83,0xec,0x48,0x48,0x89,0xd7,0x48,0x89,0xce,0x48,0x8b,0x05,0x67,0x4d,0xcb,0x08,0x48,0x31,0xe0,0x48,0x89,0x44,0x24,0x40,0xc7,0x44,0x24,0x3c,0x00}}},
    {0x11e6a38,{{0x56,0x57,0x48,0x83,0xec,0x38,0x48,0x89,0xd7,0x48,0x89,0xce,0x48,0x8b,0x05,0x75,0x50,0xcb,0x08,0x48,0x31,0xe0,0x48,0x89,0x44,0x24,0x30,0xc7,0x44,0x24,0x2c,0x00}}},
    {0x549e39a,{{0x56,0x57,0x48,0x83,0xec,0x38,0x48,0x89,0xd7,0x48,0x89,0xce,0x48,0x8b,0x05,0x13,0xd7,0x9f,0x04,0x48,0x31,0xe0,0x48,0x89,0x44,0x24,0x30,0xc6,0x44,0x24,0x2f,0x00}}},
    {0x55b823e,{{0x48,0x8b,0x42,0x20,0x48,0x83,0xf8,0x01,0x48,0x83,0xd8,0xff,0x48,0x89,0x42,0x20,0x48,0x8b,0x81,0x98,0x00,0x00,0x00,0x49,0x89,0x00,0xc3,0xcc,0x48,0x8b,0x42,0x20}}},
    {0x54a33e4,{{0x48,0x8b,0x42,0x20,0x48,0x83,0xf8,0x01,0x48,0x83,0xd8,0xff,0x48,0x89,0x42,0x20,0x48,0x8b,0x81,0xb8,0x00,0x00,0x00,0x49,0x89,0x00,0xc3,0xcc,0x48,0x8b,0x42,0x20}}},
    {0x206270c,{{0x48,0x8b,0x42,0x20,0x48,0x83,0xf8,0x01,0x48,0x83,0xd8,0xff,0x48,0x89,0x42,0x20,0x48,0x8b,0x81,0xc0,0x01,0x00,0x00,0x49,0x89,0x00,0xc3,0xcc,0x48,0x8b,0x81,0x30}}},
    {0x5804ee8,{{0x56,0x57,0x48,0x83,0xec,0x38,0x4c,0x89,0xc6,0x48,0x89,0xd7,0x48,0x8b,0x05,0xc5,0x6b,0x69,0x04,0x48,0x31,0xe0,0x48,0x89,0x44,0x24,0x30,0x0f,0x57,0xc0,0x0f,0x29}}},
}};
const auto& componentThunks(const cr::Bindings& b){return b.updated()?thermal_updated::componentThunks:thunks;}
constexpr std::array<std::uint32_t,6> typeStorageRvas{{0xf67c90,0xf67db8,0xf67d88,0xf67588,0xf68278,0xf69f20}};
// PROFILE_GENERATED_END
constexpr Export borrow(Extra e,holder_native::Entry h){const auto& p=holder_native::entries[static_cast<std::size_t>(h)];return {e,p.name,p.rva,p.bytes};}
constexpr std::array<Export,4> arrayExports{{borrow(Extra::ArrayType,holder_native::Entry::ArrayType),borrow(Extra::ArrayInner,holder_native::Entry::Inner),borrow(Extra::ObjectPtrType,holder_native::Entry::ObjectPtrType),borrow(Extra::OwnerToField,holder_native::Entry::OwnerToField)}};
constexpr std::array<Export,5> structExports{{
{Extra::ObjectValue,"?GetObjectPropertyValue@FObjectPropertyBase@Unreal@RC@@QEBAPEAVUObject@23@PEBX@Z",0x394410,{0x48,0x89,0x5c,0x24,0x10,0x57,0x48,0x83,0xec,0x40,0x48,0x8b,0xfa,0x48,0x8b,0xd9,0x44,0x8b,0x05,0x8d,0xe7,0xbd,0x00,0x65,0x48,0x8b,0x04,0x25,0x58,0x00,0x00,0x00}},
{Extra::Struct,"?GetStruct@FStructProperty@Unreal@RC@@QEBAAEBV?$TObjectPtr@VUScriptStruct@Unreal@RC@@@23@XZ",0x3a24e0,{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0xc5,0x06,0xbd,0x00,0x65,0x48,0x8b,0x04,0x25,0x58,0x00,0x00,0x00,0xb9,0x70,0x01,0x00,0x00,0x48,0x8b,0x04}},
{Extra::StructSize,"?GetPropertiesSize@UStruct@Unreal@RC@@QEAAAEAHXZ",0x37db50,{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0x55,0x50,0xbf,0x00,0x65,0x48,0x8b,0x04,0x25,0x58,0x00,0x00,0x00,0xb9,0x70,0x01,0x00,0x00,0x48,0x8b,0x04}},
{Extra::ScriptStructClass,"?StaticClass@UScriptStruct@Unreal@RC@@SAPEAVUClass@23@XZ",0x3e8140,{0x48,0x89,0x5c,0x24,0x08,0x48,0x89,0x7c,0x24,0x10,0x55,0x48,0x8d,0xac,0x24,0x10,0xfc,0xff,0xff,0x48,0x81,0xec,0xf0,0x04,0x00,0x00,0x48,0x8b,0x05,0xdf,0x27,0xb0}},
{Extra::StructType,"?StaticClassPtr@FStructProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ",0x366a40,{0x48,0x8d,0x05,0xd1,0x0e,0xc0,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x8d,0x05,0x71,0x13,0xc0,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc}},
}};

enum class Class { Primitive, Scene, Component, Actor, Material, System, Enum, Level, World, Mesh, SkeletalComponent, SkinnedComponent, SkeletalMesh, SkinnedAsset, Pawn, Controller, Agent, Count };
enum class Package { Engine, Core, Game, Count };
constexpr std::array<const wchar_t*,17> classNames{{L"PrimitiveComponent",L"SceneComponent",L"ActorComponent",L"Actor",L"MaterialInterface",L"KismetSystemLibrary",L"ERendererStencilMask",L"Level",L"World",L"MeshComponent",L"SkeletalMeshComponent",L"SkinnedMeshComponent",L"SkeletalMesh",L"SkinnedAsset",L"Pawn",L"Controller",L"Agent"}};
constexpr std::array<const wchar_t*,17> classPaths{{L"/Script/Engine.PrimitiveComponent",L"/Script/Engine.SceneComponent",L"/Script/Engine.ActorComponent",L"/Script/Engine.Actor",L"/Script/Engine.MaterialInterface",L"/Script/Engine.KismetSystemLibrary",L"/Script/Engine.ERendererStencilMask",L"/Script/Engine.Level",L"/Script/Engine.World",L"/Script/Engine.MeshComponent",L"/Script/Engine.SkeletalMeshComponent",L"/Script/Engine.SkinnedMeshComponent",L"/Script/Engine.SkeletalMesh",L"/Script/Engine.SkinnedAsset",L"/Script/Engine.Pawn",L"/Script/Engine.Controller",L"/Script/Stalker2.Agent"}};
enum class Method { Num, GetMaterial, SetMaterial, SetDepth, SetStencil, SetMask, Owner, Parent, Root, Console, Count };
enum class Type { Bool, Int, Byte, Object, Enum, String, Array, Struct, ObjectPtr, Count };
constexpr std::size_t requiredTypes=8;
struct ParamSpec {const wchar_t* name;Type type;std::uint16_t offset,size;std::uint64_t flags;Class objectClass;};
struct MethodSpec {const wchar_t* path;const wchar_t* name;Class owner;std::uint32_t flags;std::uint16_t size,returnOffset,count;std::array<ParamSpec,2> params;};
// Exact FProperty flags from the pinned target metadata, separated by the
// parameter's reflected type and role. Equality below remains authoritative.
constexpr std::uint64_t scalarInputFlags=0x0018001040000280ull,scalarReturnFlags=0x0018001040000780ull;
constexpr std::uint64_t objectInputFlags=0x0018001000000280ull,objectReturnFlags=0x0018001000000780ull;
constexpr std::uint64_t referenceReturnFlags=0x0018001000080788ull,stringInputFlags=0x0018000000000280ull;
constexpr ParamSpec emptyParam{nullptr,Type::Int,0,0,0,Class::Primitive};
constexpr std::array<MethodSpec,10> specs{{
    {L"/Script/Engine.PrimitiveComponent:GetNumMaterials",L"GetNumMaterials",Class::Primitive,0x54020402,4,0,1,{{{L"ReturnValue",Type::Int,0,4,scalarReturnFlags,Class::Primitive},emptyParam}}},
    {L"/Script/Engine.PrimitiveComponent:GetMaterial",L"GetMaterial",Class::Primitive,0x54020402,16,8,2,{{{L"ElementIndex",Type::Int,0,4,scalarInputFlags,Class::Primitive},{L"ReturnValue",Type::Object,8,8,objectReturnFlags,Class::Material}}}},
    {L"/Script/Engine.PrimitiveComponent:SetMaterial",L"SetMaterial",Class::Primitive,0x04020402,16,0xffff,2,{{{L"ElementIndex",Type::Int,0,4,scalarInputFlags,Class::Primitive},{L"Material",Type::Object,8,8,objectInputFlags,Class::Material}}}},
    {L"/Script/Engine.PrimitiveComponent:SetRenderCustomDepth",L"SetRenderCustomDepth",Class::Primitive,0x04020403,1,0xffff,1,{{{L"bValue",Type::Bool,0,1,scalarInputFlags,Class::Primitive},emptyParam}}},
    {L"/Script/Engine.PrimitiveComponent:SetCustomDepthStencilValue",L"SetCustomDepthStencilValue",Class::Primitive,0x04020403,4,0xffff,1,{{{L"Value",Type::Int,0,4,scalarInputFlags,Class::Primitive},emptyParam}}},
    {L"/Script/Engine.PrimitiveComponent:SetCustomDepthStencilWriteMask",L"SetCustomDepthStencilWriteMask",Class::Primitive,0x04020403,1,0xffff,1,{{{L"WriteMaskBit",Type::Enum,0,1,scalarInputFlags,Class::Primitive},emptyParam}}},
    {L"/Script/Engine.ActorComponent:GetOwner",L"GetOwner",Class::Component,0x54020403,8,0,1,{{{L"ReturnValue",Type::Object,0,8,objectReturnFlags,Class::Actor},emptyParam}}},
    {L"/Script/Engine.SceneComponent:GetAttachParent",L"GetAttachParent",Class::Scene,0x54020403,8,0,1,{{{L"ReturnValue",Type::Object,0,8,referenceReturnFlags,Class::Scene},emptyParam}}},
    {L"/Script/Engine.Actor:K2_GetRootComponent",L"K2_GetRootComponent",Class::Actor,0x54020403,8,0,1,{{{L"ReturnValue",Type::Object,0,8,referenceReturnFlags,Class::Scene},emptyParam}}},
    // Console's UHT signature/profile is frozen below with the other methods.
    {L"/Script/Engine.KismetSystemLibrary:GetConsoleVariableIntValue",L"GetConsoleVariableIntValue",Class::System,0x04022403,20,16,2,{{{L"VariableName",Type::String,0,16,stringInputFlags,Class::Primitive},{L"ReturnValue",Type::Int,16,4,scalarReturnFlags,Class::Primitive}}}}
}};
constexpr std::array<const wchar_t*,3> fieldNames{{L"bRenderCustomDepth",L"CustomDepthStencilValue",L"CustomDepthStencilWriteMask"}};
constexpr std::array<const wchar_t*,10> enumNames{{L"ERendererStencilMask::ERSM_Default",L"ERendererStencilMask::ERSM_255",L"ERendererStencilMask::ERSM_1",L"ERendererStencilMask::ERSM_2",L"ERendererStencilMask::ERSM_4",L"ERendererStencilMask::ERSM_8",L"ERendererStencilMask::ERSM_16",L"ERendererStencilMask::ERSM_32",L"ERendererStencilMask::ERSM_64",L"ERendererStencilMask::ERSM_128"}};
struct Mark {Address at=0;std::uint64_t value=0;std::uint8_t size=0;};
struct Marks {std::array<Mark,112> cells{};std::size_t count=0;};
struct Function {cp::Identity identity{};Marks marks{};};
struct Property {Address address=0;std::int32_t offset=0;std::uint8_t byteOffset=0,mask=0;Marks marks{};};
struct RootRecord {RootToken token{};std::uint64_t generation=0;cp::Identity actor{},root{},world{};bool retired=false;};
struct Record {Token token{};RootToken rootToken{};std::uint64_t generation=0;cp::Identity component{},actor{},root{},world{},level{},controller{},selectedPlayerController{};Address actorOuter=0,controllerCell=0;Marks agentClassChain{};std::array<cp::Identity,16> path{};std::array<Address,16> outers{};std::array<std::uint8_t,16> outerAncestors{};std::size_t count=0;bool retired=false;};
// Initial acquisition may observe an otherwise qualified UObject whose weak
// serial has never been requested. These observations are local to capture;
// no token, writer or saved restoration record accepts a zero serial.
struct CaptureObservation {std::array<cp::Identity,20> objects{};std::array<std::uint32_t,20> flags{};std::array<Marks,20> classes{};std::size_t count=0;};
struct ArrayWitness {Address header=0,data=0,cell=0,value=0;std::int32_t count=0,max=0;};
struct OverrideWitness {ArrayWitness override{},materials{};cp::Identity asset{};Address skeletalCell=0,skinnedCell=0,skeletalValue=0,skinnedValue=0;std::uint32_t assetFlags=0;bool fallback=false;};
struct PackageCapsule {cp::Identity member{},package{};Address memberOuter=0,packageOuter=0;};
bool null(const cp::Identity& id){return id==cp::Identity{};}
// Pinned Shipping FUObjectArray serial primitive; full .pdata body and its
// GUObjectArray caller/initial counter are recorded in native-serial-primitive.json.
// The normal path only increments the master counter and CASes a zero item
// serial. The exceptional diagnostic branch is excluded by the counter guard.
constexpr Address sourceSerialRva=0x432e7cc;
constexpr std::array<unsigned char,109> sourceSerialBytes{{
    0x56,0x57,0x48,0x83,0xec,0x28,0x39,0x51,0x24,0x7e,0x46,0x0f,0xb7,0xc2,0x4c,0x8b,0x41,0x10,0xc1,0xea,0x10,0x48,0x8d,0x3c,0x40,0xc1,0xe7,0x03,0x49,0x03,0x3c,0xd0,0x8b,0x47,0x10,0x85,0xc0,0x74,0x07,0x48,0x83,0xc4,0x28,0x5f,0x5e,0xc3,0xb8,0x01,0x00,0x00,0x00,0xf0,0x0f,0xc1,0x81,0xb0,0x00,0x00,0x00,0x8d,0x70,0x01,0x3d,0xe7,0x03,0x00,0x00,0x7e,0x10,0x31,0xc0,0xf0,0x0f,0xb1,0x77,0x10,0x0f,0x44,0xc6,0xeb,0xd6,0x31,0xff,0xeb,0xcb,0x48,0x8d,0x0d,0x4c,0x77,0xdb,0x05,0x48,0x8d,0x15,0xc1,0xf9,0xdb,0x03,0x41,0x89,0xf0,0xe8,0xbd,0x44,0xbb,0xfe,0xeb,0xd8
}};
// Complete .pdata function called by the pinned SetRenderCustomDepth exec
// at11e6e88 (mov rcx,rsi; call a3548). Windows x64 void(UActorComponent*).
// This is the engine's render-state dirty helper, not a property store: unlike
// a false/true depth pulse it cannot strand the component with depth disabled.
constexpr std::uint32_t renderDirtyRva=0xa3548,renderDirtyCallsiteRva=0x11e6e88;
constexpr std::array<unsigned char,100> renderDirtyBytes{{
    0x56,0x48,0x83,0xec,0x20,0x48,0x89,0xce,0x8a,0x81,0x90,0x00,0x00,0x00,0x89,0xc1,
    0xf6,0xd1,0xf6,0xc1,0x03,0x75,0x32,0x84,0xc0,0x78,0x24,0x0c,0x80,0x88,0x86,0x90,
    0x00,0x00,0x00,0x48,0x89,0xf1,0xe8,0x39,0x00,0x00,0x00,0x48,0x8d,0x0d,0x56,0x1e,
    0x19,0x0a,0x48,0x89,0xf2,0x48,0x83,0xc4,0x20,0x5e,0xe9,0x15,0xd9,0xfb,0xff,0x48,
    0x83,0xbe,0xa0,0x00,0x00,0x00,0x00,0x74,0x06,0x48,0x83,0xc4,0x20,0x5e,0xc3,0x48,
    0x89,0xf1,0xe8,0x89,0xb5,0x10,0x02,0x48,0x85,0xc0,0x75,0xed,0x8a,0x86,0x90,0x00,
    0x00,0x00,0xeb,0xb7
}};
constexpr std::array<unsigned char,8> renderDirtyCallsiteBytes{{0x48,0x89,0xf1,0xe8,0xb8,0xc6,0xeb,0xfe}};
#ifdef ZFPV_COMPONENT_TEST
// Injected fixture only; production always calls the exact pinned native ABI.
std::int32_t(*sourceSerialTest)(Address,std::int32_t)=nullptr;
void(*renderDirtyTest)(Address)=nullptr;
#endif
#ifdef _WIN32
bool renderDirtySeh(Address at,Address object){
    using Fn=void(__fastcall*)(void*);
    __try{reinterpret_cast<Fn>(at)(reinterpret_cast<void*>(object));return true;}
    __except(cr::getterExceptionFilter(GetExceptionCode())){return false;}
}
bool dispatchSeh(Address at,Address object,Address function,void* params){
    using Fn=void(__fastcall*)(void*,void*,void*);
    __try{reinterpret_cast<Fn>(at)(reinterpret_cast<void*>(object),reinterpret_cast<void*>(function),params);return true;}
    __except(cr::getterExceptionFilter(GetExceptionCode())){return false;}
}
#else
bool renderDirtySeh(Address at,Address object){reinterpret_cast<void(*)(void*)>(at)(reinterpret_cast<void*>(object));return true;}
bool dispatchSeh(Address at,Address object,Address function,void* params){reinterpret_cast<void(*)(void*,void*,void*)>(at)(reinterpret_cast<void*>(object),reinterpret_cast<void*>(function),params);return true;}
#endif
}
struct Bindings::Data {cr::Bindings base{};std::array<Address,static_cast<std::size_t>(Extra::Count)> extra{};};
BindingResult bindModules(cr::Memory memory,Address game,Address runtime,cr::Resolver resolver,void* user) noexcept {
    BindingResult out;
    try{
        const auto base=cr::bindModules(memory,game,runtime,resolver,user);
        if(!base.bindings.ready()||!base.bindings.ownerReady()||!resolver){out.status=Status::BadBinding;return out;}
        auto data=std::make_shared<Bindings::Data>();data->base=base.bindings;
        for(const auto& e:exports){Address at=resolver(user,runtime,e.name);std::array<unsigned char,32> bytes{};
            if(at!=runtime+e.rva||!cr::rawRead(memory,at,bytes.data(),bytes.size())||bytes!=e.bytes){out.status=Status::BadBinding;return out;}
            data->extra[static_cast<std::size_t>(e.role)]=at;
        }
        for(const auto& e:arrayExports){Address at=resolver(user,runtime,e.name);std::array<unsigned char,32> bytes{};if(at!=runtime+e.rva||!cr::rawRead(memory,at,bytes.data(),bytes.size())||bytes!=e.bytes){out.status=Status::BadBinding;return out;}data->extra[static_cast<std::size_t>(e.role)]=at;}
        for(const auto& e:structExports){Address at=resolver(user,runtime,e.name);std::array<unsigned char,32> bytes{};if(at!=runtime+e.rva||!cr::rawRead(memory,at,bytes.data(),bytes.size())||bytes!=e.bytes){out.status=Status::BadBinding;return out;}data->extra[static_cast<std::size_t>(e.role)]=at;}
        for(const auto& p:componentThunks(base.bindings)){std::array<unsigned char,32> bytes{};
            if(!cr::rawRead(memory,game+p.rva,bytes.data(),bytes.size())||bytes!=p.bytes){out.status=Status::BadBinding;return out;}}
        out.bindings.data_=std::move(data);out.status=Status::Pending;
    }catch(...){out.status=Status::BadBinding;}
    return out;
}
struct Provider::Impl {
    Bindings bindings;Ports ports;cr::Memory memory{};Context context{};
    std::atomic_flag busy=ATOMIC_FLAG_INIT;std::atomic<bool> reentered{false};Status status=Status::Unbound;
    std::size_t reads=0,calls=0,stage=0;bool ready=false,poisoned=false,readOnlyCapture=false,prepareShallowSerial=false,positiveSiblingOnly=false;
    std::array<cp::Identity,17> classes{};cp::Identity uclass{},ufunction{},packageClass{},enginePackage{},enumClass{},system{};
    std::array<PackageCapsule,static_cast<std::size_t>(Package::Count)> packages{};
    std::array<Address,9> types{};std::array<Function,10> functions{};std::array<Property,3> properties{};
    Marks catalog{};Property levelWorld{},overrides{},skeletalAsset{},skinnedAsset{},assetMaterials{},materialMember{},pawnController{};cp::Identity skeletalMaterial{},scriptStructClass{},gamePackage{};std::int32_t materialStride=0;Record closing{};std::bitset<256> enumValues{};std::uint8_t defaultMask=0;bool enumReady=false;
    std::array<Record,512> records{};std::array<RootRecord,128> roots{};std::size_t recordCount=0,rootCount=0;
    std::uint64_t nextToken=1;Address constructor=0;
    explicit Impl(Bindings b,Ports p):bindings(std::move(b)),ports(p){}
    Address extra(Extra e)const{return bindings.data_->extra[static_cast<std::size_t>(e)];}
    bool fail(Status value){status=value;return false;}
    bool passive(){
        if(status!=Status::Ready&&status!=Status::Pending)return false;
        if(reentered.load(std::memory_order_acquire))return fail(Status::Reentry);
        if(!context.epoch||!context.expectedEpoch||!context.expectedThread||!context.generation||!memory.thread||context.epoch->load(std::memory_order_acquire)!=context.expectedEpoch)return fail(Status::Context);
        std::uint64_t thread=0;try{thread=memory.thread(memory.user);}catch(...){return fail(Status::Context);}
        return thread==context.expectedThread&&context.epoch->load(std::memory_order_acquire)==context.expectedEpoch?true:fail(Status::Context);
    }
    bool scope(){
        if(!passive()||!ports.current)return fail(Status::Context);
        bool current=false;try{current=ports.current(ports.user,context);}catch(...){return fail(Status::Context);}
        return current&&passive()?true:fail(Status::Context);
    }
    bool start(const Context& c,cr::Memory m,bool cold=false){
        context=c;memory=m;reads=calls=0;closing={};reentered.store(false,std::memory_order_release);status=ready?Status::Ready:Status::Pending;
        if(poisoned)return fail(Status::Quarantined);
        if(!bindings.ready()||(!cold&&!ready))return fail(Status::Unbound);
        if(!cp::identity(c.world,true)||!cp::identity(c.selectedPlayerController,true)||!scope()||!live(c.selectedPlayerController,true))return fail(Status::Context);
        bool gt=false;if(!native(extra(Extra::GameThread),gt)||!gt)return fail(Status::Context);
        if(ready&&(!marks(catalog)||!packagesCurrent()))return false;
        return scope();
    }
    template<class T>bool read(Address at,T& out){
        if(!passive())return false;if(++reads>2048)return fail(Status::Budget);
        return cr::rawRead(memory,at,out)&&passive()?true:fail(Status::Read);
    }
    template<class R,class... A>bool native(Address at,R& result,A... args){
        if(!passive())return false;if(++calls>128)return fail(Status::Budget);
        if(!cr::callGetter(at,result,args...))return fail(Status::NativeCall);
        return passive();
    }
    template<class R,class... A>bool get(cr::Role role,R& result,A... args){
        const bool callback=role==cr::Role::World||role==cr::Role::FindObject;
        if(callback&&!scope())return false;
        return native(bindings.data_->base.getter(role),result,args...)&&(!callback||scope());
    }
    template<class T>bool mark(Marks* marks,Address at,const T& value){
        static_assert(sizeof(T)<=8);if(!marks)return true;
        if(marks->count==marks->cells.size())return fail(Status::Schema);
        Mark entry;entry.at=at;entry.size=sizeof(T);std::memcpy(&entry.value,&value,sizeof(T));marks->cells[marks->count++]=entry;return true;
    }
    template<class T>bool reference(cr::Role role,Address object,T& out,Marks* marks=nullptr){Address at=0;return get(role,at,object)&&read(at,out)&&mark(marks,at,out);}
    template<class T>bool reference(Extra e,Address object,T& out,Marks* marks=nullptr){Address at=0;return native(extra(e),at,object)&&read(at,out)&&mark(marks,at,out);}
    bool marks(const Marks& m){for(std::size_t i=0;i<m.count;++i){std::uint64_t value=0;if(!passive()||++reads>2048)return fail(Status::Budget);if(!cr::rawRead(memory,m.cells[i].at,&value,m.cells[i].size))return fail(Status::Read);if(value!=m.cells[i].value)return fail(Status::Schema);}return passive();}
    bool capture(Address object,cp::Identity& id,bool dynamic=false,std::uint32_t* headerFlags=nullptr){
        id={};std::uint32_t flags=0,itemFlags=0;std::int32_t count=0;Address chunks=0,chunk=0,actual=0;
        // Same pinned UObject header and24B item fields, read freshly as two
        // bounded spans. Extra item padding is ignored, never compared/adopted.
        std::array<unsigned char,32> header{};if(!cp::pointer(object))return fail(Status::Identity);if(!read(object,header))return false;
        std::memcpy(&id.vtable,header.data(),8);std::memcpy(&flags,header.data()+8,4);std::memcpy(&id.index,header.data()+12,4);std::memcpy(&id.klass,header.data()+16,8);std::memcpy(&id.name,header.data()+24,8);
        if((flags&(dynamic?0x18030u:0x18000u))||id.index<0)return fail(Status::Identity);
        if(!read(bindings.data_->base.objectCount(),count))return false;
        if(count<1||count>32000000||id.index>=count)return fail(Status::Identity);
        if(!read(bindings.data_->base.objectChunks(),chunks))return false;if(!cp::pointer(chunks))return fail(Status::Identity);
        if(!read(chunks+static_cast<Address>(id.index/65536)*8,chunk))return false;if(!cp::pointer(chunk))return fail(Status::Identity);
        const Address cell=chunk+static_cast<Address>(id.index%65536)*24;
        std::array<unsigned char,24> item{};if(!read(cell,item))return false;
        std::memcpy(&actual,item.data(),8);std::memcpy(&itemFlags,item.data()+8,4);std::memcpy(&id.serial,item.data()+16,4);
        if(actual!=object||(itemFlags&0x10200000u))return fail(Status::Identity);
        id.address=object;if(headerFlags)*headerFlags=flags;return cp::identity(id,dynamic)?true:fail(Status::Identity);
    }
    bool live(const cp::Identity& id,bool dynamic=false){cp::Identity now{};if(!capture(id.address,now,dynamic))return false;return now==id?true:fail(Status::Identity);}
    bool find(const wchar_t* path,Address& out){
        if(!get(cr::Role::FindObject,out,static_cast<const void*>(nullptr),static_cast<const void*>(nullptr),path,false,static_cast<const void*>(nullptr)))return false;
        return cp::pointer(out)?true:fail(Status::Schema);
    }
    bool findOwned(const cp::Identity& klass,const cp::Identity& owner,const wchar_t* name,Address& out){
        // The pinned public lookup supports an explicit class/owner/simple
        // name route. Its visitor alone does not prove exact physical Outer
        // or full FName equality; the caller retains those checks below.
        if(!live(klass)||!live(owner)||!get(cr::Role::FindObject,out,reinterpret_cast<const void*>(klass.address),reinterpret_cast<const void*>(owner.address),name,true,static_cast<const void*>(nullptr)))return false;
        if(!cp::pointer(out))return fail(Status::Schema);
        return live(klass)&&live(owner);
    }
    bool packageCurrent(const PackageCapsule& value){
        Address owner=0,root=0;
        return live(value.member)&&live(value.package)&&read(value.memberOuter,owner)&&owner==value.package.address&&
            read(value.packageOuter,root)&&!root?true:fail(Status::Schema);
    }
    bool packagesCurrent(){
        bool any=false;for(const auto& value:packages)if(value.member.address){any=true;if(!packageCurrent(value))return false;}
        return !any||(live(uclass)&&live(packageClass));
    }
    bool package(Package which,Address& out){
        // FindObject5 parses a dotted object path, not a package-only path.
        // Recover only these fixed packages through their exact native class
        // member and the already-pinned Outer reference getter. The capsule
        // keeps both identities and both reference cells immutable.
        constexpr std::array<const wchar_t*,3> paths{{L"/Script/Engine.PrimitiveComponent",L"/Script/CoreUObject.ScriptStruct",L"/Script/Stalker2.Agent"}};
        constexpr std::array<const wchar_t*,3> members{{L"PrimitiveComponent",L"ScriptStruct",L"Agent"}};
        constexpr std::array<const wchar_t*,3> names{{L"/Script/Engine",L"/Script/CoreUObject",L"/Script/Stalker2"}};
        const auto index=static_cast<std::size_t>(which);if(index>=paths.size())return fail(Status::Schema);
        PackageCapsule value;Address member=0,owner=0,root=0;std::uint64_t expected=0;
        if(!find(paths[index],member)||!capture(member,value.member)||value.member.klass!=uclass.address||
            !literal(members[index],expected)||value.member.name!=expected||!get(cr::Role::Outer,value.memberOuter,member)||
            !read(value.memberOuter,owner)||!capture(owner,value.package)||value.package.klass!=packageClass.address||
            !literal(names[index],expected)||value.package.name!=expected||!get(cr::Role::Outer,value.packageOuter,owner)||
            !read(value.packageOuter,root)||root)return fail(Status::Schema);
        const auto& prior=packages[index];
        if(prior.member.address&&(prior.member!=value.member||prior.package!=value.package||prior.memberOuter!=value.memberOuter||prior.packageOuter!=value.packageOuter))return fail(Status::Schema);
        if(!scope()||!packageCurrent(value)||!live(uclass)||!live(packageClass))return false;
        packages[index]=value;out=value.package.address;return true;
    }
    bool literalWord(const wchar_t* text,std::uint64_t& out){
        std::uint8_t initialized=0;Address actual=0;
        if(!read(bindings.data_->base.runtime()+camera_owner::constructorReadyRva,initialized)||initialized!=1||!read(bindings.data_->base.runtime()+camera_owner::constructorPointerRva,actual)||!cp::codePointer(actual)||(constructor&&constructor!=actual))return fail(Status::Schema);
        constructor=actual;camera_owner::NameStorage storage{};void* returned=nullptr;
        if(!native(bindings.data_->base.ownerGetter(camera_owner::Role::NameFindConstructor),returned,&storage,text,std::int32_t{0},static_cast<void*>(nullptr))||returned!=&storage)return fail(Status::Schema);
        out=camera_owner::word(storage);return static_cast<std::uint32_t>(out)!=0?true:fail(Status::Schema);
    }
    bool literal(const wchar_t* text,std::uint64_t& out){return literalWord(text,out)&&camera_owner::plain(out)?true:fail(Status::Schema);}
    bool enumLiteral(std::size_t index,std::uint64_t& out){
        // FName parses the fixed decimal suffix as Number=suffix+1. This
        // exception belongs only to these ten independently observed literals.
        constexpr std::array<std::uint32_t,10> numbers{{0,256,2,3,5,9,17,33,65,129}};
        return index<numbers.size()&&literalWord(enumNames[index],out)&&static_cast<std::uint32_t>(out>>32)==numbers[index]?true:fail(Status::Schema);
    }
    bool name(Address field,std::uint64_t& out,Marks* m){return reference(cr::Role::FieldName,field,out,m);}
    bool qualified(const cp::Identity& object,const wchar_t* expected,const cp::Identity& expectedClass){
        std::uint64_t word=0;Address outer=0;
        return object.klass==expectedClass.address&&literal(expected,word)&&object.name==word&&reference(cr::Role::Outer,object.address,outer,&catalog)&&outer==enginePackage.address?true:fail(Status::Schema);
    }
    bool ancestor(Class from,const wchar_t* expected,cp::Identity& out){
        // The live native Primitive->Scene->ActorComponent chain supplies
        // these two classes without another global name lookup. Retain the
        // actual SuperStruct reference cell and close it after callbacks.
        const auto parent=classes[static_cast<std::size_t>(from)];Address at=0;cp::Identity candidate{};
        if(!marks(catalog)||!packagesCurrent()||!live(parent)||!live(uclass)||!reference(cr::Role::SuperStruct,parent.address,at,&catalog))return false;
        if(!capture(at,candidate)||!qualified(candidate,expected,uclass))return fail(Status::Schema);
        if(!scope()||!live(parent)||!live(candidate)||!marks(catalog)||!packagesCurrent())return false;
        out=candidate;return true;
    }
    bool isA(const cp::Identity& object,Class wanted,Marks* chain=nullptr){
        Address at=object.klass;std::array<Address,32> seen{};
        for(std::size_t i=0;at&&i<seen.size();++i){for(std::size_t j=0;j<i;++j)if(seen[j]==at)return fail(Status::Schema);seen[i]=at;cp::Identity klass{};if(!capture(at,klass))return false;
            if(chain&&(!mark(chain,at,klass.vtable)||!mark(chain,at+0xc,klass.index)||!mark(chain,at+0x10,klass.klass)||!mark(chain,at+0x18,klass.name)))return false;
            if(klass==classes[static_cast<std::size_t>(wanted)])return true;if(!reference(cr::Role::SuperStruct,at,at,chain))return false;}
        return fail(Status::Schema);
    }
    bool owner(Address field,Address expected,Marks* m){
        Address variant=0,actual=0;bool object=false;
        if(!get(cr::Role::FieldOwner,variant,field)||!get(cr::Role::OwnerIsObject,object,variant)||!object||!get(cr::Role::OwnerToObject,actual,variant)||actual!=expected)return fail(Status::Schema);
        // FieldVariant storage representation is read through its real getters,
        // not decoded as a tagged pointer or assigned a guessed bit position.
        std::uint64_t word=0;return read(variant,word)&&mark(m,variant,word);
    }
    bool objectType(Address field,Marks& m){
        Address actual=0;if(!reference(cr::Role::FieldClass,field,actual,&m))return false;
        if(actual==types[static_cast<std::size_t>(Type::Object)])return true;
        Address storage=0,kind=0,stored=0;std::uint64_t n=0,expected=0;
        if(!native(extra(Extra::ObjectPtrType),storage)||storage!=bindings.data_->base.runtime()+0xf67570||!get(cr::Role::ToFieldClass,kind,storage)||actual!=kind||!cp::pointer(kind)||!reference(cr::Role::TypeName,kind,n,&m)||!literal(L"ObjectPtrProperty",expected)||n!=expected||!read(storage,stored)||stored!=kind||!mark(&m,storage,stored))return fail(Status::Schema);
        types[static_cast<std::size_t>(Type::ObjectPtr)]=kind;return true;
    }
    bool storedProperty(Address ownerAddress,const wchar_t* text,Type kind,std::int32_t width,Property& p){
        std::uint64_t n=0,expected=0;std::int32_t dim=0,size=0,ownerSize=0;
        if(!native(extra(Extra::Property),p.address,ownerAddress,text)||!cp::pointer(p.address)||!owner(p.address,ownerAddress,&p.marks)||!name(p.address,n,&p.marks)||!literal(text,expected)||n!=expected||!reference(cr::Role::ArrayDim,p.address,dim,&p.marks)||dim!=1||!reference(cr::Role::ElementSize,p.address,size,&p.marks)||size!=width||!reference(cr::Role::PropertyOffset,p.address,p.offset,&p.marks)||!reference(Extra::StructSize,ownerAddress,ownerSize,&p.marks)||ownerSize<width||ownerSize>1048576||p.offset<0||p.offset>ownerSize-width)return fail(Status::Schema);
        return kind==Type::Object?objectType(p.address,p.marks):type(p.address,kind,&p.marks);
    }
    bool storedObject(Class ownerClass,const wchar_t* text,Class declared,Property& p){
        Address actual=0;return storedProperty(classes[static_cast<std::size_t>(ownerClass)].address,text,Type::Object,8,p)&&reference(Extra::ObjectClass,p.address,actual,&p.marks)&&actual==classes[static_cast<std::size_t>(declared)].address&&marks(p.marks)?true:fail(Status::Schema);
    }
    bool innerOwner(Address inner,Address field,Marks& m){
        Address variant=0,actual=0;bool object=true;std::uint64_t word=0;
        return get(cr::Role::FieldOwner,variant,inner)&&get(cr::Role::OwnerIsObject,object,variant)&&!object&&native(extra(Extra::OwnerToField),actual,variant)&&actual==field&&read(variant,word)&&mark(&m,variant,word)?true:fail(Status::Schema);
    }
    bool skeletalStruct(){
        Address meta=0,found=0,structure=0,outer=0,core=0;std::uint64_t n=0;std::int32_t size=0;Marks sizeMarks{};
        if(!native(extra(Extra::ScriptStructClass),meta)||!find(L"/Script/CoreUObject.ScriptStruct",found)||found!=meta||!capture(meta,scriptStructClass)||scriptStructClass.klass!=uclass.address||!literal(L"ScriptStruct",n)||scriptStructClass.name!=n||!reference(cr::Role::Outer,meta,outer,&catalog)||!package(Package::Core,core)||outer!=core||!findOwned(scriptStructClass,enginePackage,L"SkeletalMaterial",structure)||!capture(structure,skeletalMaterial)||!qualified(skeletalMaterial,L"SkeletalMaterial",scriptStructClass)||!reference(Extra::StructSize,structure,size,&sizeMarks)||size<8||size>4096)return fail(Status::Schema);
        materialMember.marks=sizeMarks;materialStride=size;return true;
    }
    bool skeletalMaterials(){
        Property array,member;Address inner=0,script=0,declared=0;std::int32_t dim=0,size=0;
        if(!storedProperty(classes[static_cast<std::size_t>(Class::SkeletalMesh)].address,L"Materials",Type::Array,16,array)||!reference(Extra::ArrayInner,array.address,inner,&array.marks)||!cp::pointer(inner)||!type(inner,Type::Struct,&array.marks)||!innerOwner(inner,array.address,array.marks)||!reference(cr::Role::ArrayDim,inner,dim,&array.marks)||dim!=1||!reference(cr::Role::ElementSize,inner,size,&array.marks)||size!=materialStride||!reference(Extra::Struct,inner,script,&array.marks)||script!=skeletalMaterial.address||!live(skeletalMaterial)||!storedProperty(script,L"MaterialInterface",Type::Object,8,member)||!reference(Extra::ObjectClass,member.address,declared,&member.marks)||declared!=classes[static_cast<std::size_t>(Class::Material)].address)return fail(Status::Schema);
        if(!marks(array.marks)||!marks(member.marks)||!marks(materialMember.marks))return false;
        // Carry the actual UScriptStruct PropertiesSize reference into the
        // sealed member descriptor; no fixed FSkeletalMaterial layout/stride.
        for(std::size_t i=0;i<materialMember.marks.count;++i){const auto& mark=materialMember.marks.cells[i];if(member.marks.count==member.marks.cells.size())return fail(Status::Schema);member.marks.cells[member.marks.count++]=mark;}
        assetMaterials=array;materialMember=member;return true;
    }
    bool type(Address field,Type expected,Marks* m){Address actual=0;return reference(cr::Role::FieldClass,field,actual,m)&&actual==types[static_cast<std::size_t>(expected)]?true:fail(Status::Schema);}
    bool enumProperty(Address field,Marks* m){Address en=0,underlying=0;std::int32_t size=0,dim=0;return reference(Extra::EnumClass,field,en,m)&&en==classes[static_cast<std::size_t>(Class::Enum)].address&&reference(Extra::EnumUnderlying,field,underlying,m)&&cp::pointer(underlying)&&type(underlying,Type::Byte,m)&&reference(cr::Role::ElementSize,underlying,size,m)&&size==1&&reference(cr::Role::ArrayDim,underlying,dim,m)&&dim==1?true:fail(Status::Schema);}
    bool property(Address address,const ParamSpec& spec,Address expectedOwner,Marks& m){
        std::uint64_t actualName=0,expectedName=0,flags=0;std::int32_t offset=0,size=0,dim=0;
        if(!cp::pointer(address)||!owner(address,expectedOwner,&m)||!type(address,spec.type,&m)||!name(address,actualName,&m)||!literal(spec.name,expectedName)||actualName!=expectedName||!reference(cr::Role::PropertyFlags,address,flags,&m)||flags!=spec.flags||!reference(cr::Role::PropertyOffset,address,offset,&m)||offset!=spec.offset||!reference(cr::Role::ElementSize,address,size,&m)||size!=spec.size||!reference(cr::Role::ArrayDim,address,dim,&m)||dim!=1)return fail(Status::Schema);
        if(spec.type==Type::Object){Address klass=0;if(!reference(Extra::ObjectClass,address,klass,&m)||klass!=classes[static_cast<std::size_t>(spec.objectClass)].address)return fail(Status::Schema);}
        if(spec.type==Type::Enum&&!enumProperty(address,&m))return false;
        if(spec.type==Type::Bool){std::uint8_t offsetByte=0,mask=0;if(!reference(Extra::BoolOffset,address,offsetByte,&m)||offsetByte!=0||!reference(Extra::BoolMask,address,mask,&m)||mask!=0xff)return fail(Status::Schema);}
        return true;
    }
    bool function(std::size_t index){
        const auto& spec=specs[index];Function f;Address at=0,outer=0,entry=0,field=0;std::uint64_t expectedName=0;std::uint32_t flags=0;std::uint8_t count=0;std::uint16_t size=0,result=0;
        Address referenceEntry=0;
        if(!findOwned(ufunction,classes[static_cast<std::size_t>(spec.owner)],spec.name,at)||!capture(at,f.identity)||f.identity.klass!=ufunction.address||!literal(spec.name,expectedName)||f.identity.name!=expectedName||!reference(cr::Role::Outer,at,outer,&f.marks)||outer!=classes[static_cast<std::size_t>(spec.owner)].address||!get(cr::Role::NativeEntry,entry,at)||entry!=bindings.data_->base.game()+componentThunks(bindings.data_->base)[index].rva||!reference(Extra::FunctionNativeRef,at,referenceEntry,&f.marks)||referenceEntry!=entry||!reference(cr::Role::FunctionFlags,at,flags,&f.marks)||flags!=spec.flags||!reference(cr::Role::NumParms,at,count,&f.marks)||count!=spec.count||!reference(cr::Role::ParmsSize,at,size,&f.marks)||size!=spec.size||!reference(cr::Role::ReturnOffset,at,result,&f.marks)||result!=spec.returnOffset||!reference(cr::Role::ChildProperties,at,field,&f.marks))return fail(Status::Schema);
        std::array<Address,2> seen{};unsigned used=0;
        for(std::size_t j=0;j<spec.count;++j){for(std::size_t k=0;k<j;++k)if(seen[k]==field)return fail(Status::Schema);seen[j]=field;std::uint64_t n=0;if(!name(field,n,nullptr))return false;std::size_t matched=spec.count;for(std::size_t k=0;k<spec.count;++k){std::uint64_t expected=0;if(!literal(spec.params[k].name,expected))return false;if(n==expected)matched=k;}if(matched==spec.count||(used&(1u<<matched)))return fail(Status::Schema);if(!property(field,spec.params[matched],at,f.marks)||!reference(cr::Role::FieldNext,field,field,&f.marks))return false;used|=1u<<matched;}
        if(field||used!=((1u<<spec.count)-1u)||!marks(f.marks)||!live(f.identity))return fail(Status::Schema);functions[index]=f;return true;
    }
    bool functionCurrent(Method method){const auto i=static_cast<std::size_t>(method);return live(functions[i].identity)&&marks(functions[i].marks);}
    bool ancestryCurrent(){
        // These complete native exec profiles are direct qword-return bodies,
        // not virtual/Blueprint getters. Their fixed cells are already used by
        // close(); reprove the profile and metadata around initial capture too.
        for(const auto method:{Method::Owner,Method::Parent,Method::Root}){
            const auto i=static_cast<std::size_t>(method);std::array<unsigned char,32> bytes{};
            if(!functionCurrent(method)||!read(bindings.data_->base.game()+componentThunks(bindings.data_->base)[i].rva,bytes)||bytes!=componentThunks(bindings.data_->base)[i].bytes)return fail(Status::Schema);
        }
        return passive();
    }
    bool invoke(Method method,const cp::Identity& target,void* params){
        const bool dynamic=method!=Method::Console;
        if(!scope()||!live(target,dynamic)||!functionCurrent(method)||++calls>128)return fail(Status::NativeCall);
        bool ok=false;try{ok=dispatchSeh(extra(Extra::ProcessEvent),target.address,functions[static_cast<std::size_t>(method)].identity.address,params);}catch(...){ok=false;}
        if(!ok)return fail(Status::NativeCall);return scope()&&live(target,dynamic)&&functionCurrent(method);
    }
    bool pointer(Method method,const cp::Identity& target,Address& result){alignas(8)std::array<unsigned char,24> params{};if(!invoke(method,target,params.data()))return false;std::memcpy(&result,params.data(),8);return true;}
    bool world(const cp::Identity& object){Address result=0;if(!get(cr::Role::World,result,object.address))return false;
        if(result!=context.world.address)return fail(Status::World);return live(context.world,true);}
    bool sealOuters(Record& record,const std::array<Address,16>& targets){
        // A modular part may be physically contained by a component on its
        // already-proved attachment spine. Strictly later indices make every
        // Outer chain finite and actor-terminated without following a new
        // UObject or borrowing a serial-zero identity.
        if(!record.count||record.count>record.path.size())return fail(Status::Path);
        for(std::size_t i=0;i<record.count;++i){
            std::uint8_t ancestor=0xff;
            if(targets[i]!=record.actor.address){
                std::size_t j=i+1;for(;j<record.count;++j)if(targets[i]==record.path[j].address)break;
                if(j==record.count)return fail(Status::Owner);
                ancestor=static_cast<std::uint8_t>(j);
            }
            record.outerAncestors[i]=ancestor;
        }
        return passive();
    }
    bool outerCurrent(const Record& record,std::size_t i){
        if(i>=record.count||record.count>record.path.size())return fail(Status::Path);
        const auto ancestor=record.outerAncestors[i];Address expected=record.actor.address;
        if(ancestor!=0xff){if(ancestor<=i||ancestor>=record.count)return fail(Status::Path);expected=record.path[ancestor].address;}
        Address value=0;if(!read(record.outers[i],value))return false;return value==expected?true:fail(Status::Owner);
    }
    bool captureCandidate(Address object,cp::Identity& id,CaptureObservation* observation){
        if(!observation)return capture(object,id,true);
        std::uint32_t flags=0;if(!capture(object,id,false,&flags))return false;if(flags&0x18030u)return fail(Status::Identity);
        if(readOnlyCapture&&!prepareShallowSerial&&!id.serial)return fail(Status::UnsupportedSource);
        for(std::size_t i=0;i<observation->count;++i)if(observation->objects[i].address==object)
            return observation->objects[i]==id&&observation->flags[i]==flags?true:fail(Status::Identity);
        if(observation->count==observation->objects.size())return fail(Status::Capacity);
        const auto i=observation->count++;observation->objects[i]=id;observation->flags[i]=flags;return true;
    }
    bool candidateClass(const cp::Identity& id,Class wanted,CaptureObservation* observation){
        if(!observation)return isA(id,wanted);
        for(std::size_t i=0;i<observation->count;++i)if(observation->objects[i]==id)return isA(id,wanted,&observation->classes[i]);
        return fail(Status::Identity);
    }
    bool path(Address component,Address actor,Record& record,CaptureObservation* observation=nullptr){
        record={};record.generation=context.generation;record.world=context.world;record.selectedPlayerController=context.selectedPlayerController;
        if(!scope()||!ancestryCurrent())return false;
        if(!captureCandidate(component,record.component,observation)||!captureCandidate(actor,record.actor,observation)||!candidateClass(record.component,Class::Primitive,observation)||!isA(record.actor,Class::Agent,&record.agentClassChain)||!isA(record.actor,Class::Pawn,&record.agentClassChain)||!world(record.component)||!world(record.actor))return false;
        // Agent body only. Unknown attached/equipment actors are deliberately
        // excluded in this first writer rollout. The actual Controller cell is
        // captured once and raw-closed before every setter, without a getter.
        if(!marks(pawnController.marks)||!live(context.selectedPlayerController,true))return false;
        record.controllerCell=record.actor.address+static_cast<Address>(pawnController.offset);Address controller=0,actualController=0;
        if(!read(record.controllerCell,controller)||!native(extra(Extra::ObjectValue),actualController,pawnController.address,reinterpret_cast<const void*>(record.controllerCell))||actualController!=controller||controller==context.selectedPlayerController.address)return fail(Status::Owner);
        if(controller&&(!captureCandidate(controller,record.controller,observation)||!candidateClass(record.controller,Class::Controller,observation)))return false;
        Address level=0;if(!get(cr::Role::Outer,record.actorOuter,record.actor.address)||!read(record.actorOuter,level)||!captureCandidate(level,record.level,observation)||!candidateClass(record.level,Class::Level,observation)||!marks(levelWorld.marks))return false;
        Address levelWorldValue=0;if(!read(record.level.address+static_cast<Address>(levelWorld.offset),levelWorldValue)||levelWorldValue!=context.world.address)return fail(Status::World);
        Address root=0;if(!read(record.actor.address+0x1c0,root)||!captureCandidate(root,record.root,observation)||!candidateClass(record.root,Class::Scene,observation)||!world(record.root))return false;
        cp::Identity current=record.component;std::array<Address,16> outerTargets{};
        const auto pathLimit=readOnlyCapture?std::size_t{4}:record.path.size();
        for(std::size_t i=0;i<pathLimit;++i){
            for(std::size_t j=0;j<i;++j)if(record.path[j].address==current.address)return fail(Status::Path);
            cp::Identity same{};if(!captureCandidate(current.address,same,observation)||same!=current||!candidateClass(current,Class::Scene,observation)||!world(current))return false;
            Address ownerAddress=0;if(!read(current.address+0x98,ownerAddress)||ownerAddress!=record.actor.address)return fail(Status::Owner);
            // Save the real exported Outer reference. Once the attachment
            // spine is complete, accept only the actor or an exact later
            // ancestor on that same positive-identity spine.
            Address outer=0,outerAt=0;if(!get(cr::Role::Outer,outerAt,current.address)||!read(outerAt,outer)||!cp::pointer(outer))return fail(Status::Owner);
            outerTargets[record.count]=outer;
            record.outers[record.count]=outerAt;
            record.path[record.count++]=current;
            if(current==record.root){Address stillRoot=0;if(!read(record.actor.address+0x1c0,stillRoot)||stillRoot!=root||
                !sealOuters(record,outerTargets)||!ancestryCurrent()||
                !(observation?prepareCapture(record,*observation):close(record)))return false;return true;}
            Address parent=0;if(!read(current.address+0xb8,parent))return false;
            if(!captureCandidate(parent,current,observation))return false;
        }
        return fail(readOnlyCapture?Status::UnsupportedSource:Status::Path);
    }
    bool siblingPath(Address component,Address actor,Record& record,CaptureObservation& observation){
        // A prior token grants nothing until its complete actor/world/
        // controller/spine proof has been renewed in this incoming Call.
        Address parent=0;if(!read(component+0xb8,parent))return false;
        const Record* base=nullptr;std::size_t join=0;
        for(std::size_t i=0;i<recordCount&&!base;++i){const auto& candidate=records[i];
            if(candidate.retired||candidate.generation!=context.generation||candidate.actor.address!=actor||candidate.world!=context.world||candidate.count>4)continue;
            for(std::size_t n=0;n<candidate.count;++n)if(candidate.path[n].address==parent&&1+candidate.count-n<=4){base=&candidate;join=n;break;}}
        if(!base)return false;
        auto existing=*base;if(!renewUnchanged(existing,false)){
            if(status==Status::Identity||status==Status::Owner||status==Status::World||status==Status::Path||status==Status::Token)status=Status::UnsupportedSource;
            return false;}
        record=existing;record.component={};record.path={};record.outers={};record.outerAncestors={};record.count=0;
        if(!captureCandidate(component,record.component,&observation)||!candidateClass(record.component,Class::Primitive,&observation)||
            !candidateClass(record.component,Class::Scene,&observation)||!world(record.component)||!ancestryCurrent())return false;
        // Shared sources stay positive/exact. Only this NEW leaf may need
        // the existing fully guarded weak-serial preparation primitive.
        for(const auto& saved:{existing.actor,existing.level,existing.root,existing.controller})if(!null(saved)){
            cp::Identity now{};if(!captureCandidate(saved.address,now,&observation)||now!=saved)return fail(Status::Identity);}
        std::array<Address,16> outerTargets{};Address outerAt=0,value=0;
        if(!get(cr::Role::Outer,outerAt,component)||!read(outerAt,outerTargets[0])||!read(component+0x98,value)||value!=actor||
            !read(component+0xb8,value)||value!=parent)return fail(Status::Owner);
        record.path[0]=record.component;record.outers[0]=outerAt;record.count=1;
        for(std::size_t n=join;n<existing.count;++n){const auto& saved=existing.path[n];cp::Identity now{};
            if(saved.address==component||!captureCandidate(saved.address,now,&observation)||now!=saved)return fail(Status::Path);
            const auto at=record.count++;record.path[at]=now;record.outers[at]=existing.outers[n];
            if(!read(record.outers[at],outerTargets[at]))return false;}
        return sealOuters(record,outerTargets)&&ancestryCurrent()&&prepareCapture(record,observation);
    }
    bool captureObservationCurrent(const Record& record,const CaptureObservation& observation){
        // This closes the complete physical graph and every saved class/schema
        // before identity preparation. No unqualified pointer can be seeded.
        if(!scope()||!marks(catalog)||!packagesCurrent()||!ancestryCurrent()||!marks(record.agentClassChain)||
            !marks(pawnController.marks)||!marks(levelWorld.marks)||!live(record.world,true)||!live(record.selectedPlayerController,true))return false;
        for(std::size_t i=0;i<observation.count;++i){cp::Identity now{};std::uint32_t flags=0;
            if(!capture(observation.objects[i].address,now,false,&flags))return false;
            if(now!=observation.objects[i]||flags!=observation.flags[i]||(flags&0x18030u))return fail(Status::Identity);
            if(!marks(observation.classes[i]))return false;}
        Address value=0;
        if(!read(record.actorOuter,value)||value!=record.level.address||!read(record.level.address+static_cast<Address>(levelWorld.offset),value)||value!=record.world.address||
            !read(record.controllerCell,value)||value!=record.controller.address||value==record.selectedPlayerController.address||
            !read(record.actor.address+0x1c0,value)||value!=record.root.address)return fail(Status::Owner);
        for(std::size_t i=0;i<record.count;++i){if(!outerCurrent(record,i)||!read(record.path[i].address+0x98,value)||value!=record.actor.address)return fail(Status::Owner);
            if(i+1<record.count&&(!read(record.path[i].address+0xb8,value)||value!=record.path[i+1].address))return fail(Status::Path);}
        return passive();
    }
    bool prepareCapture(Record& record,CaptureObservation& observation){
        std::size_t missing=0;for(std::size_t i=0;i<observation.count;++i)if(!observation.objects[i].serial)++missing;
        // Extra cohort items use the strictly bounded callback-free identity
        // lane. A zero leaf remains UNCONSUMED for the next ordinary prefix;
        // it neither seeds a serial nor triggers a scalar fallback RPC here.
        if(positiveSiblingOnly&&missing)return fail(Status::Pending);
        if(readOnlyCapture&&missing>(prepareShallowSerial?1u:0u))return fail(Status::UnsupportedSource);
        const bool needed=missing!=0;
        if(!needed)return close(record);
        if(!captureObservationCurrent(record,observation))return false;
        for(std::size_t i=0;i<observation.count;++i){auto& observed=observation.objects[i];if(observed.serial)continue;
            std::int32_t before=0;if(!sourceSerialProfile(before))return false;
            cp::Identity now{};std::uint32_t flags=0;
            if(!capture(observed.address,now,false,&flags))return false;
            if(now!=observed||flags!=observation.flags[i]||(flags&0x18030u))return fail(Status::Identity);
            std::int32_t serial=0;Address entry=bindings.data_->base.game()+(bindings.data_->base.updated()?thermal_updated::sourceSerialRva:sourceSerialRva);
#ifdef ZFPV_COMPONENT_TEST
            if(!sourceSerialTest)return fail(Status::NativeCall);entry=reinterpret_cast<Address>(sourceSerialTest);
#endif
            // The same pinned FUObjectArray primitive used for material-source
            // identities. It only requests a weak serial; never writes render
            // fields, follows a new object, roots it, or invokes ProcessEvent.
            if(!native(entry,serial,bindings.data_->base.objectArray(),observed.index)||serial<=1000||serial>0x3fffffff)return fail(Status::Identity);
            auto expected=observed;expected.serial=serial;
            if(!capture(observed.address,now,true,&flags))return false;
            if(now!=expected||flags!=observation.flags[i])return fail(Status::Identity);
            const auto old=observed;observed=now;
            for(auto* id:{&record.component,&record.actor,&record.root,&record.level,&record.controller})if(*id==old)*id=now;
            for(std::size_t n=0;n<record.count;++n)if(record.path[n]==old)record.path[n]=now;
            std::int32_t after=0;if(!sourceSerialProfile(after)||after<before||!captureObservationCurrent(record,observation))return false;
        }
        return close(record);
    }
    Record* token(Token token){if(!token.value)return nullptr;for(std::size_t i=0;i<recordCount;++i)if(records[i].token.value==token.value)return &records[i];return nullptr;}
    bool savedWeakCurrent(const Record& record){
        // Inspect saved weak slots before any saved ancestor header. A streamed
        // out level/controller/parent is not an object that cleanup may query.
        std::int32_t count=0;Address chunks=0;
        if(!read(bindings.data_->base.objectCount(),count)||!read(bindings.data_->base.objectChunks(),chunks))return false;
        if(count<1||count>32000000||!cp::pointer(chunks))return fail(Status::Identity);
        const auto currentSlot=[&](const cp::Identity& id){
            if(null(id))return true;
            if(!cp::identity(id,true)||id.index>=count)return fail(Status::Identity);
            Address chunk=0;std::array<unsigned char,24> item{};
            if(!read(chunks+static_cast<Address>(id.index/65536)*8,chunk))return false;
            if(!cp::pointer(chunk))return fail(Status::Identity);
            if(!read(chunk+static_cast<Address>(id.index%65536)*24,item))return false;
            Address address=0;std::int32_t serial=0;std::uint32_t flags=0;
            std::memcpy(&address,item.data(),8);std::memcpy(&flags,item.data()+8,4);std::memcpy(&serial,item.data()+16,4);
            return address==id.address&&serial==id.serial&&!(flags&0x10200000u)?true:fail(Status::Identity);
        };
        if(!currentSlot(record.level)||!currentSlot(record.controller))return false;
        for(std::size_t i=1;i<record.count;++i)if(!currentSlot(record.path[i]))return false;
        return true;
    }
    bool renew(Record& record,bool restoring){
        if(record.retired||record.generation!=context.generation||record.world!=context.world)return fail(Status::Token);
        if(!restoring){if(!close(record))return false;closing=record;return true;}
        // Unchanged cleanup/read paths need the same complete raw proof as
        // ordinary access. A fully rebound path is reusable only in this
        // entry: start() clears closing and persistent tokens stay immutable.
        const auto& candidate=closing.token.value==record.token.value&&closing.component==record.component&&
            closing.actor==record.actor&&closing.world==record.world?closing:record;
        bool refresh=false;if(savedWeakCurrent(candidate)&&close(candidate,&refresh)){closing=candidate;return true;}
        // Stencil ownership belongs to the exact leaf and actor, not to a
        // departed streaming level, AI controller or attachment ancestor.
        // A stale saved ancestor may fail before close() can observe the
        // changed parent cell. Rebuild a complete *current* path for cleanup
        // only; never dereference a saved departed ancestor to repair it.
        const bool pathChanged=refresh||status==Status::Identity||status==Status::Owner||status==Status::World||status==Status::Path;
        if(!pathChanged)return false;
        status=Status::Ready;
        if(!passive()||!live(record.component,true)||!live(record.actor,true))return false;
        Record now;if(!path(record.component.address,record.actor.address,now))return false;
        if(now.component!=record.component||now.actor!=record.actor||now.world!=record.world)return fail(Status::Identity);
        now.token=record.token;now.rootToken=record.rootToken;
        closing=now;return true;
    }
    bool renewUnchanged(Record& record,bool restoring){
        if(!restoring)return renew(record,false);
        if(record.retired||record.generation!=context.generation||record.world!=context.world)return fail(Status::Token);
        bool refresh=false;if(!savedWeakCurrent(record)||!close(record,&refresh)){
            if(refresh||status==Status::Ready)return fail(Status::Path);return false;}
        closing=record;return true;
    }
    // These three component/actor storage offsets are NOT guessed: the exact
    // profiled no-argument native exec bodies copy precisely these qwords to
    // their return storage (Owner55b823e, Parent54a33e4, Root206270c). Outer
    // cells come from actual exported references; Level.OwningWorld uses its
    // independently checked reflected object-property offset/class/schema.
    bool close(const Record& record,bool* benignRefresh=nullptr){
        if(!scope()||!live(record.actor,true)||!live(record.level,true)||!live(record.world,true)||!marks(levelWorld.marks))return false;
        if(benignRefresh){Address owner=0;
            if(!live(record.component,true)||!outerCurrent(record,0)||!read(record.component.address+0x98,owner))return false;
            if(owner!=record.actor.address)return fail(Status::Owner);}
        Address controller=0;if(record.selectedPlayerController!=context.selectedPlayerController)return fail(Status::Owner);
        if(!marks(record.agentClassChain)||!marks(pawnController.marks)||!live(context.selectedPlayerController,true)||!read(record.controllerCell,controller))return false;
        if(controller!=record.controller.address||controller==context.selectedPlayerController.address)return fail(Status::Owner);
        if(!null(record.controller)&&!live(record.controller,true))return false;
        Address value=0;if(!read(record.actorOuter,value))return false;if(value!=record.level.address)return fail(Status::World);
        if(!read(record.level.address+static_cast<Address>(levelWorld.offset),value))return false;if(value!=record.world.address)return fail(Status::World);
        if(!read(record.actor.address+0x1c0,value))return false;
        if(value!=record.root.address){if(benignRefresh){*benignRefresh=true;return false;}return fail(Status::Path);}
        for(std::size_t i=0;i<record.count;++i){if(!live(record.path[i],true)||!outerCurrent(record,i)||!read(record.path[i].address+0x98,value))return false;
            if(value!=record.actor.address)return fail(Status::Owner);
            if(i+1<record.count){if(!read(record.path[i].address+0xb8,value))return false;if(value!=record.path[i+1].address){if(benignRefresh){*benignRefresh=true;return false;}return fail(Status::Path);}}}
        return passive();
    }
    bool arrayWitness(Address at,std::uint32_t slot,std::int32_t stride,std::int32_t member,ArrayWitness& witness){
        witness={};witness.header=at;
        if(!read(at,witness.data)||!read(at+8,witness.count)||!read(at+12,witness.max))return false;
        if(witness.count<0||witness.count>128||witness.max<witness.count||witness.max>4096||stride<8||stride>4096||member<0||member>stride-8)return fail(Status::Schema);
        if(witness.count&&!cp::pointer(witness.data))return fail(Status::UnsupportedSource);
        if(slot<static_cast<std::uint32_t>(witness.count)){witness.cell=witness.data+static_cast<Address>(slot)*static_cast<Address>(stride)+static_cast<Address>(member);if(!read(witness.cell,witness.value))return false;}
        return true;
    }
    bool arrayCurrent(const ArrayWitness& witness){
        Address data=0,value=0;std::int32_t count=0,max=0;
        if(!read(witness.header,data)||data!=witness.data||!read(witness.header+8,count)||count!=witness.count||!read(witness.header+12,max)||max!=witness.max||(witness.cell&&(!read(witness.cell,value)||value!=witness.value)))return fail(Status::SourceChanged);
        return true;
    }
    bool overrideWitness(const Record& record,std::uint32_t slot,const cp::Identity& expected,OverrideWitness& witness,bool observeAsset=false){
        if(!marks(overrides.marks)||slot>=128)return fail(Status::Schema);
        witness={};if(!arrayWitness(record.component.address+static_cast<Address>(overrides.offset),slot,8,0,witness.override))return false;
        if(witness.override.value){
            // Encoded object handles are not reinterpreted as UObject pointers.
            if(!cp::pointer(witness.override.value))return fail(Status::UnsupportedSource);
            return witness.override.value==expected.address?true:fail(Status::SourceChanged);
        }
        // Only the validated skeletal asset route is supported. Static mesh and
        // arbitrary component-specific fallback implementations remain closed.
        if(record.component.klass!=classes[static_cast<std::size_t>(Class::SkeletalComponent)].address||!materialStride)return fail(Status::UnsupportedSource);
        if(!marks(skeletalAsset.marks)||!marks(skinnedAsset.marks)||!marks(assetMaterials.marks)||!marks(materialMember.marks)||!live(skeletalMaterial)||!live(classes[static_cast<std::size_t>(Class::SkeletalMesh)])||!live(classes[static_cast<std::size_t>(Class::SkeletalComponent)]))return false;
        witness.fallback=true;witness.skeletalCell=record.component.address+static_cast<Address>(skeletalAsset.offset);witness.skinnedCell=record.component.address+static_cast<Address>(skinnedAsset.offset);
        if(!read(witness.skeletalCell,witness.skeletalValue)||!read(witness.skinnedCell,witness.skinnedValue))return false;
        // Native SkeletalMeshComponent::GetMaterial264a5f4 selects SkeletalMesh
        // first, then SkinnedAsset only when that primary cell is null. Both
        // reflected cells belong to SkinnedMeshComponent and remain witnesses.
        const Address asset=witness.skeletalValue?witness.skeletalValue:witness.skinnedValue;
        if(!cp::pointer(asset))return fail(Status::UnsupportedSource);
        if(!(observeAsset?sourceObservation(asset,witness.asset,&witness.assetFlags):capture(asset,witness.asset,true))||witness.asset.klass!=classes[static_cast<std::size_t>(Class::SkeletalMesh)].address)return fail(Status::UnsupportedSource);
        if(!arrayWitness(asset+static_cast<Address>(assetMaterials.offset),slot,materialStride,materialMember.offset,witness.materials))return false;
        if(!witness.materials.cell||!witness.materials.value||!cp::pointer(witness.materials.value))return fail(Status::UnsupportedSource);
        return witness.materials.value==expected.address?true:fail(Status::SourceChanged);
    }
    bool witnessCurrent(const OverrideWitness& witness,bool observeAsset=false){
        if(!marks(overrides.marks)||!arrayCurrent(witness.override))return false;
        if(!witness.fallback)return true;
        Address skeletal=0,skinned=0;
        if(!marks(skeletalAsset.marks)||!marks(skinnedAsset.marks)||!marks(assetMaterials.marks)||!marks(materialMember.marks)||!live(skeletalMaterial)||!(observeAsset?sourceCurrent(witness.asset,&witness.assetFlags):live(witness.asset,true))||!read(witness.skeletalCell,skeletal)||skeletal!=witness.skeletalValue||!read(witness.skinnedCell,skinned)||skinned!=witness.skinnedValue||!arrayCurrent(witness.materials))return fail(Status::SourceChanged);
        return true;
    }
    // A serial-zero observation never leaves this source-only path as an
    // identity. General capture(true) and every writer input remain strict;
    // the separate initial-capture preparation requires its complete graph.
    // Even an observation rejects template/destroying object flags.
    bool sourceObservation(Address object,cp::Identity& observed,std::uint32_t* headerFlags=nullptr){
        std::uint32_t flags=0;if(!capture(object,observed)||!read(object+8,flags)||(flags&0x18030u))return fail(Status::Identity);
        if(headerFlags)*headerFlags=flags;return true;
    }
    bool sourceCurrent(const cp::Identity& observed,const std::uint32_t* headerFlags=nullptr){cp::Identity now{};std::uint32_t flags=0;return sourceObservation(observed.address,now,&flags)&&now==observed&&(!headerFlags||flags==*headerFlags)?true:fail(Status::Identity);}
    bool sourceSerialProfile(std::int32_t& counter){
        std::int32_t major=0,minor=0;std::array<unsigned char,109> code{};const auto& base=bindings.data_->base;
        if(!read(base.runtime()+0xee8150,major)||major!=5||!read(base.runtime()+0xee8154,minor)||minor!=5||
            !read(base.game()+(base.updated()?thermal_updated::sourceSerialRva:sourceSerialRva),code)||code!=(bindings.data_->base.updated()?thermal_updated::sourceSerialBytes:sourceSerialBytes))return fail(Status::BadBinding);
        if(!read(base.serialCounter(),counter)||counter<1000||counter>0x3fffffff)return fail(Status::Identity);
        return true;
    }
    bool sourceSeal(const Record& record,const OverrideWitness& witness,const cp::Identity& material,std::uint32_t materialFlags,const Marks& classChain){
        // ports.current is the existing read-only selected-view closure. There
        // is no UObject getter/callback between this seal and the primitive.
        return close(record)&&packagesCurrent()&&marks(catalog)&&functionCurrent(Method::GetMaterial)&&
            live(classes[static_cast<std::size_t>(Class::Material)])&&marks(classChain)&&
            witnessCurrent(witness,true)&&sourceCurrent(material,&materialFlags);
    }
    bool seedSourceSerial(const Record& record,OverrideWitness& witness,cp::Identity& material,std::uint32_t materialFlags,const Marks& classChain,bool asset,bool sealedByAsset=false){
        auto& target=asset?witness.asset:material;if(target.serial!=0)return fail(Status::Identity);
        const auto observed=target;const auto flags=asset?witness.assetFlags:materialFlags;std::int32_t before=0;
        if(!sourceSerialProfile(before)||(!sealedByAsset&&!sourceSeal(record,witness,material,materialFlags,classChain)))return false;
        // Last raw reads establish the exact object's current header/item and
        // positive counter margin. No unqualified zero address can reach this
        // call; both source and component lifetime are physically witnessed.
        if(!sourceCurrent(observed,&flags)||!read(bindings.data_->base.serialCounter(),before)||before<1000||before>0x3fffffff)return fail(Status::Identity);
        std::int32_t serial=0;Address entry=bindings.data_->base.game()+(bindings.data_->base.updated()?thermal_updated::sourceSerialRva:sourceSerialRva);
#ifdef ZFPV_COMPONENT_TEST
        if(!sourceSerialTest)return fail(Status::NativeCall);entry=reinterpret_cast<Address>(sourceSerialTest);
#endif
        // Explicit weak-identity preparation side effect, not ProcessEvent,
        // a property store, borrowed rooting, or passive identity capture.
        if(!native(entry,serial,bindings.data_->base.objectArray(),observed.index)||serial<=1000)return fail(Status::Identity);
        cp::Identity actual{};std::uint32_t afterFlags=0;if(!capture(observed.address,actual,true)||actual.serial!=serial||!read(observed.address+8,afterFlags)||afterFlags!=flags)return fail(Status::Identity);
        auto expected=observed;expected.serial=serial;if(actual!=expected)return fail(Status::Identity);target=actual;
        std::int32_t after=0;if(!sourceSerialProfile(after))return false;if(after<before)return fail(Status::Identity);
        if(!sourceSeal(record,witness,material,materialFlags,classChain))return false;
        return true;
    }
    bool prepareSourceMaterial(const Record& record,std::uint32_t slot,cp::Identity& material,std::uint32_t materialFlags){
        Marks classChain{};if(!isA(material,Class::Material,&classChain)||!isA(record.component,Class::Mesh,&classChain))return false;
        OverrideWitness witness;if(!overrideWitness(record,slot,material,witness,true))return false;
        bool sealedByAsset=false;
        if(witness.fallback&&!witness.asset.serial){if(!seedSourceSerial(record,witness,material,materialFlags,classChain,true))return false;sealedByAsset=true;}
        // The asset's complete post-seal is also this immediately adjacent
        // material call's pre-seal. Everything in between is a raw read; code,
        // counter and target header/item are still checked fresh. This local
        // handoff cannot survive an entry, callback or failed witness.
        if(!witnessCurrent(witness)||!seedSourceSerial(record,witness,material,materialFlags,classChain,false,sealedByAsset))return false;
        // seedSourceSerial already closed the complete source after its native
        // call. No getter follows it; the public operation closes the selected
        // record once more before publishing the positive material identity.
        return cp::identity(material,true)?true:fail(Status::Identity);
    }
    bool write(Method method,const Record& record,void* params,const OverrideWitness* witness=nullptr){
        // All callback-capable metadata/slot/Pool work is complete. This final
        // path is native-read-only until the single ProcessEvent setter.
        if(!functionCurrent(method))return false;
        if(++calls>128)return fail(Status::Budget);
        if(!close(record)||(witness&&!witnessCurrent(*witness))||!functionCurrent(method)||!packagesCurrent()||!marks(catalog))return false;
        bool ok=false;try{ok=dispatchSeh(extra(Extra::ProcessEvent),record.component.address,functions[static_cast<std::size_t>(method)].identity.address,params);}catch(...){ok=false;}
        return ok&&passive()?true:fail(Status::WriteUncertain);
    }
    bool renderDirtyProfile(){
        std::array<unsigned char,renderDirtyBytes.size()> body{};std::array<unsigned char,renderDirtyCallsiteBytes.size()> callsite{};
        return read(bindings.data_->base.game()+(bindings.data_->base.updated()?thermal_updated::renderDirtyRva:renderDirtyRva),body)&&body==(bindings.data_->base.updated()?thermal_updated::renderDirtyBytes:renderDirtyBytes)&&
            read(bindings.data_->base.game()+(bindings.data_->base.updated()?thermal_updated::renderDirtyCallsiteRva:renderDirtyCallsiteRva),callsite)&&callsite==(bindings.data_->base.updated()?thermal_updated::renderDirtyCallsiteBytes:renderDirtyCallsiteBytes)?true:fail(Status::BadBinding);
    }
    bool dirtyRenderState(const Record& record){
        if(!renderDirtyProfile()||!functionCurrent(Method::SetDepth))return false;
        if(++calls>128)return fail(Status::Budget);
        if(!close(record)||!renderDirtyProfile()||!functionCurrent(Method::SetDepth)||!packagesCurrent()||!marks(catalog))return false;
        Address entry=bindings.data_->base.game()+(bindings.data_->base.updated()?thermal_updated::renderDirtyRva:renderDirtyRva);
#ifdef ZFPV_COMPONENT_TEST
        if(!renderDirtyTest)return fail(Status::NativeCall);entry=reinterpret_cast<Address>(renderDirtyTest);
#endif
        bool ok=false;try{ok=renderDirtySeh(entry,record.component.address);}catch(...){ok=false;}
        return ok&&passive()&&renderDirtyProfile()?true:fail(Status::WriteUncertain);
    }
    bool value(Field field,std::int32_t value)const{switch(field){case Field::RenderCustomDepth:return value==0||value==1;case Field::StencilValue:return value>=0&&value<=255;case Field::StencilWriteMask:return value>=0&&value<=255&&enumReady&&enumValues.test(static_cast<std::size_t>(value));}return false;}
    bool readField(Record& record,Field field,std::int32_t& value){
        const auto i=static_cast<std::size_t>(field);if(i>=properties.size())return fail(Status::Schema);const auto& p=properties[i];if(!marks(p.marks)||!live(record.component,true))return false;
        if(field==Field::StencilValue){if(!read(record.component.address+static_cast<Address>(p.offset),value))return false;}
        else{std::uint8_t byte=0;if(!read(record.component.address+static_cast<Address>(p.offset)+p.byteOffset,byte))return false;value=field==Field::RenderCustomDepth?((byte&p.mask)!=0?1:0):byte;}
        return this->value(field,value)?true:fail(Status::Schema);
    }
    bool number(Record& record,std::int32_t& out){alignas(8)std::array<unsigned char,24> params{};if(!invoke(Method::Num,record.component,params.data()))return false;std::memcpy(&out,params.data(),4);return out>=0&&out<=128?true:fail(Status::Schema);}
    bool material(Record& record,std::uint32_t slot,cp::Identity& out,bool validateClass=true,bool prepareSource=false){
        std::int32_t count=0;if(slot>=128||!number(record,count)||slot>=static_cast<std::uint32_t>(count))return fail(Status::SourceChanged);
        alignas(8)std::array<unsigned char,24> params{};std::memcpy(params.data(),&slot,4);if(!invoke(Method::GetMaterial,record.component,params.data()))return false;Address object=0;std::memcpy(&object,params.data()+8,8);out={};if(!object)return true;
        if(!prepareSource)return capture(object,out,true)&&(!validateClass||isA(out,Class::Material));
        cp::Identity observed{};std::uint32_t flags=0;if(!sourceObservation(object,observed,&flags))return false;
        if(observed.serial){if(!isA(observed,Class::Material))return false;out=observed;return true;}
        if(!prepareSourceMaterial(record,slot,observed,flags))return false;out=observed;return true;
    }
};
Provider::Provider(Bindings b,Ports p):impl_(std::make_unique<Impl>(std::move(b),p)){}
Provider::~Provider()=default;
std::size_t Provider::preparationStage()const noexcept{return impl_->stage;}
bool Provider::reentryObserved()const noexcept{return impl_->reentered.load(std::memory_order_acquire);}
// Public operations below acquire the provider gate before touching context or
// the Lua-free native memory port. All target failures stop the current unit.
namespace {
struct Gate {std::atomic_flag& flag;bool owned;explicit Gate(std::atomic_flag& f):flag(f),owned(!f.test_and_set(std::memory_order_acquire)){}~Gate(){if(owned)flag.clear(std::memory_order_release);}};
}
Status Provider::prepareStep(const Context& context,cr::Memory memory) noexcept {
    auto& p=*impl_;Gate gate(p.busy);if(!gate.owned){p.reentered.store(true);return Status::Reentry;}
    const auto initialStage=p.stage;
    const auto finish=[&](){if(p.status==Status::Pending&&p.stage==initialStage)p.fail(Status::Schema);return p.status;};
    struct Rollback {Impl& p;std::size_t marks;bool ready,enumReady;decltype(p.packages) packages;bool committed=false;~Rollback(){if(!committed){p.catalog.count=marks;p.ready=ready;p.enumReady=enumReady;p.packages=packages;}}}rollback{p,p.catalog.count,p.ready,p.enumReady,p.packages};
    try{
        if(!p.start(context,memory,true))return finish();
        if(p.ready)return Status::Ready;
        const auto& base=p.bindings.data_->base;
        if(p.stage==0){
            Address klass=0,function=0,package=0,engine=0,enumeration=0,core=0;std::int32_t major=0,minor=0;std::uint64_t expected=0;cp::Identity corePackage{};
            if(!p.read(base.runtime()+0xee8150,major)||major!=5||!p.mark(&p.catalog,base.runtime()+0xee8150,major)||!p.read(base.runtime()+0xee8154,minor)||minor!=5||!p.mark(&p.catalog,base.runtime()+0xee8154,minor)||!p.get(cr::Role::UClassType,klass)||!p.capture(klass,p.uclass)||p.uclass.klass!=klass||!p.get(cr::Role::UFunctionType,function)||!p.capture(function,p.ufunction)||p.ufunction.klass!=klass||!p.native(base.ownerGetter(camera_owner::Role::PackageClass),package)||!p.capture(package,p.packageClass)||p.packageClass.klass!=klass||!p.package(Package::Engine,engine)||!p.capture(engine,p.enginePackage)||p.enginePackage.klass!=package||!p.literal(L"/Script/Engine",expected)||p.enginePackage.name!=expected||!p.package(Package::Core,core)||!p.capture(core,corePackage)||corePackage.klass!=package||!p.literal(L"/Script/CoreUObject",expected)||corePackage.name!=expected||!p.find(L"/Script/CoreUObject.Enum",enumeration)||!p.capture(enumeration,p.enumClass)||p.enumClass.klass!=klass||!p.literal(L"Enum",expected)||p.enumClass.name!=expected)return p.fail(Status::Schema),p.status;
            Address outer=0;if(!p.reference(cr::Role::Outer,p.enumClass.address,outer,&p.catalog)||outer!=core||!p.reference(cr::Role::Outer,engine,outer,&p.catalog)||outer||!p.reference(cr::Role::Outer,core,outer,&p.catalog)||outer)return p.fail(Status::Schema),p.status;
        }else if(p.stage<=classNames.size()){
            const auto i=p.stage-1;Address object=0;
            const bool fromAncestry=i==static_cast<std::size_t>(Class::Scene)||i==static_cast<std::size_t>(Class::Component);
            if(fromAncestry){if(!p.ancestor(i==static_cast<std::size_t>(Class::Scene)?Class::Primitive:Class::Scene,classNames[i],p.classes[i]))return finish();}
            else if(!(i==static_cast<std::size_t>(Class::Agent)?p.find(classPaths[i],object):p.findOwned(i==static_cast<std::size_t>(Class::Enum)?p.enumClass:p.uclass,p.enginePackage,classNames[i],object))||!p.capture(object,p.classes[i]))return finish();
            if(i==static_cast<std::size_t>(Class::Agent)){
                Address package=0,outer=0;std::uint64_t n=0;
                if(!p.package(Package::Game,package)||!p.capture(package,p.gamePackage)||p.gamePackage.klass!=p.packageClass.address||!p.literal(L"/Script/Stalker2",n)||p.gamePackage.name!=n||!p.reference(cr::Role::Outer,package,outer,&p.catalog)||outer||p.classes[i].klass!=p.uclass.address||!p.literal(L"Agent",n)||p.classes[i].name!=n||!p.reference(cr::Role::Outer,object,outer,&p.catalog)||outer!=package)return p.fail(Status::Schema),p.status;
            }else if(!fromAncestry&&!p.qualified(p.classes[i],classNames[i],i==static_cast<std::size_t>(Class::Enum)?p.enumClass:p.uclass))return finish();
        }else if(p.stage<=classNames.size()+requiredTypes){
            const auto i=p.stage-classNames.size()-1;
            constexpr std::array<Extra,8> entries{{Extra::BoolType,Extra::IntType,Extra::ByteType,Extra::ObjectType,Extra::EnumType,Extra::StrType,Extra::ArrayType,Extra::StructType}};
            constexpr std::array<const wchar_t*,8> names{{L"BoolProperty",L"IntProperty",L"ByteProperty",L"ObjectProperty",L"EnumProperty",L"StrProperty",L"ArrayProperty",L"StructProperty"}};
            Address storage=0,type=0;std::uint64_t name=0,expected=0;
            if(!p.native(p.extra(entries[i]),storage)||storage!=base.runtime()+(i<typeStorageRvas.size()?typeStorageRvas[i]:(i==6?0xf676d8:0xf67918))||!p.get(cr::Role::ToFieldClass,type,storage)||!cp::pointer(type)||!p.reference(cr::Role::TypeName,type,name,&p.catalog)||!p.literal(names[i],expected)||name!=expected)return p.fail(Status::Schema),p.status;
            Address stored=0;if(!p.read(storage,stored)||stored!=type||!p.mark(&p.catalog,storage,stored))return p.fail(Status::Schema),p.status;
            p.types[i]=type;
        }else if(p.stage<=classNames.size()+requiredTypes+p.functions.size()){
            if(!p.function(p.stage-classNames.size()-requiredTypes-1))return finish();
        }else if(p.stage<=classNames.size()+requiredTypes+p.functions.size()+p.properties.size()){
            const auto i=p.stage-classNames.size()-requiredTypes-p.functions.size()-1;Property property;std::uint64_t name=0,expected=0;std::int32_t size=0,dim=0;
            if(!p.native(p.extra(Extra::Property),property.address,p.classes[static_cast<std::size_t>(Class::Primitive)].address,fieldNames[i])||!cp::pointer(property.address)||!p.owner(property.address,p.classes[static_cast<std::size_t>(Class::Primitive)].address,&property.marks)||!p.type(property.address,i==0?Type::Bool:i==1?Type::Int:Type::Enum,&property.marks)||!p.name(property.address,name,&property.marks)||!p.literal(fieldNames[i],expected)||name!=expected||!p.reference(cr::Role::ArrayDim,property.address,dim,&property.marks)||dim!=1||!p.reference(cr::Role::ElementSize,property.address,size,&property.marks)||size!=(i==1?4:1)||!p.reference(cr::Role::PropertyOffset,property.address,property.offset,&property.marks)||property.offset<0||property.offset>1048576)return p.fail(Status::Schema),p.status;
            if(i==0){if(!p.reference(Extra::BoolOffset,property.address,property.byteOffset,&property.marks)||property.byteOffset>7||!p.reference(Extra::BoolMask,property.address,property.mask,&property.marks)||!property.mask||(property.mask&(property.mask-1)))return p.fail(Status::Schema),p.status;}
            if(i==2&&!p.enumProperty(property.address,&property.marks))return finish();
            if(!p.marks(property.marks))return finish();p.properties[i]=property;
        }else if(p.stage==classNames.size()+requiredTypes+p.functions.size()+p.properties.size()+1){
            Property property;Address field=0,klass=0;std::uint64_t name=0,expected=0;std::int32_t size=0,dim=0;
            if(!p.native(p.extra(Extra::Property),field,p.classes[static_cast<std::size_t>(Class::Level)].address,L"OwningWorld")||!p.owner(field,p.classes[static_cast<std::size_t>(Class::Level)].address,&property.marks)||!p.type(field,Type::Object,&property.marks)||!p.name(field,name,&property.marks)||!p.literal(L"OwningWorld",expected)||name!=expected||!p.reference(cr::Role::ArrayDim,field,dim,&property.marks)||dim!=1||!p.reference(cr::Role::ElementSize,field,size,&property.marks)||size!=8||!p.reference(cr::Role::PropertyOffset,field,property.offset,&property.marks)||property.offset<0||property.offset>1048576||!p.reference(Extra::ObjectClass,field,klass,&property.marks)||klass!=p.classes[static_cast<std::size_t>(Class::World)].address||!p.marks(property.marks))return p.fail(Status::Schema),p.status;
            property.address=field;p.levelWorld=property;
        }else if(p.stage==classNames.size()+requiredTypes+p.functions.size()+p.properties.size()+2){
            Property property;Address field=0,inner=0,innerType=0,klass=0,variant=0,owner=0;std::uint64_t name=0,expected=0;std::int32_t dim=0,size=0;bool isObject=true;
            if(!p.native(p.extra(Extra::Property),field,p.classes[static_cast<std::size_t>(Class::Mesh)].address,L"OverrideMaterials")||!p.owner(field,p.classes[static_cast<std::size_t>(Class::Mesh)].address,&property.marks)||!p.type(field,Type::Array,&property.marks)||!p.name(field,name,&property.marks)||!p.literal(L"OverrideMaterials",expected)||name!=expected||!p.reference(cr::Role::ArrayDim,field,dim,&property.marks)||dim!=1||!p.reference(cr::Role::ElementSize,field,size,&property.marks)||size!=16||!p.reference(cr::Role::PropertyOffset,field,property.offset,&property.marks)||property.offset<0||property.offset>1048576||!p.reference(Extra::ArrayInner,field,inner,&property.marks)||!cp::pointer(inner)||!p.reference(cr::Role::FieldClass,inner,innerType,&property.marks))return p.fail(Status::Schema),p.status;
            if(innerType!=p.types[static_cast<std::size_t>(Type::Object)]){
                Address storage=0,type=0,stored=0;std::uint64_t actualName=0,expectedName=0;
                if(!p.native(p.extra(Extra::ObjectPtrType),storage)||storage!=base.runtime()+0xf67570||!p.get(cr::Role::ToFieldClass,type,storage)||type!=innerType||!p.reference(cr::Role::TypeName,type,actualName,&p.catalog)||!p.literal(L"ObjectPtrProperty",expectedName)||actualName!=expectedName||!p.read(storage,stored)||stored!=type||!p.mark(&p.catalog,storage,stored))return p.fail(Status::Schema),p.status;
                p.types[static_cast<std::size_t>(Type::ObjectPtr)]=type;
            }
            if(!p.reference(cr::Role::ArrayDim,inner,dim,&property.marks)||dim!=1||!p.reference(cr::Role::ElementSize,inner,size,&property.marks)||size!=8||!p.reference(Extra::ObjectClass,inner,klass,&property.marks)||klass!=p.classes[static_cast<std::size_t>(Class::Material)].address||!p.get(cr::Role::FieldOwner,variant,inner)||!p.get(cr::Role::OwnerIsObject,isObject,variant)||isObject||!p.native(p.extra(Extra::OwnerToField),owner,variant)||owner!=field)return p.fail(Status::Schema),p.status;
            std::uint64_t ownerWord=0;if(!p.read(variant,ownerWord)||!p.mark(&property.marks,variant,ownerWord)||!p.marks(property.marks))return finish();
            property.address=field;p.overrides=property;
        }else if(p.stage==classNames.size()+requiredTypes+p.functions.size()+p.properties.size()+3){
            Property property;if(!p.storedObject(Class::SkinnedComponent,L"SkeletalMesh",Class::SkeletalMesh,property))return finish();p.skeletalAsset=property;
        }else if(p.stage==classNames.size()+requiredTypes+p.functions.size()+p.properties.size()+4){
            Property property;if(!p.storedObject(Class::SkinnedComponent,L"SkinnedAsset",Class::SkinnedAsset,property))return finish();p.skinnedAsset=property;
        }else if(p.stage==classNames.size()+requiredTypes+p.functions.size()+p.properties.size()+5){
            if(!p.skeletalStruct())return finish();
        }else if(p.stage==classNames.size()+requiredTypes+p.functions.size()+p.properties.size()+6){
            if(!p.skeletalMaterials())return finish();
        }else if(p.stage==classNames.size()+requiredTypes+p.functions.size()+p.properties.size()+7){
            Property property;if(!p.storedObject(Class::Pawn,L"Controller",Class::Controller,property))return finish();p.pawnController=property;
        }else{
            Address array=0;struct Array{Address data=0;std::int32_t count=0,max=0;}header;
            const auto& enumeration=p.classes[static_cast<std::size_t>(Class::Enum)];
            if(!p.native(p.extra(Extra::EnumNames),array,enumeration.address)||!p.read(array,header.data)||!p.mark(&p.catalog,array,header.data)||!p.read(array+8,header.count)||!p.mark(&p.catalog,array+8,header.count)||!p.read(array+12,header.max)||!p.mark(&p.catalog,array+12,header.max)||!cp::pointer(header.data)||header.count<10||header.count>32||header.max<header.count||header.max>128)return p.fail(Status::Schema),p.status;
            std::array<std::uint64_t,10> names{};std::bitset<10> found;std::bitset<256> values;
            for(std::size_t i=0;i<names.size();++i)if(!p.enumLiteral(i,names[i]))return finish();
            for(std::int32_t i=0;i<header.count;++i){std::uint64_t name=0;std::int64_t value=0;const auto at=header.data+static_cast<Address>(i)*16;if(!p.read(at,name)||!p.mark(&p.catalog,at,name)||!p.read(at+8,value)||!p.mark(&p.catalog,at+8,value))return finish();for(std::size_t j=0;j<names.size();++j)if(name==names[j]){if(found.test(j)||value!=static_cast<std::int64_t>(j)||values.test(static_cast<std::size_t>(value)))return p.fail(Status::Schema),p.status;found.set(j);values.set(static_cast<std::size_t>(value));if(j==0)p.defaultMask=static_cast<std::uint8_t>(value);}}
            if(!found.all()||!p.marks(p.catalog)||!p.live(enumeration))return p.fail(Status::Schema),p.status;
            for(const auto& klass:p.classes)if(!p.live(klass))return finish();
            for(std::size_t i=0;i<p.functions.size();++i)if(!p.functionCurrent(static_cast<Method>(i)))return finish();
            for(const auto& property:p.properties)if(!p.marks(property.marks))return finish();
            if(!p.marks(p.levelWorld.marks))return finish();
            if(!p.marks(p.overrides.marks))return finish();
            for(const auto* property:{&p.skeletalAsset,&p.skinnedAsset,&p.assetMaterials,&p.materialMember,&p.pawnController})if(!p.marks(property->marks))return finish();
            if(!p.live(p.skeletalMaterial)||!p.live(p.scriptStructClass)||!p.live(p.gamePackage))return finish();
            Address system=0,outer=0;std::uint64_t expected=0;
            if(!p.findOwned(p.classes[static_cast<std::size_t>(Class::System)],p.enginePackage,L"Default__KismetSystemLibrary",system)||!p.capture(system,p.system)||p.system.klass!=p.classes[static_cast<std::size_t>(Class::System)].address||!p.literal(L"Default__KismetSystemLibrary",expected)||p.system.name!=expected||!p.reference(cr::Role::Outer,system,outer)||outer!=p.enginePackage.address)return p.fail(Status::Schema),p.status;
            p.enumValues=values;p.enumReady=true;p.ready=true;p.status=Status::Ready;
        }
        if(!p.scope()||!p.packagesCurrent()||!p.marks(p.catalog))return finish();++p.stage;rollback.committed=true;return p.ready?Status::Ready:Status::Pending;
    }catch(...){return p.fail(Status::NativeCall),p.status;}
}
Capture Provider::capture(const Context& context,cr::Memory memory,Address component,Address actor,bool readOnlyShallow,bool* created,bool prepareShallowSerial,bool siblingOnly) noexcept {
    if(created)*created=false;
    Capture out;auto& p=*impl_;Gate gate(p.busy);if(!gate.owned){p.reentered.store(true);out.status=Status::Reentry;return out;}
    try{
        if(!p.start(context,memory)){out.status=p.status;return out;}
        struct ReadOnlyCapture {Impl& p;~ReadOnlyCapture(){p.readOnlyCapture=false;p.prepareShallowSerial=false;p.positiveSiblingOnly=false;}}readOnlyCapture{p};
        p.readOnlyCapture=readOnlyShallow;p.prepareShallowSerial=readOnlyShallow&&prepareShallowSerial;p.positiveSiblingOnly=siblingOnly;
        Record record;CaptureObservation observation;bool sibling=false;
        if(readOnlyShallow){sibling=p.siblingPath(component,actor,record,observation);
            if(!sibling&&p.status!=Status::Ready){out.status=p.status;return out;}}
        if(!sibling){if(siblingOnly){out.status=Status::UnsupportedSource;return out;}
            if(!p.path(component,actor,record,&observation)){out.status=p.status;return out;}}
        for(std::size_t i=0;i<p.recordCount;++i){auto& old=p.records[i];if(!old.retired&&old.generation==context.generation&&old.component==record.component){if(!p.renew(old,false)){out.status=p.status;return out;}out={Status::Ready,old.token,old.rootToken,old.component,old.actor,old.root,old.world};return out;}}
        std::size_t recordSlot=p.recordCount;for(std::size_t i=0;i<p.recordCount;++i)if(p.records[i].retired){recordSlot=i;break;}
        if(recordSlot==p.records.size()||!p.nextToken||p.nextToken==UINT64_MAX){out.status=Status::Capacity;return out;}
        RootRecord* root=nullptr;for(std::size_t i=0;i<p.rootCount;++i){auto& r=p.roots[i];if(!r.retired&&r.generation==context.generation&&r.actor==record.actor&&r.root==record.root&&r.world==record.world){root=&r;break;}}
        if(!root){std::size_t rootSlot=p.rootCount;for(std::size_t i=0;i<p.rootCount;++i)if(p.roots[i].retired){rootSlot=i;break;}if(rootSlot==p.roots.size()||p.nextToken>=UINT64_MAX-1){out.status=Status::Capacity;return out;}root=&p.roots[rootSlot];if(rootSlot==p.rootCount)++p.rootCount;*root={{p.nextToken++},context.generation,record.actor,record.root,record.world,false};}
        record.token={p.nextToken++};record.rootToken=root->token;p.records[recordSlot]=record;if(recordSlot==p.recordCount)++p.recordCount;
        if(created)*created=true;
        out={Status::Ready,record.token,record.rootToken,record.component,record.actor,record.root,record.world};
    }catch(...){out.status=Status::NativeCall;}
    return out;
}
FieldsWork Provider::positiveSiblingWork()const noexcept{
    FieldsWork out;const auto& p=*impl_;if(!p.ready||p.poisoned)return out;
    std::size_t packages=0;for(const auto& value:p.packages)if(value.member.address)++packages;
    const auto packageReads=packages?12*packages+10:0;
    const auto close=23+p.levelWorld.marks.count+112+p.pawnController.marks.count+5+8*4;
    std::size_t ancestry=18;for(const auto method:{Method::Owner,Method::Parent,Method::Root})ancestry+=p.functions[static_cast<std::size_t>(method)].marks.count;
    // start; existing/new/reused-token complete closes; new leaf header;
    // <=112 saved class marks bound BOTH class walks to <=140 reads; World
    // result; two ancestry profiles; four shared identities; Outer/Owner/
    // Parent; <=three copied spine nodes;16 spare. Seven full scope replays.
    // A missing identity exits Pending BEFORE preparation, never exceeds this.
    out.reads=5+p.catalog.count+packageReads+3*close+5+140+5+2*ancestry+20+3+18+16;
    out.scopeChecks=7;out.bounded=out.reads<=2048;return out;
}
FieldsWork Provider::verifyCapturesWork(const Token* tokens,std::size_t count,bool additionalSibling)const noexcept{
    FieldsWork out;const auto& p=*impl_;const auto total=count+(additionalSibling?1u:0u);
    if(!p.ready||p.poisoned||!total||total>4||(count&&!tokens))return out;
    std::size_t packages=0;for(const auto& value:p.packages)if(value.member.address)++packages;
    out.reads=5+p.catalog.count+(packages?12*packages+10:0)+16;
    for(std::size_t n=0;n<count;++n){const Record* r=nullptr;for(std::size_t i=0;i<p.recordCount;++i)if(p.records[i].token.value==tokens[n].value){r=&p.records[i];break;}
        if(!r||r->retired||!r->count||r->count>4)return {};
        out.reads+=23+p.levelWorld.marks.count+r->agentClassChain.count+p.pawnController.marks.count+(null(r->controller)?0u:5u)+8*r->count;}
    if(additionalSibling)out.reads+=23+p.levelWorld.marks.count+112+p.pawnController.marks.count+5+8*4;
    out.scopeChecks=2+total;out.bounded=out.reads<=2048;return out;
}
Status Provider::verifyCaptures(const Context& context,cr::Memory memory,const Token* tokens,std::size_t count) noexcept {
    auto& p=*impl_;Gate gate(p.busy);if(!gate.owned){p.reentered.store(true);return Status::Reentry;}
    try{if(!tokens||!count||count>4)return Status::Schema;if(!p.start(context,memory))return p.status;
        for(std::size_t i=0;i<count;++i){auto* record=p.token(tokens[i]);if(!record)return Status::Token;
            if(!p.renewUnchanged(*record,false))return p.status;}return p.status;
    }catch(...){return Status::NativeCall;}
}
Status Provider::current(const Context& context,cr::Memory memory,Token token,bool restoring) noexcept {
    auto& p=*impl_;Gate gate(p.busy);if(!gate.owned){p.reentered.store(true);return Status::Reentry;}
    try{if(!p.start(context,memory))return p.status;auto* record=p.token(token);if(!record)return Status::Token;return p.renew(*record,restoring)?Status::Ready:p.status;}catch(...){return Status::NativeCall;}
}
bool Provider::extinctionCurrentRaw(cr::Memory memory,const ExtinctionProof& proof) noexcept {
    if(proof.status!=Status::Ready||!proof.extinct||!proof.token.value||!proof.root.value||!proof.generation||
        !cp::identity(proof.component,true)||proof.component.serial>0x3fffffff||
        !cp::identity(proof.world,true)||!cp::identity(proof.selectedPlayerController,true)||
        proof.count<1||proof.count>32000000||proof.component.index>=proof.count||
        proof.countCell<0x10000||proof.countCell>=0x800000000000ull||(proof.countCell&3)||
        !cp::pointer(proof.chunksCell)||!cp::pointer(proof.chunks)||!cp::pointer(proof.chunk))return false;
    const auto index=static_cast<Address>(proof.component.index);
    if(proof.chunkCell!=proof.chunks+(index/65536)*8||proof.itemCell!=proof.chunk+(index%65536)*24)return false;
    Address replacement=0;std::int32_t serial=0;std::memcpy(&replacement,proof.item.data(),8);std::memcpy(&serial,proof.item.data()+16,4);
    if(!extinctSlot(proof.component.address,replacement,serial,proof.item))return false;
    std::int32_t count=0;Address chunks=0,chunk=0;std::array<unsigned char,24> item{};
    // Appending unrelated UObjects does not renew or invalidate this exact
    // old slot. Keep the saved table/chunk/full item witness; shrinking or an
    // unbounded count remains unavailable. No old/replacement UObject is read.
    return cr::rawRead(memory,proof.countCell,count)&&count>=proof.count&&count<=32000000&&
        cr::rawRead(memory,proof.chunksCell,chunks)&&chunks==proof.chunks&&
        cr::rawRead(memory,proof.chunkCell,chunk)&&chunk==proof.chunk&&
        cr::rawRead(memory,proof.itemCell,item)&&item==proof.item;
}
ExtinctionProof Provider::extinction(const Context& context,cr::Memory memory,Token token) noexcept {
    ExtinctionProof out;auto& p=*impl_;Gate gate(p.busy);if(!gate.owned){p.reentered.store(true);out.status=Status::Reentry;return out;}
    try{
        if(!p.start(context,memory)){out.status=p.status;return out;}
        const auto* record=p.token(token);
        if(!record||record->retired||record->generation!=context.generation||record->world!=context.world||
            record->selectedPlayerController!=context.selectedPlayerController){out.status=Status::Token;return out;}
        out.token=record->token;out.root=record->rootToken;out.generation=record->generation;
        out.component=record->component;out.world=record->world;out.selectedPlayerController=record->selectedPlayerController;
        if(!cp::identity(out.component,true)||out.component.serial>0x3fffffff||!p.live(context.world,true)){out.status=Status::Identity;return out;}
        out.countCell=p.bindings.data_->base.objectCount();out.chunksCell=p.bindings.data_->base.objectChunks();
        if(!p.read(out.countCell,out.count)||out.count<1||out.count>32000000||out.component.index>=out.count||
            !p.read(out.chunksCell,out.chunks)||!cp::pointer(out.chunks)){out.status=Status::Identity;return out;}
        const auto index=static_cast<Address>(out.component.index);out.chunkCell=out.chunks+(index/65536)*8;
        if(!p.read(out.chunkCell,out.chunk)||!cp::pointer(out.chunk)){out.status=Status::Identity;return out;}
        out.itemCell=out.chunk+(index%65536)*24;
        if(!p.read(out.itemCell,out.item)){out.status=Status::Identity;return out;}
        Address actual=0;std::uint32_t flags=0;std::int32_t serial=0;
        std::memcpy(&actual,out.item.data(),8);std::memcpy(&flags,out.item.data()+8,4);std::memcpy(&serial,out.item.data()+16,4);
        if(actual==out.component.address){
            // A same-address serial change or flags alone never proves death.
            std::int32_t count=0;Address chunks=0,chunk=0;std::array<unsigned char,24> item{};
            out.status=serial==out.component.serial&&!(flags&0x10200000u)&&p.scope()&&
                p.read(out.countCell,count)&&count>=out.count&&count<=32000000&&p.read(out.chunksCell,chunks)&&chunks==out.chunks&&
                p.read(out.chunkCell,chunk)&&chunk==out.chunk&&p.read(out.itemCell,item)&&item==out.item&&p.passive()?Status::Ready:Status::Identity;
            if(out.status==Status::Ready)out.count=count;
            return out;
        }
        if(!extinctSlot(out.component.address,actual,serial,out.item)){out.status=Status::Identity;return out;}
        out.status=Status::Ready;out.extinct=true;
        // This route never calls renew/path/close or reads any saved instance.
        std::int32_t count=0;Address chunks=0,chunk=0;std::array<unsigned char,24> item{};
        if(!p.scope()||!p.read(out.countCell,count)||count<out.count||count>32000000||!p.read(out.chunksCell,chunks)||chunks!=out.chunks||
            !p.read(out.chunkCell,chunk)||chunk!=out.chunk||!p.read(out.itemCell,item)||item!=out.item||!p.scope()){
            out.extinct=false;out.status=p.status==Status::Ready?Status::Identity:p.status;
        }else out.count=count;
    }catch(...){out.extinct=false;out.status=Status::Read;}
    return out;
}
Read Provider::field(const Context& context,cr::Memory memory,Token token,Field field,bool restoring) noexcept {
    Read out;auto& p=*impl_;Gate gate(p.busy);if(!gate.owned){p.reentered.store(true);out.status=Status::Reentry;return out;}
    try{if(!p.start(context,memory)){out.status=p.status;return out;}auto* r=p.token(token);if(!r){out.status=Status::Token;return out;}if(!p.renew(*r,restoring)||!p.readField(*r,field,out.value)||!p.renew(*r,restoring)){out.status=p.status;return out;}out.status=Status::Ready;}catch(...){out.status=Status::NativeCall;}return out;
}
FieldsRead Provider::fields(const Context& context,cr::Memory memory,Token token,bool restoring) noexcept {
    FieldsRead out;auto& p=*impl_;Gate gate(p.busy);if(!gate.owned){p.reentered.store(true);out.status=Status::Reentry;return out;}
    try{
        if(!p.start(context,memory)){out.status=p.status;return out;}auto* r=p.token(token);if(!r){out.status=Status::Token;return out;}
        if(!p.renew(*r,restoring)){out.status=p.status;return out;}
        for(std::size_t i=0;i<out.values.size();++i)if(!p.readField(*r,static_cast<Field>(i),out.values[i])){out.status=p.status;return out;}
        if(!p.renew(*r,restoring)){out.status=p.status;return out;}
        // Closing selected-view validation can call its native memory port.
        // Recheck every scalar after that boundary, including no-op fields.
        // readField is raw/reflected metadata only, with no UObject callback.
        for(std::size_t i=0;i<out.values.size();++i){std::int32_t value=0;
            if(!p.readField(*r,static_cast<Field>(i),value)){out.status=p.status;return out;}
            if(value!=out.values[i]){out.status=Status::SourceChanged;return out;}}
        out.status=Status::Ready;
    }catch(...){out.status=Status::NativeCall;}return out;
}
FieldsRead Provider::transactFields(const Context& context,cr::Memory memory,Token token,bool restoring,const FieldsJournal& journal,bool refresh) noexcept {
    FieldsRead out;auto& p=*impl_;Gate gate(p.busy);if(!gate.owned){p.reentered.store(true);out.status=Status::Reentry;return out;}
    bool intent=false,pulse=false,changed=false;Field entered=Field::RenderCustomDepth;
    const auto complete=[&](Status status){if(intent){journal.finish(journal.user,entered,status);intent=false;}
        if(pulse){journal.refreshFinish(journal.user,status);pulse=false;}out.status=status;};
    try{
        if(!journal.plan||!journal.intent||!journal.finish){out.status=Status::Schema;return out;}
        if(refresh&&(restoring||!journal.refreshIntent||!journal.refreshFinish)){out.status=Status::Schema;return out;}
        if(!fieldsWork(token,restoring).bounded){out.status=Status::UnsupportedSource;return out;}
        if(!p.start(context,memory)){out.status=p.status;return out;}auto* r=p.token(token);if(!r){out.status=Status::Token;return out;}
        // The batched lane deliberately never rebuilds a changed path. That
        // more expensive cleanup remains the separately guarded single lane.
        const auto renew=[&]{return p.renewUnchanged(*r,restoring);};
        if(!renew()){out.status=p.status;return out;}
        for(std::size_t i=0;i<out.values.size();++i)if(!p.readField(*r,static_cast<Field>(i),out.values[i])){out.status=p.status;return out;}
        auto expected=out.values,wanted=expected;std::uint8_t change=0;
        if(!journal.plan(journal.user,expected,wanted,change)||change>7){out.status=Status::Schema;return out;}
        for(std::size_t i=0;i<wanted.size();++i)if(!p.value(static_cast<Field>(i),wanted[i])){out.status=Status::Schema;return out;}
        constexpr std::array<Field,3> order{{Field::StencilWriteMask,Field::StencilValue,Field::RenderCustomDepth}};
        for(std::size_t n=0;n<order.size();++n){const auto field=order[restoring?order.size()-1-n:n];const auto index=static_cast<std::size_t>(field);
            if(!(change&(1u<<index))||wanted[index]==expected[index])continue;
            std::int32_t actual=0;if(!p.readField(*r,field,actual)){out.status=p.status;return out;}
            if(actual!=expected[index]){out.status=Status::SourceChanged;return out;}
            if(!journal.intent(journal.user,field,actual,wanted[index])){out.status=Status::Schema;return out;}
            entered=field;intent=true;
            const auto method=field==Field::RenderCustomDepth?Method::SetDepth:field==Field::StencilValue?Method::SetStencil:Method::SetMask;
            alignas(8)std::array<unsigned char,24> params{};std::memcpy(params.data(),&wanted[index],field==Field::StencilValue?4:1);
            if(!p.write(method,p.closing,params.data())){complete(p.status);return out;}
            // A setter is the only external engine callback in this loop.
            // No later write or lease completion adopts its old path proof.
            if(!renew()||!p.readField(*r,field,actual)||actual!=wanted[index]){complete(Status::WriteUncertain);return out;}
            complete(Status::Ready);expected[index]=wanted[index];changed=true;
        }
        // CPU equality does not establish a current render proxy. Renew only
        // an unchanged privately owned tuple through the exact engine helper
        // used by SetRenderCustomDepth. No false depth edge exists, including
        // when Host expires during the callback. Borrowed state stays inert.
        if(refresh&&!changed&&expected[0]==1&&journal.refreshIntent(journal.user)){
            pulse=true;
            if(!p.dirtyRenderState(p.closing)){complete(p.status);return out;}
            if(!renew()){complete(Status::WriteUncertain);return out;}
            for(std::size_t i=0;i<expected.size();++i){std::int32_t actual=0;
                if(!p.readField(*r,static_cast<Field>(i),actual)||actual!=expected[i]){complete(Status::WriteUncertain);return out;}}
            complete(Status::Ready);
        }
        if(!renew()){out.status=p.status;return out;}
        for(std::size_t i=0;i<out.values.size();++i){if(!p.readField(*r,static_cast<Field>(i),out.values[i])){out.status=p.status;return out;}
            if(out.values[i]!=expected[i]){out.status=Status::SourceChanged;return out;}}
        out.status=Status::Ready;
    }catch(...){if(intent||pulse)complete(Status::WriteUncertain);else out.status=Status::NativeCall;}return out;
}
FieldsRead Provider::refreshRenderState(const Context& context,cr::Memory memory,Token token,const std::array<std::int32_t,3>& expected)noexcept{
    FieldsRead out;auto& p=*impl_;Gate gate(p.busy);if(!gate.owned){p.reentered.store(true);out.status=Status::Reentry;return out;}
    try{
        if(expected[0]!=1){out.status=Status::Schema;return out;}
        if(!p.start(context,memory)){out.status=p.status;return out;}auto* r=p.token(token);if(!r){out.status=Status::Token;return out;}
        if(!p.renew(*r,false)){out.status=p.status;return out;}
        for(std::size_t i=0;i<expected.size();++i)if(!p.readField(*r,static_cast<Field>(i),out.values[i])||out.values[i]!=expected[i]){out.status=p.status==Status::Ready?Status::SourceChanged:p.status;return out;}
        if(!p.dirtyRenderState(p.closing)){out.status=p.status;return out;}
        if(!p.renew(*r,false)){out.status=Status::WriteUncertain;return out;}
        for(std::size_t i=0;i<expected.size();++i)if(!p.readField(*r,static_cast<Field>(i),out.values[i])||out.values[i]!=expected[i]){out.status=Status::WriteUncertain;return out;}
        out.status=Status::Ready;
    }catch(...){out.status=Status::WriteUncertain;}return out;
}
FieldsWork Provider::fieldsWork(Token token,bool restoring)const noexcept {
    FieldsWork out;const auto& p=*impl_;if(!p.ready||p.poisoned)return out;const Record* r=nullptr;
    for(std::size_t i=0;i<p.recordCount;++i)if(p.records[i].token.value==token.value){r=&p.records[i];break;}
    if(!r||r->retired||!r->count||r->count>r->path.size())return out;
    std::size_t packages=0;for(const auto& value:p.packages)if(value.member.address)++packages;
    const auto packageReads=packages?12*packages+10:0;
    const auto close=23+p.levelWorld.marks.count+r->agentClassChain.count+p.pawnController.marks.count+
        (null(r->controller)?0u:5u)+8*r->count;
    const auto renew=close+(restoring?9+2*r->count+(null(r->controller)?0u:2u):0);
    std::size_t fields=0,functions=0;for(const auto& property:p.properties)fields+=property.marks.count+6;
    for(const auto method:{Method::SetDepth,Method::SetStencil,Method::SetMask})functions+=p.functions[static_cast<std::size_t>(method)].marks.count;
    // start + five full renewals + three fully sealed typed setters + four
    // complete scalar tuples.16 spare reads keep the bound conservative.
    out.reads=5+p.catalog.count+packageReads+5*renew+3*close+30+2*functions+3*(packageReads+p.catalog.count)+4*fields+16;
    out.scopeChecks=10;out.bounded=out.reads<=2048;return out;
}
FieldsWork Provider::verifyFieldsWork(const std::array<Token,3>& tokens,std::size_t count,bool restoring)const noexcept {
    FieldsWork out;const auto& p=*impl_;if(!p.ready||p.poisoned||!count||count>tokens.size())return out;
    std::size_t packages=0;for(const auto& value:p.packages)if(value.member.address)++packages;
    out.reads=5+p.catalog.count+(packages?12*packages+10:0)+16;
    std::size_t fields=0;for(const auto& property:p.properties)fields+=property.marks.count+6;
    for(std::size_t n=0;n<count;++n){const Record* r=nullptr;for(std::size_t i=0;i<p.recordCount;++i)if(p.records[i].token.value==tokens[n].value){r=&p.records[i];break;}
        if(!r||r->retired||!r->count||r->count>r->path.size())return {};
        const auto close=23+p.levelWorld.marks.count+r->agentClassChain.count+p.pawnController.marks.count+(null(r->controller)?0u:5u)+8*r->count;
        out.reads+=close+(restoring?9+2*r->count+(null(r->controller)?0u:2u):0)+fields;}
    out.scopeChecks=2+count;out.bounded=out.reads<=2048;return out;
}
Status Provider::verifyFields(const Context& context,cr::Memory memory,const std::array<Token,3>& tokens,
    const std::array<std::array<std::int32_t,3>,3>& expected,std::size_t count,bool restoring)noexcept {
    auto& p=*impl_;Gate gate(p.busy);if(!gate.owned){p.reentered.store(true);return Status::Reentry;}
    try{
        if(!verifyFieldsWork(tokens,count,restoring).bounded)return Status::UnsupportedSource;
        if(!p.start(context,memory))return p.status;
        // No UObject getter/setter follows the shared metadata entry. All
        // subsequent renewals and tuple reads are raw, bounded native proofs.
        for(std::size_t n=0;n<count;++n){auto* record=p.token(tokens[n]);if(!record)return Status::Token;
            if(!p.renewUnchanged(*record,restoring))return p.status;
            for(std::size_t i=0;i<3;++i){std::int32_t value=0;if(!p.readField(*record,static_cast<Field>(i),value))return p.status;
                if(value!=expected[n][i])return Status::SourceChanged;}}
        return p.status;
    }catch(...){return Status::NativeCall;}
}
Read Provider::numMaterials(const Context& context,cr::Memory memory,Token token,bool restoring) noexcept {
    Read out;auto& p=*impl_;Gate gate(p.busy);if(!gate.owned){p.reentered.store(true);out.status=Status::Reentry;return out;}
    try{if(!p.start(context,memory)){out.status=p.status;return out;}auto* r=p.token(token);if(!r){out.status=Status::Token;return out;}if(!p.renew(*r,restoring)||!p.number(*r,out.value)||!p.renew(*r,restoring)){out.status=p.status;return out;}out.status=Status::Ready;}catch(...){out.status=Status::NativeCall;}return out;
}
Read Provider::material(const Context& context,cr::Memory memory,Token token,std::uint32_t slot,bool restoring) noexcept {
    Read out;auto& p=*impl_;Gate gate(p.busy);if(!gate.owned){p.reentered.store(true);out.status=Status::Reentry;return out;}
    try{if(!p.start(context,memory)){out.status=p.status;return out;}auto* r=p.token(token);if(!r){out.status=Status::Token;return out;}if(!p.renew(*r,restoring)||!p.material(p.closing,slot,out.material,true,true)||!p.renew(*r,restoring)){out.material={};out.status=p.status;return out;}out.status=Status::Ready;}catch(...){out.material={};out.status=Status::NativeCall;}return out;
}
Read Provider::customDepthMode(const Context& context,cr::Memory memory) noexcept {
    Read out;auto& p=*impl_;Gate gate(p.busy);if(!gate.owned){p.reentered.store(true);out.status=Status::Reentry;return out;}
    try{if(!p.start(context,memory)||!p.live(p.system)){out.status=p.status;return out;}
        alignas(8)std::array<unsigned char,24> params{};constexpr char16_t text[]=u"r.CustomDepth";struct String{const char16_t* data;std::int32_t count,max;}string{text,14,14};static_assert(sizeof(String)==16);std::memcpy(params.data(),&string,16);
        if(!p.invoke(Method::Console,p.system,params.data())){out.status=p.status;return out;}std::memcpy(&out.value,params.data()+16,4);out.status=Status::Ready;
    }catch(...){out.status=Status::NativeCall;}return out;
}
Read Provider::replaceField(const Context& context,cr::Memory memory,Token token,Field field,std::int32_t expected,std::int32_t wanted,bool restoring) noexcept {
    Read out;auto& p=*impl_;Gate gate(p.busy);if(!gate.owned){p.reentered.store(true);out.status=Status::Reentry;return out;}
    try{
        if(!p.start(context,memory)){out.status=p.status;return out;}auto* r=p.token(token);if(!r){out.status=Status::Token;return out;}if(!p.value(field,expected)||!p.value(field,wanted)){out.status=Status::Schema;return out;}
        if(!p.renew(*r,restoring)||!p.readField(*r,field,out.value)){out.status=p.status;return out;}if(out.value!=expected){out.status=Status::SourceChanged;return out;}
        const auto method=field==Field::RenderCustomDepth?Method::SetDepth:field==Field::StencilValue?Method::SetStencil:Method::SetMask;
        alignas(8)std::array<unsigned char,24> params{};std::memcpy(params.data(),&wanted,field==Field::StencilValue?4:1);
        if(!p.write(method,p.closing,params.data())){out.status=p.status==Status::WriteUncertain?Status::WriteUncertain:p.status;return out;}
        if(!p.renew(*r,restoring)||!p.readField(*r,field,out.value)){out.status=Status::WriteUncertain;return out;}out.status=out.value==wanted?Status::Ready:Status::WriteUncertain;
    }catch(...){out.status=Status::WriteUncertain;}return out;
}
Read Provider::replaceMaterial(const Context& context,cr::Memory memory,Token token,std::uint32_t slot,const cp::Identity& expected,const cp::Identity& wanted,const Acquisition& acquisition,bool restoring) noexcept {
    Read out;auto& p=*impl_;Gate gate(p.busy);if(!gate.owned){p.reentered.store(true);out.status=Status::Reentry;return out;}
    try{
        if(!p.start(context,memory)){out.status=p.status;return out;}auto* r=p.token(token);if(!r){out.status=Status::Token;return out;}
        if(!p.isA(r->component,Class::Mesh)){out.status=Status::UnsupportedSource;return out;}
        if((!null(expected)&&(!p.live(expected,true)||!p.isA(expected,Class::Material)))||(!null(wanted)&&(!p.live(wanted,true)||!p.isA(wanted,Class::Material)))){out.status=p.status;return out;}
        if(!p.renew(*r,restoring)||!p.material(*r,slot,out.material)){out.status=p.status;return out;}if(out.material!=expected){out.status=Status::SourceChanged;return out;}
        if(!p.ports.verifyAcquisition){out.status=Status::Ticket;return out;}bool ticket=false;
        try{ticket=p.ports.verifyAcquisition(p.ports.user,context,r->rootToken,slot,expected,wanted,acquisition);}catch(...){ticket=false;}
        if(!ticket||!p.scope()){out.status=Status::Ticket;return out;}
        // Closing expected-slot check follows the native ledger callback. No
        // callback can silently exchange the source during ticket validation.
        if(!p.material(*r,slot,out.material,false)||out.material!=expected||(!null(wanted)&&!p.live(wanted,true))){out.status=p.status==Status::Ready?Status::SourceChanged:p.status;return out;}
        OverrideWitness witness;if(!p.overrideWitness(*r,slot,expected,witness)){out.status=p.status;return out;}
        alignas(8)std::array<unsigned char,24> params{};std::memcpy(params.data(),&slot,4);std::memcpy(params.data()+8,&wanted.address,8);
        if(!p.write(Method::SetMaterial,p.closing,params.data(),&witness)){out.status=p.status==Status::WriteUncertain?Status::WriteUncertain:p.status;return out;}
        OverrideWitness readback;
        if(!p.renew(*r,restoring)||!p.material(*r,slot,out.material)||!p.overrideWitness(*r,slot,out.material,readback)){out.status=Status::WriteUncertain;return out;}out.status=out.material==wanted?Status::Ready:Status::WriteUncertain;
    }catch(...){out.status=Status::WriteUncertain;}return out;
}
bool Provider::enumValue(std::uint8_t value)const noexcept{return impl_->ready&&impl_->enumReady&&impl_->enumValues.test(value);}
bool Provider::defaultWriteMask(std::uint8_t& value)const noexcept{if(!impl_->ready||!impl_->enumReady)return false;value=impl_->defaultMask;return true;}
bool Provider::retireToken(Token token,std::uint64_t generation) noexcept {
    auto& p=*impl_;Gate gate(p.busy);if(!gate.owned){p.reentered.store(true);return false;}
    auto* record=p.token(token);if(!record||!generation||record->generation!=generation)return false;
    record->retired=true;
    for(std::size_t i=0;i<p.rootCount;++i){auto& root=p.roots[i];if(root.token.value!=record->rootToken.value||root.generation!=generation)continue;
        bool live=false;for(std::size_t j=0;j<p.recordCount;++j)if(!p.records[j].retired&&p.records[j].rootToken.value==root.token.value){live=true;break;}
        if(!live)root.retired=true;break;}
    return true;
}
void Provider::retireGeneration(std::uint64_t generation) noexcept {auto& p=*impl_;Gate gate(p.busy);if(!gate.owned){p.reentered.store(true);return;}for(std::size_t i=0;i<p.recordCount;++i)if(p.records[i].generation==generation)p.records[i].retired=true;for(std::size_t i=0;i<p.rootCount;++i)if(p.roots[i].generation==generation)p.roots[i].retired=true;}
} // namespace zonefpv::thermal_components
