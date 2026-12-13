// Isolated exact-build render-consumer gate. Lua exports return no Lua values.
// This DLL never writes UObjects, blendable arrays, MPCs, or engine code except
// MinHook's single reviewed consumer detour. Disarm resumes normal consumption.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <bcrypt.h>
#include <atomic>
#include <array>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <cmath>
#include <cwchar>
#include <string>
#include "third_party/minhook/include/MinHook.h"
#include "sensory_profile.h"
#pragma comment(lib,"bcrypt.lib")

namespace sensory {
using Address=std::uintptr_t;
using Consumer=void(__fastcall*)(void*,void*,float);
constexpr ULONGLONG leaseMs=1000;
constexpr Address parentOffset=0x118, interfaceOffset=0x28;
constexpr std::uint32_t deadSlot=0x10200000u, deadObject=0x18030u;
static_assert(std::atomic<Address>::is_always_lock_free&&std::atomic<std::uint64_t>::is_always_lock_free&&
              std::atomic<std::uint32_t>::is_always_lock_free,"Callback publication/counters must be lock-free");
struct Identity {Address address=0,vtable=0,klass=0,outer=0,slot=0;std::uint64_t name=0;std::int32_t index=-1,serial=0;};
struct Target {Identity mid,asset,package;};
struct Session {
    std::uint64_t token=0;DWORD pid=0,thread=0;ULONGLONG refreshed=0;
    Identity world,actor,component,manager,pcm,controller;
    std::array<Identity,12> actorChain{},pcmChain{},controllerChain{};
    unsigned actorDepth=0,pcmDepth=0,controllerDepth=0,count=0;
    std::array<Target,4> targets{};
    Address array=0;std::int32_t arrayCount=0;std::array<unsigned,4> rows{};
};
// Every published word is atomic: a revoked/replaced snapshot is never raced
// through a non-atomic C++ object, even when a foreign thread enters the hook.
struct AtomicIdentity {
    std::atomic<Address> address{0},vtable{0},klass{0},outer{0},slot{0};
    std::atomic<std::uint64_t> name{0};std::atomic<std::int32_t> index{-1},serial{0};
    void store(const Identity& x) {address.store(x.address);vtable.store(x.vtable);klass.store(x.klass);outer.store(x.outer);slot.store(x.slot);name.store(x.name);index.store(x.index);serial.store(x.serial);}
    Identity load() const {Identity x;x.address=address.load();x.vtable=vtable.load();x.klass=klass.load();x.outer=outer.load();x.slot=slot.load();x.name=name.load();x.index=index.load();x.serial=serial.load();return x;}
};
struct AtomicSession {
    std::atomic<std::uint64_t> generation{0},token{0};std::atomic<ULONGLONG> refreshed{0};
    std::atomic<DWORD> pid{0},thread{0};std::atomic<unsigned> count{0},actorDepth{0},pcmDepth{0},controllerDepth{0};
    std::atomic<Address> array{0};std::atomic<std::int32_t> arrayCount{0};std::array<std::atomic<unsigned>,4> rows{};
    AtomicIdentity world,actor,component,manager,pcm,controller;
    std::array<AtomicIdentity,12> actorChain{},pcmChain{},controllerChain{};
    std::array<AtomicIdentity,4> mids{},assets{},packages{};
} quick;
struct Counters {
    std::atomic<std::uint64_t> matched{0},suppressed{0},invalid{0},expired{0},threadRejected{0};
    std::atomic<unsigned> seenMask{0};std::array<std::atomic<std::uint32_t>,4> last{};
    void reset() {matched=0;suppressed=0;invalid=0;expired=0;threadRejected=0;seenMask=0;for(auto& x:last)x=0;}
} counters;
HMODULE dllModule=nullptr;Consumer original=nullptr;SRWLOCK stateLock=SRWLOCK_INIT;
Address image=0,imageEnd=0,chunksAt=0,countAt=0;bool ready=false,initialized=false;
Session state;unsigned error=0;std::wstring directory;
#ifdef ZFPV_SENSORY_TEST
ULONGLONG testClock=100;DWORD testThread=101;
#endif
ULONGLONG now() {
#ifdef ZFPV_SENSORY_TEST
    return testClock;
#else
    return GetTickCount64();
#endif
}
DWORD threadId() {
#ifdef ZFPV_SENSORY_TEST
    return testThread;
#else
    return GetCurrentThreadId();
#endif
}
bool pointer(Address x) {return x>=0x10000 && x<0x0000800000000000ull && !(x&7);}
template<class T> bool read(Address at,T& out) {
    __try {out=*reinterpret_cast<const T*>(at);return true;}
    __except(EXCEPTION_EXECUTE_HANDLER) {return false;}
}
bool identity(Address at,Identity& x,bool zeroAllowed) {
    std::uint32_t flags=0,itemFlags=0;Address chunks=0,chunk=0,actual=0;std::int32_t count=0;
    x.address=at;
    if(!pointer(at)||!read(at,x.vtable)||x.vtable<image||x.vtable>=imageEnd||
       !read(at+8,flags)||(flags&deadObject)||!read(at+0xc,x.index)||x.index<0||
       !read(at+0x10,x.klass)||!pointer(x.klass)||!read(at+0x18,x.name)||!x.name||
       !read(at+0x20,x.outer)||!read(countAt,count)||count<=0||x.index>=count||
       !read(chunksAt,chunks)||!pointer(chunks)||!read(chunks+Address(unsigned(x.index)>>16)*8,chunk)||!pointer(chunk))return false;
    x.slot=chunk+Address(unsigned(x.index)&0xffff)*24;
    return read(x.slot,actual)&&actual==at&&read(x.slot+8,itemFlags)&&!(itemFlags&deadSlot)&&
        read(x.slot+16,x.serial)&&x.serial>=0&&(zeroAllowed||x.serial>0);
}
bool equal(const Identity& a,const Identity& b) {
    return a.address==b.address&&a.vtable==b.vtable&&a.klass==b.klass&&a.outer==b.outer&&
        a.slot==b.slot&&a.name==b.name&&a.index==b.index&&a.serial==b.serial;
}
bool current(const Identity& x,bool zero=false) {Identity y;return identity(x.address,y,zero)&&equal(x,y);}
bool chain(Address at,const Identity& world,std::array<Identity,12>& out,unsigned& count) {
    count=0;
    while(at!=world.address&&count<out.size()) {
        Identity x;if(!identity(at,x,false)||x.outer==at)return false;
        for(unsigned i=0;i<count;++i)if(out[i].address==at)return false;
        out[count++]=x;at=x.outer;
    }
    return at==world.address;
}
bool chainCurrent(const std::array<Identity,12>& xs,unsigned count,Address first,const Identity& world) {
    if(count>xs.size())return false;
    for(unsigned i=0;i<count;++i) {if(xs[i].address!=first||!current(xs[i]))return false;first=xs[i].outer;}
    return first==world.address;
}
bool staticAsset(const Identity& a,const Identity& pkg) {
    std::uint32_t af=0,pf=0;
    // Cooked assets/packages legitimately have serial0. Their slot, full header,
    // immutable package ownership and loaded/public flags are checked together.
    return a.outer==pkg.address&&pkg.outer==0&&current(a,true)&&current(pkg,true)&&
        read(a.address+8,af)&&(af&0x280003u)==0x280003u&&read(pkg.address+8,pf)&&(pf&0x80001u)==0x80001u;
}
bool captureMembership(Session& s) {
    Address data=0,object=0;std::int32_t count=0,capacity=0;
    if(!read(s.component.address+0xaf8,data)||!pointer(data)||!read(s.component.address+0xb00,count)||
       !read(s.component.address+0xb04,capacity)||count<1||count>128||capacity<count||capacity>4096)return false;
    unsigned found=0;
    for(int i=0;i<count;++i) {
        if(!read(data+Address(i)*16+8,object))return false;
        for(unsigned t=0;t<s.count;++t)if(object==s.targets[t].mid.address){if(found&(1u<<t))return false;found|=1u<<t;s.rows[t]=unsigned(i);}
    }
    Address later=0;std::int32_t laterCount=0;
    s.array=data;s.arrayCount=count;
    return read(s.component.address+0xaf8,later)&&later==data&&read(s.component.address+0xb00,laterCount)&&laterCount==count&&found==((1u<<s.count)-1);
}
bool member(const Session& s) {
    Address data=0,object=0;std::int32_t count=0,capacity=0;
    if(!read(s.component.address+0xaf8,data)||data!=s.array||!read(s.component.address+0xb00,count)||count!=s.arrayCount||
       count<1||count>128||!read(s.component.address+0xb04,capacity)||capacity<count||capacity>4096)return false;
    for(unsigned i=0;i<s.count;++i)if(s.rows[i]>=unsigned(count)||!read(data+Address(s.rows[i])*16+8,object)||object!=s.targets[i].mid.address)return false;
    return true;
}
bool reject(unsigned code,unsigned* why) {if(why)*why=code;return false;}
bool valid(const Session& s,unsigned* why=nullptr) {
    if(s.count<1||s.count>4||s.pid!=GetCurrentProcessId())return reject(25,why);
    if(!current(s.world))return reject(11,why);
    if(!current(s.actor))return reject(12,why);
    if(!current(s.component)||s.component.outer!=s.actor.address)return reject(13,why);
    if(!current(s.manager,true))return reject(14,why);
    if(!chainCurrent(s.actorChain,s.actorDepth,s.actor.outer,s.world))return reject(15,why);
    Address pcm=0,controller=0,back=0;
    // CameraManager is a startup singleton, NOT an actor owned by this World.
    // Its reflected local PCM plus reciprocal PC route establishes authority.
    if(!current(s.pcm,true)||!read(s.manager.address+0x100,pcm)||pcm!=s.pcm.address)return reject(16,why);
    if(!current(s.controller)||!read(s.pcm.address+0x2b0,controller)||controller!=s.controller.address)return reject(17,why);
    if(!read(s.controller.address+0x368,back)||back!=s.pcm.address)return reject(18,why);
    if(!chainCurrent(s.pcmChain,s.pcmDepth,s.pcm.outer,s.world))return reject(19,why);
    if(!chainCurrent(s.controllerChain,s.controllerDepth,s.controller.outer,s.world))return reject(20,why);
    for(unsigned i=0;i<s.count;++i) {
        const auto& t=s.targets[i];Address parent=0,secondary=0,slot=0;
        if(!current(t.mid,true)||t.mid.outer!=s.manager.address||t.mid.vtable!=image+profile::midVtable||
           !read(t.mid.address+interfaceOffset,secondary)||secondary!=image+profile::interfaceVtable||
           !read(secondary+16,slot)||slot!=image+profile::consumerRva)return reject(21,why);
        if(!read(t.mid.address+parentOffset,parent)||parent!=t.asset.address)return reject(22,why);
        if(!staticAsset(t.asset,t.package))return reject(23,why);
    }
    return member(s)||reject(24,why);
}
bool capture(Session& s,unsigned* why=nullptr) {
    if(why)*why=0;
    if(s.count<1||s.count>4||!s.token||s.pid!=GetCurrentProcessId())return reject(25,why);
    if(!identity(s.world.address,s.world,false))return reject(11,why);
    if(!identity(s.actor.address,s.actor,false))return reject(12,why);
    if(!identity(s.component.address,s.component,false))return reject(13,why);
    if(!identity(s.manager.address,s.manager,true))return reject(14,why);
    if(!chain(s.actor.outer,s.world,s.actorChain,s.actorDepth))return reject(15,why);
    Address pcm=0,controller=0,back=0;
    if(!read(s.manager.address+0x100,pcm)||!identity(pcm,s.pcm,true))return reject(16,why);
    if(!read(s.pcm.address+0x2b0,controller)||!identity(controller,s.controller,false))return reject(17,why);
    if(!read(s.controller.address+0x368,back)||back!=pcm)return reject(18,why);
    if(!chain(s.pcm.outer,s.world,s.pcmChain,s.pcmDepth))return reject(19,why);
    if(!chain(s.controller.outer,s.world,s.controllerChain,s.controllerDepth))return reject(20,why);
    for(unsigned i=0;i<s.count;++i) {
        auto& t=s.targets[i];
        if(!identity(t.mid.address,t.mid,true))return reject(21,why);
        if(!identity(t.asset.address,t.asset,true)||!identity(t.asset.outer,t.package,true))return reject(23,why);
        for(unsigned j=0;j<i;++j)if(t.mid.address==s.targets[j].mid.address)return reject(25,why);
    }
    if(!captureMembership(s))return reject(24,why);
    return valid(s,why);
}
void revoke(unsigned why) {quick.count.store(0,std::memory_order_release);error=why;}
void publish(const Session& s) {
    quick.count.store(0,std::memory_order_release);quick.generation.fetch_add(1);
    quick.token=s.token;quick.pid=s.pid;quick.thread=s.thread;quick.refreshed=s.refreshed;
    quick.world.store(s.world);quick.actor.store(s.actor);quick.component.store(s.component);quick.manager.store(s.manager);
    quick.pcm.store(s.pcm);quick.controller.store(s.controller);
    quick.actorDepth=s.actorDepth;quick.pcmDepth=s.pcmDepth;quick.controllerDepth=s.controllerDepth;
    quick.array=s.array;quick.arrayCount=s.arrayCount;for(unsigned i=0;i<4;++i)quick.rows[i]=s.rows[i];
    for(unsigned i=0;i<12;++i){quick.actorChain[i].store(s.actorChain[i]);quick.pcmChain[i].store(s.pcmChain[i]);quick.controllerChain[i].store(s.controllerChain[i]);}
    for(unsigned i=0;i<4;++i){quick.mids[i].store(s.targets[i].mid);quick.assets[i].store(s.targets[i].asset);quick.packages[i].store(s.targets[i].package);}
    quick.generation.fetch_add(1);quick.count.store(s.count,std::memory_order_release);
}
bool snapshot(Session& s,std::uint64_t& generation) {
    generation=quick.generation.load();if(generation&1)return false;
    s.count=quick.count.load(std::memory_order_acquire);if(!s.count||s.count>4)return false;
    s.token=quick.token.load();s.pid=quick.pid.load();s.thread=quick.thread.load();s.refreshed=quick.refreshed.load();
    s.world=quick.world.load();s.actor=quick.actor.load();s.component=quick.component.load();s.manager=quick.manager.load();
    s.pcm=quick.pcm.load();s.controller=quick.controller.load();
    s.actorDepth=quick.actorDepth.load();s.pcmDepth=quick.pcmDepth.load();s.controllerDepth=quick.controllerDepth.load();
    s.array=quick.array.load();s.arrayCount=quick.arrayCount.load();for(unsigned i=0;i<4;++i)s.rows[i]=quick.rows[i].load();
    for(unsigned i=0;i<12;++i){s.actorChain[i]=quick.actorChain[i].load();s.pcmChain[i]=quick.pcmChain[i].load();s.controllerChain[i]=quick.controllerChain[i].load();}
    for(unsigned i=0;i<4;++i){s.targets[i].mid=quick.mids[i].load();s.targets[i].asset=quick.assets[i].load();s.targets[i].package=quick.packages[i].load();}
    return quick.generation.load()==generation&&quick.count.load()==s.count;
}
// No locks, allocation, file I/O, ProcessEvent, engine getters or UObject writes.
void __fastcall consumerHook(void* interfaceThis,void* view,float weight) {
    const Address adjusted=reinterpret_cast<Address>(interfaceThis);
    const unsigned count=quick.count.load(std::memory_order_acquire);
    int target=-1;
    if(count<=4&&adjusted>=interfaceOffset)for(unsigned i=0;i<count;++i)
        if(quick.mids[i].address.load()==adjusted-interfaceOffset){target=int(i);break;}
    if(target<0){original(interfaceThis,view,weight);return;}
    counters.matched.fetch_add(1);
    Session s;std::uint64_t generation=0;
    if(!snapshot(s,generation)){original(interfaceThis,view,weight);return;}
    if(unsigned(target)>=s.count||s.targets[target].mid.address!=adjusted-interfaceOffset){original(interfaceThis,view,weight);return;}
    if(threadId()!=s.thread){counters.threadRejected.fetch_add(1);original(interfaceThis,view,weight);return;}
    const auto clock=now();
    if(clock<s.refreshed||clock-s.refreshed>leaseMs){quick.count=0;counters.expired.fetch_add(1);original(interfaceThis,view,weight);return;}
    if(!view||!std::isfinite(weight)||!valid(s)||quick.generation.load()!=generation||quick.count.load()!=s.count){
        quick.count=0;counters.invalid.fetch_add(1);original(interfaceThis,view,weight);return;
    }
    std::uint32_t bits=0;std::memcpy(&bits,&weight,4);counters.last[target]=bits;counters.seenMask.fetch_or(1u<<target);
    counters.suppressed.fetch_add(1);
    // Passing weight0 is NOT neutral: this implementation may append a node
    // with weight1 regardless. Returning before it is the scoped suppression.
}
bool whitespaceTail(FILE* f) {int c;while((c=std::fgetc(f))!=EOF)if(c!=' '&&c!='\t'&&c!='\r'&&c!='\n')return false;return !std::ferror(f);}
bool parse(FILE* f,Session& s,bool full) {
    if(_fseeki64(f,0,SEEK_END)||_ftelli64(f)<1||_ftelli64(f)>1024||_fseeki64(f,0,SEEK_SET))return false;
    char magic[9]{};unsigned long long token=0,w=0,a=0,c=0,m=0;unsigned pid=0,n=0;
    if(fscanf_s(f,"%8s %llu %u",magic,unsigned(sizeof magic),&token,&pid)!=3||std::strcmp(magic,"ZFPVS1")||!token||pid!=GetCurrentProcessId())return false;
    s.token=token;s.pid=pid;
    if(full) {
        if(fscanf_s(f," %llx %llx %llx %llx %u",&w,&a,&c,&m,&n)!=5||n<1||n>4)return false;
        s.world.address=Address(w);s.actor.address=Address(a);s.component.address=Address(c);s.manager.address=Address(m);s.count=n;
        for(unsigned i=0;i<n;++i){unsigned long long mid=0,asset=0;if(fscanf_s(f," %llx %llx",&mid,&asset)!=2)return false;s.targets[i].mid.address=Address(mid);s.targets[i].asset.address=Address(asset);}
    }
    return whitespaceTail(f);
}
bool control(Session& s,bool full) {
    const auto path=directory+L"sensory-control.txt";FILE* f=nullptr;
    if(_wfopen_s(&f,path.c_str(),L"rb")||!f)return false;
    const bool ok=parse(f,s,full);std::fclose(f);DeleteFileW(path.c_str());return ok;
}
bool hashFile(const wchar_t* path) {
    BCRYPT_ALG_HANDLE alg=nullptr;BCRYPT_HASH_HANDLE hash=nullptr;HANDLE file=INVALID_HANDLE_VALUE;
    unsigned char digest[32]{},buffer[65536]{};bool ok=false;DWORD got=0;
    if(BCryptOpenAlgorithmProvider(&alg,BCRYPT_SHA256_ALGORITHM,nullptr,0)<0)goto done;
    if(BCryptCreateHash(alg,&hash,nullptr,0,nullptr,0,0)<0)goto done;
    file=CreateFileW(path,GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_FLAG_SEQUENTIAL_SCAN,nullptr);
    if(file==INVALID_HANDLE_VALUE)goto done;
    for(;;){if(!ReadFile(file,buffer,sizeof buffer,&got,nullptr))goto done;if(!got)break;if(BCryptHashData(hash,buffer,got,0)<0)goto done;}
    ok=BCryptFinishHash(hash,digest,sizeof digest,0)>=0&&!std::memcmp(digest,profile::exeSha256,32);
done:
    if(file!=INVALID_HANDLE_VALUE)CloseHandle(file);if(hash)BCryptDestroyHash(hash);if(alg)BCryptCloseAlgorithmProvider(alg,0);return ok;
}
bool bytes(Address at,const unsigned char* expected,std::size_t n) {
    __try{return std::memcmp(reinterpret_cast<const void*>(at),expected,n)==0;}
    __except(EXCEPTION_EXECUTE_HANDLER){return false;}
}
bool initialize() {
    if(initialized)return ready;initialized=true;
    wchar_t path[32768]{};DWORD n=GetModuleFileNameW(dllModule,path,32768);if(!n||n>=32768){error=1;return false;}
    directory.assign(path,n);const auto slash=directory.find_last_of(L"\\/");if(slash==std::wstring::npos){error=1;return false;}directory.resize(slash+1);
    HMODULE game=GetModuleHandleW(nullptr);n=GetModuleFileNameW(game,path,32768);
    if(!n||n>=32768){error=1;return false;}const auto name=std::wcsrchr(path,L'\\');
    if(_wcsicmp(name?name+1:path,L"Stalker2-Win64-Shipping.exe")||!hashFile(path)){error=2;return false;}
    image=reinterpret_cast<Address>(game);imageEnd=image+profile::imageSize;chunksAt=image+0xa0d4990;countAt=image+0xa0d49a4;
    IMAGE_DOS_HEADER dos{};IMAGE_NT_HEADERS64 nt{};
    if(!read(image,dos)||dos.e_magic!=IMAGE_DOS_SIGNATURE||dos.e_lfanew<=0||dos.e_lfanew>0x100000||!read(image+dos.e_lfanew,nt)||
       nt.Signature!=IMAGE_NT_SIGNATURE||nt.FileHeader.Machine!=IMAGE_FILE_MACHINE_AMD64||nt.FileHeader.TimeDateStamp!=profile::timestamp||
       nt.OptionalHeader.SizeOfImage!=profile::imageSize||nt.OptionalHeader.Magic!=IMAGE_NT_OPTIONAL_HDR64_MAGIC){error=2;return false;}
    for(const auto& w:profile::windows)if(!bytes(image+w.rva,w.data,w.size)){error=2;return false;}
    Address slot=0;if(!read(image+profile::interfaceVtable+16,slot)||slot!=image+profile::consumerRva){error=2;return false;}
    const auto init=MH_Initialize();if(init!=MH_OK&&init!=MH_ERROR_ALREADY_INITIALIZED){error=3;return false;}
    void* target=reinterpret_cast<void*>(image+profile::consumerRva);
    if(MH_CreateHook(target,reinterpret_cast<void*>(&consumerHook),reinterpret_cast<void**>(&original))!=MH_OK){error=3;return false;}
    // package.loadlib's Lua VM may unload its handle on hot-reload. A patched
    // consumer must never outlive its detour/trampoline. Do not unhook under
    // DllMain's loader lock; pin this small module for the process lifetime.
    HMODULE pinned=nullptr;
    if(!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_PIN|GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS,
                          reinterpret_cast<LPCWSTR>(&consumerHook),&pinned)||pinned!=dllModule){
        MH_RemoveHook(target);original=nullptr;error=3;return false;
    }
    if(MH_EnableHook(target)!=MH_OK){MH_RemoveHook(target);original=nullptr;error=3;return false;}
    ready=true;error=0;return true;
}
void report() {
    if(directory.empty())return;
    const auto path=directory+L"sensory-status.txt",temp=path+L".tmp";FILE* f=nullptr;
    if(_wfopen_s(&f,temp.c_str(),L"wb")||!f)return;
    const auto clock=now();const auto stamp=quick.refreshed.load();
    const bool active=quick.count.load()&&clock>=stamp&&clock-stamp<=leaseMs;
    float last[4]{};for(unsigned i=0;i<4;++i){const auto bits=counters.last[i].load();std::memcpy(&last[i],&bits,4);}
    const int written=std::fprintf(f,"ZFPVS1 %u %u %lu %llu %llu %llu %llu %llu %llu %u %u %u %.9g %.9g\n",ready?1u:0u,active?1u:0u,
        GetCurrentProcessId(),static_cast<unsigned long long>(state.token),static_cast<unsigned long long>(counters.matched.load()),
        static_cast<unsigned long long>(counters.suppressed.load()),static_cast<unsigned long long>(counters.invalid.load()),
        static_cast<unsigned long long>(counters.expired.load()),static_cast<unsigned long long>(counters.threadRejected.load()),error,state.count,counters.seenMask.load(),last[0],last[1]);
    const int closed=std::fclose(f);if(written>0&&!closed)MoveFileExW(temp.c_str(),path.c_str(),MOVEFILE_REPLACE_EXISTING);else DeleteFileW(temp.c_str());
}
int entry(unsigned operation) {
    if(!TryAcquireSRWLockExclusive(&stateLock))return 0;
    if(operation==0)initialize();
    else if(operation==1) {
        // A bad arm cannot keep an earlier context suppressing effects.
        revoke(4);Session candidate;
        if(initialize()&&control(candidate,true)) {
            candidate.thread=threadId();candidate.refreshed=now();counters.reset();unsigned why=0;
            if(capture(candidate,&why)){state=candidate;error=0;publish(state);}
            else {
                // Publish the attempted scope and reason while INACTIVE. This
                // is not an ACK; Lua can report the actual rejection code.
                state={};state.token=candidate.token;state.pid=candidate.pid;state.count=candidate.count;error=why?why:4;
            }
        }
    } else if(operation==2||operation==4) {
        Session command;
        if(!control(command,false)||!state.token||command.token!=state.token||command.pid!=state.pid){
            // An old Lua client's cleanup must not poison the new owner's
            // status, which could otherwise trigger an indirect re-arm.
            if(!quick.count.load()&&!error)error=7;
        }
        else if(operation==4){revoke(quick.count.load()?0:error);}
        else if(!quick.count.load()||threadId()!=state.thread||now()<state.refreshed||now()-state.refreshed>leaseMs||!valid(state)) {revoke(5);}
        else {state.refreshed=now();quick.refreshed=state.refreshed;error=0;}
    }
    report();ReleaseSRWLockExclusive(&stateLock);return 0;
}
} // namespace sensory

extern "C" __declspec(dllexport) int zonefpv_sensory_init(void*) {return sensory::entry(0);}
extern "C" __declspec(dllexport) int zonefpv_sensory_arm(void*) {return sensory::entry(1);}
extern "C" __declspec(dllexport) int zonefpv_sensory_tick(void*) {return sensory::entry(2);}
extern "C" __declspec(dllexport) int zonefpv_sensory_poll(void*) {return sensory::entry(3);}
extern "C" __declspec(dllexport) int zonefpv_sensory_disarm(void*) {return sensory::entry(4);}
#ifndef ZFPV_SENSORY_TEST
BOOL WINAPI DllMain(HINSTANCE module,DWORD reason,void*) {if(reason==DLL_PROCESS_ATTACH){sensory::dllModule=module;DisableThreadLibraryCalls(module);}return TRUE;}
#endif
