#pragma once
#include <windows.h>
#include <cstdint>
#include <cwchar>

// This classifies a PE for feature-local profile selection only. It grants no
// authority to reuse another build's addresses or skip exact code proofs.
enum class NativeGameBuild : unsigned { Unsupported=0, Legacy=1, Updated=2 };
inline NativeGameBuild nativeGameBuildHeaders(const unsigned char* image) {
    if (!image) return NativeGameBuild::Unsupported;
    __try {
        const auto dos=reinterpret_cast<const IMAGE_DOS_HEADER*>(image);
        if (dos->e_magic!=IMAGE_DOS_SIGNATURE || dos->e_lfanew<=0 || dos->e_lfanew>0x100000)
            return NativeGameBuild::Unsupported;
        const auto nt=reinterpret_cast<const IMAGE_NT_HEADERS64*>(image+dos->e_lfanew);
        if (nt->Signature!=IMAGE_NT_SIGNATURE || nt->FileHeader.Machine!=IMAGE_FILE_MACHINE_AMD64 ||
            nt->OptionalHeader.Magic!=IMAGE_NT_OPTIONAL_HDR64_MAGIC) return NativeGameBuild::Unsupported;
        if (nt->FileHeader.TimeDateStamp==0xcd15cbee && nt->OptionalHeader.SizeOfImage==0x0b963000)
            return NativeGameBuild::Legacy;
        if (nt->FileHeader.TimeDateStamp==0x2b1aeebf && nt->OptionalHeader.SizeOfImage==0x0b954000)
            return NativeGameBuild::Updated;
    } __except(EXCEPTION_EXECUTE_HANDLER) {}
    return NativeGameBuild::Unsupported;
}
inline NativeGameBuild nativeGameBuild(HMODULE game) {
    if (!game) return NativeGameBuild::Unsupported;
    wchar_t name[MAX_PATH]{};
    const auto length=GetModuleFileNameW(game,name,MAX_PATH);
    if (!length || length>=MAX_PATH) return NativeGameBuild::Unsupported;
    const auto slash=std::wcsrchr(name,L'\\');
    if (_wcsicmp(slash?slash+1:name,L"Stalker2-Win64-Shipping.exe")!=0) return NativeGameBuild::Unsupported;
    return nativeGameBuildHeaders(reinterpret_cast<const unsigned char*>(game));
}
