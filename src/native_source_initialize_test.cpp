// The actual initializer is invoked against private data pages. Function
// pointers are inspected, never called; no copied game code is executable.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <cassert>
#include <cstring>
#include <iostream>
namespace {
HMODULE fixtureGame=nullptr;bool filenameValid=true;
HMODULE WINAPI fixtureModule(LPCWSTR){return fixtureGame;}
DWORD WINAPI fixtureFilename(HMODULE,LPWSTR out,DWORD n){
 const auto* name=filenameValid?L"C:\\offline-fixture\\Stalker2-Win64-Shipping.exe":L"C:\\offline-fixture\\Other.exe";
 const auto length=static_cast<DWORD>(wcslen(name));assert(n>length);std::memcpy(out,name,(length+1)*sizeof(wchar_t));return length;
}
}
#define GetModuleHandleW fixtureModule
#define GetModuleFileNameW fixtureFilename
#include "native_game_bridge.cpp"
#undef GetModuleHandleW
#undef GetModuleFileNameW
namespace {
unsigned char* image(bool updated){
 const auto size=updated?0xb954000u:gameImageSize;
 auto* p=static_cast<unsigned char*>(VirtualAlloc(nullptr,size,MEM_COMMIT|MEM_RESERVE,PAGE_READWRITE));assert(p);
 auto* dos=reinterpret_cast<IMAGE_DOS_HEADER*>(p);dos->e_magic=IMAGE_DOS_SIGNATURE;dos->e_lfanew=0x100;
 auto* nt=reinterpret_cast<IMAGE_NT_HEADERS64*>(p+0x100);nt->Signature=IMAGE_NT_SIGNATURE;nt->FileHeader.Machine=IMAGE_FILE_MACHINE_AMD64;
 nt->FileHeader.TimeDateStamp=updated?0x2b1aeebf:gameTimestamp;nt->OptionalHeader.Magic=IMAGE_NT_OPTIONAL_HDR64_MAGIC;nt->OptionalHeader.SizeOfImage=size;
 const auto put=[&](std::uintptr_t rva,const auto& bytes){std::memcpy(p+rva,bytes,sizeof(bytes));};
 if(updated){for(const auto& row:concussionSourceUpdated::proofs)std::memcpy(p+row.rva,row.bytes,row.size);
  put(0x241db49,updatedConcussion_worldBinding);put(0x36f378,updatedConcussion_worldCollectionArray);
 }else{
  put(0x292b6c,source_remove);put(0x2636a70,source_retain);put(0x2f54785,source_core);put(0x292cae,source_registry);
  put(0x292e84,source_stride);put(0x293185,source_match);put(0x292fdb,source_callbacks);put(0x6bb8dcd,source_manager);
  put(0x2930e5,source_signedTable);put(0x293076,source_sidField);put(0x2930fc,source_signedKey);put(0x293162,source_stringSlot);
  put(0x68ffb40,source_pawnCore);put(0x24e5203,concussion_worldBinding);
 }
 return p;
}
void reset(unsigned char* p){fixtureGame=reinterpret_cast<HMODULE>(p);sourceState=SourceState{};concussionArrayGlobals={};sourceStringManager=0;sourceRetain=nullptr;sourceRemove=nullptr;}
void rejected(unsigned char* p){reset(p);assert(initializeSource(nullptr,nullptr,nullptr));assert(!sourceState.ready&&sourceState.error==2&&!sourceRetain&&!sourceRemove&&!sourceStringManager&&!concussionArrayGlobals.chunks);}
}
int main(){
 auto* p=image(true);reset(p);assert(sourceProfile(p));assert(initializeSource(nullptr,nullptr,nullptr));
 assert(sourceState.ready&&sourceState.error==0&&"Actual Updated initializer must accept its independently proven current source profile");
 auto base=reinterpret_cast<std::uintptr_t>(p);
 assert(sourceStringManager==base+concussionSourceUpdated::stringManagerRva);
 assert(reinterpret_cast<std::uintptr_t>(sourceRetain)==base+concussionSourceUpdated::retainRva&&reinterpret_cast<std::uintptr_t>(sourceRemove)==base+concussionSourceUpdated::removeRva);
 assert(concussionArrayGlobals.chunks==base+updatedConcussionChunksRva&&concussionArrayGlobals.count==base+updatedConcussionCountRva);
 std::cout<<"PASS actual Updated source initializer chooses current manager, retain/remove ABI and GUObject globals without calling them\n";
 filenameValid=false;rejected(p);filenameValid=true;
 auto* nt=reinterpret_cast<IMAGE_NT_HEADERS64*>(p+0x100);nt->FileHeader.TimeDateStamp^=1;rejected(p);nt->FileHeader.TimeDateStamp^=1;
 for(auto rva:{concussionSourceUpdated::removeRva,std::uintptr_t{0x241db49}}){p[rva]^=1;rejected(p);p[rva]^=1;}
 assert(VirtualFree(p,0,MEM_RELEASE));
 std::cout<<"PASS actual initializer rejects wrong executable name/header, corrupted source ABI and GUObject proof before publishing any function pointer\n";
 p=image(false);reset(p);assert(sourceProfile(p));assert(initializeSource(nullptr,nullptr,nullptr)&&sourceState.ready&&sourceState.error==0);base=reinterpret_cast<std::uintptr_t>(p);
 assert(sourceStringManager==base+0xb120760&&reinterpret_cast<std::uintptr_t>(sourceRetain)==base+0x2636a70&&reinterpret_cast<std::uintptr_t>(sourceRemove)==base+0x292b6c);
 assert(concussionArrayGlobals.chunks==base+0xa0e68d0&&concussionArrayGlobals.count==base+0xa0e68e4);assert(VirtualFree(p,0,MEM_RELEASE));
 std::cout<<"PASS unchanged Legacy source initializer profile remains supported without accepting Updated addresses\n";
}
