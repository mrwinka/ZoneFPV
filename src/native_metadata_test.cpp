// Offline cold-export fixture. Only the DLL path and game module identity
// APIs are routed to an owned PE image. No copied engine code is executed.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <string>
#include <vector>
#include <cassert>
#include <iostream>
#include <cwchar>
#include <cstring>
namespace {
unsigned char* fixtureImage=nullptr;
std::wstring fixtureDirectory;
unsigned directoryLookups=0;
bool foreignGameName=false;
HMODULE WINAPI metadataFixtureModule(LPCWSTR) {return reinterpret_cast<HMODULE>(fixtureImage);}
DWORD WINAPI metadataFixtureFilename(HMODULE module,LPWSTR buffer,DWORD size) {
    const auto path=module==reinterpret_cast<HMODULE>(0x12340000)?fixtureDirectory+L"ZoneFPVNative.dll":
        foreignGameName?L"C:\\Fixture\\DifferentGame.exe":L"C:\\Fixture\\Stalker2-Win64-Shipping.exe";
    if (module==reinterpret_cast<HMODULE>(0x12340000)) ++directoryLookups;
    if (path.size()>=size) return size;
    std::memcpy(buffer,path.c_str(),(path.size()+1)*sizeof(wchar_t));
    return static_cast<DWORD>(path.size());
}
}
#define GetModuleHandleW metadataFixtureModule
#define GetModuleFileNameW metadataFixtureFilename
#ifndef ZONEFPV_METADATA_SOURCE
#define ZONEFPV_METADATA_SOURCE "native_game_bridge.cpp"
#endif
#include ZONEFPV_METADATA_SOURCE
#undef GetModuleHandleW
#undef GetModuleFileNameW
#ifdef ZONEFPV_METADATA_BASELINE
#include ZONEFPV_METADATA_COLD_FIXTURE
#endif

namespace {
void writeFixture(const wchar_t* name,const std::string& text) {
    FILE* file=nullptr;assert(!_wfopen_s(&file,(fixtureDirectory+name).c_str(),L"wb") && file);
    assert(std::fwrite(text.data(),1,text.size(),file)==text.size());assert(!std::fclose(file));
}
std::string readFixture(const wchar_t* name) {
    FILE* file=nullptr;assert(!_wfopen_s(&file,(fixtureDirectory+name).c_str(),L"rb") && file);
    char text[4096]{};const auto count=std::fread(text,1,sizeof(text),file);assert(count<sizeof(text));
    assert(!std::fclose(file));return {text,count};
}
void request(std::uintptr_t pawn=0,std::uintptr_t npc=0) {
    char text[256]{};std::snprintf(text,sizeof(text),"ZFPVM7 181 %llx 1\n%llx\n",
        static_cast<unsigned long long>(pawn),static_cast<unsigned long long>(npc));
    writeFixture(L"native-metadata-control.txt",text);
    zonefpv_metadata_query(nullptr);
}
#ifndef ZONEFPV_METADATA_BASELINE
void resetMetadata() {
    metadataInitialized=INIT_ONCE_STATIC_INIT;metadataReady=false;
    metadataProfile=nullptr;metadataImage=0;relationLevel=nullptr;factionName=nullptr;factionParent=nullptr;
}
void populate(std::vector<unsigned char>& image,const MetadataProfile& profile) {
    std::fill(image.begin(),image.end(),static_cast<unsigned char>(0));
    auto* dos=reinterpret_cast<IMAGE_DOS_HEADER*>(image.data());dos->e_magic=IMAGE_DOS_SIGNATURE;dos->e_lfanew=0x100;
    auto* nt=reinterpret_cast<IMAGE_NT_HEADERS64*>(image.data()+0x100);
    nt->Signature=IMAGE_NT_SIGNATURE;nt->FileHeader.Machine=IMAGE_FILE_MACHINE_AMD64;
    nt->OptionalHeader.Magic=IMAGE_NT_OPTIONAL_HDR64_MAGIC;
    nt->FileHeader.TimeDateStamp=profile.build==NativeGameBuild::Legacy?0xcd15cbee:0x2b1aeebf;
    nt->OptionalHeader.SizeOfImage=static_cast<DWORD>(profile.imageSize);
    for (std::size_t i=0;i<profile.proofCount;++i) {
        const auto& proof=profile.proofs[i];std::memcpy(image.data()+proof.rva,proof.bytes,proof.size);
    }
    fixtureImage=image.data();resetMetadata();
}
unsigned relationCalls=0,factionCalls=0,parentCalls=0;
std::uint32_t* mutateActor=nullptr;
std::uint32_t* mutatePlayer=nullptr;
int __fastcall metadataRelation(std::uint64_t player,std::uint64_t actor) {
    assert(player==11 && actor==99);++relationCalls;
    if (mutateActor) ++*mutateActor;
    if (mutatePlayer) ++*mutatePlayer;
    return 0;
}
std::uint64_t* __fastcall metadataFaction(std::uint64_t* output,std::uint64_t key) {
    ++factionCalls;assert(key==1 || key==2);*output=key==1?471:472;return output;
}
FactionDesc* __fastcall metadataParent(FactionDesc* output,const FactionDesc* input) {
    ++parentCalls;assert(input->valid==1);output->key=2;output->valid=input->key==1;return output;
}
struct FixtureActor {
    alignas(8) std::array<unsigned char,0x658> object{};
    alignas(8) std::array<std::uint64_t,0x148/8> core{};
    FixtureActor(const MetadataProfile& profile,std::uint64_t relation,std::uint32_t guid) {
        const auto vtable=reinterpret_cast<std::uintptr_t>(fixtureImage)+profile.imageSize-8;
        const std::uintptr_t klass=0x200000,coreAddress=reinterpret_cast<std::uintptr_t>(core.data());
        std::memcpy(object.data(),&vtable,8);std::memcpy(object.data()+0x10,&klass,8);
        std::memcpy(object.data()+0x650,&coreAddress,8);
        core[0x10/8]=guid;core[0x120/8]=1;core[0x140/8]=relation;
    }
    std::uintptr_t address()const {return reinterpret_cast<std::uintptr_t>(object.data());}
    std::uint32_t* guid() {return reinterpret_cast<std::uint32_t*>(reinterpret_cast<unsigned char*>(core.data())+0x10);}
};
void exercise(const MetadataProfile& profile,std::vector<unsigned char>& image) {
    populate(image,profile);
    assert(metadataProfileForImage(image.data(),profile.build)==&profile);
    assert(!metadataProfileForImage(image.data(),NativeGameBuild::Unsupported));
    assert(!metadataProfileForImage(image.data(),profile.build==NativeGameBuild::Updated?NativeGameBuild::Legacy:NativeGameBuild::Updated));
    // Actual first export initializes the DLL root/profile itself. An invalid
    // pawn prevents any call through the freshly proven engine addresses.
    request();
    assert(root==fixtureDirectory && metadataReady && metadataProfile==&profile && metadataImage==reinterpret_cast<std::uintptr_t>(image.data()));
    assert(readFixture(L"native-metadata-status.txt")=="ZFPVM7 1 181 1 8\n0 -1 0\n");
    assert(relationLevel==reinterpret_cast<RelationLevel>(metadataImage+profile.relation));
    assert(factionName==reinterpret_cast<FactionName>(metadataImage+profile.faction));
    assert(factionParent==reinterpret_cast<FactionParent>(metadataImage+profile.parent));
    assert(!state.ready && !visualState.ready && !originalReceive && !originalScalar);
    // Substitute only callable test implementations after the cold code proof.
    relationLevel=&metadataRelation;factionName=&metadataFaction;factionParent=&metadataParent;
    unsigned char bucket=0;const auto buckets=reinterpret_cast<std::uintptr_t>(&bucket);const std::uint32_t count=1;
    std::memcpy(image.data()+profile.buckets,&buckets,8);std::memcpy(image.data()+profile.count,&count,4);
    FixtureActor pawn(profile,11,11),npc(profile,99,99);
    request(pawn.address(),npc.address());
    auto status=readFixture(L"native-metadata-status.txt");
    assert(status.find("ZFPVM7 1 181 1 0\n")==0 && status.find(" 0 2 471 472\n")!=std::string::npos);
    CoreInfo info;assert(coreInfo(npc.address(),info));
    const auto outside=metadataImage+profile.imageSize;
    std::memcpy(npc.object.data(),&outside,8);assert(!coreInfo(npc.address(),info));
    const auto inside=outside-8;std::memcpy(npc.object.data(),&inside,8);
    mutateActor=npc.guid();request(pawn.address(),npc.address());mutateActor=nullptr;
    assert(readFixture(L"native-metadata-status.txt").find(" -1 0\n")!=std::string::npos);
    mutatePlayer=pawn.guid();request(pawn.address(),npc.address());mutatePlayer=nullptr;
    assert(readFixture(L"native-metadata-status.txt").find("ZFPVM7 1 181 1 8\n")==0);
    // Every code/layout/global proof is required, through the actual export.
    for (std::size_t i=0;i<profile.proofCount;++i) {
        const auto rva=profile.proofs[i].rva;image[rva]^=1;resetMetadata();
        request(0xdead0000,0xdead0008);
        assert(!metadataReady && !metadataProfile && !relationLevel && !factionName && !factionParent);
        assert(readFixture(L"native-metadata-status.txt")=="ZFPVM7 0 181 1 2\ndead0008 -1 0\n");
        image[rva]^=1;
    }
    auto* nt=reinterpret_cast<IMAGE_NT_HEADERS64*>(image.data()+0x100);nt->FileHeader.TimeDateStamp^=1;resetMetadata();
    request(0xdead0000,0xdead0008);
    assert(!metadataReady && readFixture(L"native-metadata-status.txt").find("ZFPVM7 0 181 1 2\n")==0);
    writeFixture(L"native-metadata-control.txt","not a metadata request\n");zonefpv_metadata_query(nullptr);
    assert(readFixture(L"native-metadata-status.txt")=="ZFPVM7 0 0 0 7\n");
    nt->FileHeader.TimeDateStamp^=1;foreignGameName=true;resetMetadata();request();foreignGameName=false;
    assert(!metadataReady && readFixture(L"native-metadata-status.txt").find("ZFPVM7 0 181 1 2\n")==0);
}
#endif
}
int main() {
    wchar_t cwd[32768]{};assert(GetCurrentDirectoryW(32768,cwd));
    fixtureDirectory=std::wstring(cwd)+L"\\metadata-native-fixture\\";
    assert(CreateDirectoryW(fixtureDirectory.c_str(),nullptr) || GetLastError()==ERROR_ALREADY_EXISTS);
    bridgeModule=reinterpret_cast<HMODULE>(0x12340000);
#ifdef ZONEFPV_METADATA_BASELINE
    std::vector<unsigned char> image(0xb954000);seedMetadataColdFixture(image);fixtureImage=image.data();
    request();
    assert(root==fixtureDirectory && metadataReady && "baseline metadata export never initialized its independent root/profile");
    assert(readFixture(L"native-metadata-status.txt")=="ZFPVM7 1 181 1 8\n0 -1 0\n");
    std::cout<<"PASS identical current-PE cold-export replay initialized root/profile and published fresh token without combat initialization or engine execution\n";
#else
    std::vector<unsigned char> image(0xb963000);
    exercise(metadataUpdatedProfile,image);exercise(metadataLegacyProfile,image);
    assert(directoryLookups==1 && relationCalls==6 && factionCalls==12 && parentCalls==12);
    assert(!verifiedImageIdentity(reinterpret_cast<HMODULE>(fixtureImage)) || nativeGameBuildHeaders(fixtureImage)==NativeGameBuild::Legacy);
    std::cout<<"PASS cold native metadata export: independent InitOnce/root, both exact PE profiles, every corrupt proof/unknown build/name rejected before actor reads, real token/status IO, selected image bounds, actual relation+selector ABI fixtures and stale actor/player GUID rejection; no engine code executed\n";
#endif
    DeleteFileW((fixtureDirectory+L"native-metadata-status.txt").c_str());
    DeleteFileW((fixtureDirectory+L"native-metadata-control.txt").c_str());
    assert(RemoveDirectoryW(fixtureDirectory.c_str()));
}
