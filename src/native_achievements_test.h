namespace {
std::atomic<unsigned> achievementOriginalCalls{0};
unsigned achievementManagerInitCalls=0;
std::uintptr_t* achievementFixtureSingleton=nullptr;
bool achievementFixtureSwapSingleton=false,achievementFixtureChangeName=false;
void __fastcall achievementInitializeFixture(void* manager) {
    auto* bytes=static_cast<unsigned char*>(manager);
    assert(bytes[0x130]==1 && bytes[0x131]==0);
    ++achievementManagerInitCalls;
    bytes[0x131]=1; // Fixture models the game's legitimate Init, not a production write.
    if (achievementFixtureSwapSingleton) *achievementFixtureSingleton=0;
    if (achievementFixtureChangeName) ++bytes[0x18];
}
__declspec(noinline) bool __fastcall achievementPredicateFixture() {
    achievementOriginalCalls.fetch_add(1);return true;
}
void achievementOneProfileFixture(const AchievementProfile& profile) {
    achievementManagerInitCalls=0;
    auto* image=static_cast<unsigned char*>(VirtualAlloc(nullptr,profile.imageSize,MEM_RESERVE|MEM_COMMIT,PAGE_EXECUTE_READWRITE));
    assert(image);
    auto* dos=reinterpret_cast<IMAGE_DOS_HEADER*>(image);dos->e_magic=IMAGE_DOS_SIGNATURE;dos->e_lfanew=0x80;
    auto* nt=reinterpret_cast<IMAGE_NT_HEADERS64*>(image+0x80);
    nt->Signature=IMAGE_NT_SIGNATURE;nt->FileHeader.Machine=IMAGE_FILE_MACHINE_AMD64;
    nt->OptionalHeader.Magic=IMAGE_NT_OPTIONAL_HDR64_MAGIC;nt->OptionalHeader.SizeOfImage=static_cast<DWORD>(profile.imageSize);
    nt->FileHeader.TimeDateStamp=profile.build==NativeGameBuild::Legacy?0xcd15cbee:0x2b1aeebf;
    for (std::size_t i=0;i<profile.proofCount;++i) {
        const auto& proof=profile.proofs[i];std::memcpy(image+proof.rva,proof.bytes,proof.size);
    }
    const auto initializeAddress=reinterpret_cast<std::uintptr_t>(image)+profile.initialize;
    std::memcpy(image+profile.vtableInit,&initializeAddress,8);
    assert(achievementProfileBytes(image,profile));
    assert(achievementProfileForImage(image,profile.build)==&profile);
    assert(!achievementProfileForImage(image,NativeGameBuild::Unsupported));
    const auto& other=profile.build==NativeGameBuild::Legacy?updatedAchievementProfile:legacyAchievementProfile;
    assert(!achievementProfileBytes(image,other) && !achievementProfileForImage(image,other.build));
    for (std::size_t i=0;i<profile.proofCount;++i) {
        const auto rva=profile.proofs[i].rva;
        image[rva]^=1;assert(!achievementProfileBytes(image,profile) && !achievementProfileForImage(image,profile.build));image[rva]^=1;
    }
    image[profile.vtableInit]^=1;assert(!achievementProfileBytes(image,profile));image[profile.vtableInit]^=1;
    ++nt->FileHeader.TimeDateStamp;assert(!achievementProfileForImage(image,profile.build));--nt->FileHeader.TimeDateStamp;
    ++nt->OptionalHeader.SizeOfImage;assert(!achievementProfileForImage(image,profile.build));--nt->OptionalHeader.SizeOfImage;
    nt->FileHeader.Machine=IMAGE_FILE_MACHINE_I386;assert(!achievementProfileForImage(image,profile.build));nt->FileHeader.Machine=IMAGE_FILE_MACHINE_AMD64;
    assert(!achievementProfileBytes(nullptr,profile));
    assert(!achievementProfileBytes(reinterpret_cast<const unsigned char*>(1),profile));
    const auto base=reinterpret_cast<std::uintptr_t>(image);
    for (const auto rva:profile.returns) {
        assert(achievementCaller(base+rva,base,profile));
        assert(!achievementCaller(base+rva-1,base,profile) && !achievementCaller(base+rva+1,base,profile));
    }
    for (const auto rva:other.returns) assert(!achievementCaller(base+rva,base,profile));
    assert(!achievementCaller(base,0,profile) && !achievementCaller(base-1,base,profile) && !achievementCaller(base+profile.imageSize,base,profile));
    // Real machine-code calls place their return address at each allowed native
    // RVA; this proves the detour ABI and caller scope, without executing game.
    std::array<AchievementPredicate,3> callers{};
    const auto fixture=reinterpret_cast<std::uintptr_t>(&achievementPredicateFixture);
    for (std::size_t i=0;i<callers.size();++i) {
        auto* stub=image+profile.returns[i]-16;
        constexpr unsigned char code[]={0x48,0x83,0xec,0x28,0x48,0xb8,0,0,0,0,0,0,0,0,0xff,0xd0,0x48,0x83,0xc4,0x28,0xc3};
        std::memcpy(stub,code,sizeof(code));std::memcpy(stub+6,&fixture,8);
        callers[i]=reinterpret_cast<AchievementPredicate>(stub);
    }
    FlushInstructionCache(GetCurrentProcess(),image,profile.imageSize);
    assert(ensureMinHookInitialized() && ensureMinHookInitialized() && "achievement and combat init share MinHook safely");
    assert(MH_CreateHook(reinterpret_cast<void*>(&achievementPredicateFixture),reinterpret_cast<void*>(&achievementPredicateHook),
        reinterpret_cast<void**>(&originalAchievementPredicate))==MH_OK);
    achievementActiveProfile.store(&profile);achievementImage.store(base);assert(MH_EnableHook(reinterpret_cast<void*>(&achievementPredicateFixture))==MH_OK);
    achievementOriginalCalls.store(0);
    for (const auto invoke:callers) assert(!invoke() && "initialization and both warning paths receive the normal unmodded achievement result");
    assert(achievementOriginalCalls.load()==0);
    AchievementPredicate volatile unrelated=&achievementPredicateFixture;
    assert(unrelated() && achievementOriginalCalls.load()==1 && "any other caller preserves original mod detection");
    // A real live UObject fixture proves late recovery checks without touching
    // game, account, achievement records or Steam. Existing progress is sentinel data.
    alignas(8) std::array<unsigned char,0x138> manager{};
    constexpr int managerIndex=6;
    std::array<unsigned char,24*7> chunk{};
    const auto managerAddress=reinterpret_cast<std::uintptr_t>(manager.data());
    const auto chunkAddress=reinterpret_cast<std::uintptr_t>(chunk.data());
    std::array<std::uintptr_t,1> chunks{{chunkAddress}};
    const auto chunksAddress=reinterpret_cast<std::uintptr_t>(chunks.data());
    const auto vtable=base+profile.vtable,klass=base+0x1000;
    std::memcpy(manager.data(),&vtable,8);std::memcpy(manager.data()+0xc,&managerIndex,4);std::memcpy(manager.data()+0x10,&klass,8);
    std::memcpy(chunk.data()+managerIndex*24,&managerAddress,8);
    const int count=7;
    std::memcpy(image+profile.array+0x24,&count,4);std::memcpy(image+profile.array+0x10,&chunksAddress,8);
    std::memcpy(image+profile.singleton,&managerAddress,8);
    manager[0x130]=0;manager[0x131]=1;manager[0x100]=77;
    achievementReady=true;achievementInitializeManager=&achievementInitializeFixture;
    auto checked=achievementCheckManager(0);
    assert(checked.valid==1 && checked.enabled==0 && checked.recovered==0 && checked.error==0 && achievementManagerInitCalls==0);
    manager[0x130]=1;manager[0x131]=0;
    checked=achievementCheckManager(0);
    assert(checked.valid==1 && checked.enabled==1 && checked.recovered==1 && checked.error==0 && achievementManagerInitCalls==1);
    assert(manager[0x100]==77 && "legitimate retry preserves existing progress");
    checked=achievementCheckManager(managerAddress);
    assert(checked.enabled==1 && checked.recovered==0 && checked.error==0 && achievementManagerInitCalls==1 && "enabled managers are never initialized again");
    std::uintptr_t missing=0;
    std::memcpy(image+profile.singleton,&missing,8);assert(achievementCheckManager(0).error==8);
    std::memcpy(image+profile.singleton,&managerAddress,8);
    assert(achievementCheckManager(managerAddress+8).error==8 && "valid previous-world pointers cannot replace active singleton");
    std::memcpy(chunk.data()+managerIndex*24,&missing,8);assert(achievementCheckManager(0).error==8);
    std::memcpy(chunk.data()+managerIndex*24,&managerAddress,8);
    for (const unsigned flags:{0x10u,0x20u,0x8000u,0x10000u}) {
        std::memcpy(manager.data()+8,&flags,4);assert(achievementCheckManager(0).error==8);
    }
    const unsigned noFlags=0;
    std::memcpy(manager.data()+8,&noFlags,4);
    for (const unsigned flags:{0x200000u,0x10000000u}) {
        std::memcpy(chunk.data()+managerIndex*24+8,&flags,4);assert(achievementCheckManager(0).error==8);
    }
    std::memcpy(chunk.data()+managerIndex*24+8,&noFlags,4);
    manager[0x130]=2;assert(achievementCheckManager(0).error==8);manager[0x130]=1;
    manager[0x131]=2;assert(achievementCheckManager(0).error==8);manager[0x131]=1;
    const int outOfRange=count;std::memcpy(manager.data()+0xc,&outOfRange,4);assert(achievementCheckManager(0).error==8);
    const int negativeIndex=-1;std::memcpy(manager.data()+0xc,&negativeIndex,4);assert(achievementCheckManager(0).error==8);
    std::memcpy(manager.data()+0xc,&managerIndex,4);
    const auto* savedProfile=achievementActiveProfile.exchange(nullptr);assert(achievementCheckManager(0).error==2);achievementActiveProfile.store(savedProfile);
    const auto foreignVtable=vtable+8;
    std::memcpy(manager.data(),&foreignVtable,8);assert(achievementCheckManager(0).error==8);
    std::memcpy(manager.data(),&vtable,8);
    const std::int32_t destroyedSerial=-1;
    std::memcpy(chunk.data()+managerIndex*24+16,&destroyedSerial,4);assert(achievementCheckManager(0).error==8);
    assert(achievementManagerInitCalls==1 && "all invalid and foreign objects were forwarded safely without reinitialization");
    const std::int32_t liveSerial=0;std::memcpy(chunk.data()+managerIndex*24+16,&liveSerial,4);
    achievementFixtureSingleton=reinterpret_cast<std::uintptr_t*>(image+profile.singleton);
    manager[0x131]=0;achievementFixtureSwapSingleton=true;
    assert(achievementCheckManager(0).error==9 && achievementManagerInitCalls==2);
    achievementFixtureSwapSingleton=false;*achievementFixtureSingleton=managerAddress;
    manager[0x131]=0;achievementFixtureChangeName=true;
    assert(achievementCheckManager(0).error==9 && achievementManagerInitCalls==3);
    achievementFixtureChangeName=false;
    assert(manager[0x100]==77 && "Init callback identity/singleton change is never reported as recovery");
    achievementFixtureSingleton=nullptr;
    achievementReady=false;achievementInitializeManager=nullptr;
    assert(MH_DisableHook(reinterpret_cast<void*>(&achievementPredicateFixture))==MH_OK);
    for (const auto invoke:callers) assert(invoke());
    assert(achievementOriginalCalls.load()==4 && "removing the hook restores the original predicate");
    assert(MH_RemoveHook(reinterpret_cast<void*>(&achievementPredicateFixture))==MH_OK);
    assert(MH_Uninitialize()==MH_OK);originalAchievementPredicate=nullptr;achievementImage.store(0);achievementActiveProfile.store(nullptr);
    assert(VirtualFree(image,0,MEM_RELEASE));
    std::cout << "PASS native achievement profile " << static_cast<unsigned>(profile.build) << ": " << profile.proofCount << " exact byte spans, header isolation, vtable and exact3 callers; actual MinHook forwards unknown callers and restores original\n";
    std::cout << "PASS native achievement late recovery: only current singleton with exact live UObject membership/vtable/flags and initialized-disabled state retries legitimate Init once; pending constructor, already enabled, old manager, CDO/archetype, dying/unreachable objects rejected; progress sentinel preserved\n";
}
void achievementFixtureTests() {
    assert(!verifiedImageIdentity(GetModuleHandleW(nullptr)) && nativeGameBuild(GetModuleHandleW(nullptr))==NativeGameBuild::Unsupported);
    zonefpv_achievements_init(nullptr);
    assert(!achievementReady && achievementError==2 && !achievementImage.load() && !achievementActiveProfile.load());
    assert(!originalAchievementPredicate && "unsupported fixture host never creates a hook");
    achievementOneProfileFixture(legacyAchievementProfile);
    achievementOneProfileFixture(updatedAchievementProfile);
}

}
