#define ZFPV_SENSORY_TEST
#include "../../src/native_sensory_gate.cpp"
#include <vector>
#include <stdexcept>
#define CHECK(x) do{if(!(x))throw std::runtime_error("line " + std::to_string(__LINE__) + ": " #x);}while(0)
using namespace sensory;
unsigned calls=0;void* seenThis=nullptr;void* seenView=nullptr;float seenWeight=0;
__declspec(noinline) void __fastcall sink(void* a,void* b,float w){++calls;seenThis=a;seenView=b;seenWeight=w;}
template<class T>void put(Address a,T x){std::memcpy(reinterpret_cast<void*>(a),&x,sizeof x);}
struct Fixture {
    void* mapped=nullptr;std::array<std::array<unsigned char,0xc00>,12> objects{};
    std::array<unsigned char,24*12> slots{};std::array<Address,1> chunks{};Address chunksPointer=0;
    std::int32_t objectCount=12;struct Row {float weight;unsigned pad;Address object;};std::array<Row,2> rows{};
    Session s;
    Address o(unsigned n){return reinterpret_cast<Address>(objects[n].data());}
    Fixture(){
        quick.count=0;testClock=100;testThread=101;calls=0;counters.reset();original=&sink;
        mapped=VirtualAlloc(nullptr,profile::imageSize,MEM_RESERVE,PAGE_READWRITE);CHECK(mapped);
        image=reinterpret_cast<Address>(mapped);imageEnd=image+profile::imageSize;
        CHECK(VirtualAlloc(mapped,4096,MEM_COMMIT,PAGE_READWRITE));
        CHECK(VirtualAlloc(reinterpret_cast<void*>((image+profile::midVtable)&~Address(4095)),4096,MEM_COMMIT,PAGE_READWRITE));
        put(image+profile::interfaceVtable+16,image+profile::consumerRva);
        chunks[0]=reinterpret_cast<Address>(slots.data());chunksPointer=reinterpret_cast<Address>(chunks.data());
        chunksAt=reinterpret_cast<Address>(&chunksPointer);countAt=reinterpret_cast<Address>(&objectCount);
        for(unsigned i=0;i<12;++i){put(o(i),image+0x800);put(o(i)+0xc,std::int32_t(i));put(o(i)+0x10,o(11));put(o(i)+0x18,std::uint64_t(i+1));put(reinterpret_cast<Address>(slots.data())+i*24,o(i));put(reinterpret_cast<Address>(slots.data())+i*24+16,std::int32_t(i+10));}
        put(o(1)+0x20,o(0));put(o(2)+0x20,o(1));put(o(3)+0x20,o(0));
        put(reinterpret_cast<Address>(slots.data())+3*24+16,std::int32_t(0));
        for(unsigned i=0;i<2;++i){
            const unsigned mid=4+i*3,asset=mid+1,pkg=mid+2;
            put(o(mid),image+profile::midVtable);put(o(mid)+0x28,image+profile::interfaceVtable);put(o(mid)+0x20,o(3));put(o(mid)+parentOffset,o(asset));
            put(o(asset)+0x20,o(pkg));put(o(asset)+8,std::uint32_t(0x280003));put(o(pkg)+8,std::uint32_t(0x80001));
            for(unsigned j=mid;j<=pkg;++j)put(reinterpret_cast<Address>(slots.data())+j*24+16,std::int32_t(0));
            rows[i]={1,0,o(mid)};s.targets[i].mid.address=o(mid);s.targets[i].asset.address=o(asset);
        }
        put(o(2)+0xaf8,reinterpret_cast<Address>(rows.data()));put(o(2)+0xb00,std::int32_t(2));put(o(2)+0xb04,std::int32_t(2));
        s.world.address=o(0);s.actor.address=o(1);s.component.address=o(2);s.manager.address=o(3);
        s.pid=GetCurrentProcessId();s.token=123;s.count=2;s.thread=testThread;s.refreshed=testClock;
        CHECK(capture(s));state=s;ready=true;initialized=true;error=0;publish(s);
    }
    ~Fixture(){quick.count=0;VirtualFree(mapped,0,MEM_RELEASE);}
    void call(unsigned t=0,float weight=1){consumerHook(reinterpret_cast<void*>(s.targets[t].mid.address+0x28),reinterpret_cast<void*>(0x12340),weight);}
    std::string full(){char b[512];std::snprintf(b,sizeof b,"ZFPVS1 %llu %lu %llx %llx %llx %llx 2 %llx %llx %llx %llx\n",s.token,s.pid,s.world.address,s.actor.address,s.component.address,s.manager.address,s.targets[0].mid.address,s.targets[0].asset.address,s.targets[1].mid.address,s.targets[1].asset.address);return b;}
};
void controlFile(const std::string& text){FILE*f=nullptr;CHECK(!_wfopen_s(&f,(directory+L"sensory-control.txt").c_str(),L"wb"));CHECK(std::fwrite(text.data(),1,text.size(),f)==text.size());std::fclose(f);}
bool parsed(const std::string& text,bool full){FILE*f=nullptr;CHECK(!tmpfile_s(&f));std::fwrite(text.data(),1,text.size(),f);std::rewind(f);Session s;const bool ok=parse(f,s,full);std::fclose(f);return ok;}
int main(){try{
    {Fixture f;const auto before=f.objects;f.call();f.call(1,.375f);CHECK(calls==0&&counters.suppressed==2&&counters.seenMask==3);CHECK(before==f.objects);
     void* wrongAbiThis=reinterpret_cast<void*>(f.o(4));consumerHook(wrongAbiThis,reinterpret_cast<void*>(0x12340),.25f);CHECK(calls==1&&seenThis==wrongAbiThis&&seenWeight==.25f);
     void* foreign=reinterpret_cast<void*>(f.o(10)+0x28);consumerHook(foreign,reinterpret_cast<void*>(0x12340),.61328125f);CHECK(calls==2&&seenThis==foreign&&seenWeight==.61328125f);
     for(unsigned frame=0;frame<8;++frame){f.rows[0].weight=float(frame)/8;f.call(0,f.rows[0].weight);CHECK(calls==2&&f.rows[0].weight==float(frame)/8);}CHECK(counters.suppressed==10);}
    std::puts("PASS scope, original arguments, XMM2 weights and no UObject writes");
    for(unsigned fault=0;fault<15;++fault){Fixture f;switch(fault){
      case 0:put(f.o(4)+0x18,std::uint64_t(999));break;
      case 1:put(f.o(4)+0x10,f.o(10));break;
      case 2:put(reinterpret_cast<Address>(f.slots.data())+4*24+16,std::int32_t(99));break;
      case 3:put(f.o(4)+0x20,f.o(10));break;
      case 4:put(f.o(4)+parentOffset,f.o(8));break;
      case 5:put(f.o(2)+0x20,f.o(10));break;
      case 6:f.rows[0].object=f.o(10);break;
      case 7:put(f.o(3)+0x20,f.o(10));break;
      case 8:put(f.o(5)+8,std::uint32_t(0));break;
      case 9:put(f.o(6)+0x20,f.o(0));break;
      case 10:put(reinterpret_cast<Address>(f.slots.data())+8,std::uint32_t(0x10000000));break;
      case 11:put(f.o(2)+0xb00,std::int32_t(129));break;
      case 12:put(f.o(4)+0x28,image+0x900);break;
      case 13:put(f.o(4)+8,std::uint32_t(0x8000));break;
      case 14:put(f.o(3)+8,std::uint32_t(0x10000));break;
     }f.call();CHECK(calls==1&&quick.count==0&&counters.invalid==1);}
    std::puts("PASS 15 identity, reuse, destroyed flags, serial0 ownership, parent, package and membership rejections");
    {Fixture f;testThread=102;f.call();CHECK(calls==1&&counters.threadRejected==1&&quick.count==2);testThread=101;testClock=1101;f.call();CHECK(calls==2&&counters.expired==1&&quick.count==0);}
    {Fixture f;testClock=99;f.call();CHECK(calls==1&&quick.count==0);}
    std::puts("PASS foreign thread, wall expiry and clock rewind fail open");
    {Fixture f;auto text=f.full();CHECK(parsed(text,true));CHECK(!parsed(text+"junk",true));CHECK(!parsed(text+std::string(1025,' '),true));CHECK(!parsed("ZFPVS1 0 1",false));CHECK(!parsed("ZFPVS1 1 0",false));
     auto bad=f.s;bad.count=3;CHECK(!capture(bad));bad=f.s;bad.targets[1].mid.address=bad.targets[0].mid.address;CHECK(!capture(bad));
     for(unsigned i=0;i<3;++i){Fixture x;put(reinterpret_cast<Address>(x.slots.data())+i*24+16,std::int32_t(0));CHECK(!capture(x.s));}}
    std::puts("PASS bounded parser, duplicate targets and mandatory positive world/actor/component serials");
    {Fixture f;wchar_t temp[MAX_PATH]{};CHECK(GetTempPathW(MAX_PATH,temp));directory=std::wstring(temp)+L"ZoneFPV-Sensory-Isolated-"+std::to_wstring(GetCurrentProcessId())+L"\\";CHECK(CreateDirectoryW(directory.c_str(),nullptr)||GetLastError()==ERROR_ALREADY_EXISTS);
     controlFile(f.full());zonefpv_sensory_arm(nullptr);CHECK(quick.count==2);f.call();const auto saved=counters.last[0].load();
     const auto minimal="ZFPVS1 123 "+std::to_string(GetCurrentProcessId());controlFile("ZFPVS1 124 "+std::to_string(GetCurrentProcessId()));zonefpv_sensory_disarm(nullptr);CHECK(quick.count==2&&error==0);
     controlFile("ZFPVS1 124 "+std::to_string(GetCurrentProcessId()));zonefpv_sensory_tick(nullptr);CHECK(quick.count==2&&error==0&&quick.refreshed==100);
     testClock=500;controlFile(minimal);zonefpv_sensory_tick(nullptr);CHECK(quick.refreshed==500);testClock=1400;f.call();CHECK(counters.suppressed==2);
     controlFile(minimal);zonefpv_sensory_disarm(nullptr);CHECK(quick.count==0&&counters.last[0]==saved&&counters.seenMask==1);f.call();CHECK(calls==1);
     controlFile("bad");zonefpv_sensory_arm(nullptr);CHECK(quick.count==0);DeleteFileW((directory+L"sensory-status.txt").c_str());RemoveDirectoryW(directory.c_str());directory.clear();}
    std::puts("PASS token-fenced heartbeat/disarm, retained diagnostic weights and malformed-arm revocation");
    {Fixture f;auto status=MH_Initialize();CHECK(status==MH_OK||status==MH_ERROR_ALREADY_INITIALIZED);CHECK(MH_CreateHook(reinterpret_cast<void*>(&sink),reinterpret_cast<void*>(&consumerHook),reinterpret_cast<void**>(&original))==MH_OK);CHECK(MH_EnableHook(reinterpret_cast<void*>(&sink))==MH_OK);
     Consumer volatile call=&sink;call(reinterpret_cast<void*>(f.o(4)+0x28),reinterpret_cast<void*>(0x12340),.8125f);CHECK(calls==0&&counters.suppressed==1);
     void* foreign=reinterpret_cast<void*>(f.o(10)+0x28);call(foreign,reinterpret_cast<void*>(0x23450),.71875f);CHECK(calls==1&&seenThis==foreign&&seenView==reinterpret_cast<void*>(0x23450)&&seenWeight==.71875f);
     CHECK(MH_DisableHook(reinterpret_cast<void*>(&sink))==MH_OK);CHECK(MH_RemoveHook(reinterpret_cast<void*>(&sink))==MH_OK);original=&sink;}
    std::puts("PASS actual isolated x64 MinHook trampoline preserves RCX/RDX/XMM2 and skips only qualified consumer");
    std::puts("ALL 6 GROUPS GREEN; no game process, engine calls, GPU work or target writes");return 0;
}catch(const std::exception& e){std::fprintf(stderr,"FAIL %s\n",e.what());return 1;}}
