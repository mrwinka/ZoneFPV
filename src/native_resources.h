#pragma once
#include "native_game_identity.h"
// Read-only pressure telemetry. The signature and offsets are proven against
// this exact game build and the installed UE4SS GUObjectArray resolver.
namespace {
struct ResourceArray {int maximum=0,highWater=0,reusable=0;unsigned capacityState=0;};
struct ResourceCodeSpan {std::uint32_t rva;const unsigned char* bytes;std::size_t size;};
constexpr unsigned char resource_allocate_pop_a[]={0x48,0x8d,0x0d,0x81,0xbf,0x55,0x09,0xff,0x15,0xbb,0xf5,0x0b,0x09,0x85,0xff,0x79,0x3a,0x80,0x3d,0x4c,0xbf,0x55,0x09,0x00,0x0f,0x85,0x20,0x01,0x00,0x00,0x8b,0x05,0x94,0xbf,0x55,0x09,0x85,0xc0,0x0f,0x8e,0xfa,0x00,0x00,0x00,0x48,0x8d,0x0d,0x7d,0xbf,0x55,0x09,0x48,0x8b,0x15,0x76,0xbf,0x55,0x09,0x8b,0x7c,0x82,0xfc,0xff,0xc8,0x89,0x05,0x72,0xbf,0x55,0x09,0xe8,0x8d,0x5f,0x55,0x01};
constexpr unsigned char resource_allocate_unlock_a[]={0x48,0x8d,0x0d,0x9a,0xbe,0x55,0x09,0xff,0x15,0xcc,0xf8,0x0b,0x09};
constexpr unsigned char resource_allocate_pop_b[]={0x48,0x8d,0x0d,0x0f,0xcc,0xcf,0x07,0xff,0x15,0x49,0x02,0x86,0x07,0x85,0xff,0x79,0x3a,0x80,0x3d,0xda,0xcb,0xcf,0x07,0x00,0x0f,0x85,0x87,0x02,0x00,0x00,0x8b,0x05,0x22,0xcc,0xcf,0x07,0x85,0xc0,0x0f,0x8e,0x30,0x02,0x00,0x00,0x48,0x8d,0x0d,0x0b,0xcc,0xcf,0x07,0x48,0x8b,0x15,0x04,0xcc,0xcf,0x07,0x8b,0x7c,0x82,0xfc,0xff,0xc8,0x89,0x05,0x00,0xcc,0xcf,0x07,0xe8,0x1b,0x6c,0xcf,0xff};
constexpr unsigned char resource_replacement_free_push[]={0x48,0x63,0x15,0x91,0xc4,0xcf,0x07,0x8d,0x42,0x01,0x89,0x05,0x88,0xc4,0xcf,0x07,0x3b,0x05,0x86,0xc4,0xcf,0x07,0x77,0x4a,0x48,0x8b,0x05,0x71,0xc4,0xcf,0x07,0x44,0x89,0x0c,0x90};
constexpr unsigned char resource_replacement_unlock[]={0x48,0x8d,0x0d,0x3e,0xc4,0xcf,0x07,0xff,0x15,0x70,0xfe,0x85,0x07};
constexpr unsigned char resource_gc_free_lock[]={0x48,0x8d,0x0d,0xbf,0x83,0xb3,0x07,0xff,0x15,0xf9,0xb9,0x69,0x07};
constexpr unsigned char resource_gc_free_push[]={0x4c,0x63,0x25,0x2b,0x83,0xb3,0x07,0x41,0x8d,0x44,0x24,0x01,0x89,0x05,0x20,0x83,0xb3,0x07,0x3b,0x05,0x1e,0x83,0xb3,0x07,0x77,0x7d,0x48,0x8b,0x05,0x09,0x83,0xb3,0x07,0x46,0x89,0x3c,0xa0};
constexpr unsigned char resource_gc_free_unlock[]={0x48,0x8d,0x0d,0x4d,0x82,0xb3,0x07,0xff,0x15,0x7f,0xbc,0x69,0x07};
constexpr ResourceCodeSpan resourceFreeCode[]={
 {0xb8a968,resource_allocate_pop_a,sizeof(resource_allocate_pop_a)},
 {0xb8aa4f,resource_allocate_unlock_a,sizeof(resource_allocate_unlock_a)},
 {0x23e9cda,resource_allocate_pop_b,sizeof(resource_allocate_pop_b)},
 {0x23ea488,resource_replacement_free_push,sizeof(resource_replacement_free_push)},
 {0x23ea4ab,resource_replacement_unlock,sizeof(resource_replacement_unlock)},
 {0x25ae52a,resource_gc_free_lock,sizeof(resource_gc_free_lock)},
 {0x25ae5ee,resource_gc_free_push,sizeof(resource_gc_free_push)},
 {0x25ae69c,resource_gc_free_unlock,sizeof(resource_gc_free_unlock)},
};

constexpr unsigned char resourceUpdatedConstructor[]={0x56,0x53,0x48,0x83,0xec,0x28,0x44,0x89,0xc3,0x89,0xce,0x89,0x15,0x55,0x22,0x66,0x06,0x31,0xc0,0x85,0xd2,0x0f,0x9f,0xc0};
constexpr unsigned char resourceUpdated_allocate_pop_a[]={0x48,0x8d,0x0d,0x80,0x0b,0x53,0x09,0xff,0x15,0x0a,0x32,0x09,0x09,0x85,0xff,0x79,0x3a,0x80,0x3d,0x4b,0x0b,0x53,0x09,0x00,0x0f,0x85,0x1b,0x01,0x00,0x00,0x8b,0x05,0x93,0x0b,0x53,0x09,0x85,0xc0,0x0f,0x8e,0xf5,0x00,0x00,0x00,0x48,0x8d,0x0d,0x7c,0x0b,0x53,0x09,0x48,0x8b,0x15,0x75,0x0b,0x53,0x09,0x8b,0x7c,0x82,0xfc,0xff,0xc8,0x89,0x05,0x71,0x0b,0x53,0x09,0xe8,0xa6,0xbb,0x46,0x01};
constexpr unsigned char resourceUpdated_allocate_unlock_a[]={0x48,0x8d,0x0d,0x9e,0x0a,0x53,0x09,0xff,0x15,0x20,0x35,0x09,0x09};
constexpr unsigned char resourceUpdated_allocate_pop_b[]={0x48,0x8d,0x0d,0xaa,0x1e,0xd5,0x07,0xff,0x15,0x34,0x45,0x8b,0x07,0x85,0xff,0x79,0x3a,0x80,0x3d,0x75,0x1e,0xd5,0x07,0x00,0x0f,0x85,0x82,0x02,0x00,0x00,0x8b,0x05,0xbd,0x1e,0xd5,0x07,0x85,0xc0,0x0f,0x8e,0x2b,0x02,0x00,0x00,0x48,0x8d,0x0d,0xa6,0x1e,0xd5,0x07,0x48,0x8b,0x15,0x9f,0x1e,0xd5,0x07,0x8b,0x7c,0x82,0xfc,0xff,0xc8,0x89,0x05,0x9b,0x1e,0xd5,0x07,0xe8,0xd0,0xce,0xc8,0xff};
constexpr unsigned char resourceUpdated_allocate_unlock_b[]={0x48,0x8d,0x0d,0xcb,0x1d,0xd5,0x07,0xff,0x15,0x4d,0x48,0x8b,0x07};
constexpr unsigned char resourceUpdated_replacement_free_push[]={0x48,0x63,0x15,0x1f,0x17,0xd5,0x07,0x8d,0x42,0x01,0x89,0x05,0x16,0x17,0xd5,0x07,0x3b,0x05,0x14,0x17,0xd5,0x07,0x77,0x4a,0x48,0x8b,0x05,0xff,0x16,0xd5,0x07,0x44,0x89,0x0c,0x90};
constexpr unsigned char resourceUpdated_replacement_unlock[]={0x48,0x8d,0x0d,0xcc,0x16,0xd5,0x07,0xff,0x15,0x4e,0x41,0x8b,0x07};
constexpr unsigned char resourceUpdated_gc_free_lock[]={0x48,0x8d,0x0d,0xa3,0xbf,0xb4,0x07,0xff,0x15,0x2d,0xe6,0x6a,0x07};
constexpr unsigned char resourceUpdated_gc_free_push[]={0x4c,0x63,0x25,0x0f,0xbf,0xb4,0x07,0x41,0x8d,0x44,0x24,0x01,0x89,0x05,0x04,0xbf,0xb4,0x07,0x3b,0x05,0x02,0xbf,0xb4,0x07,0x77,0x7d,0x48,0x8b,0x05,0xed,0xbe,0xb4,0x07,0x46,0x89,0x3c,0xa0};
constexpr unsigned char resourceUpdated_gc_free_unlock[]={0x48,0x8d,0x0d,0x31,0xbe,0xb4,0x07,0xff,0x15,0xb3,0xe8,0x6a,0x07};
constexpr unsigned char resourceUpdated_allocate_empty_a[]={0x48,0x8d,0x0d,0x3f,0x0a,0x53,0x09,0xba,0x01,0x00,0x00,0x00,0xe8,0x5f,0x36,0x65,0xff,0x89,0xc7,0xe9,0x12,0xff,0xff,0xff};
constexpr unsigned char resourceUpdated_allocate_empty_b[]={0x48,0x8d,0x0d,0x33,0x1c,0xd5,0x07,0xba,0x01,0x00,0x00,0x00,0xe8,0x53,0x48,0xe7,0xfd,0x89,0xc7,0xe9,0xdc,0xfd,0xff,0xff};
constexpr unsigned char resourceUpdated_claimed_counter[]={0x8b,0x05,0xc9,0x0f,0x3e,0x09,0x8b,0x0d,0xff,0x0f,0x3e,0x09,0x03,0x0d,0x99,0x0f,0x3e,0x09,0x29,0xc8};
constexpr ResourceCodeSpan resourceUpdatedFreeCode[]={
 {0xba3e29,resourceUpdated_allocate_pop_a,sizeof(resourceUpdated_allocate_pop_a)},
 {0xba3f0b,resourceUpdated_allocate_unlock_a,sizeof(resourceUpdated_allocate_unlock_a)},
 {0x2382aff,resourceUpdated_allocate_pop_b,sizeof(resourceUpdated_allocate_pop_b)},
 {0x2382bde,resourceUpdated_allocate_unlock_b,sizeof(resourceUpdated_allocate_unlock_b)},
 {0x23832ba,resourceUpdated_replacement_free_push,sizeof(resourceUpdated_replacement_free_push)},
 {0x23832dd,resourceUpdated_replacement_unlock,sizeof(resourceUpdated_replacement_unlock)},
 {0x2588a06,resourceUpdated_gc_free_lock,sizeof(resourceUpdated_gc_free_lock)},
 {0x2588aca,resourceUpdated_gc_free_push,sizeof(resourceUpdated_gc_free_push)},
 {0x2588b78,resourceUpdated_gc_free_unlock,sizeof(resourceUpdated_gc_free_unlock)},
 {0xba3f4a,resourceUpdated_allocate_empty_a,sizeof(resourceUpdated_allocate_empty_a)},
 {0x2382d56,resourceUpdated_allocate_empty_b,sizeof(resourceUpdated_allocate_empty_b)},
 {0xcf39d5,resourceUpdated_claimed_counter,sizeof(resourceUpdated_claimed_counter)},
};

struct ResourceProfile {
 NativeGameBuild build;std::uint32_t arrayRva,constructorRva,mutexRva,availableRva,enterRva,leaveRva;
 const unsigned char* constructorBytes;std::size_t constructorSize;const ResourceCodeSpan* code;std::size_t codeCount;
};
constexpr unsigned char resourceLegacyConstructor[]={0x56,0x53,0x48,0x83,0xec,0x28,0x44,0x89,0xc3,0x89,0xce,0x89,0x15,0x23,0x2e,0xfb,0x06,0x31,0xc0,0x85,0xd2,0x0f,0x9f,0xc0};
constexpr ResourceProfile resourceLegacyProfile{NativeGameBuild::Legacy,0xa0e68c0,0x3133a94,0xa0e68f0,0xa0e6918,0x9c49f30,0x9c4a328,resourceLegacyConstructor,sizeof(resourceLegacyConstructor),resourceFreeCode,sizeof(resourceFreeCode)/sizeof(resourceFreeCode[0])};
constexpr ResourceProfile resourceUpdatedProfile{NativeGameBuild::Updated,0xa0d4980,0x3a72722,0xa0d49b0,0xa0d49d8,0x9c37040,0x9c37438,resourceUpdatedConstructor,sizeof(resourceUpdatedConstructor),resourceUpdatedFreeCode,sizeof(resourceUpdatedFreeCode)/sizeof(resourceUpdatedFreeCode[0])};
const ResourceProfile* resourceProfile(NativeGameBuild build) {
 return build==NativeGameBuild::Legacy?&resourceLegacyProfile:build==NativeGameBuild::Updated?&resourceUpdatedProfile:nullptr;
}
bool resourceArrayBytes(const unsigned char* image,ResourceArray& out,const ResourceProfile& profile=resourceLegacyProfile) {
 if(!image||!bytesMatch(image,profile.constructorRva,profile.constructorBytes,profile.constructorSize))return false;
 __try {
  std::int32_t displacement=0;std::memcpy(&displacement,image+profile.constructorRva+13,4);
  const auto array=image+profile.constructorRva+17+displacement-8;if(array!=image+profile.arrayRva)return false;
  const auto chunks=*reinterpret_cast<const std::uintptr_t*>(array+0x10);
  const auto maximum=*reinterpret_cast<const int*>(array+0x20),highWater=*reinterpret_cast<const int*>(array+0x24);
  const auto maxChunks=*reinterpret_cast<const int*>(array+0x28),numChunks=*reinterpret_cast<const int*>(array+0x2c);
  if(chunks<0x10000||maximum<65536||maximum>32000000||highWater<0||highWater>maximum||maxChunks<1||maxChunks>512||numChunks<1||numChunks>maxChunks||maximum>maxChunks*65536||highWater>numChunks*65536)return false;
  out={maximum,highWater};return true;
 }__except(EXCEPTION_EXECUTE_HANDLER){return false;}
}

constexpr unsigned char resource_available_array[]={0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0xb5,0x20,0xbc,0x00,0x65,0x48,0x8b,0x04,0x25,0x58,0x00,0x00,0x00,0xb9,0x70,0x01,0x00,0x00,0x48,0x8b,0x04,0xd0,0x8b,0x04,0x01,0x39,0x05,0xc2,0x76,0xbb,0x00,0x7f,0x10,0x48,0x63,0x05,0xb5,0x76,0xbb,0x00,0x48,0x03,0xc3,0x48,0x83,0xc4,0x20,0x5b,0xc3,0x48,0x8d,0x0d,0xa9,0x76,0xbb,0x00,0xe8,0x38,0x9f,0x5b,0x00,0x83,0x3d,0x9d,0x76,0xbb,0x00,0xff,0x75,0xdb,0x48,0x8d,0x4c,0x24,0x30,0xe8,0xb5,0xca,0xff,0xff,0x89,0x05,0x87,0x76,0xbb,0x00,0x48,0x8d,0x0d,0x84,0x76,0xbb,0x00,0xe8,0xa7,0x9e,0x5b,0x00,0x48,0x63,0x05,0x74,0x76,0xbb,0x00,0x48,0x03,0xc3,0x48,0x83,0xc4,0x20,0x5b,0xc3,0xcc,0xcc,0xcc};
constexpr unsigned char resource_game_thread[]={0x40,0x53,0x48,0x83,0xec,0x20,0x80,0x3d,0x31,0x7f,0xbc,0x00,0x00,0x74,0x17,0x8b,0x1d,0x2b,0x7f,0xbc,0x00,0xe8,0x3f,0x80,0x5c,0x00,0x3b,0xc3,0x75,0x08,0xb0,0x01};

// These are the exact profiled allocator's mutex/TArray addresses, independently
// corroborated by UE4SS member metadata. They are not inferred from live items.
constexpr std::uintptr_t resourceArrayRva=0xa0e68c0,resourceMutexRva=0xa0e68f0,resourceAvailableRva=0xa0e6918;
static_assert(sizeof(CRITICAL_SECTION)==40);
struct ResourceAvailableArray {std::uintptr_t data=0;std::int32_t count=0,maximum=0;};
static_assert(sizeof(ResourceAvailableArray)==16);
using ResourceAvailableGetter=const void*(__fastcall*)(const void*);
using ResourceGameThreadGetter=bool(__fastcall*)();
struct ResourceAccessors {ResourceAvailableGetter available=nullptr;ResourceGameThreadGetter gameThread=nullptr;};
bool resourceFreeProfile(const unsigned char* image,const ResourceProfile& profile=resourceLegacyProfile) {
    if(!image)return false;
    for(std::size_t i=0;i<profile.codeCount;++i){const auto& span=profile.code[i];if(!bytesMatch(image,span.rva,span.bytes,span.size))return false;}
    __try {
        const auto kernel=GetModuleHandleW(L"kernel32.dll");
        return *reinterpret_cast<const void*const*>(image+profile.enterRva)==reinterpret_cast<const void*>(GetProcAddress(kernel,"EnterCriticalSection"))&&
            *reinterpret_cast<const void*const*>(image+profile.leaveRva)==reinterpret_cast<const void*>(GetProcAddress(kernel,"LeaveCriticalSection"));
    }__except(EXCEPTION_EXECUTE_HANDLER){return false;}
}
bool resourceWritableRange(const void* address,std::size_t bytes) {
    const auto first=reinterpret_cast<std::uintptr_t>(address);
    if(first<0x10000||first>=0x800000000000ull||!bytes||bytes>64||first+bytes<first)return false;
    auto current=first;const auto end=first+bytes;
    for(unsigned page=0;page<2&&current<end;++page){MEMORY_BASIC_INFORMATION info{};
        if(!VirtualQuery(reinterpret_cast<const void*>(current),&info,sizeof(info))||info.State!=MEM_COMMIT||
            (info.Protect&PAGE_GUARD)||(info.Protect&0xff)!=PAGE_READWRITE)return false;
        const auto region=reinterpret_cast<std::uintptr_t>(info.BaseAddress)+info.RegionSize;
        if(region<=current)return false;current=region<end?region:end;
    }
    return current==end;
}
#ifdef ZFPV_RESOURCE_CAPACITY_TEST
void(*resourceCapacityFaultProbe)()=nullptr;
#endif
bool resourceReadAvailableLocked(const unsigned char* image,const void* available,ResourceArray& out,const ResourceProfile& profile=resourceLegacyProfile) {
    auto* mutex=reinterpret_cast<CRITICAL_SECTION*>(const_cast<unsigned char*>(image)+profile.mutexRva);
    if(available!=image+profile.availableRva||!resourceWritableRange(mutex,sizeof(*mutex))||
        !resourceWritableRange(available,sizeof(ResourceAvailableArray))){out.capacityState=5;return false;}
    // Refuse recursive/contended/uninitialized snapshots. TryEnter never waits.
    CRITICAL_SECTION before{};std::memcpy(&before,mutex,sizeof(before));
    if(before.LockCount!=-1||before.RecursionCount||before.OwningThread){out.capacityState=4;return false;}
    if(!TryEnterCriticalSection(mutex)){out.capacityState=4;return false;}
    bool good=false;
    __try {
#ifdef ZFPV_RESOURCE_CAPACITY_TEST
        if(resourceCapacityFaultProbe)resourceCapacityFaultProbe();
#endif
        ResourceArray locked{};ResourceAvailableArray list{};
        std::memcpy(&list,available,sizeof(list));
        if(!resourceArrayBytes(image,locked,profile)||list.count<0||list.maximum<list.count||list.maximum>locked.maximum||
            list.count>locked.highWater||(list.maximum&&(list.data<0x10000||(list.data&3)||!resourceWritableRange(reinterpret_cast<const void*>(list.data),4)))||
            (!list.maximum&&list.data)||image[profile.arrayRva+0xc]!=0||image[profile.arrayRva+0xb4]!=1){out.capacityState=5;}
        else {out=locked;out.reusable=list.count;out.capacityState=1;good=true;}
    }__finally {LeaveCriticalSection(mutex);}
    return good;
}
bool resourceReadAvailable(const unsigned char* image,const void* available,ResourceArray& out,const ResourceProfile& profile=resourceLegacyProfile) {
    out.reusable=0;out.capacityState=2;
    __try {
        return resourceFreeProfile(image,profile)&&resourceReadAvailableLocked(image,available,out,profile);
    }__except(EXCEPTION_EXECUTE_HANDLER){out.reusable=0;out.capacityState=6;return false;}
}
ResourceAccessors resourceCapacityAccessors() {
    const auto runtime=GetModuleHandleW(L"UE4SS.dll");ResourceAccessors out{};if(!runtime)return out;
    const auto image=reinterpret_cast<const unsigned char*>(runtime);
    const auto available=GetProcAddress(runtime,"?GetObjAvailableList427@FUObjectArray@Unreal@RC@@AEBAAEBV?$TArray@HV?$TSizedDefaultAllocator@$0CA@@Unreal@RC@@@23@XZ");
    const auto gameThread=GetProcAddress(runtime,"?IsInGameThreadRaw@Unreal@RC@@YA_NXZ");
    constexpr unsigned char currentAvailable[]={
        0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0xd9,0x8b,0x15,0x45,0xa8,0xf1,0x00,0x65,
        0x48,0x8b,0x04,0x25,0x58,0x00,0x00,0x00,0xb9,0x70,0x01,0x00,0x00,0x48,0x8b,0x04,
        0xd0,0x8b,0x04,0x01,0x39,0x05,0x12,0x00,0xf1,0x00,0x7f,0x10,0x48,0x63,0x05,0x05,
        0x00,0xf1,0x00,0x48,0x03,0xc3,0x48,0x83,0xc4,0x20,0x5b,0xc3};
    constexpr unsigned char currentGameThread[]={
        0x40,0x53,0x48,0x83,0xec,0x20,0x80,0x3d,0x8f,0x1a,0xf2,0x00,0x00,0x74,0x17,0x8b,
        0x1d,0x83,0x1a,0xf2,0x00,0xe8,0x2b,0xe5,0x86,0x00,0x3b,0xc3,0x75,0x08,0xb0,0x01,
        0x48,0x83,0xc4,0x20,0x5b,0xc3,0x32,0xc0,0x48,0x83,0xc4,0x20,0x5b,0xc3};
    const auto matches=[&](ResourceCodeSpan getter,ResourceCodeSpan thread){
        return reinterpret_cast<const unsigned char*>(available)==image+getter.rva
            && reinterpret_cast<const unsigned char*>(gameThread)==image+thread.rva
            && bytesMatch(image,getter.rva,getter.bytes,getter.size)
            && bytesMatch(image,thread.rva,thread.bytes,thread.size);
    };
    if(!matches({0x3b0af0,resource_available_array,sizeof(resource_available_array)},
                {0x39f860,resource_game_thread,sizeof(resource_game_thread)})
       && !matches({0x43b8f0,currentAvailable,sizeof(currentAvailable)},
                   {0x429350,currentGameThread,sizeof(currentGameThread)}))return out;
    out.available=reinterpret_cast<ResourceAvailableGetter>(available);out.gameThread=reinterpret_cast<ResourceGameThreadGetter>(gameThread);return out;
}
const void* resourceAvailableAddress(ResourceAvailableGetter getter,const void* array) {
    try{return getter?getter(array):nullptr;}catch(...){return nullptr;}
}
void resourceQualifyCapacityWith(const unsigned char* image,ResourceArray& out,ResourceAccessors access,const ResourceProfile& profile=resourceLegacyProfile) {
    out.reusable=0;out.capacityState=2;
    __try {
        if(!access.available||!access.gameThread)return;
        if(!access.gameThread()){out.capacityState=3;return;}
        const auto available=resourceAvailableAddress(access.available,image+profile.arrayRva);
        resourceReadAvailable(image,available,out,profile);
        if(!access.gameThread()){out.reusable=0;out.capacityState=3;}
    }__except(EXCEPTION_EXECUTE_HANDLER){out.reusable=0;out.capacityState=6;}
}
void resourceQualifyCapacity(const unsigned char* image,ResourceArray& out,const ResourceProfile& profile=resourceLegacyProfile) {
    resourceQualifyCapacityWith(image,out,resourceCapacityAccessors(),profile);
}
bool resourceArrayForImage(const unsigned char* image,NativeGameBuild build,ResourceArray& out) {
 const auto profile=resourceProfile(build);
 if(!profile||nativeGameBuildHeaders(image)!=build||!resourceArrayBytes(image,out,*profile))return false;
 resourceQualifyCapacity(image,out,*profile);return true;
}
bool resourceArray(ResourceArray& out) {
 const auto game=GetModuleHandleW(nullptr);
 return resourceArrayForImage(reinterpret_cast<const unsigned char*>(game),nativeGameBuild(game),out);
}
struct ResourceStatusFile {
    HANDLE handle=INVALID_HANDLE_VALUE;
    DWORD previousLength=0;
    std::wstring requestedPath,openedName;
    ResourceStatusFile()=default;
    ResourceStatusFile(const ResourceStatusFile&)=delete;
    ResourceStatusFile& operator=(const ResourceStatusFile&)=delete;
    ~ResourceStatusFile() {close();}
    void close() {
        if (handle!=INVALID_HANDLE_VALUE) CloseHandle(handle);
        handle=INVALID_HANDLE_VALUE;previousLength=0;requestedPath.clear();openedName.clear();
    }
    bool sameName(bool first) {
        wchar_t name[32768]{};
        const DWORD length=GetFinalPathNameByHandleW(handle,name,32768,FILE_NAME_NORMALIZED|VOLUME_NAME_DOS);
        if (!length || length>=32768) return false;
        if (first) {openedName.assign(name,length);return true;}
        return openedName.size()==length && std::memcmp(openedName.data(),name,length*sizeof(wchar_t))==0;
    }
    bool write(const std::wstring& path,const char* packet,DWORD length) {
        // The Lua owner reads this snapshot synchronously after poll returns.
        // Reuse one shared handle instead of creating, closing and renaming
        // a temporary file on every game-thread sample. No disk durability is
        // needed for this disposable status; WriteFile completion makes the
        // bytes available to that subsequent reader through the system cache.
        if (handle!=INVALID_HANDLE_VALUE) {
            FILE_STANDARD_INFO info{};
            if (requestedPath!=path || !GetFileInformationByHandleEx(handle,FileStandardInfo,&info,sizeof(info)) ||
                info.DeletePending || !sameName(false)) close();
        }
        if (handle==INVALID_HANDLE_VALUE) {
            handle=CreateFileW(path.c_str(),GENERIC_WRITE,FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,
                nullptr,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);
            if (handle==INVALID_HANDLE_VALUE) return false;
            requestedPath=path;
            if (!sameName(true)) {close();return false;}
        }
        const LARGE_INTEGER start{};
        DWORD written=0;
        const bool good=SetFilePointerEx(handle,start,nullptr,FILE_BEGIN) &&
            WriteFile(handle,packet,length,&written,nullptr) && written==length &&
            (length>=previousLength || SetEndOfFile(handle));
        if (!good) {
            close();DeleteFileW(path.c_str());return false;
        }
        previousLength=length;return true;
    }
};
struct ResourcePollLock {
    SRWLOCK* lock;
    explicit ResourcePollLock(SRWLOCK& value):lock(&value) {AcquireSRWLockExclusive(lock);}
    ~ResourcePollLock() {ReleaseSRWLockExclusive(lock);}
    ResourcePollLock(const ResourcePollLock&)=delete;
    ResourcePollLock& operator=(const ResourcePollLock&)=delete;
};
}
// Capability marker only. New Lua can retain an unbuffered reader because
// this DLL overwrites the same status file instead of replacing its inode.
// Older DLLs lack this export and keep the open/read/close reader path.
extern "C" __declspec(dllexport) int zonefpv_resources_persistent_io(void*) {return 0;}
extern "C" __declspec(dllexport) int zonefpv_resources_poll(void*) {
    MEMORYSTATUSEX memory{};memory.dwLength=sizeof(memory);
    if (!GlobalMemoryStatusEx(&memory)) return 0;
    ResourceArray array;const bool known=resourceArray(array);
    static SRWLOCK lock=SRWLOCK_INIT;
    const ResourcePollLock held(lock);
    static std::wstring path;
    static ResourceStatusFile output;
    if (path.empty()) {
        wchar_t filename[32768]{};
        const auto length=GetModuleFileNameW(bridgeModule,filename,32768);
        if (!length || length>=32768) return 0;
        path.assign(filename,length);
        const auto slash=path.find_last_of(L"\\/");
        if (slash==std::wstring::npos) {path.clear();return 0;}
        path.resize(slash+1);path+=L"native-resources-status.txt";
    }
    static unsigned long long sequence=0;
    char packet[160]{};
    const int length=std::snprintf(packet,sizeof(packet),"ZFPVR12 %llu %llu %llu %u %d %d %d %u\n",++sequence,
        memory.ullAvailPhys/1048576ull,memory.ullAvailPageFile/1048576ull,known?1u:0u,array.highWater,array.maximum,array.reusable,array.capacityState);
    if (length>0 && static_cast<std::size_t>(length)<sizeof(packet)) output.write(path,packet,static_cast<DWORD>(length));
    return 0;
}
