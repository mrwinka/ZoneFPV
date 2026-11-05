#include "native_thermal_materials.h"
#include <algorithm>
#include <cstring>

namespace zonefpv::thermal_materials {
#ifdef _MSC_VER
#define ZFPV_MATERIAL_NOINLINE __declspec(noinline)
#else
#define ZFPV_MATERIAL_NOINLINE
#endif
namespace {
enum Extra {Dispatch,DefaultObject,NameType,ObjectType,EnumType,StructType,ByteType,PropertyClass,
    Struct,Underlying,Enum,Serial,StructSize,StructAlignment,OwnerField,ScriptStructClass,
    InternalIndex,ObjectItem,ItemFlags,SetRoot,ClearRoot};
struct Profile {const char* name;Address rva;std::array<unsigned char,32> bytes;};
// Exact named exports/32B windows generated from the pinned on-disk UE4SS.
// The wrapper's configured ProcessEvent map remains a live dispatch boundary;
// missing maps throw/reject, never fall back to a guessed virtual slot.
constexpr std::array<Profile,21> profiles{{
    {"?ProcessEvent@UObject@Unreal@RC@@QEAAXPEAVUFunction@23@PEAX@Z",0x3647c0,{{0x48,0x89,0x5c,0x24,0x10,0x48,0x89,0x74,0x24,0x18,0x57,0x48,0x83,0xec,0x40,0x49,0x8b,0xf8,0x48,0x8b,0xf2,0x48,0x8b,0xd9,0x44,0x8b,0xd,0xd5,0xe3,0xc0,0x0,0x65}}},
    {"?GetClassDefaultObject@UClass@Unreal@RC@@QEAAAEAV?$TObjectPtr@VUObject@Unreal@RC@@@23@XZ",0x3902a0,{{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0x5,0x29,0xbe,0x0,0x65,0x48,0x8b,0x4,0x25,0x58,0x0,0x0,0x0,0xb9,0x70,0x1,0x0,0x0,0x48,0x8b,0x4}}},
    {"?StaticClassPtr@FNameProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ",0x3669b0,{{0x48,0x8d,0x5,0x21,0x36,0xc0,0x0,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x8d,0x5,0x81,0x10,0xc0,0x0,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc}}},
    {"?StaticClassPtr@FObjectProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ",0x3669d0,{{0x48,0x8d,0x5,0xb1,0xb,0xc0,0x0,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x8d,0x5,0xb1,0xb,0xc0,0x0,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc}}},
    {"?StaticClassPtr@FEnumProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ",0x3b3040,{{0x48,0x8d,0x5,0x31,0x52,0xbb,0x0,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x83,0xec,0x28,0x8b,0xd,0x5a,0xfb,0xbb,0x0,0x65,0x48,0x8b,0x4,0x25,0x58}}},
    {"?StaticClassPtr@FStructProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ",0x366a40,{{0x48,0x8d,0x5,0xd1,0xe,0xc0,0x0,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x8d,0x5,0x71,0x13,0xc0,0x0,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc}}},
    {"?StaticClassPtr@FByteProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ",0x3668a0,{{0x48,0x8d,0x5,0xe1,0x14,0xc0,0x0,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x48,0x8d,0x5,0x51,0x20,0xc0,0x0,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc}}},
    {"?GetPropertyClass@FObjectPropertyBase@Unreal@RC@@QEAAAEAV?$TObjectPtr@VUClass@Unreal@RC@@@23@XZ",0x3944c0,{{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0xe5,0xe6,0xbd,0x0,0x65,0x48,0x8b,0x4,0x25,0x58,0x0,0x0,0x0,0xb9,0x70,0x1,0x0,0x0,0x48,0x8b,0x4}}},
    {"?GetStruct@FStructProperty@Unreal@RC@@QEBAAEBV?$TObjectPtr@VUScriptStruct@Unreal@RC@@@23@XZ",0x3a24e0,{{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0xc5,0x6,0xbd,0x0,0x65,0x48,0x8b,0x4,0x25,0x58,0x0,0x0,0x0,0xb9,0x70,0x1,0x0,0x0,0x48,0x8b,0x4}}},
    {"?GetUnderlyingProp@FEnumProperty@Unreal@RC@@QEAAAEAPEAVFNumericProperty@23@XZ",0x3b2e80,{{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0x25,0xfd,0xbb,0x0,0x65,0x48,0x8b,0x4,0x25,0x58,0x0,0x0,0x0,0xb9,0x70,0x1,0x0,0x0,0x48,0x8b,0x4}}},
    {"?GetEnum@FEnumProperty@Unreal@RC@@QEAAAEAV?$TObjectPtr@VUEnum@Unreal@RC@@@23@XZ",0x3b2d80,{{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0x25,0xfe,0xbb,0x0,0x65,0x48,0x8b,0x4,0x25,0x58,0x0,0x0,0x0,0xb9,0x70,0x1,0x0,0x0,0x48,0x8b,0x4}}},
    {"?AllocateSerialNumber@FUObjectArray@Unreal@RC@@SAHH@Z",0x3afdc0,{{0x48,0x89,0x5c,0x24,0x8,0x57,0x48,0x83,0xec,0x50,0x8b,0xd9,0x85,0xc9,0x78,0x33,0x48,0x8b,0xd,0xf9,0x80,0xbb,0x0,0xe8,0x94,0x11,0x0,0x0,0x48,0x8b,0xc8,0xe8}}},
    {"?GetPropertiesSize@UStruct@Unreal@RC@@QEAAAEAHXZ",0x37db50,{{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0x55,0x50,0xbf,0x0,0x65,0x48,0x8b,0x4,0x25,0x58,0x0,0x0,0x0,0xb9,0x70,0x1,0x0,0x0,0x48,0x8b,0x4}}},
    {"?GetMinAlignment@UStruct@Unreal@RC@@QEBAAEBFXZ",0x37d8a0,{{0xe9,0x6b,0xff,0xff,0xff,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0xf5,0x52,0xbf,0x0,0x65}}},
    {"?ToField@FFieldVariant@Unreal@RC@@QEAAPEAVFField@23@XZ",0x24b610,{{0x83,0x3d,0x39,0xcb,0xc9,0x0,0x5,0x7f,0x11,0x75,0x9,0x83,0x3d,0x32,0xcb,0xc9,0x0,0x3,0x7d,0x6,0xf,0xb6,0x41,0x8,0xeb,0x5,0xf,0xb6,0x1,0x24,0x1,0x84}}},
    {"?StaticClass@UScriptStruct@Unreal@RC@@SAPEAVUClass@23@XZ",0x3e8140,{{0x48,0x89,0x5c,0x24,0x8,0x48,0x89,0x7c,0x24,0x10,0x55,0x48,0x8d,0xac,0x24,0x10,0xfc,0xff,0xff,0x48,0x81,0xec,0xf0,0x4,0x0,0x0,0x48,0x8b,0x5,0xdf,0x27,0xb0}}},
    {"?GetInternalIndex@UObjectBase@Unreal@RC@@QEAAHXZ",0x35da40,{{0x48,0x89,0x5c,0x24,0x10,0x48,0x89,0x6c,0x24,0x18,0x48,0x89,0x74,0x24,0x20,0x57,0x48,0x81,0xec,0x80,0x0,0x0,0x0,0x48,0x8b,0x5,0xe2,0xce,0xb8,0x0,0x48,0x33}}},
    {"?IndexToObject@FUObjectArray@Unreal@RC@@SAPEAUFUObjectItem@23@H@Z",0x3b2040,{{0x40,0x53,0x48,0x83,0xec,0x20,0x8b,0xd9,0x85,0xc9,0x78,0x33,0x48,0x8b,0xd,0x7d,0x5e,0xbb,0x0,0xe8,0x18,0xef,0xff,0xff,0x48,0x8b,0xc8,0xe8,0x10,0xe9,0xff,0xff}}},
    {"?GetFlags@FUObjectItem@Unreal@RC@@AEAAAEAHXZ",0x3b0160,{{0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0x45,0x2a,0xbc,0x0,0x65,0x48,0x8b,0x4,0x25,0x58,0x0,0x0,0x0,0xb9,0x70,0x1,0x0,0x0,0x48,0x8b,0x4}}},
    {"?SetRootSet@UObject@Unreal@RC@@QEAAXXZ",0x365dd0,{{0x48,0x83,0xec,0x28,0xe8,0x67,0x7c,0xff,0xff,0x8b,0xc8,0xe8,0x60,0xc2,0x4,0x0,0x48,0x8b,0xc8,0x48,0x83,0xc4,0x28,0xe9,0xd4,0xc7,0x4,0x0,0xcc,0xcc,0xcc,0xcc}}},
    {"?ClearRootSet@UObject@Unreal@RC@@QEAAXXZ",0x35b4d0,{{0x48,0x83,0xec,0x28,0xe8,0x67,0x25,0x0,0x0,0x8b,0xc8,0xe8,0x60,0x6b,0x5,0x0,0x48,0x8b,0xc8,0x48,0x83,0xc4,0x28,0xe9,0x4,0x73,0x5,0x0,0xcc,0xcc,0xcc,0xcc}}}
}};
constexpr std::array<Address,5> nativeRvas{{0x57b0584,0x11fa688,0x5855a00,0xd1e7e6,0x3de83be}};
constexpr std::array<std::array<unsigned char,32>,5> nativePrefixes{{
    {{0x56,0x57,0x48,0x83,0xec,0x48,0x4c,0x89,0xc6,0x48,0x89,0xd7,0x48,0x8b,0x5,0x29,0xb5,0x6e,0x4,0x48,0x31,0xe0,0x48,0x89,0x44,0x24,0x40,0x48,0xc7,0x44,0x24,0x38}},
    {{0x56,0x57,0x48,0x83,0xec,0x68,0x48,0x89,0xd7,0x48,0x89,0xce,0x48,0x8b,0x5,0x25,0x14,0xca,0x8,0x48,0x31,0xe0,0x48,0x89,0x44,0x24,0x60,0x48,0xc7,0x44,0x24,0x38}},
    {{0x56,0x57,0x53,0x48,0x83,0xec,0x40,0x4c,0x89,0xc6,0x48,0x89,0xd3,0x48,0x89,0xcf,0x48,0x8b,0x5,0xa9,0x60,0x64,0x4,0x48,0x31,0xe0,0x48,0x89,0x44,0x24,0x38,0x48}},
    {{0x56,0x57,0x48,0x81,0xec,0xa8,0x0,0x0,0x0,0x48,0x89,0xd7,0x48,0x89,0xce,0x48,0x8b,0x5,0xc4,0xd2,0x17,0x9,0x48,0x31,0xe0,0x48,0x89,0x84,0x24,0xa0,0x0,0x0}},
    {{0x56,0x57,0x53,0x48,0x81,0xec,0x80,0x0,0x0,0x0,0x4c,0x89,0xc6,0x48,0x89,0xd3,0x48,0x89,0xcf,0x48,0x8b,0x5,0xe8,0x36,0xb,0x6,0x48,0x31,0xe0,0x48,0x89,0x44}}
}};
constexpr std::array<std::uint32_t,5> sizes{{40,24,24,12,12}};
constexpr std::array<std::uint32_t,5> functionPolicies{{0x04022403,0x04820403,0x04820403,0x04020403,0x04020403}};
constexpr std::array<const wchar_t*,5> functions{{L"CreateDynamicMaterialInstance",L"SetVectorParameterValue",L"K2_GetVectorParameterValue",L"SetScalarParameterValue",L"K2_GetScalarParameterValue"}};
constexpr std::array<const wchar_t*,6> parameters{{L"EncodedTemperature",L"ThermalMode",L"StencilID",L"VolumeStrength",L"WorldFloor",L"WorldCeiling"}};
struct Field {const wchar_t* name;unsigned offset,size,type;const wchar_t* object;};
cr::GameByteProfile materialThunk(const cr::Bindings& base,std::size_t i){return base.updated()?thermal_updated::materialThunks[i]:cr::GameByteProfile{static_cast<std::uint32_t>(nativeRvas[i]),nativePrefixes[i]};}
struct RootWindow {Address rva;const char* bytes;};
constexpr std::array<RootWindow,15> rootWindows{{
    {0x365dd0,"4883ec28e8677cffff8bc8e860c20400488bc84883c428e9d4c70400"},
    {0x35b4d0,"4883ec28e8672500008bc8e8606b0500488bc84883c428e904730500"},
    {0x35da40,"48895c241048896c24184889742420574881ec80000000488b05e2ceb8004833c44889442470488be98b0d4551c10065488b042558000000ba70010000488b1cc84803da8b033905d087c0000f8f8d0000008b033905ce87c0000f8fb4000000488b05b987c000483b05da86c000744c803da187c000007416486348308b042989442430c6442433008b442430eb07486340308b0428488b4c24704833cce8bdce60004c8d9c2480000000498b5b18498b6b20498b7328498be35fc3488d153dbf6600488d4c2438e83317e6ff488d153c6fb200488d4c2438e84ee36000cc488d0d3687c000e845cf6000833d2a87c000ff0f855affffffe81359000088051587c000488d0d1287c000e8b5ce6000e93effffff488d0d0d87c000e810cf6000833d0187c000ff0f8533ffffff0f57c00f1144245048c74424600000000048c74424680000000041b815000000488d157c76a200488d4c2450e85288e6ff4c8d5424504c8b442450488b7c24684883ff074d0f47d048ba25232284e49cf2cb4c8b4c24604f8d1c0933c94d85db742548bbb3010000000100000f1f8000000000410fb6040a4833d0480fafd348ffc1493bcb72ec488b0db585c0004823ca4803c9488b059085c000488b5cc808483b1d7485c0007466488b34c8660f1f440000488d531048837b28077603488b12488d4c24504883ff07490f47c84c3b4b207407b901000000eb254d85c9750433c9eb1c4d8bc1e8979ce7ff85c00f95c1488b7c24684c8b4c24604c8b44245084c9740d483bde7406488b5b08eba433db488b050385c0004885db480f45c3488905cd85c0004883ff07764c488d147d02000000498bc04881fa00100000722f4883c2274d8b40f8492bc04883e8084883f81f761a48c7442420000000004533c94533c033d233c9ff15dd946600cc498bc8e884d2600090488d0d7c85c000e813cd6000e9aafdffff"},
    {0x3b2040,"40534883ec208bd985c97833488b0d7d5ebb00e818efffff488bc8e810e9ffff3b187d1b488b0d655ebb00e800efffff8bd3488bc84883c4205be911f1ffff33c04883c4205bc3"},
    {0x3b25c0,"ba00000040e936ffffff"},
    {0x3b27f0,"ba00000040e936ffffff"},
    {0x3b2500,"4889742410574883ec208b05405cb3008bf2488bf983f8057f438b0d345cb300750583f9077d3683f8047f1c750583f90d7d15488bcfe825d9ffff0930488b7424384883c4205fc3488bcfe810dcffff0930488b7424384883c4205fc3488bcf48895c2430e8f6dcffff488bcf488b1848c1fb200bdee8e5dcffff4863db488bcf48c1e320486300480bd8e8d0dcffff488b742438488918488b5c24304883c4205fc3"},
    {0x3b2730,"4889742410574883ec208b05105ab3008bfa488bf183f8057f478b0d045ab300750583f9077d3a83f8047f1e750583f90d7d17488bcef7d7e8f3d6ffff2138488b7424384883c4205fc3488bcee8ded9fffff7d72138488b7424384883c4205fc3488bce48895c2430e8c2dafffff7d7488bce488b1848c1fb2023dfe8afdaffff4863db488bce48c1e320486300480bd8e89adaffff488b742438488918488b5c24304883c4205fc3"},
    {0x3b0160,"40534883ec20488bd98b15452abc0065488b042558000000b970010000488b04d08b040139050a7fbb007f10486305fd7ebb004803c34883c4205bc3488d0df17ebb00e8c8a85b00833de57ebb00ff75db488d4c2430e845c5ffff8905cf7ebb00488d0dcc7ebb00e837a85b00486305bc7ebb004803c34883c4205bc3"},
    {0x3ac700,"48895c24084889742410574883ec70488b052ae2b3004833c448894424680f57c048c74424580000000041b80500000048c744246000000000488d1520069d00488d4c24480f11442448e8a19ce1ff488b7424604c8d5424484c8b4424584883fe074c8b4c244848ba25232284e49cf2cb4d0f47d133c94f8d1c004d85db742448bbb301000000010000660f1f440000410fb6040a48ffc14833d0480fafd3493bcb72ec488b0de5b7bb00488b05c6b7bb004823ca4803c9488b5cc808483b1da4b7bb007463488b3cc8660f1f44000048837b2807488d53107603488b124883fe07488d4c2448490f47c94c3b43207407b901000000eb224d85c0750433c9eb19e8eab0e2ff488b74246085c04c8b4424584c8b4c24480f95c184c9740d483bdf7406488b5b08eba733db488b3d36b7bb004885db480f45fb4883fe07764b488d147502000000498bc14881fa00100000722f4d8b49f84883c227492bc14883e8084883f81f761a4533c948c7442420000000004533c033d233c9ff1537a96100cc498bc9e8dee65b00483b3dd7b6bb0074228b4730488b4c24684833cce8fde05b004c8d5c2470498b5b10498b7318498be35fc3488d1504c16200488d4c2430e87a29e1ff488d158381ad00488d4c2430e895f55b00cc"},
    {0x3b0f70,"40534883ec20488bd98b15351cbc0065488b042558000000b970010000488b04d08b040139051a72bb007f104863050d72bb004803c34883c4205bc3488d0d0172bb00e8b89a5b00833df571bb00ff75db488d4c2430e8b5cdffff8905df71bb00488d0ddc71bb00e8279a5b00486305cc71bb004803c34883c4205bc3"},
    {0x3b0970,"40534883ec20488bd98b153522bc0065488b042558000000b970010000488b04d08b04013905a277bb007f104863059577bb004803c34883c4205bc3488d0d8977bb00e8b8a05b00833d7d77bb00ff75db488d4c2430e855caffff89056777bb00488d0d6477bb00e827a05b004863055477bb004803c34883c4205bc3"},
    {0x3b1190,"48895c2408574883ec208bda488bf9448b050e1abc0065488b042558000000b9700100004a8b04c08b04013905a370bb007f73833d866fb300047c467509833d7f6fb300137e3b488bcfe8710200004c8bc08bc3990fb7d203c28bc80fb7c02bc2c1f9104863d1498b080faf055f70bb004898480304d1488b5c24304883c4205fc3488bcfe836020000488bd08b053d70bb000fafc34898480302488b5c24304883c4205fc3488d0d2770bb00e82e985b00833d1b70bb00ff0f8574ffffffe8fc1300008b1089150470bb00488d0d0170bb00e89c975b00e956ffffff"},
    {0x3b1450,"40534883ec20488bd98b155517bc0065488b042558000000b970010000488b04d08b04013905926cbb007f10486305856cbb004803c34883c4205bc3488d0d796cbb00e8d8955b00833d6d6cbb00ff75db488d4c2430e875ceffff8905576cbb00488d0d546cbb00e847955b00486305446cbb004803c34883c4205bc3"},
    {0x3b2650,"4883ec288b0d5a05bc0065488b042558000000ba70010000488b04c88b040239058f5abb007f0c488d05825abb004883c428c3488d0d7a5abb00e8e1835b00833d6e5abb00ff75df488d4c2430e8fed0ffff8905585abb00488d0d555abb00e850835b00488d05455abb004883c428c3"}
}};
constexpr std::array<Field,5> factoryFields{{{L"WorldContextObject",0,8,1,L"/Script/CoreUObject.Object"},
    {L"Parent",8,8,1,L"/Script/Engine.MaterialInterface"},{L"OptionalName",16,8,0,nullptr},
    {L"CreationFlags",24,1,2,nullptr},{L"ReturnValue",32,8,1,L"/Script/Engine.MaterialInstanceDynamic"}}};
constexpr Field inputName{L"ParameterName",0,8,0,nullptr};
bool voidDispatch(Address entry,Address object,Address function,void* buffer) noexcept {
    return hn::callVoid(entry,reinterpret_cast<void*>(object),reinterpret_cast<void*>(function),buffer);
}
std::size_t recordIndex(std::size_t cell)noexcept{return cell>=2049&&cell<=2177?cell-2049:129;}
}
Bindings Bindings::bind(cr::Bindings base,cr::Memory memory,cr::Resolver resolve,void* user) noexcept {
    Bindings out;if(!base.ready()||!base.ownerReady()||!resolve)return out;
    for(std::size_t i=0;i<profiles.size();++i){Address entry=0;std::array<unsigned char,32>b{};
        try{entry=resolve(user,base.runtime(),profiles[i].name);}catch(...){return {};}
        if(entry!=base.runtime()+profiles[i].rva||!cr::rawRead(memory,entry,b.data(),b.size())||b!=profiles[i].bytes)return {};
        out.extra_[i]=entry;
    }
    for(std::size_t i=0;i<nativeRvas.size();++i){std::array<unsigned char,32>b{};
        if(!cr::rawRead(memory,base.game()+materialThunk(base,i).rva,b.data(),b.size())||b!=materialThunk(base,i).bytes)return {};}
    std::array<unsigned char,32> transientRoute{};
    if(!cr::rawRead(memory,base.game()+hn::transientPackageWindowFor(base.updated()).rva,transientRoute.data(),transientRoute.size())||transientRoute!=hn::transientPackageWindowFor(base.updated()).bytes)return {};
    out.base_=base;out.ready_=true;return out;
}
bool Factory::fail(Status s)noexcept{if(error_==Status::Ready)error_=s;return false;}
bool Factory::current()noexcept{
    if(error_!=Status::Ready)return false;
    if((!cold_&&(!phase_||!static_cast<bool>(*phase_)))||!context_.epoch||!context_.expectedEpoch||!context_.expectedThread||!memory_.thread||
        context_.epoch->load()!=context_.expectedEpoch)return fail(Status::WrongContext);
    try{if(memory_.thread(memory_.user)!=context_.expectedThread)return fail(Status::WrongContext);}catch(...){return fail(Status::WrongContext);}
    return context_.epoch->load()==context_.expectedEpoch||fail(Status::WrongContext);
}
bool Factory::start(thermal_host::Phase& phase)noexcept{
    cold_=false;counts_={};callLimit_=128;phase_=&phase;memory_=phase.memory();const auto c=phase.context();context_={c.epoch,c.expectedEpoch,c.expectedThread};
    error_=Status::Ready;return bindings_.ready_?current():fail(Status::Binding);
}
bool Factory::bytes(Address at,void*out,std::size_t size)noexcept{
    if(!current())return false;if(++counts_.reads>2048)return fail(Status::Budget);
    if(!cr::rawRead(memory_,at,out,size))return fail(Status::ReadFault);return current();
}
bool Factory::remember(Prepared&p,Address at,void*out,std::size_t size)noexcept{
    if(size>8||!size||p.count==p.cells.size()||!bytes(at,out,size))return fail(Status::Schema);
    auto& c=p.cells[p.count++];c.at=at;c.size=static_cast<std::uint8_t>(size);std::memcpy(c.bytes.data(),out,size);return true;
}
bool Factory::capture(Address at,cp::Identity& id,bool dynamic)noexcept{
    id={};Address chunks=0,chunk=0,actual=0;std::uint32_t f=0,sf=0;std::int32_t count=0;
    if(!cp::pointer(at)||!read(at,id.vtable)||!read(at+8,f)||(f&(dynamic?0x18030u:0x18000u))||
        !read(at+12,id.index)||!read(at+16,id.klass)||!read(at+24,id.name)||id.index<0||
        !read(bindings_.base_.objectCount(),count)||count<1||count>32000000||id.index>=count||
        !read(bindings_.base_.objectChunks(),chunks)||!cp::pointer(chunks)||
        !read(chunks+static_cast<Address>(id.index/65536)*8,chunk)||!cp::pointer(chunk))return fail(Status::Changed);
    const auto slot=chunk+static_cast<Address>(id.index%65536)*24;
    if(!read(slot,actual)||actual!=at||!read(slot+8,sf)||(sf&0x10200000u)||!read(slot+16,id.serial))return fail(Status::Changed);
    id.address=at;return cp::identity(id,dynamic)||fail(Status::Changed);
}
bool Factory::same(const cp::Identity&id,bool dynamic)noexcept{cp::Identity now{};return capture(id.address,now,dynamic)&&(id==now||fail(Status::Changed));}
bool Factory::object(Prepared&p,const cp::Identity&id)noexcept{
    if(!same(id))return false;for(std::size_t i=0;i<p.objectCount;++i)if(p.objects[i].address==id.address)return p.objects[i]==id||fail(Status::Changed);
    if(p.objectCount==p.objects.size())return fail(Status::Budget);p.objects[p.objectCount++]=id;return true;
}
bool Factory::ref(Prepared&p,cr::Role role,Address at,void*out,std::size_t size)noexcept{
    if(!current()||++counts_.calls>callLimit_)return fail(Status::Budget);const void* ptr=nullptr;
    if(!cr::callGetter(bindings_.base_.getter(role),ptr,reinterpret_cast<const void*>(at)))return fail(Status::GetterFault);
    return current()&&remember(p,reinterpret_cast<Address>(ptr),out,size);
}
bool Factory::extraRef(Prepared&p,std::size_t extra,Address at,void*out,std::size_t size)noexcept{
    if(!current()||extra>=bindings_.extra_.size()||++counts_.calls>callLimit_)return fail(Status::Budget);const void* ptr=nullptr;
    if(!cr::callGetter(bindings_.extra_[extra],ptr,reinterpret_cast<const void*>(at)))return fail(Status::GetterFault);
    return current()&&remember(p,reinterpret_cast<Address>(ptr),out,size);
}
bool Factory::literal(const wchar_t*text,std::uint64_t&word)noexcept{
    std::uint8_t ready=0;Address ctor=0;
    if(!read(bindings_.base_.runtime()+camera_owner::constructorReadyRva,ready)||ready!=1||
        !read(bindings_.base_.runtime()+camera_owner::constructorPointerRva,ctor)||!cp::codePointer(ctor)||++counts_.calls>callLimit_)return fail(Status::GetterFault);
    camera_owner::NameStorage storage{};void*ret=nullptr;
    if(!cr::callGetter(bindings_.base_.ownerGetter(camera_owner::Role::NameFindConstructor),ret,&storage,text,std::int32_t{0},static_cast<void*>(nullptr))||
        ret!=&storage||!current())return fail(Status::GetterFault);
    word=camera_owner::word(storage);std::uint8_t after=0;Address ptr=0;
    return read(bindings_.base_.runtime()+camera_owner::constructorReadyRva,after)&&after==1&&
        read(bindings_.base_.runtime()+camera_owner::constructorPointerRva,ptr)&&ptr==ctor&&camera_owner::plain(word)||fail(Status::Changed);
}
bool Factory::find(const wchar_t*text,Address&at)noexcept{
    if(!current()||++counts_.calls>callLimit_)return fail(Status::Budget);void*ret=nullptr;
    if(!cr::callGetter(bindings_.base_.getter(cr::Role::FindObject),ret,static_cast<void*>(nullptr),static_cast<void*>(nullptr),text,false,static_cast<void*>(nullptr)))return fail(Status::GetterFault);
    at=reinterpret_cast<Address>(ret);return current()&&cp::pointer(at)||fail(Status::Schema);
}
bool Factory::qualified(Prepared&p,const cp::Identity&id,const wchar_t*name,const wchar_t*package)noexcept{
    std::uint64_t n=0,pn=0;Address outer=0,root=0;cp::Identity oi{};
    return literal(name,n)&&literal(package,pn)&&id.name==n&&object(p,id)&&ref(p,cr::Role::Outer,id.address,&outer,8)&&
        capture(outer,oi)&&oi.name==pn&&object(p,oi)&&ref(p,cr::Role::Outer,outer,&root,8)&&!root||fail(Status::Schema);
}
bool Factory::type(Address at,cp::TypeIdentity& t,Prepared*p)noexcept{
    t={};t.address=at;Address name=0;
    if(!cp::pointer(at)||!current()||++counts_.calls>callLimit_)return fail(Status::Schema);
    if(!cr::callGetter(bindings_.base_.getter(cr::Role::TypeName),name,reinterpret_cast<const void*>(at))||!current())return fail(Status::GetterFault);
    if(p?!remember(*p,name,&t.name,8):!read(name,t.name))return false;
    if(++counts_.calls>callLimit_||!cr::callGetter(bindings_.base_.getter(cr::Role::TypeCastFlags),t.castFlags,reinterpret_cast<const void*>(at)))return fail(Status::GetterFault);
    return current()&&cp::typeIdentity(t)||fail(Status::Schema);
}
bool Factory::catalog(std::size_t which,cp::TypeIdentity&t,Prepared&p)noexcept{
    Address storage=0,field=0;const auto entry=which==4?bindings_.base_.getter(cr::Role::FloatTypeStorage):which==5?bindings_.extra_[ByteType]:bindings_.extra_[which+NameType];
    if(!current()||++counts_.calls>callLimit_||!cr::callGetter(entry,storage))return fail(Status::GetterFault);
    if(!current()||++counts_.calls>callLimit_||!cr::callGetter(bindings_.base_.getter(cr::Role::ToFieldClass),field,reinterpret_cast<const void*>(storage)))return fail(Status::GetterFault);
    Address stored=0;std::uint8_t tag=255;
    if(!remember(p,storage,&stored,8)||!remember(p,storage+8,&tag,1)||stored!=field||tag||!type(field,t,&p))return fail(Status::Schema);
    return true;
}
bool Factory::renew(Prepared&p)noexcept{
    if(!p.ready||!current())return fail(Status::Unavailable);
    std::array<unsigned char,32> code{};const auto functionIndex=static_cast<std::size_t>(p.kind);
    if(!bytes(bindings_.base_.game()+materialThunk(bindings_.base_,functionIndex).rva,code.data(),code.size())||code!=materialThunk(bindings_.base_,functionIndex).bytes)return fail(Status::Changed);
    for(std::size_t i=0;i<p.objectCount;++i)if(!same(p.objects[i]))return false;
    for(std::size_t i=0;i<p.count;++i){std::array<unsigned char,8>b{};const auto& c=p.cells[i];
        if(!bytes(c.at,b.data(),c.size)||std::memcmp(b.data(),c.bytes.data(),c.size))return fail(Status::Changed);}
    for(std::size_t i=0;i<p.typeCount;++i){cp::TypeIdentity t{};if(!type(p.types[i].address,t)||!(t==p.types[i]))return fail(Status::Changed);}
    for(std::size_t i=0;i<p.ownerCount;++i){bool isObject=false;Address owner=0;
        if(++counts_.calls>callLimit_||!cr::callGetter(bindings_.base_.getter(cr::Role::OwnerIsObject),isObject,reinterpret_cast<const void*>(p.owners[i]))||!isObject||!current()||
            ++counts_.calls>callLimit_||!cr::callGetter(bindings_.base_.getter(cr::Role::OwnerToObject),owner,reinterpret_cast<const void*>(p.owners[i]))||owner!=p.function.address||!current())return fail(Status::Changed);}
    if(p.enumOwnerVariant){bool isObject=true;Address owner=0;
        if(++counts_.calls>callLimit_||!cr::callGetter(bindings_.base_.getter(cr::Role::OwnerIsObject),isObject,reinterpret_cast<const void*>(p.enumOwnerVariant))||isObject||!current()||
            ++counts_.calls>callLimit_||!cr::callGetter(bindings_.extra_[OwnerField],owner,reinterpret_cast<const void*>(p.enumOwnerVariant))||owner!=p.enumOwnerField||!current())return fail(Status::Changed);}
    cr::NativeExec entry=nullptr;if(++counts_.calls>callLimit_||!cr::callGetter(bindings_.base_.getter(cr::Role::NativeEntry),entry,reinterpret_cast<const void*>(p.function.address)))return fail(Status::GetterFault);
    if(!current()||reinterpret_cast<Address>(entry)!=bindings_.base_.game()+materialThunk(bindings_.base_,static_cast<std::size_t>(p.kind)).rva)return fail(Status::Changed);
    // No getter/callback follows these closing raw checks before dispatch.
    for(std::size_t i=0;i<p.objectCount;++i)if(!same(p.objects[i]))return false;
    for(std::size_t i=0;i<p.count;++i){std::array<unsigned char,8>b{};const auto&c=p.cells[i];
        if(!bytes(c.at,b.data(),c.size)||std::memcmp(b.data(),c.bytes.data(),c.size))return fail(Status::Changed);}
    return current();
}
ZFPV_MATERIAL_NOINLINE bool Factory::acquire(Function kind,Prepared&p)noexcept{
    p={};p.kind=kind;const auto k=static_cast<std::size_t>(kind);if(k>=5)return fail(Status::Schema);
    Address owner=0,function=0,uc=0,uf=0;
    if(!find(kind==Function::Create?L"/Script/Engine.KismetMaterialLibrary":L"/Script/Engine.MaterialInstanceDynamic",owner)||
        ++counts_.calls>callLimit_||!cr::callGetter(bindings_.base_.getter(cr::Role::UClassType),uc)||!current()||
        ++counts_.calls>callLimit_||!cr::callGetter(bindings_.base_.getter(cr::Role::UFunctionType),uf)||!current())return fail(Status::GetterFault);
    cp::Identity classId{},functionType{};
    if(!capture(uc,classId)||classId.klass!=uc||!object(p,classId)||!capture(uf,functionType)||functionType.klass!=uc||!object(p,functionType)||
        !capture(owner,p.owner)||p.owner.klass!=uc||!qualified(p,p.owner,kind==Function::Create?L"KismetMaterialLibrary":L"MaterialInstanceDynamic",L"/Script/Engine"))return fail(Status::Schema);
    // UObject::GetFunctionByNameInChain searches its receiver's class. Read
    // the existing owner CDO reference; passing the UClass searches UClass.
    {Address cdo=0;if(!extraRef(p,DefaultObject,owner,&cdo,8)||!capture(cdo,p.context)||p.context.klass!=owner||!object(p,p.context))return fail(Status::Schema);}
    if(++counts_.calls>callLimit_||!cr::callGetter(bindings_.base_.getter(cr::Role::FunctionByName),function,reinterpret_cast<const void*>(p.context.address),functions[k])||!current())return fail(Status::GetterFault);
    Address outer=0;std::uint64_t fn=0;std::uint32_t ff=0;std::uint8_t count=0;std::uint16_t size=0,ret=0;Address first=0;
    if(!capture(function,p.function)||p.function.klass!=uf||!object(p,p.function)||!literal(functions[k],fn)||p.function.name!=fn||
        !ref(p,cr::Role::Outer,function,&outer,8)||outer!=owner||!ref(p,cr::Role::FunctionFlags,function,&ff,4)||ff!=functionPolicies[k]||
        !ref(p,cr::Role::NumParms,function,&count,1)||count!=(kind==Function::Create?5:2)||
        !ref(p,cr::Role::ParmsSize,function,&size,2)||size!=sizes[k]||
        !ref(p,cr::Role::ReturnOffset,function,&ret,2)||ret!=(kind==Function::Create?32:(kind==Function::GetVector||kind==Function::GetScalar)?8:0xffff)||
        !ref(p,cr::Role::ChildProperties,function,&first,8))return fail(Status::Schema);
    p.size=size;
    std::array<cp::TypeIdentity,5> types{};const auto needed=kind==Function::Create?3u:(kind==Function::SetVector||kind==Function::GetVector)?4u:5u;
    // Only used catalogs are required; no unused optional type dependency.
    for(std::size_t i=0;i<needed;++i){if(kind!=Function::Create&&i!=0&&i!=(needed-1))continue;
        if(!catalog(i,types[i],p))return false;p.types[p.typeCount++]=types[i];}
    std::array<Address,5> seen{};Address field=first;
    for(std::size_t i=0;i<count;++i){if(!cp::pointer(field))return fail(Status::Schema);
        for(std::size_t j=0;j<i;++j)if(seen[j]==field)return fail(Status::Schema);seen[i]=field;
        Field spec=kind==Function::Create?factoryFields[i]:i==0?inputName:Field{(kind==Function::GetVector||kind==Function::GetScalar)?L"ReturnValue":L"Value",8,
            (kind==Function::SetVector||kind==Function::GetVector)?16u:4u,(kind==Function::SetVector||kind==Function::GetVector)?3u:4u,nullptr};
        std::int32_t dim=0,sz=0,offset=0;std::uint64_t f=0,name=0,expected=0;Address klass=0,next=0,variant=0,own=0;
        if(!ref(p,cr::Role::ArrayDim,field,&dim,4)||dim!=1||!ref(p,cr::Role::ElementSize,field,&sz,4)||sz!=static_cast<int>(spec.size)||
            !ref(p,cr::Role::PropertyOffset,field,&offset,4)||offset!=static_cast<int>(spec.offset)||!ref(p,cr::Role::PropertyFlags,field,&f,8)||
            !(f&cp::parmFlag)||(f&cp::referenceParmFlag)||!ref(p,cr::Role::FieldName,field,&name,8)||!literal(spec.name,expected)||name!=expected||
            !ref(p,cr::Role::FieldClass,field,&klass,8)||!ref(p,cr::Role::FieldNext,field,&next,8))return fail(Status::Schema);
        const bool output=i+1==count&&(kind==Function::Create||kind==Function::GetVector||kind==Function::GetScalar);
        if(output?((f&(cp::returnParmFlag|cp::outParmFlag))!=(cp::returnParmFlag|cp::outParmFlag)):(f&(cp::returnParmFlag|cp::outParmFlag)))return fail(Status::Schema);
        cp::TypeIdentity actual{};if(!type(klass,actual,&p)||!(actual==types[spec.type]))return fail(Status::Schema);
        // Exact property owner variant is captured; only native UFunction owners.
        if(++counts_.calls>callLimit_||!cr::callGetter(bindings_.base_.getter(cr::Role::FieldOwner),variant,reinterpret_cast<const void*>(field))||!current())return fail(Status::GetterFault);
        bool isObject=false;if(++counts_.calls>callLimit_||!cr::callGetter(bindings_.base_.getter(cr::Role::OwnerIsObject),isObject,reinterpret_cast<const void*>(variant))||!isObject||!current()||
            ++counts_.calls>callLimit_||!cr::callGetter(bindings_.base_.getter(cr::Role::OwnerToObject),own,reinterpret_cast<const void*>(variant))||own!=function||!current())return fail(Status::Schema);
        if(p.ownerCount==p.owners.size())return fail(Status::Budget);p.owners[p.ownerCount++]=variant;
        if(spec.object){Address declared=0,wanted=0;cp::Identity id{};
            if(!extraRef(p,PropertyClass,field,&declared,8)||!find(spec.object,wanted)||declared!=wanted||!capture(declared,id)||id.klass!=uc||!object(p,id))return fail(Status::Schema);
            if(kind==Function::Create&&i==4)p.resultClass=id;}
        if(spec.type==3){Address structure=0,wanted=0,structClass=0;cp::Identity id{},classIdentity{};
            if(++counts_.calls>callLimit_||!cr::callGetter(bindings_.extra_[ScriptStructClass],structClass)||!current()||
                !capture(structClass,classIdentity)||classIdentity.klass!=uc||!object(p,classIdentity)||
                !extraRef(p,Struct,field,&structure,8)||!find(L"/Script/CoreUObject.LinearColor",wanted)||structure!=wanted||!capture(structure,id)||id.klass!=structClass||!object(p,id))return fail(Status::Schema);
            std::int32_t ss=0;std::int16_t align=0;if(!extraRef(p,StructSize,structure,&ss,4)||ss!=16||!extraRef(p,StructAlignment,structure,&align,2)||align!=4)return fail(Status::Schema);}
        if(spec.type==2){Address enumAt=0,wanted=0,under=0,enumClass=0;cp::Identity ei{},classIdentity{};std::int32_t es=0,udim=0,uoffset=-1;Address bt=0,uv=0,ownerField=0;std::uint64_t uflags=0,uname=0,expectedName=0;
            if(!find(L"/Script/CoreUObject.Enum",enumClass)||!capture(enumClass,classIdentity)||classIdentity.klass!=uc||!object(p,classIdentity)||
                !extraRef(p,Enum,field,&enumAt,8)||!find(L"/Script/Engine.EMIDCreationFlags",wanted)||enumAt!=wanted||!capture(enumAt,ei)||ei.klass!=enumClass||!object(p,ei)||
                !extraRef(p,Underlying,field,&under,8)||!ref(p,cr::Role::ElementSize,under,&es,4)||es!=1||!ref(p,cr::Role::FieldClass,under,&bt,8))return fail(Status::Schema);
            cp::TypeIdentity byteType{},observed{};bool underlyingIsObject=true;
            if(!catalog(5,byteType,p)||!type(bt,observed,&p)||!(observed==byteType)||!ref(p,cr::Role::ArrayDim,under,&udim,4)||udim!=1||
                !ref(p,cr::Role::PropertyOffset,under,&uoffset,4)||uoffset!=0||!ref(p,cr::Role::PropertyFlags,under,&uflags,8)||
                (uflags&(cp::parmFlag|cp::outParmFlag|cp::returnParmFlag|cp::referenceParmFlag))||
                !ref(p,cr::Role::FieldName,under,&uname,8)||!literal(L"UnderlyingType",expectedName)||uname!=expectedName||
                ++counts_.calls>callLimit_||!cr::callGetter(bindings_.base_.getter(cr::Role::FieldOwner),uv,reinterpret_cast<const void*>(under))||!current()||
                ++counts_.calls>callLimit_||!cr::callGetter(bindings_.base_.getter(cr::Role::OwnerIsObject),underlyingIsObject,reinterpret_cast<const void*>(uv))||underlyingIsObject||!current()||
                ++counts_.calls>callLimit_||!cr::callGetter(bindings_.extra_[OwnerField],ownerField,reinterpret_cast<const void*>(uv))||ownerField!=field||!current())return fail(Status::Schema);
            if(p.typeCount==p.types.size())return fail(Status::Budget);p.types[p.typeCount++]=byteType;p.enumOwnerVariant=uv;p.enumOwnerField=field;}
        field=next;
    }
    if(field)return fail(Status::Schema);
    if(kind==Function::Create){Address transient=0,packageClass=0,transientOuter=1;cp::Identity packageType{};std::array<unsigned char,32> route{};
        // MID::Create's pinned null-Outer branch reads this existing package.
        // Slash-only package paths are not valid inputs to FindObject5.
        for(std::size_t offset=0;offset<route.size();offset+=8)
            if(!remember(p,bindings_.base_.game()+hn::transientPackageWindowFor(bindings_.base_.updated()).rva+offset,route.data()+offset,8))return false;
        if(route!=hn::transientPackageWindowFor(bindings_.base_.updated()).bytes)return fail(Status::Binding);
        if(!find(L"/Script/CoreUObject.Package",packageClass)||!capture(packageClass,packageType)||packageType.klass!=uc||
            !qualified(p,packageType,L"Package",L"/Script/CoreUObject")||
            !remember(p,bindings_.base_.game()+hn::transientPackageRvaFor(bindings_.base_.updated()),&transient,8)||!capture(transient,p.transientPackage)||
            p.transientPackage.klass!=packageClass||!object(p,p.transientPackage)||!ref(p,cr::Role::Outer,transient,&transientOuter,8)||transientOuter)return fail(Status::Schema);
        // The existing typed Base::Outer getter independently gives the actual
        // field reference. Require its target-known UObject header offset;
        // fresh instances can then be checked with raw reads before pinning.
        for(std::size_t i=0;i<p.count;++i)if(p.cells[i].at==p.owner.address+0x20&&p.cells[i].size==8)p.outerOffset=0x20;
        if(!p.outerOffset||!warmRoot(p))return fail(Status::Schema);
    }
    p.ready=true;return renew(p);
}
Status Factory::prepare(thermal_host::Phase&phase,Function fn)noexcept{
    if(busy_.test_and_set())return Status::Reentry;struct Unlock{std::atomic_flag&b;~Unlock(){b.clear();}}u{busy_};
    const auto index=static_cast<std::size_t>(fn);if(index>=5)return Status::Schema;prepared_[index]={};
    if(!start(phase))return error_;callLimit_=256;Prepared p;try{if(acquire(fn,p))prepared_[index]=p;}catch(...){fail(Status::GetterFault);}
    phase_=nullptr;return error_;
}
Status Factory::prepareCold(cr::Memory memory,hn::Context context,Function fn)noexcept{
    if(busy_.test_and_set())return Status::Reentry;struct Unlock{std::atomic_flag&b;~Unlock(){b.clear();}}u{busy_};
    phase_=nullptr;cold_=true;struct Scope{bool&cold;~Scope(){cold=false;}}scope{cold_};
    counts_={};callLimit_=256;memory_=memory;context_=context;error_=Status::Ready;
    const auto index=static_cast<std::size_t>(fn);if(index>=prepared_.size()){fail(Status::Schema);return error_;}prepared_[index]={};
    if(!bindings_.ready_){fail(Status::Binding);return error_;}if(!current())return error_;
    Prepared p;try{if(acquire(fn,p))prepared_[index]=p;}catch(...){fail(Status::GetterFault);}
    return error_;
}
bool Factory::invoke(Prepared&p,const cp::Identity& target,void*data)noexcept{
    if(cold_||!phase_)return fail(Status::WrongContext);
    if(!renew(p)||!same(target,p.kind!=Function::Create)||!current())return false;if(++counts_.calls>callLimit_)return fail(Status::Budget);
    const bool ack=voidDispatch(bindings_.extra_[Dispatch],target.address,p.function.address,data);
    // false/throw MAY have applied. Caller records intent before this point.
    if(!ack||!current())return fail(Status::Changed);
    // A NEW unrooted return must be pinned before ANY post-return getter or
    // serial helper. Only the create caller may perform that private handoff.
    if(p.kind==Function::Create)return true;
    return renew(p)&&same(target,true)||fail(Status::Changed);
}
bool Factory::slot(const cp::Identity&id,Address&at,std::uint32_t&flags)noexcept{
    Address chunks=0,chunk=0,object=0;std::int32_t count=0,serial=0;
    if(!read(bindings_.base_.objectCount(),count)||id.index<0||id.index>=count||
        !read(bindings_.base_.objectChunks(),chunks)||!cp::pointer(chunks)||
        !read(chunks+static_cast<Address>(id.index/65536)*8,chunk)||!cp::pointer(chunk))return fail(Status::Changed);
    at=chunk+static_cast<Address>(id.index%65536)*24;
    return read(at,object)&&object==id.address&&read(at+8,flags)&&!(flags&0x10200000u)&&
        read(at+16,serial)&&serial==id.serial||fail(Status::Changed);
}
bool Factory::rootRoute()noexcept{
    std::int32_t major=0,minor=0;if(!read(bindings_.base_.runtime()+0xee8150,major)||major!=5||!read(bindings_.base_.runtime()+0xee8154,minor)||minor!=5)return fail(Status::Binding);
    for(const auto&w:rootWindows){const auto count=std::strlen(w.bytes)/2;
        for(std::size_t offset=0;offset<count;offset+=128){const auto size=(std::min)(std::size_t{128},count-offset);std::array<unsigned char,128>b{};
            if(!bytes(bindings_.base_.runtime()+w.rva+offset,b.data(),size))return false;
            const auto digit=[](char c)->unsigned{return c>='0'&&c<='9'?c-'0':c-'a'+10;};
            for(std::size_t j=0;j<size;++j)if(b[j]!=(digit(w.bytes[(offset+j)*2])*16+digit(w.bytes[(offset+j)*2+1])))return fail(Status::Binding);}}
    return current();
}
bool Factory::warmRoot(Prepared&p)noexcept{
    if(!rootRoute()||!same(p.context))return false;std::int32_t index=-1;Address actual=0,flagsAt=0,expected=0;std::uint32_t flags=0;
    if(++counts_.calls>callLimit_||!cr::callGetter(bindings_.extra_[InternalIndex],index,reinterpret_cast<const void*>(p.context.address))||index!=p.context.index||!current()||
        ++counts_.calls>callLimit_||!cr::callGetter(bindings_.extra_[ObjectItem],actual,index)||!current()||
        !slot(p.context,expected,flags)||actual!=expected||++counts_.calls>callLimit_||
        !cr::callGetter(bindings_.extra_[ItemFlags],flagsAt,reinterpret_cast<const void*>(actual))||!current()||flagsAt!=expected+8)return fail(Status::Binding);
    // Offset/static paths for GetInternalIndex/IndexToObject/GetFlags are now
    // exercised on known objects BEFORE creating an unretained UObject.
    return same(p.context)&&rootRoute();
}
bool Factory::temporaryRoot(Record&r,const cp::Identity&id,bool set)noexcept{
    if(!current()||!rootRoute()||!same(id))return false;Address at=0;std::uint32_t before=0,after=0;
    if(!slot(id,at,before)||((before&0x40000000u)!=0)==set)return fail(Status::Changed);
    if(set){if(r.temporaryRootIntent||r.temporaryRootOwned)return fail(Status::Changed);r.temporaryRootIntent=true;}
    else if(!r.temporaryRootIntent||!r.temporaryRootOwned)return fail(Status::Changed);
    if(++counts_.calls>callLimit_||!hn::callVoid(bindings_.extra_[set?SetRoot:ClearRoot],reinterpret_cast<void*>(id.address)))return fail(Status::Changed);
    // No getter follows mutation. A false/throw remains bounded root intent;
    // it is never interpreted as permission to root/unroot another object.
    if(!current()||!same(id)||!slot(id,at,after)||((after&0x40000000u)!=0)!=set)return fail(Status::Changed);
    r.temporaryRootOwned=set;r.temporaryRootIntent=set;return current();
}
bool Factory::root(const RootToken&t)noexcept{
    const auto&q=t.qualification_;Address parentOuter=0,parentPackageOuter=1,classOuter=0,engineOuter=1;
    if(context_.epoch!=t.context_.epoch||context_.expectedEpoch!=t.context_.expectedEpoch||context_.expectedThread!=t.context_.expectedThread||
        !same(t.world_,true)||!same(t.parent_)||!same(q.materialClass)||!same(q.parentPackage)||!same(q.enginePackage)||
        t.parent_.klass!=q.materialClass.address||
        !read(q.parentOuterCell,parentOuter)||parentOuter!=q.parentPackage.address||
        !read(q.parentPackageOuterCell,parentPackageOuter)||parentPackageOuter||
        !read(q.classOuterCell,classOuter)||classOuter!=q.enginePackage.address||!read(q.engineOuterCell,engineOuter)||engineOuter)return fail(Status::WrongContext);
    // Only Service mints this tuple after resolving both fixed asset paths and
    // their exact Material class in the closed cold inspection. Renew those
    // complete identities here without another global lookup callback.
    return same(t.parent_)&&same(q.materialClass)&&same(q.parentPackage)&&same(q.enginePackage)&&
        read(q.parentOuterCell,parentOuter)&&parentOuter==q.parentPackage.address&&
        read(q.parentPackageOuterCell,parentPackageOuter)&&!parentPackageOuter&&
        read(q.classOuterCell,classOuter)&&classOuter==q.enginePackage.address&&read(q.engineOuterCell,engineOuter)&&!engineOuter||fail(Status::WrongContext);
}
Result Factory::result(Status s,const Record*r,std::size_t cell)const noexcept{
    Result out;out.status=s;out.counts=counts_;if(r&&r->state==State::Held){out.handle.owner_=reinterpret_cast<std::uint64_t>(this);out.handle.cell_=cell;out.handle.nonce_=r->nonce;out.nativeTicket=r->ticket;}return out;
}
ZFPV_MATERIAL_NOINLINE Result Factory::createAndHold(thermal_host::Phase&phase,const RootToken&t,mp::Port&port,std::size_t cell)noexcept{
    if(busy_.test_and_set()){Result r;r.status=Status::Reentry;return r;}struct Unlock{std::atomic_flag&b;~Unlock(){b.clear();}}u{busy_};
    if(!start(phase)||!root(t))return result(error_);const auto ix=recordIndex(cell);
    if(ix==129||(t.compositor_!=(cell==2177))||records_[ix].state!=State::Empty||nonce_==UINT64_MAX)return result(Status::Capacity);
    auto&p=prepared_[0];if(!renew(p)||!warmRoot(p))return result(error_);auto&r=records_[ix];
    alignas(8) std::array<unsigned char,40> params{};std::memcpy(params.data(),&t.world_.address,8);std::memcpy(params.data()+8,&t.parent_.address,8);
    // NameNone and CreationFlags::None are both exact zero; engine factory
    // chooses a fresh unique name. No caller-supplied FName or creation flag.
    r.state=State::Intent;r.nonce=++nonce_;r.parent=t.parent_;r.compositor=t.compositor_;
    Result out;out.creationAttempted=true;
    const bool acknowledged=invoke(p,p.context,params.data());Address created=0;std::memcpy(&created,params.data()+32,8);
    cp::Identity id{};Address outer=0;
    std::uint32_t objectFlags=0;
    if(!acknowledged||!capture(created,id)||id.index>=0x1000000||!read(created+8,objectFlags)||(objectFlags&0x30u)||
        id.klass!=p.resultClass.address||!read(created+p.outerOffset,outer)){
        r.state=State::Debt;out.status=Status::CreateUncertain;out.counts=counts_;return out;}
    // Exact native Kismet57b06f8 branches: game/PIE selected world types call
    // MID::Create(Parent,null,Name) then add RF_Transient; other types use World.
    // MID::Create8e4d20 substitutes the engine transient package for null Outer.
    if(outer!=t.world_.address){
        if(!(objectFlags&0x40u)||outer!=p.transientPackage.address||!same(p.transientPackage)){
            r.state=State::Debt;out.status=Status::CreateUncertain;out.counts=counts_;return out;}}
    r.material=id;
    if(!temporaryRoot(r,id,true)||!renew(p)){r.state=State::Debt;out.status=Status::CreateUncertain;out.counts=counts_;return out;}
    if(id.serial==0){std::int32_t serial=0;const auto original=id;
        if(++counts_.calls>callLimit_||!cr::callGetter(bindings_.extra_[Serial],serial,id.index)||serial<=0||!current()||!capture(created,id,true)||
            id.serial!=serial||id.address!=original.address||id.vtable!=original.vtable||id.klass!=original.klass||id.name!=original.name||id.index!=original.index){r.state=State::Debt;out.status=Status::CreateUncertain;out.counts=counts_;return out;}}
    out.holdAttempted=true;auto captured=port.capture(context_,created);
    if(!captured||!current()){r.state=State::Debt;out.status=Status::HoldUncertain;out.counts=counts_;return out;}
    const auto held=port.transact(context_,captured->proof.token,cell,"hold",captured->descriptor,&*captured);
    if(held.status!=mp::Status::Applied||!held.raw||!held.raw->readback||!held.raw->nativeTicket.present()||!current()){r.state=State::Debt;out.status=Status::HoldUncertain;out.counts=counts_;return out;}
    r.material=id;r.descriptor=captured->descriptor;r.token=captured->proof.token;r.ticket=held.raw->nativeTicket;
    if(!temporaryRoot(r,id,false)){r.state=State::Debt;out.status=Status::HoldUncertain;out.nativeTicket=r.ticket;out.counts=counts_;return out;}
    r.state=State::Held;out=result(Status::Held,&r,cell);out.holdOutcome=held;out.material=r.material;out.descriptor=r.descriptor;
    out.creationAttempted=out.holdAttempted=true;return out;
}
Factory::Record* Factory::held(const RootToken&t,const Handle&h)noexcept{
    const auto ix=recordIndex(h.cell_);if(h.owner_!=reinterpret_cast<std::uint64_t>(this)||ix==129)return nullptr;auto&r=records_[ix];
    return r.state==State::Held&&r.nonce==h.nonce_&&r.parent==t.parent_&&r.compositor==t.compositor_?&r:nullptr;
}
ZFPV_MATERIAL_NOINLINE bool Factory::verify(mp::Port&port,Record&r,std::size_t cell)noexcept{
    const auto checked=port.verifyCell(context_,cell,r.ticket.view());
    return checked.status==mp::Status::Verified&&checked.raw&&checked.raw->readback&&current()&&same(r.material,true)||fail(Status::Changed);
}
Result Factory::configure(thermal_host::Phase&phase,const RootToken&t,mp::Port&port,const Handle&h,Tier tier)noexcept{
    if(static_cast<unsigned>(tier)>3){Result r;r.status=Status::WrongContext;return r;}
    return configureColor(phase,t,port,h,tierColor(tier));
}
Result Factory::neutralize(thermal_host::Phase&phase,const RootToken&t,mp::Port&port,const Handle&h)noexcept{
    return configureColor(phase,t,port,h,Color{.5f,.5f,.5f,1.f});
}
ZFPV_MATERIAL_NOINLINE Result Factory::configureColor(thermal_host::Phase&phase,const RootToken&t,mp::Port&port,const Handle&h,Color wanted)noexcept{
    if(busy_.test_and_set()){Result r;r.status=Status::Reentry;return r;}struct Unlock{std::atomic_flag&b;~Unlock(){b.clear();}}u{busy_};
    if(!start(phase)||!root(t))return result(error_);auto*r=held(t,h);if(!r||r->compositor)return result(Status::WrongContext);
    if(!verify(port,*r,h.cell_))return result(error_);std::uint64_t name=0;if(!literal(parameters[0],name))return result(error_);
    alignas(8) std::array<unsigned char,24> params{};std::memcpy(params.data(),&name,8);std::memcpy(params.data()+8,&wanted,16);
    if(!invoke(prepared_[1],r->material,params.data()))return result(Status::ConfigureUncertain);
    params.fill(0);std::memcpy(params.data(),&name,8);
    if(!invoke(prepared_[2],r->material,params.data())||std::memcmp(params.data()+8,&wanted,16)||!verify(port,*r,h.cell_))return result(Status::ConfigureUncertain);
    return result(Status::Configured,r,h.cell_);
}
ZFPV_MATERIAL_NOINLINE Result Factory::configure(thermal_host::Phase&phase,const RootToken&t,mp::Port&port,const Handle&h,Parameter parameter,float value)noexcept{
    if(busy_.test_and_set()){Result r;r.status=Status::Reentry;return r;}struct Unlock{std::atomic_flag&b;~Unlock(){b.clear();}}u{busy_};
    if(!start(phase)||!root(t))return result(error_);auto*r=held(t,h);const auto index=static_cast<std::size_t>(parameter);
    // Only declared PP CPU configuration; zero mode required before attachment.
    if(!r||!r->compositor||index<1||index>5||!std::isfinite(value)||
        (index==1&&value!=0.f&&value!=3.f&&value!=4.f&&value!=5.f&&value!=6.f&&value!=7.f&&value!=8.f&&value!=9.f&&value!=11.f&&value!=13.f&&value!=14.f&&value!=15.f)||
        (index==2&&value!=241.f)||(index>=3&&(value<0.f||value>1.f)))return result(Status::WrongContext);
    if(!verify(port,*r,h.cell_))return result(error_);std::uint64_t name=0;if(!literal(parameters[index],name))return result(error_);
    alignas(8) std::array<unsigned char,12> params{};std::memcpy(params.data(),&name,8);std::memcpy(params.data()+8,&value,4);
    if(!invoke(prepared_[3],r->material,params.data()))return result(Status::ConfigureUncertain);
    params.fill(0);std::memcpy(params.data(),&name,8);
    if(!invoke(prepared_[4],r->material,params.data())||std::memcmp(params.data()+8,&value,4)||!verify(port,*r,h.cell_))return result(Status::ConfigureUncertain);
    return result(Status::Configured,r,h.cell_);
}
bool Factory::released(const Handle&h,const mp::Outcome&out)noexcept{
    if(busy_.test_and_set())return false;struct Unlock{std::atomic_flag&b;~Unlock(){b.clear();}}u{busy_};
    const auto index=recordIndex(h.cell_);if(h.owner_!=reinterpret_cast<std::uint64_t>(this)||index>=records_.size())return false;
    auto&r=records_[index];if(r.state!=State::Held||!r.nonce||r.nonce!=h.nonce_||out.status!=mp::Status::Cleared||!out.raw)return false;
    const auto&raw=*out.raw;
    if(raw.index!=h.cell_||!raw.nativeTicket.present()||raw.nativeTicket!=r.ticket||!raw.readback||!raw.matched||!raw.setterOK||raw.after||
        (raw.before&&*raw.before!=r.descriptor)||!(raw.proof.token==r.token)||!raw.proof.verified||!raw.proof.current||!raw.proof.privateHolder||!raw.proof.rootOwned||!raw.proof.transient||raw.proof.schema!=1||raw.proof.capacity!=hn::capacity)return false;
    r={};return true;
}
} // namespace zonefpv::thermal_materials
#undef ZFPV_MATERIAL_NOINLINE
