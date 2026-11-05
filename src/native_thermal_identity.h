#pragma once
// Actual bounded object-table observations inside a native Host/inspection
// epoch. No UObject helper, weak-serial allocation, or borrowed root operation.
#include "../tools/thermal-material/prototype/native/native_camera_reflection_provider.h"

namespace zonefpv::thermal_identity {
namespace cr=camera_reflection;namespace cp=camera_prototype;
inline bool capture(cr::Memory memory,cr::Address game,const cr::Context& context,
                    cr::Address address,cp::Identity& output,bool dynamic=true,bool updated=false) noexcept {
    output={};
    const auto current=[&]() noexcept {
        if(!context.epoch||!context.expectedEpoch||!context.expectedThread||!memory.thread)return false;
        try{return context.epoch->load(std::memory_order_acquire)==context.expectedEpoch&&
            memory.thread(memory.user)==context.expectedThread&&
            context.epoch->load(std::memory_order_acquire)==context.expectedEpoch;}
        catch(...){return false;}
    };
    const auto read=[&](cr::Address at,auto& value) noexcept {
        return current()&&cr::rawRead(memory,at,value)&&current();
    };
    cp::Identity observed{};observed.address=address;
    std::uint32_t flags=0,slotFlags=0;std::int32_t count=0;
    cr::Address chunks=0,chunk=0,actual=0;
    if(!cp::pointer(game)||!cp::pointer(address)||!read(address,observed.vtable)||
        !read(address+8,flags)||(flags&(dynamic?0x18030u:0x18000u))||
        !read(address+0xc,observed.index)||observed.index<0||!read(address+0x10,observed.klass)||
        !read(address+0x18,observed.name)||!read(game+(updated?thermal_updated::objectCount:0xa0e68e4),count)||count<1||count>32000000||
        observed.index>=count||!read(game+(updated?thermal_updated::objectChunks:0xa0e68d0),chunks)||!cp::pointer(chunks)||
        !read(chunks+static_cast<cr::Address>(observed.index/65536)*8,chunk)||!cp::pointer(chunk))return false;
    const auto cell=chunk+static_cast<cr::Address>(observed.index%65536)*24;
    if(!read(cell,actual)||actual!=address||!read(cell+8,slotFlags)||(slotFlags&0x10200000u)||
        !read(cell+16,observed.serial)||!cp::identity(observed,dynamic)||!current())return false;
    output=observed;return true;
}
inline bool same(cr::Memory memory,cr::Address game,const cr::Context& context,
                 const cp::Identity& expected,bool dynamic=true) noexcept {
    cp::Identity actual{};return capture(memory,game,context,expected.address,actual,dynamic)&&actual==expected;
}
inline bool capture(cr::Memory memory,const cr::Bindings& bindings,const cr::Context& context,
                    cr::Address address,cp::Identity& output,bool dynamic=true)noexcept{
    return bindings.ready()&&capture(memory,bindings.game(),context,address,output,dynamic,bindings.updated());
}
inline bool same(cr::Memory memory,const cr::Bindings& bindings,const cr::Context& context,
                 const cp::Identity& expected,bool dynamic=true)noexcept{
    cp::Identity actual{};return capture(memory,bindings,context,expected.address,actual,dynamic)&&actual==expected;
}

}
