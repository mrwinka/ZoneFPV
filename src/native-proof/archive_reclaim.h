#pragma once
// BUILD-ONLY future Service helper. Not included by production.
// This is a raw witness algorithm, NOT an exposed capability/API. A Service
// integration must supply only its own archived capture and fingerprinted
// registry cells, retain the full original journal, and commit only after its
// existing final Host/view/thread/epoch/entry closure. No Lua value is trusted.
#include "native_thermal_components.h"
#include <type_traits>
#include <limits>
#include <cstring>

namespace zonefpv::thermal_archive_reclaim {
namespace tc=thermal_components;
namespace cr=camera_reflection;
namespace cp=camera_prototype;
using Address=cr::Address;

// Construct privately from Service::bindings.reflection().objectCount() and
// objectChunks(), after the current exact-module/profile admission. Never
// accept addresses, old captures or witness bytes from an RPC parameter.
struct RegistryCells {Address count=0,chunks=0;};
struct Witness {
    bool candidate=false;
    std::uint64_t archivedGeneration=0;
    tc::Capture capture{};
    cp::Identity selectedPlayer{};
    RegistryCells registry{};
    Address chunks=0,chunk=0,chunkCell=0,itemCell=0;
    std::int32_t observedCount=0;
    std::array<unsigned char,24> item{};
};

inline bool trustedCaptureShape(const tc::Capture& c,
                                const cp::Identity& selectedPlayer,
                                std::uint64_t archivedGeneration)noexcept {
    // Shape checking cannot mint provenance. The exact immutable Service
    // archive tuple/journal/revision must be checked again at commit.
    return archivedGeneration&&c.status==tc::Status::Ready&&c.token.value&&
        c.root.value&&cp::identity(c.component,true)&&
        c.component.serial<=0x3fffffff&&cp::identity(c.actor,true)&&
        cp::identity(c.rootComponent,true)&&cp::identity(c.world,true)&&
        cp::identity(selectedPlayer,true);
}
inline bool sameCapture(const tc::Capture& x,const tc::Capture& y)noexcept {
    return x.status==y.status&&x.token.value==y.token.value&&
        x.root.value==y.root.value&&x.component==y.component&&x.actor==y.actor&&
        x.rootComponent==y.rootComponent&&x.world==y.world;
}
inline bool extinctItem(Address acquired,
                        const std::array<unsigned char,24>& item)noexcept {
    Address actual=0;std::int32_t serial=0;
    std::memcpy(&actual,item.data(),8);
    std::memcpy(&serial,item.data()+16,4);
    if(serial<0||serial>0x3fffffff)return false;
    // Identical address ALWAYS retains, including serial-only or flag changes.
    // A null pointer needs the complete24-byte item reset, not a partial free.
    // Different aligned pointer proves only extinction of this OLD identity;
    // no replacement object's header, class, ownership or fields are queried.
    return actual?cp::pointer(actual)&&actual!=acquired:
        item==std::array<unsigned char,24>{};
}
inline bool closeRaw(cr::Memory memory,const Witness& w)noexcept {
    if(!w.candidate||!trustedCaptureShape(w.capture,w.selectedPlayer,w.archivedGeneration)||
        w.registry.count<0x10000||w.registry.count>=0x800000000000ull||
        (w.registry.count&3)||!cp::pointer(w.registry.chunks)||
        !cp::pointer(w.chunks)||!cp::pointer(w.chunk)||
        w.observedCount<1||w.observedCount>32000000||
        w.capture.component.index>=w.observedCount)return false;
    const auto index=static_cast<Address>(w.capture.component.index);
    if(w.chunkCell!=w.chunks+(index/65536)*8||
        w.itemCell!=w.chunk+(index%65536)*24||
        !extinctItem(w.capture.component.address,w.item))return false;
    std::int32_t count=0;Address chunks=0,chunk=0;
    std::array<unsigned char,24> item{};
    // Four bounded reads,44bytes. Count growth is allowed; shrinking/table or
    // chunk relocation/item change fails. Never follows an old/replacement
    // UObject address. The caller supplies a metered native phase/closing port.
    return cr::rawRead(memory,w.registry.count,count)&&
        count>=w.observedCount&&count<=32000000&&
        cr::rawRead(memory,w.registry.chunks,chunks)&&chunks==w.chunks&&
        cr::rawRead(memory,w.chunkCell,chunk)&&chunk==w.chunk&&
        cr::rawRead(memory,w.itemCell,item)&&item==w.item;
}
inline Witness observe(cr::Memory memory,RegistryCells registry,
                       const tc::Capture& capture,
                       const cp::Identity& selectedPlayer,
                       std::uint64_t archivedGeneration)noexcept {
    Witness out{};
    if(!trustedCaptureShape(capture,selectedPlayer,archivedGeneration)||
        registry.count<0x10000||registry.count>=0x800000000000ull||
        (registry.count&3)||!cp::pointer(registry.chunks))return out;
    out.capture=capture;out.selectedPlayer=selectedPlayer;
    out.archivedGeneration=archivedGeneration;out.registry=registry;
    if(!cr::rawRead(memory,registry.count,out.observedCount)||
        out.observedCount<1||out.observedCount>32000000||
        capture.component.index>=out.observedCount||
        !cr::rawRead(memory,registry.chunks,out.chunks)||!cp::pointer(out.chunks))return out;
    const auto index=static_cast<Address>(capture.component.index);
    out.chunkCell=out.chunks+(index/65536)*8;
    if(!cr::rawRead(memory,out.chunkCell,out.chunk)||!cp::pointer(out.chunk))return out;
    out.itemCell=out.chunk+(index%65536)*24;
    if(!cr::rawRead(memory,out.itemCell,out.item)||
        !extinctItem(capture.component.address,out.item))return out;
    out.candidate=true;
    if(!closeRaw(memory,out))out.candidate=false;
    return out;
}
// The archive stays Service-owned. Exact is a trusted compiled noexcept full-
// capsule comparison, including journals and all Capture fields; never memcmp
// padding and never accept a Lua-provided comparator or capture/index/cell.
template<class Record>struct Pending {
    bool valid=false;std::size_t index=0,count=0;
    std::uint64_t revision=0;Record original{};Witness witness{};
};
template<class Record>bool archivedShape(const Record& record)noexcept {
    if(!record.valid||!record.handle||record.scope.view().empty()||
        record.name.view().empty()||record.fields.size()!=3||
        !trustedCaptureShape(record.captured,record.player,record.generation))return false;
    bool owned=false;
    for(const auto& field:record.fields){if(field.owned&&!field.captured)return false;owned=owned||field.owned;}
    return owned;
}
template<class Record,class Current>
Pending<Record> stage(const std::array<Record,512>& archive,std::size_t count,
                      std::uint64_t revision,std::size_t index,
                      RegistryCells registry,cr::Memory memory,
                      const Current& current)noexcept {
    static_assert(std::is_trivially_copyable<Record>::value&&
                  std::is_trivially_destructible<Record>::value,
                  "Archive capsule copies must have no callbacks/destructors");
    static_assert(noexcept(current()),"Native current check must be noexcept");
    Pending<Record> pending{};
    if(count>archive.size()||index>=count||revision==UINT64_MAX||!current())return pending;
    const auto original=archive[index];
    if(!archivedShape(original))return pending;
    const auto witness=observe(memory,registry,original.captured,original.player,original.generation);
    if(!witness.candidate||!current())return pending;
    pending={true,index,count,revision,original,witness};return pending;
}
template<class Record,class Exact,class Current>
bool commit(std::array<Record,512>& archive,std::size_t& count,
            std::uint64_t& revision,std::size_t& cursor,Pending<Record>& pending,
            cr::Memory memory,const Exact& exact,const Current& current)noexcept {
    static_assert(std::is_trivially_copyable<Record>::value&&
                  std::is_trivially_destructible<Record>::value,
                  "Archive capsule copies must have no callbacks/destructors");
    static_assert(noexcept(exact(pending.original,pending.original)),
                  "Native exact capsule comparison must be noexcept");
    static_assert(noexcept(current()),"Final native closure must be noexcept");
    // current() is a pure native check of the already-completed Host/view/stack
    // proof plus its exact epoch/thread/entry. It must never call a getter.
    // Check twice because even a synthetic/adversarial read port can retire it.
    const auto intact=[&]()noexcept{return count<=archive.size()&&count==pending.count&&
        revision==pending.revision&&revision!=UINT64_MAX&&pending.index<count&&
        sameCapture(pending.witness.capture,pending.original.captured)&&
        pending.witness.selectedPlayer==pending.original.player&&
        pending.witness.archivedGeneration==pending.original.generation&&
        archivedShape(archive[pending.index])&&exact(archive[pending.index],pending.original);};
    const bool allowed=pending.valid&&current()&&intact()&&
        closeRaw(memory,pending.witness)&&current()&&intact();
    if(!allowed){pending.valid=false;return false;}
    // O(1), fixed-capacity local bookkeeping. No archive sweep, allocation,
    // UObject access, engine writer or alteration of another retained journal.
    const auto index=pending.index,last=count-1;
    if(index!=last)archive[index]=archive[last];
    archive[last]={};--count;++revision;cursor=index<count?index:0;
    pending.valid=false;return true;
}
} // namespace zonefpv::thermal_archive_reclaim
