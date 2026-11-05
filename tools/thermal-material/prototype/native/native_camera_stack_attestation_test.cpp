#define main included_reflection_fixture_main
#include "native_camera_reflection_test.cpp"
#undef main
#undef CHECK
#include "native_camera_stack_attestation.h"
#include "native_camera_diagnostic_host.h"
#include <functional>
#include <iostream>
#include <map>
#include <stdexcept>
#include <type_traits>
#include <vector>
namespace st=zonefpv::camera_stack;
static_assert(!std::is_copy_constructible<st::WindowsWalk>::value&&!std::is_copy_assignable<st::WindowsWalk>::value);
using st::Address;
#define CHECK(x)do{if(!(x))throw std::runtime_error(std::string("line ")+std::to_string(__LINE__)+": " #x);}while(false)
namespace {
struct StackMemory {
    std::map<Address,std::vector<unsigned char>> blocks;
    template<class T>void put(Address at,const T& value){auto& row=blocks[at];row.resize(sizeof(value));std::memcpy(row.data(),&value,sizeof(value));}
    void bytes(Address at,const void* value,std::size_t size){auto& row=blocks[at];row.resize(size);std::memcpy(row.data(),value,size);}
    bool read(Address at,void* value,std::size_t size)const{
        auto it=blocks.upper_bound(at);if(it==blocks.begin())return false;--it;
        if(at-it->first>it->second.size()||size>it->second.size()-static_cast<std::size_t>(at-it->first))return false;
        std::memcpy(value,it->second.data()+at-it->first,size);return true;
    }
};
struct StackFixture {
    static constexpr Address runtime=0x180000000,own=0x190000000,stack=0x50000000,engine=0x63000000;
    StackMemory memory;std::vector<st::Cursor> next;std::size_t position=0,moduleAcquires=0,unwindCalls=0;
    std::vector<Address> known{runtime,own},acquired;bool throwUnwind=false,failUnwind=false,throwModule=false;
    st::Cursor start{own+0x2000,stack+0x1000,engine};
    static void image(StackMemory& m,Address base,std::uint32_t size,std::uint32_t pdata,std::vector<st::Function> functions){
        m.put(base,std::uint16_t{0x5a4d});m.put(base+0x3c,std::int32_t{0x80});
        m.put(base+0x80,std::uint32_t{0x4550});m.put(base+0x84,std::uint16_t{0x8664});m.put(base+0x86,std::uint16_t{2});
        m.put(base+0x88,std::uint32_t{0x6a880a94});m.put(base+0x94,std::uint16_t{0xf0});m.put(base+0x98,std::uint16_t{0x20b});
        m.put(base+0xd0,size);m.put(base+0xd4,std::uint32_t{0x400});m.put(base+0x104,std::uint32_t{16});
        m.put(base+0x120,pdata);m.put(base+0x124,static_cast<std::uint32_t>(functions.size()*12));
        const auto section=base+0x188;const auto rdata=size>0x10000?0x900000u:0x9000u;
        m.put(section+8,rdata-0x1000);m.put(section+12,std::uint32_t{0x1000});m.put(section+16,rdata-0x1000);m.put(section+36,std::uint32_t{0x60000020});
        m.put(section+48,size-rdata);m.put(section+52,rdata);m.put(section+56,size-rdata);m.put(section+76,std::uint32_t{0x40000040});
        for(std::size_t i=0;i<functions.size();++i)m.put(base+pdata+i*12,functions[i]);
    }
    StackFixture(){
        image(memory,runtime,0xfca000,0x900000,{{static_cast<std::uint32_t>(st::dispatcherBegin),static_cast<std::uint32_t>(st::dispatcherEnd),static_cast<std::uint32_t>(st::dispatcherUnwind)}});
        image(memory,own,0x10000,0x9000,{{0x2000,0x2100,0xa000},{0x3000,0x3100,0xa004}});
        const std::uint32_t leaf=1;memory.put(own+0xa000,leaf);memory.put(own+0xa004,leaf);
        std::array<unsigned char,175> bytes{};const auto digit=[](char c){return c<='9'?c-'0':c-'a'+10;};
        for(std::size_t i=0;i<bytes.size();++i)bytes[i]=static_cast<unsigned char>(digit(st::dispatcherHex[i*2])*16+digit(st::dispatcherHex[i*2+1]));
        memory.bytes(runtime+st::dispatcherBegin,bytes.data(),bytes.size());memory.put(runtime+st::dispatcherUnwind,st::unwindBytes);
        next={{runtime+st::acceptedReturn,stack+0x1100,engine},{own+0x3000,stack+0x1200},{0,stack+0x1300}};
    }
    static bool read(void* user,Address at,void* out,std::size_t size){return static_cast<StackFixture*>(user)->memory.read(at,out,size);}
    static bool module(void* user,Address pc,Address& base){auto& f=*static_cast<StackFixture*>(user);if(f.throwModule)throw std::runtime_error("module failure");
        for(auto candidate:f.known)if(pc>=candidate&&pc<candidate+(candidate==runtime?0xfca000:0x10000)){
            if(std::find(f.acquired.begin(),f.acquired.end(),candidate)==f.acquired.end()){f.acquired.push_back(candidate);++f.moduleAcquires;}
            base=candidate;return true;}return false;
    }
    static bool unwind(void* user,Address,const st::Function& entry,st::Cursor& cursor){auto& f=*static_cast<StackFixture*>(user);
        if(!entry.begin&&!entry.end&&!entry.unwind)return true; // backend leaf-context synchronization only
        ++f.unwindCalls;if(f.throwUnwind)throw std::runtime_error("unwind failure");if(f.failUnwind||f.position>=f.next.size())return false;
        cursor=f.next[f.position++];return true;
    }
    st::Observation run(Address low=stack,Address high=stack+0x10000){
        st::Reader reader({this,&read,nullptr},{this,&module,&unwind});return reader.walk(start,runtime,88,low,high);
    }
};
__declspec(noinline) st::Observation ownWindowsWalk(){
    StackFixture fixture;st::WindowsWalk native;ULONG_PTR low=0,high=0;GetCurrentThreadStackLimits(&low,&high);
    RtlCaptureContext(&native.context);
    struct Mixed {StackFixture* fixture;};Mixed mixed{&fixture};
    const auto read=[](void* user,Address at,void* value,std::size_t size){auto& m=*static_cast<Mixed*>(user);
        if(at>=StackFixture::runtime&&at<StackFixture::runtime+0xfca000)return m.fixture->memory.read(at,value,size);
        return cr::windowsRead(nullptr,at,value,size);
    };
    st::Reader reader({&mixed,read,nullptr},{&native,&st::WindowsWalk::module,&st::WindowsWalk::unwind});
    return reader.walk({native.context.Rip,native.context.Rsp,native.context.Rsi},StackFixture::runtime,GetCurrentThreadId(),low,high);
}
struct BudgetFixture {
    StackFixture stack;
    Fixture reflected;
    st::ReadBudget budget;
    zonefpv::camera_diagnostic::CandidateHost host;
    static bool read(void* user,Address at,void* value,std::size_t size){auto& self=*static_cast<BudgetFixture*>(user);
        if(self.stack.memory.read(at,value,size))return true;
        return Fixture::read(&self.reflected,at,value,size);
    }
    static std::uint64_t thread(void* user){return static_cast<BudgetFixture*>(user)->reflected.thread;}
    static std::uint64_t now(void*){return 500;}
    BudgetFixture():budget({this,&read,&thread}),host(reflected.bindings(),budget.memory(),{nullptr,&now},{0x1234,0x5678},
        zonefpv::camera_diagnostic::MetadataMode::StrictLiteralSignature){reflected.strictFlags();}
    st::Observation capture(){st::Reader reader(budget.memory(),{&stack,&StackFixture::module,&StackFixture::unwind});
        stack.position=0;return reader.walk(stack.start,StackFixture::runtime,reflected.thread,StackFixture::stack,StackFixture::stack+0x10000);}
    zonefpv::camera_diagnostic::Report metadata(){return host.inspect({{0x1234,0x5678},1,reflected.context.camera.address,
        reflected.context.cameraActor.address,reflected.context.world.address});}
};
}
int main(){
    unsigned count=0;const auto test=[&](const char* label,const std::function<void()>& body){body();++count;std::cout<<"PASS "<<label<<'\n';};
    try{
        test("one exact pre-Tick frame through static pdata and bounded unwind calls",[]{StackFixture f;const auto r=f.run();
            CHECK(r.status==st::Status::Observed&&r.tickPC==StackFixture::runtime+st::acceptedReturn&&r.tickSP==StackFixture::stack+0x1100);
            CHECK(r.nativeEngineCandidate==StackFixture::engine);
            CHECK(r.frames==3&&r.unwinds==3&&r.modules==2&&f.moduleAcquires==2&&r.reads<500);
            std::cout<<"METRIC injected stack frames="<<r.frames<<" modules="<<r.modules<<" reads="<<r.reads<<" os_unwinds="<<r.unwinds<<" (not native timings)\n";
        });
        test("wrong dispatcher bytes or PE identity reject before module/unwind backend",[]{
            StackFixture a;a.memory.put(StackFixture::runtime+0x88,std::uint32_t{1});CHECK(a.run().status==st::Status::ProfileRejected&&a.unwindCalls==0);
            StackFixture b;b.memory.blocks.at(StackFixture::runtime+st::dispatcherBegin)[0]=0xcc;CHECK(b.run().status==st::Status::ProfileRejected&&b.unwindCalls==0);
        });
        test("post-iteration and arbitrary dispatcher return cannot adopt pre phase",[]{
            for(auto pc:{StackFixture::runtime+0x3dad08,StackFixture::runtime+0x3dacdb}){StackFixture f;f.next[0].pc=pc;CHECK(f.run().status==st::Status::WrongTickPhase);}
        });
        test("second physical Tick frame rejects completed walk as recursive",[]{StackFixture f;
            f.next[1]={StackFixture::runtime+st::acceptedReturn,StackFixture::stack+0x1200};CHECK(f.run().status==st::Status::RecursiveTick);
        });
        test("outer pre cannot override a nearer post Tick",[]{StackFixture f;f.next[0].pc=StackFixture::runtime+0x3dad08;
            f.next[1].pc=StackFixture::runtime+st::acceptedReturn;CHECK(f.run().status==st::Status::WrongTickPhase&&f.unwindCalls==1);
        });
        test("no Tick succeeds only as unavailable after full root walk",[]{StackFixture f;f.next[0].pc=StackFixture::own+0x3000;CHECK(f.run().status==st::Status::NoTick);});
        test("stack bounds alignment canonical limits and span reject",[]{
            for(unsigned kind=0;kind<6;++kind){StackFixture f;if(kind==0)f.start.sp=StackFixture::stack-8;if(kind==1)f.start.sp++;if(kind==2)f.start.pc=0x800000000000ull;
                auto r=kind==3?f.run(StackFixture::stack+8,StackFixture::stack):kind==4?f.run(StackFixture::stack,StackFixture::stack+st::maximumStackSpan+8):kind==5?f.run(StackFixture::stack+1,StackFixture::stack+0x10000):f.run();
                CHECK(r.status==st::Status::BadStack);}
        });
        test("unwind cycles backwards and out-of-bounds SP fail closed",[]{for(unsigned kind=0;kind<3;++kind){StackFixture f;
            f.next[0].sp=kind==0?f.start.sp:kind==1?f.start.sp-8:StackFixture::stack+0x10008;CHECK(f.run().status==st::Status::BadStack);}
        });
        test("mapped image required; unknown module and callback exceptions reject",[]{
            StackFixture a;a.start.pc=0x290002000;CHECK(a.run().status==st::Status::BadImage);
            StackFixture b;b.throwModule=true;CHECK(b.run().status==st::Status::BadImage&&b.unwindCalls==0);
        });
        test("malformed optional header section bounds or directory shape reject",[]{for(unsigned kind=0;kind<6;++kind){StackFixture f;
            if(kind==0)f.memory.put(StackFixture::own+0x94,std::uint16_t{0x20});if(kind==1)f.memory.put(StackFixture::own+0x124,std::uint32_t{13});
            if(kind==2)f.memory.put(StackFixture::own+0x120,std::uint32_t{0xfffc});if(kind==3)f.memory.put(StackFixture::own+0x86,std::uint16_t{97});
            if(kind==4)f.memory.put(StackFixture::own+0x188+52,std::uint32_t{0x2000});if(kind==5)f.memory.put(StackFixture::own+0x104,std::uint32_t{3});
            CHECK(f.run().status==st::Status::BadImage&&f.unwindCalls==0);}
        });
        test("executable sections and exact Tick runtime-function identity are required",[]{
            StackFixture a;a.memory.put(StackFixture::own+0x188+36,std::uint32_t{0x40000040});CHECK(a.run().status==st::Status::BadImage);
            StackFixture b;b.memory.put(StackFixture::runtime+0x900000,st::Function{0x3dac70,0x3dad1f,0xdcfdd0});CHECK(b.run().status==st::Status::ProfileRejected);
        });
        test("invalid function regions unaligned xdata and neighbor overlap reject",[]{for(unsigned kind=0;kind<3;++kind){StackFixture f;
            if(kind==0)f.memory.put(StackFixture::own+0x9000,st::Function{0x2100,0x2000,0xa000});
            if(kind==1)f.memory.put(StackFixture::own+0x9000,st::Function{0x2000,0x2100,0xa001});
            if(kind==2)f.memory.put(StackFixture::own+0x900c,st::Function{0x2080,0x3100,0xa004});CHECK(f.run().status==st::Status::BadFunction);}
        });
        test("unwind version opcode operand counts and handler RVA are bounded",[]{for(unsigned kind=0;kind<5;++kind){StackFixture f;
            if(kind==0)f.memory.put(StackFixture::own+0xa000,std::array<std::uint8_t,4>{{2,0,0,0}});
            if(kind==1){f.memory.put(StackFixture::own+0xa000,std::array<std::uint8_t,4>{{1,1,1,0}});f.memory.put(StackFixture::own+0xa004,std::uint16_t{0x0601});}
            if(kind==2){f.memory.put(StackFixture::own+0xa000,std::array<std::uint8_t,4>{{1,1,1,0}});f.memory.put(StackFixture::own+0xa004,std::uint16_t{0x0101});}
            if(kind==3){f.memory.put(StackFixture::own+0xa000,std::array<std::uint8_t,4>{{9,0,0,0}});f.memory.put(StackFixture::own+0xa004,std::uint32_t{0x9000});}
            if(kind==4)f.memory.put(StackFixture::own+0xa000,std::array<std::uint8_t,4>{{41,0,0,0}});
            CHECK(f.run().status==st::Status::BadUnwind&&f.unwindCalls==0);}
        });
        test("language-handler record validated but never dispatched by backend",[]{StackFixture f;
            f.memory.put(StackFixture::own+0xa000,std::array<std::uint8_t,4>{{9,0,0,0}});f.memory.put(StackFixture::own+0xa004,std::uint32_t{0x4000});
            // second function needs separate xdata because first gained tail.
            f.memory.put(StackFixture::own+0x900c,st::Function{0x3000,0x3100,0xa020});f.memory.put(StackFixture::own+0xa020,std::uint32_t{1});
            CHECK(f.run().status==st::Status::Observed&&f.unwindCalls==3);
        });
        test("chained unwind bounded and cycles cannot call OS backend",[]{StackFixture f;
            f.memory.put(StackFixture::own+0xa000,std::array<std::uint8_t,4>{{33,0,0,0}});
            f.memory.put(StackFixture::own+0xa004,st::Function{0x2000,0x2100,0xa000});CHECK(f.run().status==st::Status::BadUnwind&&f.unwindCalls==0);
        });
        test("unreadable static metadata fails before native unwind",[]{StackFixture f;f.memory.blocks.erase(StackFixture::own+0xa000);
            CHECK(f.run().status==st::Status::ReadFault&&f.unwindCalls==0);
        });
        test("leaf gaps use guarded saved return and synchronize backend context",[]{StackFixture f;f.start.pc=StackFixture::own+0x4000;
            f.memory.put(f.start.sp,StackFixture::runtime+st::acceptedReturn);
            f.next={{StackFixture::own+0x3000,StackFixture::stack+0x1200},{0,StackFixture::stack+0x1300}};
            const auto r=f.run();CHECK(r.status==st::Status::Observed&&r.leaves==1&&r.unwinds==2&&r.tickSP==f.start.sp+8&&r.nativeEngineCandidate==f.start.rsi);
        });
        test("unwind failure or exception cannot produce a stack observation",[]{StackFixture a;a.failUnwind=true;CHECK(a.run().status==st::Status::UnwindFault);
            StackFixture b;b.throwUnwind=true;CHECK(b.run().status==st::Status::UnwindFault);
        });
        test("walk cap cannot accept an incomplete tail after matching Tick",[]{StackFixture f;f.next.clear();
            f.next.push_back({StackFixture::runtime+st::acceptedReturn,StackFixture::stack+0x1100,StackFixture::engine});
            for(std::size_t i=1;i<st::maximumFrames;++i)f.next.push_back({StackFixture::own+0x3000,StackFixture::stack+0x1100+i*8});
            const auto r=f.run();CHECK(r.status==st::Status::Budget&&r.frames==st::maximumFrames&&r.unwinds==st::maximumFrames);
        });
        test("exact walk limit accepts only a fully terminated stack",[]{StackFixture f;f.next.clear();
            f.next.push_back({StackFixture::runtime+st::acceptedReturn,StackFixture::stack+0x1100,StackFixture::engine});
            for(std::size_t i=1;i<st::maximumFrames-1;++i)f.next.push_back({StackFixture::own+0x3000,StackFixture::stack+0x1100+i*8});
            f.next.push_back({0,StackFixture::stack+0x2000});const auto r=f.run();
            CHECK(r.status==st::Status::Observed&&r.frames==st::maximumFrames&&r.unwinds==st::maximumFrames);
        });
        test("module cap and dedup remain bounded per walk",[]{StackFixture f;f.next.clear();
            for(std::size_t i=0;i<17;++i){const auto base=0x200000000ull+i*0x100000;f.known.push_back(base);
                StackFixture::image(f.memory,base,0x10000,0x9000,{{0x2000,0x2100,0xa000}});f.memory.put(base+0xa000,std::uint32_t{1});
                f.next.push_back({base+0x2000,StackFixture::stack+0x1100+i*8});}
            const auto r=f.run();CHECK(r.status==st::Status::Budget&&r.modules==st::maximumModules);
        });
        test("before-after witness is single call and cannot survive changed SP thread PC limits or status",[]{StackFixture f;const auto a=f.run();CHECK(st::same(a,a));
            for(unsigned kind=0;kind<7;++kind){auto b=a;if(kind==0)b.tickSP+=8;if(kind==1)b.thread++;if(kind==2)b.tickPC++;if(kind==3)b.low+=8;if(kind==4)b.high+=8;if(kind==5)b.runtime+=0x1000;if(kind==6)b.status=st::Status::NoTick;CHECK(!st::same(a,b));}
        });
        test("engine candidate uses restored RSI at exact pre-Tick before parent unwind",[]{StackFixture f;
            f.start.rsi=0x61000000;f.next[0].rsi=StackFixture::engine;f.next[1].rsi=0x64000000;
            const auto r=f.run();CHECK(r.status==st::Status::Observed&&r.nativeEngineCandidate==StackFixture::engine);
            CHECK(r.nativeEngineCandidate!=f.start.rsi&&r.nativeEngineCandidate!=f.next[1].rsi);
        });
        test("invalid dispatcher RSI cannot become an engine candidate",[]{
            for(auto value:{Address{0},Address{1},Address{0x63000001},Address{0x800000000000ull}}){StackFixture f;f.next[0].rsi=value;
                const auto r=f.run();CHECK(r.status==st::Status::BadEngineCandidate&&r.nativeEngineCandidate==0&&f.unwindCalls==1);}
        });
        test("same-query renewal rejects changed or absent native engine candidate",[]{StackFixture before,after;after.next[0].rsi=0x65000000;
            const auto a=before.run(),b=after.run();CHECK(a.status==st::Status::Observed&&b.status==st::Status::Observed&&!st::same(a,b));
            auto absent=a;absent.nativeEngineCandidate=0;CHECK(!st::same(absent,absent)&&!st::same(a,absent));
        });
        test("Windows backend keeps RSI through leaf sync and rejects inconsistent cursor",[]{st::WindowsWalk native;
            native.context.Rip=StackFixture::own+0x4000;native.context.Rsp=StackFixture::stack+0x1000;native.context.Rsi=StackFixture::engine;
            st::Cursor leaf{StackFixture::runtime+st::acceptedReturn,native.context.Rsp+8,StackFixture::engine};
            CHECK(st::WindowsWalk::unwind(&native,StackFixture::own,{},leaf));
            CHECK(native.context.Rip==leaf.pc&&native.context.Rsp==leaf.sp&&native.context.Rsi==leaf.rsi);
            auto mismatch=leaf;mismatch.rsi+=8;CHECK(!st::WindowsWalk::unwind(&native,StackFixture::own,{},mismatch));
            const st::Function neverCalled{0x2000,0x2100,0xa000};
            CHECK(!st::WindowsWalk::unwind(&native,StackFixture::own,neverCalled,mismatch));
            mismatch=leaf;mismatch.pc+=8;CHECK(!st::WindowsWalk::unwind(&native,StackFixture::own,neverCalled,mismatch));
            mismatch=leaf;mismatch.sp+=8;CHECK(!st::WindowsWalk::unwind(&native,StackFixture::own,neverCalled,mismatch));
        });
        test("Windows module refs deduplicate exact own static image and reject non-image code",[]{st::WindowsWalk owner;Address first=0,second=0;
            const auto pc=reinterpret_cast<Address>(&ownWindowsWalk);CHECK(st::WindowsWalk::module(&owner,pc,first)&&st::WindowsWalk::module(&owner,pc,second)&&first==second&&owner.count==1);
            auto memory=VirtualAlloc(nullptr,4096,MEM_RESERVE|MEM_COMMIT,PAGE_EXECUTE_READWRITE);CHECK(memory);Address rejected=0;
            CHECK(!st::WindowsWalk::module(&owner,reinterpret_cast<Address>(memory),rejected));CHECK(VirtualFree(memory,0,MEM_RELEASE));
        });
        test("actual OS capture/static PE reader/VirtualUnwind walk owned fixture executable only",[]{const auto r=ownWindowsWalk();
            std::cout<<"METRIC owned Windows walk status="<<st::statusName(r.status)<<" frames="<<r.frames<<" modules="<<r.modules<<" reads="<<r.reads<<" os_unwinds="<<r.unwinds<<" failure_pc="<<std::hex<<r.failurePC<<std::dec<<'\n';
            CHECK(r.status==st::Status::NoTick&&r.frames>2&&r.unwinds>1&&r.modules<=st::maximumModules);
        });
        test("default missing runtime gate never captures target context or fabricates proof",[]{st::ReadBudget budget({nullptr,&cr::windowsRead,&cr::windowsThread});const auto r=st::captureWindows(0,budget);
            CHECK(r.status==st::Status::ProfileRejected&&r.frames==0&&r.reads==0);
        });
        test("one shared explicit140000 budget covers stack-before real metadata and stack-after",[]{BudgetFixture f;
            const auto before=f.capture();CHECK(before.status==st::Status::Observed);const auto beforeCost=f.budget.used;
            const auto metadata=f.metadata();CHECK(metadata.metadataComplete&&metadata.strictSignatureValidated);const auto metadataCost=f.budget.used-beforeCost;
            const auto after=f.capture();CHECK(st::same(before,after)&&!f.budget.exhausted);
            CHECK(f.budget.used==beforeCost+metadataCost+after.reads&&f.budget.used<=st::ReadBudget::limit);
            std::cout<<"METRIC combined injected query before="<<beforeCost<<" metadata="<<metadataCost<<" after="<<after.reads<<" total="<<f.budget.used<<" explicit reads (not native timings)\n";
        });
        test("shared budget exhaustion before metadata performs zero reflected getters",[]{BudgetFixture f;
            f.budget.used=st::ReadBudget::limit-5;const auto before=f.capture();
            CHECK(before.status!=st::Status::Observed&&f.budget.exhausted&&f.budget.used==st::ReadBudget::limit&&f.reflected.calls==0);
        });
        test("shared budget exhaustion inside real CandidateHost blocks metadata and post memory access",[]{BudgetFixture f;
            f.budget.used=st::ReadBudget::limit-1000;CHECK(f.capture().status==st::Status::Observed);
            const auto metadata=f.metadata();CHECK(!metadata.metadataComplete&&f.budget.exhausted&&f.reflected.calls>0&&f.budget.used==st::ReadBudget::limit);
            const auto after=f.capture();CHECK(after.status!=st::Status::Observed&&f.budget.used==st::ReadBudget::limit);
        });
        test("shared remaining budget cannot authorize a post-query stack with an incomplete tail",[]{
            BudgetFixture measured;const auto first=measured.capture();CHECK(first.status==st::Status::Observed);const auto beforeCost=measured.budget.used;
            CHECK(measured.metadata().metadataComplete);const auto metadataCost=measured.budget.used-beforeCost;
            BudgetFixture limited;limited.budget.used=st::ReadBudget::limit-beforeCost-metadataCost-5;
            const auto before=limited.capture();CHECK(before.status==st::Status::Observed&&limited.metadata().metadataComplete);
            const auto after=limited.capture();CHECK(!st::same(before,after)&&limited.budget.exhausted&&limited.budget.used==st::ReadBudget::limit);
        });
        test("budget source counts accepted failed reads and never calls source beyond cap",[]{std::size_t sourceCalls=0;
            const auto read=[](void* user,Address,void*,std::size_t){++*static_cast<std::size_t*>(user);return false;};
            st::ReadBudget budget({&sourceCalls,read,nullptr});budget.used=st::ReadBudget::limit-1;std::uint64_t value=0;
            CHECK(!cr::rawRead(budget.memory(),0x10000,value)&&budget.used==st::ReadBudget::limit&&sourceCalls==1);
            CHECK(!cr::rawRead(budget.memory(),0x10000,value)&&budget.exhausted&&sourceCalls==1);
        });
        test("inner JSON labels sampled proof exactly with camera and mutation unavailable",[]{zonefpv::camera_diagnostic::Report report;
            report.nativeTickStackVerified=true;report.stackBefore.status=report.stackAfter.status=st::Status::Observed;
            const auto text=zonefpv::camera_diagnostic::encodeReport(report);
            CHECK(text.find("verified_native_tick_stack_at_query")!=text.npos&&text.find("\"mutation_allowed\":false")!=text.npos);
            CHECK(text.find("\"current_camera_authority\":\"unavailable\"")!=text.npos&&text.find("owned_native_dispatch_frame")==text.npos);
        });
    }catch(const std::exception& e){std::cerr<<"FAIL "<<e.what()<<'\n';return 1;}
    std::cout<<"PASS all "<<count<<" native stack attestation contracts; injected metadata plus owned executable OS unwind only; no target DLL/game/hooks/mutations\n";
    return 0;
}
