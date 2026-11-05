// Offline test host. It maps executable bytes as DATA; no game routine runs.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <cassert>
#include <cstdio>
#include <cstring>
#include <vector>
#include <iostream>
namespace {
HMODULE fixtureGame=nullptr;
HMODULE WINAPI fixtureModule(LPCWSTR) {return fixtureGame;}
DWORD WINAPI fixtureFilename(HMODULE,LPWSTR out,DWORD n) {
    constexpr wchar_t path[]=L"C:\\offline-fixture\\Stalker2-Win64-Shipping.exe";
    if(n<sizeof(path)/sizeof(wchar_t))return 0;
    std::memcpy(out,path,sizeof(path));return static_cast<DWORD>(sizeof(path)/sizeof(wchar_t)-1);
}
}
#define GetModuleHandleW fixtureModule
#define GetModuleFileNameW fixtureFilename
#include "native_game_bridge.cpp"
#undef GetModuleHandleW
#undef GetModuleFileNameW
#include "native_artifact_test.h"
namespace {
unsigned forwarded=0;
std::uint32_t forwardedFlags=0;
__declspec(noinline) void __fastcall originalFixture(void*,const void*,std::uint32_t flags) {++forwarded;forwardedFlags=flags;}
unsigned char* mapData(const char* path) {
    FILE* f=nullptr;assert(fopen_s(&f,path,"rb")==0 && f);
    assert(std::fseek(f,0,SEEK_END)==0);const auto n=std::ftell(f);assert(n>0);
    std::rewind(f);std::vector<unsigned char> raw(static_cast<std::size_t>(n));
    assert(std::fread(raw.data(),1,raw.size(),f)==raw.size());std::fclose(f);
    auto* dos=reinterpret_cast<IMAGE_DOS_HEADER*>(raw.data());assert(dos->e_magic==IMAGE_DOS_SIGNATURE);
    auto* nt=reinterpret_cast<IMAGE_NT_HEADERS64*>(raw.data()+dos->e_lfanew);
    auto* image=static_cast<unsigned char*>(VirtualAlloc(nullptr,nt->OptionalHeader.SizeOfImage,MEM_RESERVE|MEM_COMMIT,PAGE_EXECUTE_READWRITE));assert(image);
    std::memcpy(image,raw.data(),nt->OptionalHeader.SizeOfHeaders);
    const auto* section=IMAGE_FIRST_SECTION(nt);
    for(unsigned i=0;i<nt->FileHeader.NumberOfSections;++i)if(section[i].SizeOfRawData)
        std::memcpy(image+section[i].VirtualAddress,raw.data()+section[i].PointerToRawData,section[i].SizeOfRawData);
    const auto delta=reinterpret_cast<std::uintptr_t>(image)-nt->OptionalHeader.ImageBase;
    const auto dir=nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_BASERELOC];
    std::size_t at=dir.VirtualAddress;
    while(at<dir.VirtualAddress+dir.Size) {
        auto* block=reinterpret_cast<IMAGE_BASE_RELOCATION*>(image+at);assert(block->SizeOfBlock>=8);
        auto* entries=reinterpret_cast<WORD*>(block+1);
        for(unsigned i=0;i<(block->SizeOfBlock-8)/2;++i) {
            const auto type=entries[i]>>12;
            if(type==IMAGE_REL_BASED_DIR64)*reinterpret_cast<std::uintptr_t*>(image+block->VirtualAddress+(entries[i]&4095))+=delta;
            else assert(type==IMAGE_REL_BASED_ABSOLUTE);
        }
        at+=block->SizeOfBlock;
    }
    return image;
}
void profileTests(unsigned char* image) {
    fixtureGame=reinterpret_cast<HMODULE>(image);
    initializeMetadata(nullptr,nullptr,nullptr);assert(metadataReady);
    assert(verifiedProfile(fixtureGame) && "current installed game damage receiver must be supported");
    assert(artifactProfile() && "current installed game Take All must be supported");
    assert(aggressionProfile() && "current installed game focused-enemy/reset ABI must be supported");
    // Every independent ABI window matters, including each vtable constructor.
    for(const auto rva:{0xc4c814u,0xc4c88au,0x6897a17u,0x6897a79u,0xc4c98bu,0xc4c935u,0x31397c3u,0x31397f3u,0x3139815u,0x21707fau,0x3139858u,0x8c765b8u}) {
        image[rva]^=1;assert(!verifiedProfile(fixtureGame));image[rva]^=1;
    }
    for(const auto rva:{0x6804b62u,0x101f766u,0x6c882e2u,0x6c882cdu,0x2602ebau,0x101f7a3u,0x6b07effu,0xf63a22u,0xff1646u,0x687ff36u,0x687ffb1u,0xb21953u,0x33e1748u,0x3201772u,0x32017a0u,0x25f990fu,0x6c882c0u}) {
        const auto old=image[rva];image[rva]^=1;
        assert(!artifactProfile());image[rva]=old;
    }
    for(const auto rva:{0x6b08202u,0x3359f32u,0x66b11c0u,0x6bbafd6u,0x66ba073u,0x1fb470cu,0x8c2d5a0u,0x8c2d5a8u,0x8c3b380u,0x8c3b388u}) {
        image[rva]^=1;assert(!aggressionProfile());image[rva]^=1;
    }
    assert(artifactProfile());
    auto* nt=reinterpret_cast<IMAGE_NT_HEADERS64*>(image+reinterpret_cast<IMAGE_DOS_HEADER*>(image)->e_lfanew);
    nt->FileHeader.TimeDateStamp^=1;assert(!verifiedProfile(fixtureGame)&&!artifactProfile()&&!aggressionProfile());nt->FileHeader.TimeDateStamp^=1;
    // initialize patches only this private data mapping, never its executable.
    initialize(nullptr,nullptr,nullptr);assert(state.ready && state.error==0);
    assert(aggressionProfile() && "post-init profile must not reject its own receiver detour");
    assert(artifactProfile());
    image[0xc4c935]^=1;assert(!aggressionProfile());image[0xc4c935]^=1;
    assert(MH_DisableHook(image+0xc4c814)==MH_OK);assert(MH_RemoveHook(image+0xc4c814)==MH_OK);
    assert(MH_Uninitialize()==MH_OK);
    std::cout<<"PASS current PE profiles: exact combat, artifact, AI ABI, mutation fail-closed and post-detour independent guards\n";
}
void receiverTests() {
    assert(MH_Initialize()==MH_OK);
    assert(MH_CreateHook(reinterpret_cast<void*>(&originalFixture),reinterpret_cast<void*>(&receiveHook),reinterpret_cast<void**>(&originalReceive))==MH_OK);
    assert(MH_EnableHook(reinterpret_cast<void*>(&originalFixture))==MH_OK);
    alignas(8) unsigned char core[32]{},other[32]{};const std::uint32_t uid=71;
    std::memcpy(core+0x10,&uid,4);
    state=State{};state.ready=true;state.token=1;state.guid=uid;state.core=reinterpret_cast<std::uintptr_t>(core);state.refreshed=GetTickCount64();receiveCore.store(state.core);
    Receive volatile invoke=&originalFixture;
    for(unsigned source:{2u,5u,6u,9u,23u,37u,40u,46u,48u}) {
        std::array<unsigned char,0x90> payload{};const float amount=3;const std::uint32_t attacker=100+source;
        std::memcpy(payload.data(),&amount,4);std::memcpy(payload.data()+0x20,&attacker,4);payload[0x79]=static_cast<unsigned char>(source);
        invoke(core,payload.data(),19);
    }
    assert(state.hits==9 && state.total==27 && state.attackerCount==9 && forwarded==0);
    auto payload=std::array<unsigned char,0x90>{};const float damage=5;std::memcpy(payload.data(),&damage,4);payload[0x79]=2;
    invoke(other,payload.data(),91);assert(forwarded==1 && forwardedFlags==91);
    payload[0x79]=21;invoke(core,payload.data(),0);assert(state.hits==9);
    state.refreshed=GetTickCount64()-leaseMilliseconds-1;payload[0x79]=48;invoke(core,payload.data(),92);assert(forwarded==2 && forwardedFlags==92 && state.hits==9);
    assert(MH_DisableHook(reinterpret_cast<void*>(&originalFixture))==MH_OK);assert(MH_RemoveHook(reinterpret_cast<void*>(&originalFixture))==MH_OK);assert(MH_Uninitialize()==MH_OK);
    std::cout<<"PASS current damage receiver: bullet and mutant sources including Rat48, body cancellation, foreign/expired forwarding\n";
}
// The following fixture is the existing complete transfer/cleanup oracle with
// only the current typed class RVAs and native pending-container offset.
void updatedArtifactFixtureTests();
}
int main(int argc,char** argv) {
    assert(argc==2);auto* image=mapData(argv[1]);profileTests(image);receiverTests();updatedArtifactFixtureTests();
    assert(VirtualFree(image,0,MEM_RELEASE));
}

namespace {
void updatedArtifactFixtureTests() {
    assert(artifactProfile());
    const auto base=artifactProfileProof.image;
    alignas(8) std::array<unsigned char,0x400> actor{};
    alignas(8) std::array<unsigned char,0x11a0> pawn{};
    alignas(8) std::array<unsigned char,0x680> core{};
    alignas(8) std::array<unsigned char,0x50> nativeClass{},derivedClass{},unrelatedClass{};
    alignas(8) std::array<unsigned char,0x1c8> inventory{};
    alignas(8) std::array<unsigned char,0xa0> component{};
    alignas(8) std::array<unsigned char,0x38> wrapper{};
    alignas(8) std::array<unsigned char,0xb8> detail{};
    alignas(8) std::array<std::uint32_t,8> sourceItems{},destinationItems{};
    const auto image=reinterpret_cast<std::uintptr_t>(fixtureGame);
    const auto source=artifactProfileProof.poolAddress+17*0x1d0+0x10;
    const auto destination=artifactProfileProof.poolAddress+18*0x1d0+0x10;
    const std::uint32_t uid=17,wrongUID=23,item=123,sourceUID=0x30000011,destinationUID=0x40000012;
    const std::uintptr_t klass=0x200000,manager=0x400000;
    const auto put=[](std::uintptr_t address,std::size_t offset,const auto& value){std::memcpy(reinterpret_cast<void*>(address+offset),&value,sizeof(value));};
    const auto a=reinterpret_cast<std::uintptr_t>(actor.data()),p=reinterpret_cast<std::uintptr_t>(pawn.data());
    const auto c=reinterpret_cast<std::uintptr_t>(component.data()),k=reinterpret_cast<std::uintptr_t>(core.data());
    const auto inv=reinterpret_cast<std::uintptr_t>(inventory.data());
    put(a,0,image+0x8bee320);put(a,0x10,klass);put(a,0x2b8,source);put(a,0x2f0,c);
    put(a,0x3d8,reinterpret_cast<std::uintptr_t>(wrapper.data()));
    put(reinterpret_cast<std::uintptr_t>(wrapper.data()),0x30,reinterpret_cast<std::uintptr_t>(detail.data()));
    const auto native=reinterpret_cast<std::uintptr_t>(nativeClass.data()),derived=reinterpret_cast<std::uintptr_t>(derivedClass.data());
    const auto unrelated=reinterpret_cast<std::uintptr_t>(unrelatedClass.data());
    for(const auto node:{native,derived,unrelated}){put(node,0,image+0x80b78f0);put(node,0x10,klass);}
    put(derived,0x40,native);put(image+0xa2df818,0,native);
    // Polymorphic player fixture: a different in-image primary table, while
    // its exact UClass ancestry remains native Obj. Never execute this table.
    put(p,0,image+0x8d5b1d8);put(p,0x10,derived);put(p,0x650,k);put(k,0x10,uid);put(k,0x678,inv);put(inv,0x1c0,destination);
    put(c,0,image+0x8bf6730);put(c,0x10,klass);put(c,0x98,a);
    put(artifactProfileProof.playerGuidAddress,0,uid);put(base+0xaefc140,0,wrongUID);
    put(artifactProfileProof.managerAddress,0,manager);
    put(source,8,sourceUID);put(source,0xdc,6u);put(source,0x110,reinterpret_cast<std::uintptr_t>(sourceItems.data()));
    put(source,0x118,1);put(source,0x11c,2);put(source,0x198,static_cast<unsigned char>(4));sourceItems[0]=item;
    put(destination,8,destinationUID);put(destination,0x110,reinterpret_cast<std::uintptr_t>(destinationItems.data()));
    put(destination,0x11c,2);
    ArtifactPickupState s;s.actor=a;s.pawn=p;s.started=GetTickCount64();
    const auto validated=artifactValidate(s);
    if(validated)std::fprintf(stderr,"artifact validation code=%u stage=%u\n",validated,s.validationStage);
    assert(validated==0 && s.item==item && s.destination==destination && s.destinationUID==destinationUID);
    auto* profileBytes=reinterpret_cast<unsigned char*>(base);
    for(const auto rva:{0x25f986au,0x25f990fu,0x4977u,0x4dfdu,0x4a03u,0x4a70u,0x4a5eu,0x80b7c28u}) {
        profileBytes[rva]^=1;assert(!artifactProfile());profileBytes[rva]^=1;assert(artifactProfile());
    }

    put(p,0x10,unrelated);assert(artifactValidate(s)==8&&s.validationStage==2);put(p,0x10,derived);
    put(derived,0x40,derived);assert(artifactValidate(s)==8&&s.validationStage==2);put(derived,0x40,native);
    put(derived,8,0x8000u);assert(artifactValidate(s)==8&&s.validationStage==2);put(derived,8,0u);
    put(native,8,0x10000u);assert(artifactValidate(s)==8&&s.validationStage==2);put(native,8,0u);
    put(image+0xa2df818,0,std::uintptr_t{0});assert(artifactValidate(s)==8&&s.validationStage==2);put(image+0xa2df818,0,native);
    put(derived,0,klass);assert(artifactValidate(s)==8&&s.validationStage==2);put(derived,0,image+0x80b78f0);
    put(derived,0x10,std::uintptr_t{0});assert(artifactValidate(s)==8&&s.validationStage==2);put(derived,0x10,klass);
    assert(artifactValidate(s)==0);

    put(artifactProfileProof.playerGuidAddress,0,wrongUID);assert(artifactValidate(s)==8 && s.validationStage==4);
    put(artifactProfileProof.playerGuidAddress,0,uid);
    put(source,8,sourceUID+1);assert(artifactValidate(s)==8 && s.validationStage==16);put(source,8,sourceUID);
    put(inv,0x1c0,source);assert(artifactValidate(s)==8 && s.validationStage==17);put(inv,0x1c0,destination);
    put(artifactProfileProof.managerAddress,0,std::uintptr_t{0});assert(artifactValidate(s)==8 && s.validationStage==18);
    put(artifactProfileProof.managerAddress,0,manager);
    destinationItems[0]=item;put(destination,0x118,1);assert(artifactValidate(s)==9 && s.validationStage==19);put(destination,0x118,0);
    put(p,0x6e0,source);assert(artifactValidate(s)==3 && s.validationStage==13);
    // Real public entry point must initialize its own metadata prerequisite,
    // even when no scanner/metadata query has ever been used. Pending native
    // inventory blocks before any copied game function can run.
    metadataReady=false;metadataProfile=nullptr;metadataImage=0;
    wchar_t cwd[32768]{};assert(GetCurrentDirectoryW(32768,cwd));root=std::wstring(cwd)+L"\\";
    FILE* request=nullptr;assert(_wfopen_s(&request,(root+L"native-artifact-control.txt").c_str(),L"wb")==0);
    std::fprintf(request,"ZFPVA12 999 %llx %llx\n",(unsigned long long)p,(unsigned long long)a);std::fclose(request);
    zonefpv_artifact_start(nullptr);
    assert(metadataReady && artifactPickup.code==3 && artifactPickup.validationStage==13 && artifactFixtureCalls==0);
    assert(MH_DisableHook(reinterpret_cast<void*>(base+0xc4c814))==MH_OK);
    assert(MH_RemoveHook(reinterpret_cast<void*>(base+0xc4c814))==MH_OK);assert(MH_Uninitialize()==MH_OK);
    put(p,0x6e0,std::uintptr_t{0});
    assert(artifactValidate(s)==0);artifactFixtureState=&s;
    put(c,8,0x10000u);assert(!artifactInvokeTransfer(s,artifactTransferFixture));put(c,8,0u);
    put(p,8,0x8000u);assert(!artifactInvokeTransfer(s,artifactTransferFixture));put(p,8,0u);
    assert(artifactFixtureCalls==0);
    assert(artifactInvokeTransfer(s,artifactTransferFixture) && artifactObserve(s)==0);
    s.started=GetTickCount64()-10001;assert(artifactObserve(s)==10);s.started=GetTickCount64();
    for (unsigned mode=1;mode<=3;++mode) {
        put(source,0x118,1);put(destination,0x118,0);artifactFixtureMode=mode;
        assert(artifactInvokeTransfer(s,artifactTransferFixture));s.code=artifactObserve(s);s.cleanup=0;
        assert(s.code==(mode==1?1u:12u));
        artifactFinalize(s,artifactCleanupFixture);artifactFinalize(s,artifactCleanupFixture);
        assert(artifactFixtureCleanups==1 && "only successful original UID transfer retires the artifact, once");
    }
    put(source,0x118,1);put(destination,0x118,0);artifactFixtureMode=4;
    assert(!artifactInvokeTransfer(s,artifactTransferFixture) && artifactObserve(s)==0);
    assert(artifactTransferResult(s,false)==11 && "an exception before mutation must still fail");
    artifactFixtureMode=5;
    assert(artifactTransferResult(s,artifactInvokeTransfer(s,artifactTransferFixture))==1 && "confirmed transfer followed by callback exception must report success");
    put(source,0x118,1);put(destination,0x118,0);
    artifactFixtureMode=1;assert(artifactInvokeTransfer(s,artifactTransferFixture) && artifactObserve(s)==1);
    put(destination,8,destinationUID+1);assert(artifactObserve(s)==8);put(destination,8,destinationUID);
    put(source,8,sourceUID+1);assert(artifactObserve(s)==8);put(source,8,sourceUID);
    assert(!artifactPoolContainer(0xffffffffu,source) && !artifactPoolContainer(0x100000u,source));
    bool found=false;int n=0;put(destination,0x118,16385);assert(!artifactMembership(destination,item,found,n));
    put(destination,0x118,1);put(destination,0x11c,0);assert(!artifactMembership(destination,item,found,n));
    put(destination,0x11c,2);put(destination,0x118,2);destinationItems[0]=456;destinationItems[4]=item;
    assert(artifactMembership(destination,item,found,n) && found && n==2 && "native item entries have stride sixteen");
    artifactProfileProof=ArtifactProfileProof{};artifactFixtureState=nullptr;
    std::cout << "PASS native artifact v12: proven Take All ABI, original source/player inventory pool identities, both-side exact item UID confirmation, no loot flag write, guarded post-transfer native retirement, no false UI/empty-source/substitute success\n";
}
}
