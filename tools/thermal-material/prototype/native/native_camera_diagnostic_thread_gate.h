#pragma once
#include "native_camera_reflection_provider.h"
#include <string_view>
// Exact source: thread-serial-entry-audit.json and UE4SS SHA9ff380fb... .
// Raw bool only: false when its cached game-thread ID is uninitialized. This
// does NOT attest EngineTick, world, Lua-owner epoch or current camera.
namespace zonefpv::camera_diagnostic::glue {
constexpr char rawThreadExport[] = "?IsInGameThreadRaw@Unreal@RC@@YA_NXZ";
constexpr std::uintptr_t rawThreadRva = 0x39f860;
constexpr std::array<unsigned char,32> rawThreadBytes{0x40,0x53,0x48,0x83,0xec,0x20,0x80,0x3d,0x31,0x7f,0xbc,0x00,0x00,0x74,0x17,0x8b,0x1d,0x2b,0x7f,0xbc,0x00,0xe8,0x3f,0x80,0x5c,0x00,0x3b,0xc3,0x75,0x08,0xb0,0x01};
inline bool rawThreadEntry(camera_reflection::Memory memory, std::uintptr_t runtime, std::uintptr_t resolved) {
    std::array<unsigned char,32> actual{};
    return camera_prototype::pointer(runtime) && runtime <= std::numeric_limits<std::uintptr_t>::max() - rawThreadRva && resolved == runtime + rawThreadRva &&
        camera_reflection::rawRead(memory, resolved, actual.data(), actual.size()) && actual == rawThreadBytes;
}
// Caller must FIRST verify the exact mapped-module profile and retain it for
// this whole call. Invoke is the Windows SEH boundary or a standalone fake.
using RawThreadInvoke = bool(*)(std::uintptr_t, bool&);
inline bool rawThreadAllowed(camera_reflection::Memory memory, std::uintptr_t runtime, std::uintptr_t resolved, RawThreadInvoke invoke) {
    if (!invoke || !rawThreadEntry(memory,runtime,resolved)) return false;
    bool allowed = false;
    try { return invoke(resolved,allowed) && allowed; } catch (...) { return false; }
}
struct RuntimeInventory {
    static constexpr std::size_t maximumModules = 4096;
    std::uintptr_t expected = 0; std::size_t entries = 0, matches = 0; bool invalid = false;
    void observe(std::wstring_view name, std::uintptr_t module) {
        if (++entries > maximumModules) { invalid=true; return; }
        constexpr std::wstring_view wanted=L"ue4ss.dll";
        if(name.size()!=wanted.size())return;
        for(std::size_t i=0;i<name.size();++i) {
            const auto lower=name[i]>=L'A'&&name[i]<=L'Z'?name[i]+(L'a'-L'A'):name[i];
            if(lower!=wanted[i])return;
        }
        ++matches;if(module!=expected)invalid=true;
    }
    bool unique() const { return !invalid && camera_prototype::pointer(expected) && matches==1 && entries>0; }
};
} // namespace zonefpv::camera_diagnostic::glue
