// Actual initializer and file export against exact PE files mapped as DATA.
// Native game/UE4SS code is never executable or invoked in this fixture.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <cassert>
#include <cstdio>
#include <cstring>
#include <vector>
#include <fstream>
#include <filesystem>
#include <iostream>
#include <thread>
namespace {
HMODULE dataGame=nullptr,dataRuntime=nullptr;bool validFilename=true,validExport=true;
HMODULE WINAPI dataModule(LPCWSTR name){return name?(_wcsicmp(name,L"UE4SS.dll")==0?dataRuntime:nullptr):dataGame;}
DWORD WINAPI dataFilename(HMODULE,LPWSTR out,DWORD n){const auto* text=validFilename?L"C:\\data-fixture\\Stalker2-Win64-Shipping.exe":L"C:\\data-fixture\\Other.exe";const auto size=static_cast<DWORD>(wcslen(text));assert(n>size);std::memcpy(out,text,(size+1)*2);return size;}
FARPROC WINAPI dataExport(HMODULE module,LPCSTR name){return validExport&&module==dataRuntime&&std::strcmp(name,"?ProcessEvent@UObject@Unreal@RC@@QEAAXPEAVUFunction@23@PEAX@Z")==0?reinterpret_cast<FARPROC>(reinterpret_cast<std::uintptr_t>(module)+0x3647c0):nullptr;}
}
#define GetModuleHandleW dataModule
#define GetModuleFileNameW dataFilename
#define GetProcAddress dataExport
#include "native_game_bridge.cpp"
#undef GetModuleHandleW
#undef GetModuleFileNameW
#undef GetProcAddress
#include "native_pda_geometry_test.h"
namespace {
unsigned char* mapData(const char* name){
 FILE* file=nullptr;assert(!fopen_s(&file,name,"rb")&&file);assert(!std::fseek(file,0,SEEK_END));auto n=std::ftell(file);assert(n>0);std::rewind(file);
 std::vector<unsigned char> bytes(static_cast<size_t>(n));assert(std::fread(bytes.data(),1,bytes.size(),file)==bytes.size());std::fclose(file);
 auto* dos=reinterpret_cast<IMAGE_DOS_HEADER*>(bytes.data());auto* nt=reinterpret_cast<IMAGE_NT_HEADERS64*>(bytes.data()+dos->e_lfanew);
 auto* image=static_cast<unsigned char*>(VirtualAlloc(nullptr,nt->OptionalHeader.SizeOfImage,MEM_RESERVE|MEM_COMMIT,PAGE_READWRITE));assert(image);
 std::memcpy(image,bytes.data(),nt->OptionalHeader.SizeOfHeaders);auto* section=IMAGE_FIRST_SECTION(nt);
 for(unsigned i=0;i<nt->FileHeader.NumberOfSections;++i)if(section[i].SizeOfRawData)std::memcpy(image+section[i].VirtualAddress,bytes.data()+section[i].PointerToRawData,section[i].SizeOfRawData);
 const auto delta=reinterpret_cast<std::uintptr_t>(image)-nt->OptionalHeader.ImageBase;const auto d=nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_BASERELOC];
 for(std::size_t at=d.VirtualAddress;at<d.VirtualAddress+d.Size;){auto* block=reinterpret_cast<IMAGE_BASE_RELOCATION*>(image+at);assert(block->SizeOfBlock>=8);auto* entries=reinterpret_cast<WORD*>(block+1);
  for(unsigned i=0;i<(block->SizeOfBlock-8)/2;++i){auto type=entries[i]>>12;if(type==IMAGE_REL_BASED_DIR64)*reinterpret_cast<std::uintptr_t*>(image+block->VirtualAddress+(entries[i]&4095))+=delta;else assert(type==IMAGE_REL_BASED_ABSOLUTE);}at+=block->SizeOfBlock;
 }
 return image;
}
template<class P>auto selected(P& p,int)->decltype(p.thunks){return p.thunks;}
template<class P>auto selected(P&,long){return pdaThunkRvas;}
void reject(unsigned code){pdaGeometryProfile={};assert(initializePdaGeometry(nullptr,nullptr,nullptr));assert(!pdaGeometryProfile.ready&&pdaGeometryProfile.error==code);}
}
int main(int argc,char** argv){
 _set_error_mode(_OUT_TO_STDERR);assert(argc==3);auto* game=mapData(argv[1]);auto* runtime=mapData(argv[2]);dataGame=reinterpret_cast<HMODULE>(game);dataRuntime=reinterpret_cast<HMODULE>(runtime);
 assert(InitOnceExecuteOnce(&pdaGeometryInitialized,initializePdaGeometry,nullptr,nullptr));
 assert(pdaGeometryProfile.ready&&pdaGeometryProfile.error==0&&"Actual Updated PDA initializer must accept current qualified game/runtime instead of Shipping error2");
 const std::array<std::uintptr_t,4> current={0x5316988,0x533bc10,0x533b430,0x534f042};assert(selected(pdaGeometryProfile,0)==current);
 assert(pdaGeometryProfile.chunksAddress==reinterpret_cast<std::uintptr_t>(game)+0xa0d4990&&pdaGeometryProfile.countAddress==reinterpret_cast<std::uintptr_t>(game)+0xa0d49a4);
 std::cout<<"PASS actual current PE/runtime initializer selects4qualified current thunks and current GUObject globals\n";
 const auto good=pdaGeometryProfile;
 for(auto rva:{0x5316988u,0x533bc10u,0x533b430u,0x534f042u,0x2667a96u,0x241db4cu,0x8471ad0u}){game[rva]^=1;reject(2);game[rva]^=1;}
 validFilename=false;reject(2);validFilename=true;validExport=false;reject(3);validExport=true;
 runtime[0x3647c0]^=1;reject(3);runtime[0x3647c0]^=1;
 auto* nt=reinterpret_cast<IMAGE_NT_HEADERS64*>(game+reinterpret_cast<IMAGE_DOS_HEADER*>(game)->e_lfanew);nt->FileHeader.TimeDateStamp^=1;reject(2);nt->FileHeader.TimeDateStamp^=1;
 std::cout<<"PASS actual initializer rejects changed thunk/copy/GU/registration, foreign filename/header and mismatched runtime export/body\n";
 pdaGeometryProfile=good;pdaGeometryProfile.processEvent=&pdaProcessEventFixture;PdaFixture fixture;activePdaFixture=&fixture;fixture.request.token=248;
 PdaGeometryResult result;assert(pdaGeometrySample(fixture.request,result)&&fixture.calls==4&&result.x==100&&result.y==50&&result.width==400&&result.height==200);
 assert(selected(pdaGeometryProfile,0)==current&&"Copied metadata must use selected current thunks, not Legacy fixtures");
 const auto calls=fixture.calls;fixture.put(6,0xd8,pdaGeometryProfile.image+pdaThunkRvas[0]);result={};
 assert(!pdaGeometrySample(fixture.request,result)&&result.code==6&&fixture.calls==calls&&"Current profile must reject a Legacy thunk before any reflected call");
 fixture.put(6,0xd8,pdaGeometryProfile.image+current[0]);
 root=std::filesystem::current_path().wstring()+L"\\";const auto control=root+L"native-pda-geometry-control.txt";FILE* f=nullptr;assert(!_wfopen_s(&f,control.c_str(),L"wb")&&f);
 std::fprintf(f,"ZFPVPG51 248 %llx %llx %llx %llx %llx %llx %llx\n",static_cast<unsigned long long>(fixture.request.addresses[0]),static_cast<unsigned long long>(fixture.request.addresses[1]),static_cast<unsigned long long>(fixture.request.addresses[2]),static_cast<unsigned long long>(fixture.request.addresses[3]),static_cast<unsigned long long>(fixture.request.addresses[4]),static_cast<unsigned long long>(fixture.request.addresses[5]),static_cast<unsigned long long>(fixture.request.addresses[6]));assert(!std::fclose(f));
 assert(zonefpv_pda_geometry_query(nullptr)==0&&fixture.calls==8);std::ifstream status(std::filesystem::path(root)/L"native-pda-geometry-status.txt");std::string line;std::getline(status,line);assert(line=="ZFPVPG51 248 1 0 400 200 100 50");
 std::cout<<"PASS actual current-profile metadata/opaque geometry/scale transform and synchronous IPC code0 after Shipping-shaped request248\n";
 assert(VirtualFree(game,0,MEM_RELEASE)&&VirtualFree(runtime,0,MEM_RELEASE));
}
