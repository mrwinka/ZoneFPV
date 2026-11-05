"""Offline generation/verification of the exact target holder entry profile.

Reads PE files as data. Never imports, loads, injects or executes either image.
"""
from __future__ import annotations
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("camera_audit", HERE.parent / "audit_camera_native.py")
camera = importlib.util.module_from_spec(spec)
assert spec.loader is not None
spec.loader.exec_module(camera)
DLL = Path(r"D:\SteamLibrary\steamapps\common\S.T.A.L.K.E.R. 2 Heart of Chornobyl\Stalker2\Binaries\Win64\ue4ss\UE4SS.dll")
GAME = DLL.parent.parent / "Stalker2-Win64-Shipping.exe"
DLL_HASH = "9ff380fb95a8ca205171c35050900855de671db984d55d7906c371cac63e526b"
GAME_HASH = "61bc1e030740cebc30cf1dad0c86cf65e39e12ff0500225821d684181e08d56b"
ENTRIES = [
    ("Parameters", "??0FStaticConstructObjectParameters@Unreal@RC@@QEAA@PEBVUClass@12@PEAVUObject@12@@Z", 0x27DDF0),
    ("Construct", "?StaticConstructObject@UObjectGlobals@Unreal@RC@@YAPEAVUObject@23@AEBUFStaticConstructObjectParameters@23@@Z", 0x377110),
    ("SetRoot", "?SetRootSet@UObject@Unreal@RC@@QEAAXXZ", 0x365DD0),
    ("ClearRoot", "?ClearRootSet@UObject@Unreal@RC@@QEAAXXZ", 0x35B4D0),
    ("IsRoot", "?IsRootSet@UObject@Unreal@RC@@QEAA_NXZ", 0x3631D0),
    ("SafeRoot", "?IsSafeForRootSet@UObject@Unreal@RC@@QEBA_NXZ", 0x3631F0),
    ("GameThread", "?IsInGameThreadRaw@Unreal@RC@@YA_NXZ", 0x39F860),
    ("Serial", "?AllocateSerialNumber@FUObjectArray@Unreal@RC@@SAHH@Z", 0x3AFDC0),
    ("Property", "?GetPropertyByNameInChain@UObject@Unreal@RC@@QEAAPEAVFProperty@23@PEB_W@Z", 0x360760),
    ("Value", "?GetValuePtrByPropertyNameInChain@UObject@Unreal@RC@@QEAAPEAXPEB_W@Z", 0x3612F0),
    ("Inner", "?GetInner@FArrayProperty@Unreal@RC@@QEAAAEAPEAVFProperty@23@XZ", 0x3955A0),
    ("PropertyClass", "?GetPropertyClass@FObjectPropertyBase@Unreal@RC@@QEAAAEAV?$TObjectPtr@VUClass@Unreal@RC@@@23@XZ", 0x3944C0),
    ("GetCell", "?GetObjectPropertyValue@FObjectPropertyBase@Unreal@RC@@QEBAPEAVUObject@23@PEBX@Z", 0x394410),
    ("SetCell", "?SetObjectPropertyValue@FObjectPropertyBase@Unreal@RC@@QEBAXPEAXPEAVUObject@23@@Z", 0x394670),
    ("ArrayType", "?StaticClassPtr@FArrayProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ", 0x366860),
    ("ObjectType", "?StaticClassPtr@FObjectProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ", 0x3669D0),
    ("ObjectPtrType", "?StaticClassPtr@FObjectPtrProperty@Unreal@RC@@CAPEAVFFieldClassVariant@23@XZ", 0x3669F0),
    ("OwnerToField", "?ToField@FFieldVariant@Unreal@RC@@QEAAPEAVFField@23@XZ", 0x24B610),
    ("BlueprintType", "?StaticClass@UBlueprintGeneratedClass@Unreal@RC@@SAPEAVUClass@23@XZ", 0x391FD0),
]
WINDOWS = [(0x254320, 48), (0x254350, 48), (0x254380, 48), (0x253F30, 382), (0x253D22, 32),
           (0x377339, 35), (0x3772F5, 68), (0x283730, 43)]

def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()

def build() -> tuple[str, dict]:
    if digest(DLL) != DLL_HASH or digest(GAME) != GAME_HASH:
        raise RuntimeError("Pinned target files changed; no profile produced")
    pe = camera.pefile.PE(str(DLL), fast_load=True)
    game = camera.pefile.PE(str(GAME), fast_load=True)
    pe.parse_data_directories(directories=[0])
    exports = {(e.name or b"").decode(): e.address for e in pe.DIRECTORY_ENTRY_EXPORT.symbols}
    lines = ["#pragma once", "// Generated offline from the pinned PE files; no target code executes.",
             '#include "native_camera_reflection_provider.h"', "namespace zonefpv::holder_native {",
             "enum class Entry { " + ", ".join(e[0] for e in ENTRIES) + ", Count };",
             "struct EntryProfile { Entry role; const char* name; std::uint32_t rva; std::array<unsigned char,32> bytes; };",
             "inline constexpr std::array<EntryProfile,static_cast<std::size_t>(Entry::Count)> entries = {{"]
    facts = []
    for role, name, rva in ENTRIES:
        if exports.get(name) != rva:
            raise RuntimeError("Export address differs: " + name)
        block = camera.block(pe, rva, 32)
        octets = ",".join("0x" + block["bytes"][i:i+2] for i in range(0,64,2))
        lines.append(f'    {{Entry::{role}, "{name}", 0x{rva:x}, {{{octets}}}}},')
        facts.append({"role": role, "name": name, **block})
    lines += ["}};", "struct ReadWindow { std::uint32_t rva; std::array<unsigned char,32> bytes; };",
              f"inline constexpr std::array<ReadWindow,{len(WINDOWS)}> readWindows = {{{{"]
    for rva, _ in WINDOWS:
        block = camera.block(pe, rva, 32)
        octets = ",".join("0x" + block["bytes"][i:i+2] for i in range(0,64,2))
        lines.append(f"    {{0x{rva:x}, {{{octets}}}}},")
    lines += ["}};"]
    block = camera.block(game, 0x23E71AE, 32)
    octets = ",".join("0x" + block["bytes"][i:i+2] for i in range(0,64,2))
    lines += [f"inline constexpr ReadWindow factoryWindow = {{0x23e71ae, {{{octets}}}}};",
              "} // namespace zonefpv::holder_native", ""]
    return "\n".join(lines), {"schema":1,"state":"offline_pinned_holder_entries", "dll":str(DLL),"dll_sha256":DLL_HASH,
        "game":str(GAME),"game_sha256":GAME_HASH,"entries":facts,
        "read_windows":[camera.block(pe,rva,size) for rva,size in WINDOWS],"factory_prefix":block,
        "factory_rva_basis":"Existing UE4SS startup log StaticConstructObject_Internal 0x7ff7ad4871ae minus same log GUObjectArray 0x7ff7b51868c0 minus pinned GUObjectArray RVA0xa0e68c0 = image base0x7ff7ab0a0000. Prefix decoded as data only. Live binding still must exactly match this RVA.",
        "target_code_executed":False,"ownership_semantics_url":"https://dev.epicgames.com/documentation/unreal-engine/API/Runtime/CoreUObject/UObject/FStaticConstructObjectParameters?application_version=5.5"}

if __name__ == "__main__":
    args = argparse.ArgumentParser()
    args.add_argument("--verify", action="store_true")
    options = args.parse_args()
    header, audit = build()
    target = HERE / "ue4ss_holder_profile.h"
    if options.verify:
        if target.read_text(encoding="utf-8") != header:
            raise SystemExit("Holder profile differs")
        print("PASS pinned holder profile:19 exports,8 read windows,1 factory prefix")
    else:
        target.write_text(header,encoding="utf-8",newline="\n")
        (HERE / "holder-entry-profile.json").write_text(json.dumps(audit,indent=2)+"\n",encoding="utf-8")
        print("Generated exact holder entry profile; no target launch")
