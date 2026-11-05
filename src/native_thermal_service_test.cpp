// Isolated executable: actual Service implementation, injected cell boundary.
// No UE getter, ProcessEvent, object construction or loaded-module binding runs.
#define ZFPV_THERMAL_SERVICE_TEST 1
#include "native_thermal_service.cpp"
#include <iostream>
#include <stdexcept>
#include <thread>
#include <new>
#include <cstdlib>
#include <vector>
#include <functional>

namespace {std::atomic<unsigned> failAllocationAt{0},allocationAttempts{0};}
void* operator new(std::size_t size){
    const auto target=failAllocationAt.load();if(target&&allocationAttempts.fetch_add(1)+1==target){failAllocationAt.store(0);throw std::bad_alloc();}
    if(auto* p=std::malloc(size?size:1))return p;throw std::bad_alloc();
}
void operator delete(void* p)noexcept{std::free(p);}
void operator delete(void* p,std::size_t)noexcept{std::free(p);}

namespace zonefpv::thermal_host {
// Replace only the platform owner for this executable. No Windows residency
// acquisition is linked or executed. The tested Service state remains actual.
Host& processHost() noexcept {static Host h(Platform{});return h;}
}

namespace zonefpv::thermal_runtime {
namespace {
void require(bool value,const char* message){if(!value)throw std::runtime_error(message);}
cp::Identity id(std::uint64_t address,std::int32_t serial=4){return {address,0x200000,0x210000,address/8,static_cast<std::int32_t>(address/256),serial};}
struct Boundary {
    unsigned calls=0;bool good=true,cancel=false;std::atomic<std::uint64_t>* epoch=nullptr;
    static bool verify(void* u,std::size_t,std::uint64_t){auto& b=*static_cast<Boundary*>(u);++b.calls;
        if(b.cancel&&b.epoch)b.epoch->fetch_add(1);return b.good;}
};
struct BootstrapClock {
    std::uint64_t now=100,frame=1;unsigned samples=0,rawReads=0;
    static th::Acquisition acquire(void*,th::ResidentLease& lease){lease={0x50000000,0x60000000,0x140000000,1};return th::Acquisition::Acquired;}
    static void release(void*,th::ResidentLease&)noexcept{}
    static std::uint64_t thread(void*){return GetCurrentThreadId();}
    static bool time(void* u,std::uint64_t& out){out=static_cast<BootstrapClock*>(u)->now;return true;}
    static bool sample(void* u,Address,cr::Memory,th::NativeFrame& out){auto& clock=*static_cast<BootstrapClock*>(u);++clock.samples;out={clock.frame,GetCurrentThreadId()};return true;}
    static bool read(void* u,Address at,void* out,std::size_t bytes){auto& clock=*static_cast<BootstrapClock*>(u);++clock.rawReads;
        if(at==0x140000000+th::frameCounterRva&&bytes==8)std::memcpy(out,&clock.frame,8);else std::memset(out,0,bytes);return true;}
};
struct ExtinctionMemory {
    tc::ExtinctionProof proof{};unsigned reads=0,otherReads=0;std::int32_t countGrowth=0;
    static bool read(void* u,Address at,void* out,std::size_t size){auto& m=*static_cast<ExtinctionMemory*>(u);++m.reads;
        const auto copy=[&](Address expected,const void* value,std::size_t width){if(at!=expected||size!=width)return false;std::memcpy(out,value,width);return true;};
        const auto count=m.proof.count+m.countGrowth;
        if(copy(m.proof.countCell,&count,4)||copy(m.proof.chunksCell,&m.proof.chunks,8)||
            copy(m.proof.chunkCell,&m.proof.chunk,8)||copy(m.proof.itemCell,m.proof.item.data(),24))return true;
        ++m.otherReads;return false;}
};
}
struct TestAccess {
    static void run(){
        unsigned groups=0;const auto passed=[&](const char* title){++groups;std::cout<<"PASS "<<title<<'\n';};
        constexpr std::uint64_t mb=1024*1024;
        for(const auto use:{ResourceUse::ReadOnly,ResourceUse::BoundedThermal,ResourceUse::GenericAllocation}){
            const auto floor=resourceFloor(use);require(resourceValues(use,256*mb,floor*mb,720896,428550),"exact private operation floor admitted");
            require(!resourceValues(use,256*mb,(floor-1)*mb,720896,428550),"one MB below exact private floor denied");
            require(!resourceValues(use,255*mb,floor*mb,720896,428550),"physical256MB remains mandatory");
            require(!resourceValues(use,256*mb,floor*mb,0,0)&&!resourceValues(use,256*mb,floor*mb,100000,97000),"unknown and97percent object capacity denied");}
        require(resourceFloor(ResourceUse::ReadOnly)==256&&resourceFloor(ResourceUse::BoundedThermal)==512&&resourceFloor(ResourceUse::GenericAllocation)==2048,
            "fixed thermal policy cannot lower generic encoder allocation floor");
        passed("native thermal resource admission separates256 read512 fixed allocation and2048 generic allocation with unchanged physical/object gates");
        for(const auto use:{ResourceUse::ReadOnly,ResourceUse::BoundedThermal}){
            require(resourceValues(use,196*mb,5239*mb,720896,405497),"observed196MB physical with5239MB commit admits only fixed thermal path");
            require(resourceValues(use,196*mb,2048*mb,720896,405497),"exact ample commit boundary admits reclaimable physical pressure");
            require(!resourceValues(use,196*mb,2047*mb,720896,405497),"below ample commit still requires physical256MB");
            require(!resourceValues(use,196*mb,5239*mb,0,0)&&!resourceValues(use,196*mb,5239*mb,100000,97000),"unknown/pressured object capacity never becomes admitted");}
        require(!resourceValues(ResourceUse::GenericAllocation,196*mb,5239*mb,720896,405497),"generic encoder allocation keeps physical256MB floor");
        passed("only fixed thermal operations can use ample2048MB commit under physical cache pressure");
        require(resourceValues(ResourceUse::ReadOnly,196*mb,5239*mb,720896,608547)&&resourceValues(ResourceUse::BoundedThermal,196*mb,5239*mb,720896,608547),"actual second-entry sample84.4percent remains below97percent and retains112349 free slots");
        require(!resourceValues(ResourceUse::GenericAllocation,256*mb,5239*mb,720896,608547),"generic encoder allocation keeps previous80percent policy");
        require(resourceValues(ResourceUse::ReadOnly,256*mb,5239*mb,720896,698128)&&!resourceValues(ResourceUse::BoundedThermal,256*mb,5239*mb,720896,698128),"read-only lane needs no32768 allocation reserve");
        require(resourceValues(ResourceUse::BoundedThermal,256*mb,5239*mb,100000,67232)&&!resourceValues(ResourceUse::BoundedThermal,256*mb,5239*mb,100000,67233),"exact32768 free-slot fixed allocation reserve");
        passed("actual608547 second-entry object count uses matching native fixed-thermal admission while97percent and allocation reserve remain hard gates");
        for(unsigned fault=0;fault<7;++fault){std::string text="ZTW1 nonce 1 epoch gen materialCreateAndHold 10000 20000 30000 2177 compositor - - - holder lease";
            if(fault==1)text.replace(text.find("2177"),4,"2049");if(fault==2)text.replace(text.find("compositor"),10,"encoder");
            if(fault==3)text.replace(text.find(" - - - "),7," skin - - ");if(fault==4)text.replace(text.find(" - - - "),7," - r0000000000000001 - ");
            if(fault==5)text+=" extra";if(fault==6)text.replace(text.find("materialCreateAndHold"),21,"materialConfigure");
            tw::Request request;require(request.parse(text),"bounded allocation schema fixture parses");require(fixedCompositor(request)==(fault==0),"only exact fixed2177 compositor selects bounded admission");}
        passed("bounded native allocation classification cannot be selected by encoder other index extra argument or another opcode");
        struct ResourceMemory {
            Address base=0x140000000;
            std::array<unsigned char,24> code{{0x56,0x53,0x48,0x83,0xec,0x28,0x44,0x89,0xc3,0x89,0xce,0x89,0x15,0x23,0x2e,0xfb,0x06,0x31,0xc0,0x85,0xd2,0x0f,0x9f,0xc0}};
            struct Array {Address chunks=0x71000000,preallocated=0;std::int32_t maximum=720896,used=428550,maxChunks=11,numChunks=7;}objects;
            unsigned reads=0;bool unavailable=false;
            static bool read(void* user,Address at,void* out,std::size_t size){auto& m=*static_cast<ResourceMemory*>(user);++m.reads;if(m.unavailable)return false;
                if(at==m.base+0x3133a94&&size==m.code.size()){std::memcpy(out,m.code.data(),size);return true;}
                if(at==m.base+0xa0e68d0&&size==sizeof(m.objects)){std::memcpy(out,&m.objects,size);return true;}return false;}
        };
        for(unsigned fault=0;fault<8;++fault){ResourceMemory sample;if(fault==1)sample.code[0]^=1;if(fault==2)sample.objects.chunks=0;
            if(fault==3)sample.objects.maximum=0;if(fault==4)sample.objects.used=sample.objects.maximum+1;if(fault==5)sample.objects.numChunks=12;
            if(fault==6)sample.objects.maxChunks=0;if(fault==7)sample.unavailable=true;
            std::int32_t maximum=0,used=0;require(resourceObjects({&sample,&ResourceMemory::read,nullptr},sample.base,maximum,used)==(fault==0),
                "only pinned initialized GUObject globals supply native headroom");require(sample.reads<=2,"resource proof has two bounded raw spans and no UObject dereference");}
        passed("native resource headroom rejects unknown profile unreadable uninitialized or malformed global array without UObject calls");
        ResourceMemory meteredResource;camera_stack::ReadBudget resourceBudget{{&meteredResource,&ResourceMemory::read,nullptr}};
        for(unsigned unit=0;unit<4;++unit){std::int32_t maximum=0,used=0;
            require(resourceObjects(resourceBudget.memory(),meteredResource.base,maximum,used),"resource globals use the actual shared cold read wrapper");}
        require(resourceBudget.used==8&&!resourceBudget.exhausted,"four resource admissions debit the same aggregate budget instead of hidden extra reads");
        passed("preparation resource witnesses debit their original shared140000read budget");
        Service service;auto& s=*service.impl_;std::atomic<std::uint64_t> epoch{5};Boundary boundary;boundary.epoch=&epoch;
        s.generation=12;s.objects.epoch=&epoch;s.objects.expectedEpoch=5;s.objects.expectedThread=GetCurrentThreadId();
        s.testCellUser=&boundary;s.testCellVerifier=&Boundary::verify;
        const auto original=id(0x300000),encoder=id(0x310000),foreign=id(0x320000);
        auto& cell=s.cells[0];cell.held=true;cell.acquisition=31;cell.ticket.assign("original-ticket");require(mp::project(original,cell.descriptor),"original descriptor");
        auto& held=s.cells[2048];held.held=true;held.acquisition=41;held.ticket.assign("encoder-ticket");require(mp::project(encoder,held.descriptor),"encoder descriptor");
        auto& mid=s.mids[0];mid.occupied=true;mid.configured=true;mid.root=91;mid.identity=encoder;mid.index=2049;mid.acquisition=41;
        auto context=s.componentContext();const tc::RootToken root{91};const tc::Acquisition acquisition{1,31};
        const auto assign=[&](const cp::Identity& before,const cp::Identity& wanted,tc::RootToken r=tc::RootToken{91},tc::Acquisition a=tc::Acquisition{1,31}){
            return Service::Impl::acquisition(&s,context,r,0,before,wanted,a);};
        require(assign(original,encoder),"owned source to same-root encoder");require(assign(encoder,original),"same-root encoder restores retained source");
        passed("actual acquisition permits exact original/owned encoder pair in both directions");
        const auto count=boundary.calls;require(!assign(original,encoder,root,{1,30}),"stale acquisition rejected");
        require(boundary.calls==count,"stale ticket rejected before native cell boundary");
        require(!assign(original,encoder,root,{0,31}),"index zero unavailable");require(!assign(original,encoder,root,{2049,31}),"encoder index cannot substitute original acquisition");
        passed("stale acquisition and wrong ranges never spend a native verification");
        require(!assign(original,encoder,{92},acquisition),"cross-root encoder rejected");
        require(!assign(foreign,encoder),"foreign before cannot borrow unrelated original ticket");
        require(!assign(encoder,foreign),"foreign restore destination rejected");
        passed("cross-root and unrelated before/after pairing are rejected");
        cell.debt=true;const auto debtCount=boundary.calls;require(!assign(original,encoder),"original debt rejected");require(boundary.calls==debtCount,"debt before verifier");cell.debt=false;
        held.debt=true;require(!assign(original,encoder),"encoder debt rejected");held.debt=false;
        boundary.good=false;require(!assign(original,encoder),"failed exact cell verifier rejected");boundary.good=true;
        passed("either side's retention debt and unavailable native verification fail closed");
        mid.configured=false;require(!assign(original,encoder),"unconfigured encoder rejected");mid.configured=true;
        mid.neutralized=true;require(!assign(original,encoder),"neutralized encoder cannot be newly assigned");require(assign(encoder,original),"neutralized encoder can restore original");mid.neutralized=false;
        mid.compositor=true;require(!assign(original,encoder),"PP cannot become surface tier");mid.compositor=false;
        passed("unconfigured/PP/neutralized tiers cannot acquire ordinary assignment authority");
        ++context.generation;const auto wrongGeneration=boundary.calls;require(!assign(original,encoder),"old generation rejected");require(boundary.calls==wrongGeneration,"generation before native verification");--context.generation;
        boundary.cancel=true;require(!assign(original,encoder),"epoch loss inside verifier rejected");boundary.cancel=false;
        s.objects.expectedEpoch=epoch.load();context=s.componentContext();
        passed("generation drift and callback epoch revocation prevent a trusted acquisition result");
        require(!assign(cp::Identity{},encoder),"null original intentionally unsupported");require(!assign(encoder,cp::Identity{}),"null restore intentionally unsupported");
        passed("no parser-only null ticket route becomes a production acquisition");
        require(!s.encodersSafeToRemove(),"encoded tier blocks compositor removal");mid.neutralized=true;require(s.encodersSafeToRemove(),"all held tiers neutralized");
        auto& other=s.mids[1];other.occupied=true;other.root=92;other.neutralized=false;
        require(!s.encodersSafeToRemove(),"second root still encoded");other.compositor=true;require(s.encodersSafeToRemove(),"PP excluded from tier neutrality");other={};
        passed("row removal is blocked until every root's remaining encoder is neutralized");
        s.pendingMutation=true;s.hasReceipt=false;Service::Impl::delivered(&s,false);
        require(s.cleanupOnly&&!s.terminal&&!s.pendingMutation&&!s.hasReceipt,"uncertain output enters cleanup-only without losing owner");
        Service::Impl::delivered(&s,true);require(s.cleanupOnly,"later success cannot restore ordinary mode");
        passed("lost mutator output irreversibly disables ordinary work while retaining cleanup owner");
        Service readonlyService;auto& read=*readonlyService.impl_;read.pendingMutation=false;Service::Impl::delivered(&read,false);
        require(!read.cleanupOnly,"lost read-only reply does not invent mutation debt");read.pendingMutation=true;Service::Impl::delivered(&read,true);require(!read.cleanupOnly&&!read.pendingMutation,"verified delivery consumes scalar acknowledgement");
        passed("delivery acknowledgements distinguish mutations from read-only failures");
        const auto cleanup=[&](const char* tail){std::string text="ZTW1 nonce 1 epoch gen ";text+=tail;tw::Request r;require(r.parse(text),"cleanup request parse");return s.cleanupOperation(r);};
        const auto lowResources=[&](const char* tail,bool expected){std::string text="ZTW1 nonce 1 epoch gen ";text+=tail;tw::Request request;
            require(request.parse(text),"actual cleanup resource request parses");unsigned checks=0;
            const bool admitted=s.readAdmitted(request,false,[&]{++checks;return false;});
            require(admitted==expected&&checks==(expected?0u:1u),"only existing exact cleanup bypasses denied read admission");};
        for(const char* tail:{"componentFields 10000 20000 30000 c0000000000000001 release 0","camera 10000 20000 30000 remove o0000000000000001 0",
            "neutralizeEncoder 10000 20000 30000 o0000000000000001","holderTransact 10000 20000 30000 2177 clear key - ticket - gen lease",
            "generationEnd 10000 20000 30000 0"})lowResources(tail,true);
        for(const char* tail:{"componentFields 10000 20000 30000 c0000000000000001 arm 241","componentFields 10000 20000 30000 c0000000000000001 release 241",
            "camera 10000 20000 30000 activate o0000000000000001 3","componentCapture 10000 20000 30000 40000 50000",
            "materialCreateAndHold 10000 20000 30000 2177 compositor - - - gen lease","unknown 10000 20000 30000"})lowResources(tail,false);
        passed("actual parsed cleanup request resource boundary remains open under denied reserve while arm capture create and unknown work stay denied");
        require(cleanup("neutralizeEncoder 10000 20000 30000 o000000000000000a"),"neutralize cleanup");
        require(cleanup("holderTransact 10000 20000 30000 1 clear key - ticket - gen lease"),"clear cleanup");
        require(cleanup("camera 10000 20000 30000 remove o0000000000000001 0"),"remove cleanup");
        require(cleanup("componentReplaceMaterial 10000 20000 30000 c0000000000000001 0 old new 1 1 ticket 0"),"original restoration cleanup");
        require(!cleanup("materialCreateAndHold 10000 20000 30000 2049 encoder skin r0000000000000001 - gen lease"),"no constructor retry while cleanup-only");
        require(!cleanup("camera 10000 20000 30000 activate o0000000000000001 3"),"no reactivation while cleanup-only");
        require(!cleanup("componentReplaceMaterial 10000 20000 30000 c0000000000000001 0 old new 0 1 ticket 0"),"no ordinary replacement cleanup bypass");
        passed("cleanup verb filter allows restoration and rejects constructor/activate/ordinary replacement");
        for(const auto value:{10ull,15ull,16ull,255ull,256ull}){const auto text=Service::Impl::handle('o',value);std::uint64_t parsed=0;require(text.size()==17&&Service::Impl::handleNumber(text,'o',parsed)&&parsed==value,"hex handle round trip");}
        std::uint64_t parsed=0;require(!Service::Impl::handleNumber("o000000000000000g",'o',parsed),"invalid hex");require(!Service::Impl::handleNumber("c000000000000000a",'o',parsed),"kind mismatch");
        passed("native opaque handles preserve hexadecimal digits and exact kind/width");
        const auto* remembered=s.remember(original);require(remembered&&s.remember(original)==remembered,"same full descriptor deduplicates");
        auto changed=original;++changed.serial;require(s.remember(changed)!=remembered,"serial ABA produces another private object handle");
        require(!s.remember(id(0x330000,0)),"dynamic material candidate serial zero unavailable");
        passed("private object ledger deduplicates full identities and rejects nonpositive serials");
        thermal_rpc::Output output{};tw::Json json(output);mp::Identity4 projected{};require(mp::project(original,projected),"identity projection");
        identity(json,projected,"o000000000000000a");require(json.good()&&output.size<thermal_rpc::outputLimit,"actual identity serializer bounded");
        tw::Request malformed;require(!malformed.parse("ZTW1  HELLO"),"empty word");require(!malformed.parse("ZTW1 HELLO "),"trailing word");
        require(!malformed.parse("ZTW1 HELLO\""),"quote token");require(!malformed.parse(std::string(513,'x')),"input cap");
        passed("finite production parser and identity serializer retain strict framing/bounds");
        Service earlyService;auto& early=*earlyService.impl_;early.generation=1;early.generationSequence=1;early.generationName.assign("gen");early.scopeName.assign("epoch");
        early.holderCreated=true;early.holderFinalized=true;early.materialStep=3;early.cleanupOnly=true;std::fill_n(early.nonce.begin(),32,'a');
        const std::string finish="ZTW1 "+std::string(32,'a')+" 1 epoch gen generationEnd 10000 20000 30000 0";
        thermal_rpc::Output finished{};require(early.execute(finish,finished),"early generationEnd actual decoder");
        require(std::string_view(finished.bytes,finished.size).find("\"result\":[true]")!=std::string_view::npos,"early generationEnd verified boolean");
        require(!early.generation&&!early.viewReady&&!early.ready&&!early.cleanupOnly&&early.sequence==1,"earlyempty resets only generation state");
        require(early.holderCreated&&early.materialStep==3&&early.afterAssetsStage()==Service::Impl::Bootstrap::Materials,"same process holder retains pending metadata instead of reconstructing");
        require(early.afterMetadataStage()==Service::Impl::Bootstrap::HolderPrepare,"existing holder resumes preparation after metadata");
        early.holderReady=true;require(early.afterAssetsStage()==Service::Impl::Bootstrap::Materials&&early.afterMetadataStage()==Service::Impl::Bootstrap::Complete,"partial metadata resumes before complete existing holder");early.materialStep=5;
        require(early.afterAssetsStage()==Service::Impl::Bootstrap::Components,"fully prepared material schemas reused");
        passed("actual early generationEnd preserves one process holder and bounded cold preparation progress");
        // Simulate failure of the outer Call AFTER the actual empty commit.
        // The injected Host has no native platform at all; any renewal would
        // fail. Only the exact completed scalar tuple may be acknowledged.
        early.cleanupOnly=true;early.testCellUser=&boundary;early.testCellVerifier=&Boundary::verify;
        const auto callsBeforeRetry=boundary.calls;
        const auto retry=[&](std::uint64_t seq,const char* scope,const char* gen,const char* camera,const char* flag){
            const std::string request="ZTW1 "+std::string(32,'a')+" "+std::to_string(seq)+" "+scope+" "+gen+" generationEnd "+camera+" 20000 30000 "+flag;
            thermal_rpc::Output reply{};require(early.execute(request,reply),"ended generation has bounded decoder response");
            return std::string(reply.bytes,reply.size).find("\"result\":[true]")!=std::string::npos;
        };
        require(retry(2,"epoch","gen","10000","0"),"post-commit failure can acknowledge exact actual empty completion");
        require(!retry(3,"other","gen","10000","0")&&!retry(4,"epoch","old","10000","0"),"completed scope and generation cannot change");
        require(!retry(5,"epoch","gen","40000","0")&&!retry(6,"epoch","gen","10000","2"),"completed candidates and bool grammar stay exact");
        require(boundary.calls==callsBeforeRetry&&!early.generation&&early.cleanupOnly&&!early.viewReady&&!early.ready,"scalar completion performs no native callbacks or writer reenabling");
        early.generation=2;early.scopeName.assign("next");early.generationName.assign("nextgen");
        require(!retry(7,"epoch","gen","10000","0")&&early.generation==2,"old completion cannot end a new active generation");
        passed("actual empty commit survives post-commit failure with exact scalar-only completion replay and no new-generation authority");
        Service debtService;auto& debt=*debtService.impl_;debt.generation=1;debt.generationName.assign("gen");debt.scopeName.assign("epoch");debt.hostDebt=true;std::fill_n(debt.nonce.begin(),32,'a');
        thermal_rpc::Output refused{};require(debt.execute(finish,refused),"debt generationEnd still returns bounded result");
        require(std::string_view(refused.bytes,refused.size).find("\"result\":[false]")!=std::string_view::npos&&debt.generation==1&&debt.hostDebt,"uncertain construction cannot be forgotten via early close");
        debt.hostDebt=false;debt.rowActive=true;require(!debt.emptyGeneration(),"active row retained");debt.rowActive=false;
        debt.cells[8].debt=true;require(!debt.emptyGeneration(),"cell debt retained");debt.cells[8]={};debt.mids[0].occupied=true;require(!debt.emptyGeneration(),"held MID retained");debt.mids[0]={};
        require(debt.emptyGeneration(),"only proven empty native ledger can close");
        passed("unknown constructor/cell/row/material state blocks the actual empty-generation close path");
        Service endingService;auto& ending=*endingService.impl_;
        const auto resetEnding=[&]{ending.sequence=1;ending.generation=12;ending.generationSequence=12;
            ending.scopeName.assign("epoch");ending.generationName.assign("gen");std::fill_n(ending.nonce.begin(),32,'a');
            ending.terminal=false;ending.cleanupOnly=false;ending.hostDebt=false;ending.ready=true;ending.viewReady=true;
            ending.rowActive=false;ending.rowPresence=false;ending.hasReceipt=false;ending.pendingMutation=false;ending.phase=nullptr;ending.inspectionID=0;
            ending.generationEnd={};ending.inspectionEpoch.store(17);ending.selected={};
            ending.selected.objects[static_cast<std::size_t>(cv::Object::Camera)]=id(0x10000);
            ending.selected.objects[static_cast<std::size_t>(cv::Object::Actor)]=id(0x20000);
            ending.selected.objects[static_cast<std::size_t>(cv::Object::World)]=id(0x30000);
            ending.objects={id(0x10000),id(0x20000),id(0x30000),&epoch,epoch.load(),GetCurrentThreadId()};
            ending.entryView={true,1,12,GetCurrentThreadId(),17,ending.selected,{}};
            ending.meshes[0]={};ending.cells[0]={};ending.ended={};};
        resetEnding();BootstrapClock endClock;th::Limits endLimits;
        // Match the unchanged Windows Host's seven-unit operation admission.
        endLimits.callCalls=1024;endLimits.frameCalls=2048;endLimits.callReads=16384;endLimits.frameReads=32768;
        endLimits.callNanoseconds=16000000;endLimits.frameNanoseconds=16000000;
        endLimits.controlCallReads=69632;endLimits.controlFrameReads=139264;
        endLimits.controlCallBytes=557056;endLimits.controlFrameBytes=1114112;
        th::Host endHost({&endClock,&BootstrapClock::acquire,&BootstrapClock::release,&BootstrapClock::thread,&BootstrapClock::time},
            {&endClock,&BootstrapClock::sample},endLimits);
        require(endHost.ensureResident()==th::Status::Ok,"isolated end Host resident");
        const auto endOwner=endHost.attachOwner(reinterpret_cast<void*>(0x720000));require(static_cast<bool>(endOwner),"end Host owner");
        auto endCall=endHost.beginCall(endOwner,reinterpret_cast<void*>(0x720000),{&endClock,&BootstrapClock::read,&BootstrapClock::thread});
        require(static_cast<bool>(endCall),"fresh ready-generation end Call");
        tw::Request endRequest;require(endRequest.parse(finish),"actual ready generationEnd request");thermal_rpc::Output endOutput{};tw::Json endJson(endOutput);
        require(ending.operation(endRequest,endCall,endJson,false),"actual ready generationEnd operation stages completion");
        require(ending.generation==12&&ending.ready&&ending.viewReady&&ending.generationEnd.pending&&ending.preparedScopeCurrent(),
            "generation and selection remain current until the same entry finishes all closing proofs");
        ending.phase=nullptr;ending.route={};require(endCall.finish()==th::Status::Ok,"unchanged real Host end closes");
        require(ending.commitGenerationEnd(true,17)&&!ending.generation&&!ending.terminal&&!ending.ready&&!ending.viewReady&&ending.ended.valid,
            "closed empty generation ends after its valid final proof rather than invalidating that proof");
        Service::Impl::delivered(&ending,false);
        const std::string endRetry="ZTW1 "+std::string(32,'a')+" 2 epoch gen generationEnd 10000 20000 30000 0";
        thermal_rpc::Output endRetryOutput{};require(ending.execute(endRetry,endRetryOutput)&&
            std::string_view(endRetryOutput.bytes,endRetryOutput.size).find("\"result\":[true]")!=std::string_view::npos,
            "lost successful end delivery retries only the exact scalar completion");
        ending.generation=13;ending.scopeName.assign("next");ending.generationName.assign("nextgen");
        require(!ending.terminal&&ending.generationSequence==12&&!ending.viewReady&&ending.emptyGeneration(),
            "next generation starts with no terminal quarantine and no inherited component ownership");
        passed("actual ready generationEnd preserves closing authority then commits and permits a new empty generation after lost delivery");
        for(unsigned fault=0;fault<11;++fault){resetEnding();require(ending.stageGenerationEnd(),"stage exact empty generation before closing fault");
            if(fault==0)++ending.sequence;if(fault==1)++ending.generation;if(fault==2)ending.inspectionEpoch.fetch_add(1);
            if(fault==3)++ending.entryView.thread;if(fault==4)ending.selected.objects[static_cast<std::size_t>(cv::Object::World)].serial++;
            if(fault==5)ending.scopeName.assign("foreign");if(fault==6)ending.generationName.assign("foreign");
            if(fault==7)ending.meshes[0].fields[0].owned=true;if(fault==8)ending.cells[0].debt=true;if(fault==9)ending.terminal=true;
            require(!ending.commitGenerationEnd(fault!=10,17)&&ending.generation!=0&&!ending.ended.valid,
                "failed Host/view/stack or changed private generation/ledger leaves completion uncommitted");}
        resetEnding();ending.meshes[0].fields[1].owned=true;
        require(!ending.stageGenerationEnd()&&!ending.generationEnd.pending&&ending.generation==12,"owned fields never stage an empty end");
        passed("ready generation end rejects failed closure current-scope drift and every newly introduced field or retention debt");
        const auto resetQuarantine=[&]{resetEnding();ending.quarantinedCount=0;ending.pendingQuarantineCount=0;
            ending.componentRetirement={};ending.fieldRetirement={};ending.retireDeliveryDebt=0;ending.assignments=0;
            ending.mids[0]={};ending.cells[0]={};
            ending.selected.objects[static_cast<std::size_t>(cv::Object::PlayerController)]=id(0x40000);ending.entryView.snapshot=ending.selected;
            auto& m=ending.meshes[0];m.occupied=true;m.handle=81;m.captured={tc::Status::Ready,{42},{91},id(0x900000),id(0x940000),id(0x950000),id(0x30000)};
            m.fields[0]={true,true,0,1};m.fields[1]={true,true,18,242};m.fields[2]={true,true,4,7};};
        resetQuarantine();const auto oldCapture=ending.meshes[0].captured;
        require(!ending.emptyGeneration()&&ending.stageGenerationQuarantine()&&ending.generation==12&&ending.quarantinedCount==0&&
            ending.fieldOwnership(ending.meshes[0])==7,"terminal handoff is staged without pretending to restore any field");
        require(ending.commitGenerationEnd(true,17)&&ending.generation==0&&ending.quarantinedCount==1&&ending.ended.quarantined==1,
            "final Host view stack and exact ledger closure transfers field debt into fixed process quarantine");
        const auto& archived=ending.quarantinedFields[0];
        require(archived.valid&&archived.generation==12&&archived.handle==81&&archived.captured.component==oldCapture.component&&
            archived.fields[0].owned&&archived.fields[1].owned&&archived.fields[2].owned&&archived.fields[1].original==18&&archived.fields[1].written==242,
            "immutable ownership originals and last writes survive active generation disposal");
        require(ending.quarantinedIdentity(oldCapture.component),"same exact quarantined identity cannot be acquired by another flight");
        auto replacement=oldCapture.component;++replacement.serial;
        require(!ending.quarantinedIdentity(replacement),"positively distinct replacement identity is not an old-object capability");
        Service::Impl::delivered(&ending,false);thermal_rpc::Output parkedRetry{};
        const std::string parkedText="ZTW1 "+std::string(32,'a')+" 2 epoch gen generationQuarantine 10000 20000 30000";
        require(ending.execute(parkedText,parkedRetry)&&std::string_view(parkedRetry.bytes,parkedRetry.size).find("\"fieldDebt\":1")!=std::string_view::npos&&
            ending.quarantinedCount==1,"lost quarantine delivery replays exact scalar receipt without duplicate archival or old object access");
        thermal_rpc::Output falseClean{};require(ending.execute("ZTW1 "+std::string(32,'a')+" 3 epoch gen generationEnd 10000 20000 30000 0",falseClean)&&
            std::string_view(falseClean.bytes,falseClean.size).find("completed generation changed")!=std::string_view::npos,"parked debt cannot be replayed as clean generation end");
        passed("closed field-only quarantine preserves immutable debt fences same identity and allows idempotent nonclean detachment");
        for(bool latch:{false,true})for(unsigned fault=0;fault<15;++fault){resetQuarantine();ending.cleanupOnly=latch;
            if(fault==0)ending.hostDebt=true;if(fault==1){ending.cleanupOnly=true;ending.pendingMutation=true;}if(fault==2)ending.pendingMutation=true;
            if(fault==3)ending.rowPresence=true;if(fault==4)ending.rowActive=true;if(fault==5)ending.hasReceipt=true;
            if(fault==6)ending.mids[0].occupied=true;if(fault==7)ending.cells[0].debt=true;if(fault==8)ending.meshes[0].slots[0].owned=true;
            if(fault==9)ending.retireDeliveryDebt=81;if(fault==10)ending.assignments=1;if(fault==11)ending.quarantinedCount=512;
            if(fault==12)ending.meshes[0].fields[1].captured=false;if(fault==13)ending.terminal=true;if(fault==14)ending.componentRetirement.pending=true;
            require(!ending.stageGenerationQuarantine()&&ending.generation==12&&ending.fieldOwnership(ending.meshes[0])==7,
                "unknown Host writer receipt material slot row dependency or full archive cannot be detached");}
        resetQuarantine();ending.mids[0]={};ending.cells[0]={};ending.assignments=0;ending.meshes[0].slots[0]={};
        for(bool latch:{false,true})for(unsigned fault=0;fault<9;++fault){resetQuarantine();ending.cleanupOnly=latch;require(ending.stageGenerationQuarantine(),"stage quarantine before late closure fault");
            if(fault==0)++ending.sequence;if(fault==1)++ending.generation;if(fault==2)ending.inspectionEpoch.fetch_add(1);
            if(fault==3)++ending.entryView.thread;if(fault==4)++ending.selected.objects[static_cast<std::size_t>(cv::Object::World)].serial;
            if(fault==5)++ending.meshes[0].captured.component.serial;if(fault==6)++ending.meshes[0].fields[1].original;
            if(fault==7)ending.meshes[0].fields[2].owned=false;
            require(!ending.commitGenerationEnd(fault!=8,17)&&ending.generation!=0&&ending.quarantinedCount==0,
                "late Host selection scope exact field ledger or identity drift cannot archive ownership");}
        resetQuarantine();for(auto& f:ending.meshes[0].fields)f.owned=false;
        require(!ending.stageGenerationQuarantine()&&ending.emptyGeneration(),"ordinary clean end is not mislabeled quarantine");
        passed("quarantine excludes unrelated or unknown debt and requires exact closing authority with finite never overwritten capacity");
        Service preparationService;auto& preparation=*preparationService.impl_;
        const auto resetPreparation=[&]{preparation.sequence=0;preparation.generation=12;preparation.generationSequence=12;
            preparation.scopeName.assign("epoch");preparation.generationName.assign("gen");std::fill_n(preparation.nonce.begin(),32,'a');
            preparation.ready=false;preparation.viewReady=true;preparation.terminal=false;preparation.cleanupOnly=false;preparation.hostDebt=false;
            preparation.phase=nullptr;preparation.inspectionID=0;preparation.progress=1;preparation.stage=Service::Impl::Bootstrap::Assets;
            preparation.selected={};preparation.selected.objects[static_cast<std::size_t>(cv::Object::Camera)]=id(0x10000);
            preparation.selected.objects[static_cast<std::size_t>(cv::Object::Actor)]=id(0x20000);
            preparation.selected.objects[static_cast<std::size_t>(cv::Object::World)]=id(0x30000);};
        const auto prepareText=[&](std::uint64_t seq,const std::string& scope="epoch",const std::string& gen="gen",
            const std::string& camera="10000",const std::string& actor="20000",const std::string& world="30000"){
            return "ZTW1 "+std::string(32,'a')+" "+std::to_string(seq)+" "+scope+" "+gen+" generationPrepare "+camera+" "+actor+" "+world;};
        unsigned resourceChecks=0,preparedUnits=0;
        const auto prepareInjected=[&](const std::string& text,bool resource,const std::function<bool()>& step){
            tw::Request request;require(request.parse(text),"preparation fixture uses actual finite parser");
            thermal_rpc::Output reply{};tw::Json json(reply);preparation.envelope(json,1);
            require(preparation.prepareGeneration(request,json,[&]{++resourceChecks;return resource;},[&]{++preparedUnits;return step();})&&json.good(),
                "preparation router emits a bounded canonical response");return std::string(reply.bytes,reply.size);};
        const auto eligible=[](const std::string& text,bool value){return text.find(value?"\"prepareOnly\":true":"\"prepareOnly\":false")!=std::string::npos;};
        for(const auto stage:{Service::Impl::Bootstrap::Assets,Service::Impl::Bootstrap::HolderMetadata,Service::Impl::Bootstrap::Materials,
            Service::Impl::Bootstrap::Components,Service::Impl::Bootstrap::Camera}){
            resetPreparation();preparation.stage=stage;const auto resourcesBefore=resourceChecks,unitsBefore=preparedUnits;
            const auto reply=prepareInjected(prepareText(1),true,[&]{require(!preparation.phase&&!preparation.inspectionID&&!preparation.ready,
                "prepare routing itself enters no Host or writer scope");++preparation.progress;return true;});
            require(eligible(reply,true)&&resourceChecks==resourcesBefore+16&&preparedUnits==unitsBefore+16&&preparation.progress==17&&
                preparation.generation==12&&!preparation.ready&&!preparation.holderCreated,
                "each cold batch invokes at most sixteen existing units without allocation/readiness authority");}
        passed("prepare-only routing admits sixteen existing cold metadata units and rechecks resources before every unit");
        resetPreparation();
        const auto beforeMissing=preparedUnits;
        const auto missingAssetReply=prepareInjected(prepareText(1),true,[]{return true;});
        require(eligible(missingAssetReply,true)&&preparedUnits==beforeMissing+1&&preparation.progress==1,
            "a missing cold asset waits for another pump without consuming the retry allowance in one batch");
        const auto resumed=prepareInjected(prepareText(2),true,[&]{++preparation.progress;return true;});
        require(eligible(resumed,true)&&preparation.progress==17,"a later pump resumes verified preparation");
        resetPreparation();unsigned admissions=0;tw::Request timedRequest;require(timedRequest.parse(prepareText(1)),"timer fixture schema");
        thermal_rpc::Output timedOutput{};tw::Json timedJson(timedOutput);preparation.envelope(timedJson,1);
        require(preparation.prepareGeneration(timedRequest,timedJson,[&]{return ++admissions<=2;},[&]{++preparation.progress;return true;})&&
            preparation.progress==3&&admissions==3,"elapsed/resource admission stops the next unit without discarding completed progress");
        camera_stack::ReadBudget shared{{nullptr,[](void*,Address,void* out,std::size_t size){std::memset(out,0,size);return true;},nullptr}};
        resetPreparation();thermal_rpc::Output budgetOutput{};tw::Json budgetJson(budgetOutput);preparation.envelope(budgetJson,1);unsigned meteredUnits=0;
        require(preparation.prepareGeneration(timedRequest,budgetJson,[&]{return shared.used<camera_stack::ReadBudget::limit;},[&]{
            ++meteredUnits;std::uint8_t value=0;for(unsigned n=0;n<35000;++n)if(!cr::rawRead(shared.memory(),0x10000,&value,1))return false;
            ++preparation.progress;return true;})&&meteredUnits==4&&shared.used==140000&&!shared.exhausted,
            "all four units use one unchanged aggregate raw-read budget rather than four reset budgets");
        std::uint8_t exhaustedByte=0;require(!cr::rawRead(shared.memory(),0x10000,&exhaustedByte,1)&&shared.exhausted&&shared.used==140000,
            "aggregate budget rejects the next read at the original cap");
        passed("cold batch admission preserves completed units and one aggregate140000read budget");
        resetPreparation();preparation.stage=Service::Impl::Bootstrap::Camera;
        const auto boundaryReply=prepareInjected(prepareText(1),true,[&]{++preparation.progress;preparation.stage=Service::Impl::Bootstrap::HolderCreate;return true;});
        const auto boundaryUnits=preparedUnits,boundaryResources=resourceChecks;
        require(eligible(boundaryReply,false)&&preparation.progress==2&&!preparation.holderCreated,"last metadata step reports next writer boundary inertly");
        require(eligible(prepareInjected(prepareText(2),true,[]{return false;}),false)&&preparedUnits==boundaryUnits&&resourceChecks==boundaryResources,
            "repeated prepare at constructor boundary cannot reach resource admission constructor Host serial root or writer");
        passed("prepare-only returns false at the exact next writer boundary and never dispatches that writer");
        for(const auto stage:{Service::Impl::Bootstrap::View,Service::Impl::Bootstrap::HolderCreate,Service::Impl::Bootstrap::HolderFinish,
            Service::Impl::Bootstrap::HolderPrepare,Service::Impl::Bootstrap::Complete}){
            resetPreparation();preparation.stage=stage;const auto unitsBefore=preparedUnits,resourcesBefore=resourceChecks;
            require(eligible(prepareInjected(prepareText(1),true,[]{return false;}),false)&&preparedUnits==unitsBefore&&resourceChecks==resourcesBefore,
                "view discovery and every writer stage stay outside prepare-only");}
        for(unsigned inactive=0;inactive<3;++inactive){resetPreparation();if(inactive==0)preparation.generation=0;
            if(inactive==1)preparation.viewReady=false;if(inactive==2)preparation.ready=true;
            const auto unitsBefore=preparedUnits,resourcesBefore=resourceChecks;
            require(eligible(prepareInjected(prepareText(1),true,[]{return false;}),false)&&preparedUnits==unitsBefore&&resourceChecks==resourcesBefore,
                "missing generation/view and already Ready cannot initialize discover or publish Ready through prepare");}
        passed("prepare-only cannot create a generation inspect a view enter holder work or republish ready state");
        resetPreparation();const auto deferredUnits=preparedUnits;
        const auto deferred=prepareInjected(prepareText(1),false,[]{return false;});
        require(eligible(deferred,true)&&preparation.progress==1&&preparedUnits==deferredUnits&&!preparation.ready,
            "resource deferral keeps exact cold stage/progress and grants no readiness or constructor authority");
        passed("prepare-only resource floor pauses metadata without advancing or invoking a provider");
        for(unsigned fault=0;fault<8;++fault){resetPreparation();std::string request=prepareText(1);
            if(fault==0)request=prepareText(1,"foreign");if(fault==1)request=prepareText(1,"epoch","foreign");
            if(fault==2)request=prepareText(1,"epoch","gen","40000");if(fault==3)request=prepareText(1,"epoch","gen","10000","40000");
            if(fault==4)request=prepareText(1,"epoch","gen","10000","20000","40000");if(fault==5)request+=" extra";
            if(fault==6)preparation.progress=257;if(fault==7)preparation.progress=256;
            const auto unitsBefore=preparedUnits,resourcesBefore=resourceChecks;const auto reply=prepareInjected(request,true,[]{return false;});
            require(reply.find("\"result\":[null,")!=std::string::npos&&preparedUnits==unitsBefore&&resourceChecks==resourcesBefore&&!preparation.ready,
                "schema scope full tuple and finite-progress denials happen before preparation");}
        passed("prepare-only rejects foreign scope generation full tuple extra arguments and exhausted progress before work");
        resetPreparation();preparation.cells[0].debt=true;
        const auto failedPreparation=prepareInjected(prepareText(1),true,[&]{preparation.quarantineCold();return false;});
        require(failedPreparation.find("\"result\":[null,")!=std::string::npos&&preparation.terminal&&!preparation.viewReady&&
            preparation.progress==1&&preparation.cells[0].debt&&!preparation.ready,"failed existing cold closing proof cannot publish progress or discard debt");
        preparation.cells[0]={};passed("prepare-only preserves the existing fail-closed quarantine on a failed cold closing proof");
        resetPreparation();preparation.stage=Service::Impl::Bootstrap::HolderCreate;
        thermal_rpc::Output prepareDecoded{};require(preparation.execute(prepareText(1),prepareDecoded)&&
            eligible(std::string(prepareDecoded.bytes,prepareDecoded.size),false)&&preparation.sequence==1&&preparation.generation==12&&!preparation.holderCreated,
            "actual prepare decoder returns inert writer boundary without any bound Host/platform or initialized native provider");
        thermal_rpc::Output replayedPrepare{};require(!preparation.execute(prepareText(1),replayedPrepare)&&preparation.sequence==1,
            "new preparation verb retains exact transport replay rejection");
        thermal_rpc::Output foreignPrepare{};require(preparation.execute(prepareText(2,"foreign"),foreignPrepare)&&
            std::string_view(foreignPrepare.bytes,foreignPrepare.size).find("scope or generation changed")!=std::string_view::npos&&
            preparation.generation==12&&!preparation.holderCreated,"actual prepare decoder never adopts another generation scope");
        passed("actual prepare opcode uses unchanged nonce sequence and full-scope transport while writer boundary stays inert");
        resetPreparation();preparation.stage=Service::Impl::Bootstrap::HolderCreate;
        auto beginDeferredText=prepareText(1);beginDeferredText.replace(beginDeferredText.find("generationPrepare"),17,"generationBegin");
        thermal_rpc::Output beginDeferred{};require(preparation.execute(beginDeferredText,beginDeferred)&&
            std::string_view(beginDeferred.bytes,beginDeferred.size).find("\"status\":\"Pending\"")!=std::string_view::npos&&
            preparation.stage==Service::Impl::Bootstrap::HolderCreate&&!preparation.holderCreated&&!preparation.hasReceipt&&!preparation.pendingMutation&&!preparation.hostDebt,
            "unavailable bounded holder allocation parks before Host constructor serial or root action");
        resetPreparation();preparation.ready=true;preparation.stage=Service::Impl::Bootstrap::Complete;
        const auto createText=std::string("ZTW1 ")+std::string(32,'a')+" 1 epoch gen materialCreateAndHold 10000 20000 30000 2177 compositor - - - holder lease";
        thermal_rpc::Output createDeferred{};require(preparation.execute(createText,createDeferred)&&
            std::string_view(createDeferred.bytes,createDeferred.size).find("\"status\":\"Deferred\",\"index\":2177,\"allocationAttempted\":false")!=std::string_view::npos&&
            !preparation.hasReceipt&&!preparation.pendingMutation&&!preparation.cleanupOnly&&!preparation.cells[2176].held,
            "fixed compositor pre-constructor denial is explicit negative proof without intent or held-cell mutation");
        passed("actual resource denials park holder bootstrap and report only pre-constructor fixed compositor deferral");
        Service leaseService;auto& leases=*leaseService.impl_;Service::Impl::FieldLease prior{true,true,7,241},attempt{true,true,9,241};
        auto rejected=attempt;leases.finishFieldLease(rejected,prior,false,tc::Status::SourceChanged);
        require(rejected.original==7&&rejected.written==241&&rejected.owned&&!leases.cleanupOnly,"rejected prewrite restores exact prior lease");
        auto uncertain=attempt;leases.finishFieldLease(uncertain,prior,false,tc::Status::WriteUncertain);
        require(uncertain.original==9&&uncertain.written==241&&uncertain.owned&&leases.cleanupOnly,"unknown applied write keeps attempted baseline for cleanup");
        auto restored=prior;leases.finishFieldLease(restored,prior,true,tc::Status::Ready);require(!restored.owned&&restored.original==7&&leases.cleanupOnly,"verified restore clears own field without reenabling ordinarywork");
        passed("actual field-result handler rolls back no-write leases but preserves uncertain-write cleanup debt");
        leases.rowActive=true;leases.cleanupOnly=false;
        for(std::int32_t tag=241;tag<=244;++tag){Service::Impl::FieldLease next{};
            require(leases.beginFieldLease(next,tc::Field::StencilValue,17,tag,false,7),"each fixed component tier may establish field intent");
            require(next.captured&&next.owned&&next.original==17&&next.written==tag,"tier preserves exact original and attempted value");}
        for(const std::int32_t value:{-1,0,1,240,245,255,256,INT32_MAX}){Service::Impl::FieldLease next{};
            require(!leases.beginFieldLease(next,tc::Field::StencilValue,17,value,false,7)&&!next.captured&&!next.owned,
                "unknown stencil cannot create field intent");}
        Service::Impl::FieldLease unchanged{};
        require(!leases.beginFieldLease(unchanged,tc::Field::RenderCustomDepth,0,0,false,7),"ordinary depth cannot be disabled");
        require(!leases.beginFieldLease(unchanged,tc::Field::StencilWriteMask,4,4,false,7),"ordinary mask must remain exact reflected default");
        require(!leases.beginFieldLease(unchanged,static_cast<tc::Field>(99),0,7,false,7),"unknown field is not an alternate tag route");
        passed("ordinary field contract admits only stencil241 through244 and retains exact depth and mask restrictions");
        for(std::int32_t tag=241;tag<=244;++tag){Service::Impl::FieldLease next{};
            leases.rowActive=false;require(!leases.beginFieldLease(next,tc::Field::StencilValue,17,tag,false,7),"inactive row denies every tier");
            leases.rowActive=true;leases.cleanupOnly=true;require(!leases.beginFieldLease(next,tc::Field::StencilValue,17,tag,false,7),"cleanup-only cannot arm a new tier");
            require(!next.captured&&!next.owned,"denied scope leaves field lease unchanged");leases.cleanupOnly=false;}
        passed("all four component tags require an active owned row and ordinary-work permission before intent");
        for(std::int32_t tag=241;tag<=244;++tag)for(const std::int32_t baseline:{0,17,240,245,255}){
            Service::Impl::FieldLease next{};require(leases.beginFieldLease(next,tc::Field::StencilValue,baseline,tag,false,7),"capture source stencil");
            leases.rowActive=false;leases.cleanupOnly=true;
            require(leases.beginFieldLease(next,tc::Field::StencilValue,tag,baseline,true,7),"exact original restoration remains allowed outside tag range and ordinary mode");
            require(!leases.beginFieldLease(next,tc::Field::StencilValue,tag+1,baseline,true,7),"foreign current value cannot restore through saved lease");
            require(!leases.beginFieldLease(next,tc::Field::StencilValue,tag,baseline+1,true,7),"different restore destination rejected");
            auto missing=next;missing.captured=false;require(!leases.beginFieldLease(missing,tc::Field::StencilValue,tag,baseline,true,7),"uncaptured original cannot authorize restoration");
            const auto captured=next;leases.finishFieldLease(next,captured,true,tc::Status::Ready);
            require(!next.owned&&next.original==baseline&&next.written==tag&&leases.cleanupOnly,"verified restoration clears only owned field without enabling new writes");
            leases.rowActive=true;leases.cleanupOnly=false;}
        passed("every component tag restores only its exact captured original including non-tag stencil values");
        for(std::int32_t tag=241;tag<=244;++tag){Service::Impl::FieldLease next{true,true,13,tag};
            const auto before=next;const auto wanted=tag==244?241:tag+1;
            require(leases.beginFieldLease(next,tc::Field::StencilValue,tag,wanted,false,7)&&next.original==13,"owned tier transition preserves first baseline");
            const auto transitioned=next;
            require(leases.beginFieldLease(next,tc::Field::StencilValue,77,tag,false,7)&&next.original==77,"observed external change becomes tentative exact baseline");
            leases.finishFieldLease(next,transitioned,false,tc::Status::SourceChanged);
            require(next.original==transitioned.original&&next.written==transitioned.written&&next.owned,"native compare rejection rolls tentative change back");
            for(const auto status:{tc::Status::Identity,tc::Status::Owner,tc::Status::Path,tc::Status::Context,tc::Status::Budget}){
                next={true,true,77,wanted};leases.finishFieldLease(next,before,false,status);
                require(next.original==before.original&&next.written==before.written&&next.owned&&!leases.cleanupOnly,"failed native proof cannot adopt new field intent");}}
        passed("tier changes and external field mutation retain exact baselines while source and scope failures roll back intent");
        for(std::int32_t tag=241;tag<=244;++tag){Service::Impl::FieldLease next{true,true,13,241};const auto before=next;
            require(leases.beginFieldLease(next,tc::Field::StencilValue,77,tag,false,7),"prepare uncertain field write");
            leases.finishFieldLease(next,before,false,tc::Status::WriteUncertain);
            require(next.owned&&next.original==77&&next.written==tag&&leases.cleanupOnly,"unknown write retains exact attempted tag and baseline debt");
            require(!leases.beginFieldLease(unchanged,tc::Field::StencilValue,0,tag,false,7),"uncertainty cannot admit another ordinary tag");
            leases.rowActive=false;require(leases.beginFieldLease(next,tc::Field::StencilValue,tag,77,true,7),"uncertainty retains guarded restore authority");
            const auto pending=next;leases.finishFieldLease(next,pending,true,tc::Status::Ready);
            require(!next.owned&&leases.cleanupOnly,"exact restore releases field but cannot clear global uncertain-work latch");
            leases.rowActive=true;leases.cleanupOnly=false;}
        passed("unknown writes for every tier preserve cleanup debt and permit only exact guarded restoration");
        Service tupleService;auto& tuple=*tupleService.impl_;auto& tupleMesh=tuple.meshes[0];tuple.rowActive=true;
        std::array<std::int32_t,3> values{{0,18,4}};std::vector<tc::Field> tupleWrites;unsigned tupleReads=0;
        tc::Status readFailure=tc::Status::Ready,writeFailure=tc::Status::Ready;unsigned failReadAt=0,failWriteAt=0;bool applyUnknown=true;
        std::function<void()> closingTuple;
        const auto tupleRead=[&](bool){++tupleReads;if(tupleReads==2&&closingTuple)closingTuple();
            if(failReadAt==tupleReads)return tc::FieldsRead{readFailure,{}};
            return tc::FieldsRead{tc::Status::Ready,values};};
        const auto tupleWrite=[&](tc::Field f,std::int32_t expected,std::int32_t wanted,bool restoring){
            require(tupleReads>=1,"all guarded tuple baselines precede first setter");require(tuple.pendingMutation,"native tuple intent precedes callback");
            const auto i=static_cast<std::size_t>(f);require(tupleMesh.fields[i].owned,"exact field intent owns attempted callback");
            require(values[i]==expected,"tuple CAS uses exact observed scalar");tupleWrites.push_back(f);
            if(failWriteAt==tupleWrites.size()){
                if(writeFailure==tc::Status::WriteUncertain&&applyUnknown)values[i]=wanted;
                return tc::Read{writeFailure,values[i],{}};}
            if(restoring)require(wanted==tupleMesh.fields[i].original,"tuple restore destination remains exact original");
            values[i]=wanted;return tc::Read{tc::Status::Ready,wanted,{}};
        };
        const auto resetTuple=[&]{tupleMesh.fields={};values={{0,18,4}};tupleWrites.clear();tupleReads=0;tuple.pendingMutation=false;
            tuple.cleanupOnly=false;tuple.rowActive=true;failReadAt=failWriteAt=0;readFailure=writeFailure=tc::Status::Ready;applyUnknown=true;closingTuple={};};
        const auto armTuple=[&](std::uint8_t tag){return tuple.transactFields(tupleMesh,tag,false,7,tupleRead,tupleWrite);};
        const auto releaseTuple=[&]{return tuple.transactFields(tupleMesh,0,true,7,tupleRead,tupleWrite);};
        for(unsigned tag=241;tag<=244;++tag){resetTuple();const auto armed=armTuple(static_cast<std::uint8_t>(tag));
            require(armed.status==tc::Status::Ready&&armed.changed&&tupleReads==2&&tupleWrites.size()==3,"bounded two tuple/three CAS arm");
            require(tupleWrites==std::vector<tc::Field>{tc::Field::StencilWriteMask,tc::Field::StencilValue,tc::Field::RenderCustomDepth},"tuple arm order");
            require(values==std::array<std::int32_t,3>{{1,static_cast<std::int32_t>(tag),7}}&&tuple.fieldOwnership(tupleMesh)==7,"exact tier tuple");
            tupleWrites.clear();tupleReads=0;require(releaseTuple().status==tc::Status::Ready,"tuple reverse release");
            require(tupleWrites==std::vector<tc::Field>{tc::Field::RenderCustomDepth,tc::Field::StencilValue,tc::Field::StencilWriteMask},"tuple reverse restore order");
            require(values==std::array<std::int32_t,3>{{0,18,4}}&&!tuple.fieldOwnership(tupleMesh),"all exact originals restored");}
        passed("single-component tuple captures all baselines then arms and restores all four tags in bounded order");
        resetTuple();require(armTuple(242).status==tc::Status::Ready,"tuple baseline arm");tupleWrites.clear();tupleReads=0;
        require(!armTuple(242).changed&&tupleWrites.empty()&&tupleReads==2&&tuple.fieldOwnership(tupleMesh)==7,"unchanged audit is read only and fully closes");
        tupleWrites.clear();tupleReads=0;require(armTuple(243).status==tc::Status::Ready&&tupleWrites.size()==1,"retier only changes stencil");
        require(tupleMesh.fields[1].original==18&&tupleMesh.fields[1].written==243,"retier keeps original");require(releaseTuple().status==tc::Status::Ready&&values[1]==18,"retier exact release");
        resetTuple();values[1]=242;require(armTuple(241).status==tc::Status::Ready&&armTuple(242).status==tc::Status::Ready,"retier back to captured original");
        tupleWrites.clear();tupleReads=0;require(releaseTuple().status==tc::Status::Ready&&tupleWrites.size()==2&&!tuple.fieldOwnership(tupleMesh)&&values[1]==242,"already-original owned scalar relinquishes only after final tuple without a no-op setter");
        resetTuple();values={{1,241,7}};require(!armTuple(241).changed&&!tuple.fieldOwnership(tupleMesh),"preexisting desired fields grant no ownership");
        require(releaseTuple().status==tc::Status::Ready&&tupleWrites.empty(),"unowned tuple cannot gain restore writers");
        passed("tuple audits and retiering preserve originals while preexisting desired fields remain borrowed");
        resetTuple();require(armTuple(241).status==tc::Status::Ready,"foreign tuple arm");values={{0,88,4}};tupleWrites.clear();tupleReads=0;
        require(releaseTuple().status==tc::Status::Ready&&!tuple.fieldOwnership(tupleMesh)&&tupleWrites.empty()&&tupleReads==2,"foreign tuple revalidated and relinquished without overwrite");
        require(values==std::array<std::int32_t,3>{{0,88,4}},"external scalar values preserved");
        passed("foreign tuple changes win through fresh guarded scalar observations without restore setters");
        for(const auto status:{tc::Status::Identity,tc::Status::Owner,tc::Status::Path,tc::Status::Context,tc::Status::Budget}){
            resetTuple();failReadAt=1;readFailure=status;require(armTuple(241).status==status&&tupleWrites.empty()&&!tuple.pendingMutation&&!tuple.fieldOwnership(tupleMesh),"failed tuple capture cannot start a writer");}
        resetTuple();require(armTuple(240).status==tc::Status::Context&&tupleReads==0,"unknown tag denied before reads");tuple.rowActive=false;
        require(armTuple(241).status==tc::Status::Context&&tupleReads==0,"inactive row denied before reads");
        passed("tuple tag row identity path scope and budget failures reject before field mutation");
        for(unsigned at=1;at<=3;++at)for(bool applied:{false,true}){resetTuple();failWriteAt=at;writeFailure=tc::Status::WriteUncertain;applyUnknown=applied;
            require(armTuple(244).status==tc::Status::WriteUncertain&&tuple.cleanupOnly&&tuple.fieldOwnership(tupleMesh),"unknown tuple outcome retains native exact intents");
            const auto tupleWriteCount=tupleWrites.size();require(armTuple(241).status==tc::Status::Context&&tupleWrites.size()==tupleWriteCount,"unknown tuple cannot continue ordinary work");
            failWriteAt=0;tupleReads=0;require(releaseTuple().status==tc::Status::Ready&&!tuple.fieldOwnership(tupleMesh),"fresh cleanup resolves only exact owned fields");
            require(values==std::array<std::int32_t,3>{{0,18,4}},"partial applied/unapplied tuple restored");}
        passed("unknown outcomes at each tuple setter preserve partial debt and only fresh exact cleanup resolves it");
        resetTuple();failWriteAt=2;writeFailure=tc::Status::SourceChanged;
        require(armTuple(242).status==tc::Status::SourceChanged&&tuple.fieldOwnership(tupleMesh)==4&&!tuple.cleanupOnly,"known second CAS rejection preserves only first applied field");
        require(!tupleMesh.fields[1].captured&&!tupleMesh.fields[0].captured,"unentered fields cannot adopt baselines");failWriteAt=0;
        require(releaseTuple().status==tc::Status::Ready&&!tuple.fieldOwnership(tupleMesh)&&values[2]==4,"partial first field cleanup");
        resetTuple();require(armTuple(241).status==tc::Status::Ready,"owned tuple before restore failure");tupleWrites.clear();tupleReads=0;failReadAt=1;readFailure=tc::Status::Owner;
        require(releaseTuple().status==tc::Status::Owner&&tuple.fieldOwnership(tupleMesh)==7&&!tupleWrites.size(),"stale target retains all restore debt");
        require(!tuple.emptyGeneration(),"tuple debt blocks generation end");
        passed("known partial tuple rejection rolls back only unentered intent and stale restoration remains native debt");
        resetTuple();require(armTuple(241).status==tc::Status::Ready,"arm before no-op closing drift");tupleWrites.clear();tupleReads=0;
        closingTuple=[&]{values[0]=0;};require(armTuple(241).status==tc::Status::SourceChanged&&tupleWrites.empty()&&tuple.fieldOwnership(tupleMesh)==7,"no-op audit must observe full final tuple and retain debt");
        resetTuple();require(armTuple(241).status==tc::Status::Ready,"arm before foreign closing drift");values={{0,88,4}};tupleWrites.clear();tupleReads=0;
        closingTuple=[&]{values[1]=89;};require(releaseTuple().status==tc::Status::SourceChanged&&tupleWrites.empty()&&tuple.fieldOwnership(tupleMesh)==7,"foreign ownership is not relinquished on failed final proof");
        resetTuple();values[0]=1;closingTuple=[&]{values[0]=0;};require(armTuple(242).status==tc::Status::SourceChanged&&tupleWrites.size()==2&&tuple.fieldOwnership(tupleMesh)==6,"later setter callback cannot silently invalidate an earlier no-op field");
        passed("mandatory final tuple catches no-op foreign and callback drift without discarding native debt");
        require(cleanup("componentFields 10000 20000 30000 c0000000000000001 release 0"),"compound release is cleanup authority");
        require(!cleanup("componentFields 10000 20000 30000 c0000000000000001 arm 241"),"compound arm never becomes cleanup authority");
        require(!cleanup("componentFields 10000 20000 30000 c0000000000000001 release 241"),"compound cleanup schema is exact");
        passed("cleanup-only compound opcode admits exact release and rejects ordinary or malformed tags");
        Service extinctService;auto& extinct=*extinctService.impl_;auto& deadMesh=extinct.meshes[0];ExtinctionMemory extinctMemory;
        const auto resetExtinct=[&]{extinct.sequence=31;extinct.generation=12;extinct.terminal=false;extinct.cleanupOnly=false;extinct.hostDebt=false;
            extinct.pendingMutation=false;extinct.hasReceipt=false;extinct.phase=nullptr;extinct.inspectionID=0;extinct.inspectionEpoch.store(17);extinct.fieldRetirement={};
            const auto component=id(0x900000);const auto world=id(0x910000);const auto pc=id(0x920000);
            extinct.selected={};extinct.selected.objects[static_cast<std::size_t>(cv::Object::World)]=world;
            extinct.selected.objects[static_cast<std::size_t>(cv::Object::PlayerController)]=pc;
            extinct.objects={};extinct.objects.world=world;extinct.objects.epoch=&epoch;extinct.objects.expectedEpoch=epoch.load();extinct.objects.expectedThread=GetCurrentThreadId();
            extinct.entryView={true,extinct.sequence,extinct.generation,GetCurrentThreadId(),17,extinct.selected,{}};
            deadMesh={};deadMesh.occupied=true;deadMesh.handle=71;deadMesh.captured={tc::Status::Ready,{42},{91},component,id(0x940000),id(0x950000),world};
            deadMesh.fields[0]={true,true,0,1};deadMesh.fields[1]={true,true,18,241};deadMesh.fields[2]={true,false,0,0};
            extinctMemory={};auto& proof=extinctMemory.proof;proof.status=tc::Status::Ready;proof.extinct=true;proof.token={42};proof.root={91};proof.generation=12;
            proof.component=component;proof.world=world;proof.selectedPlayerController=pc;
            proof.countCell=0x70000004;proof.chunksCell=0x70000008;proof.count=100000;proof.chunks=0x71000000;proof.chunk=0x72000000;
            proof.chunkCell=proof.chunks+(static_cast<Address>(component.index)/65536)*8;
            proof.itemCell=proof.chunk+(static_cast<Address>(component.index)%65536)*24;
            const Address replacement=0x960000;std::memcpy(proof.item.data(),&replacement,8);};
        const auto extinctionRaw=[&]{return tc::Provider::extinctionCurrentRaw({&extinctMemory,&ExtinctionMemory::read,nullptr},
            extinct.fieldRetirement.pending?extinct.fieldRetirement.proof:extinctMemory.proof);};
        resetExtinct();require(extinct.retryableFieldRelease(deadMesh,tc::Status::Identity)&&extinct.fieldOwnership(deadMesh)==3,
            "known identity release rejection only schedules another exact proof without relinquishing fields");
        for(const auto status:{tc::Status::Context,tc::Status::World,tc::Status::Owner,tc::Status::Read,tc::Status::WriteUncertain,tc::Status::Ready})
            require(!extinct.retryableFieldRelease(deadMesh,status),"unrelated failure cannot select identity transition recovery");
        for(unsigned fault=0;fault<4;++fault){resetExtinct();if(fault==0)extinct.cleanupOnly=true;if(fault==1)extinct.hostDebt=true;
            if(fault==2)extinct.pendingMutation=true;if(fault==3)for(auto& f:deadMesh.fields)f.owned=false;
            require(!extinct.retryableFieldRelease(deadMesh,tc::Status::Identity),"unknown outcome mutation or empty ledger cannot acquire recovery scheduling");}
        passed("identity release retry permission is inert and excludes unknown writer Host scope and empty-ledger outcomes");
        resetExtinct();require(extinctionRaw()&&extinct.stageFieldRetirement(deadMesh,extinctMemory.proof),"exact extinction can stage field-only acknowledgment");
        require(extinct.fieldOwnership(deadMesh)==3&&!extinct.pendingMutation,"staged proof grants no setter or premature ledger authority");
        require(!extinct.commitFieldRetirement(false,17)&&extinct.fieldOwnership(deadMesh)==3,"failed final Host/view/stack closure preserves fields");
        passed("extinct field acknowledgment is staged and never clears ownership before final gates");
        // The user's streamed third flight reached active and then lost its
        // whole writer at a read-only componentFields closing witness. Growing
        // GUObject count is unrelated to the saved extinct component's item.
        resetExtinct();extinct.generationSequence=12;
        const auto flightWorld=extinctMemory.proof.world,flightPlayer=extinctMemory.proof.selectedPlayerController;
        const auto flightComponent=extinctMemory.proof.component;
        for(unsigned flight=0;flight<5;++flight){
            // Only inject each newly observed scope. Do not reset terminal,
            // cleanupOnly, row/field debts, counters or process owner between
            // flights: the actual previous end must have released its ledger.
            if(flight){require(!extinct.generation&&!extinct.terminal&&!extinct.cleanupOnly&&!extinct.hostDebt&&extinct.emptyGeneration(),"previous flight closed its actual native ledger");
                extinct.generation=++extinct.generationSequence;++extinct.sequence;
                extinct.selected={};extinct.selected.objects[static_cast<std::size_t>(cv::Object::World)]=flightWorld;
                extinct.selected.objects[static_cast<std::size_t>(cv::Object::PlayerController)]=flightPlayer;
                extinct.objects.world=flightWorld;extinct.objects.epoch=&epoch;extinct.objects.expectedEpoch=epoch.load();extinct.objects.expectedThread=GetCurrentThreadId();
                extinct.entryView={true,extinct.sequence,extinct.generation,GetCurrentThreadId(),17,extinct.selected,{}};
                deadMesh={};deadMesh.occupied=true;deadMesh.handle=71+flight;
                deadMesh.captured={tc::Status::Ready,{42+flight},{91+flight},flightComponent,id(0x940000),id(0x950000),flightWorld};
                deadMesh.fields[0]={true,true,0,1};deadMesh.fields[1]={true,true,18,241};
                extinctMemory.proof.generation=extinct.generation;extinctMemory.proof.token=deadMesh.captured.token;extinctMemory.proof.root=deadMesh.captured.root;
            }
            extinct.scopeName.assign("streamed-scope");extinct.generationName.assign("streamed-generation");
            const auto camera=id(0x970000),actor=id(0x980000);
            extinct.selected.objects[static_cast<std::size_t>(cv::Object::Camera)]=camera;
            extinct.selected.objects[static_cast<std::size_t>(cv::Object::Actor)]=actor;
            extinct.objects.camera=camera;extinct.objects.cameraActor=actor;extinct.entryView.snapshot=extinct.selected;
            require(extinct.stageFieldRetirement(deadMesh,extinctMemory.proof),"streamed retirement stages exact old ledger");
            extinctMemory.countGrowth=1+static_cast<std::int32_t>(flight)*65536;
            require(extinctionRaw(),"unrelated appended UObjects must not invalidate exact extinct slot closure");
            require(extinct.commitFieldRetirement(true,17)&&!extinct.fieldOwnership(deadMesh),"growing count closes only exact old field ledger");
            extinct.rowPresence=true;extinct.rowActive=true;
            extinct.finishCamera(ca::Action::Remove,{ca::Status::Verified,0,0,true,false,false});
            require(!extinct.rowPresence&&!extinct.rowActive&&extinct.stageGenerationEnd()&&extinct.commitGenerationEnd(true,17),
                "verified camera removal and closed field release permit repeated generation end");
            require(!extinct.terminal&&!extinct.generation&&!extinct.viewReady&&extinct.ended.valid&&extinctMemory.otherReads==0,
                "five streamed lifecycle closures retain no old UObject reads or writer poison");
        }
        passed("five actual Service ledger cycles use actual Components extinct-slot proof despite unrelated global count growth");
        for(unsigned fault=0;fault<6;++fault){resetExtinct();extinctMemory.countGrowth=1024;
            if(fault==0)extinctMemory.countGrowth=-1;if(fault==1)extinctMemory.countGrowth=32000001-extinctMemory.proof.count;
            if(fault==2)extinctMemory.proof.chunk++;if(fault==3)extinctMemory.proof.chunks++;
            const auto saved=extinctMemory.proof;require(extinct.stageFieldRetirement(deadMesh,saved),"negative extinction stage");
            if(fault==2)extinctMemory.proof.chunk++;if(fault==3)extinctMemory.proof.chunks++;
            if(fault==4)extinctMemory.proof.item[0]^=8;if(fault==5)extinctMemory.proof.item[16]^=1;
            require(!extinctionRaw()&&extinct.fieldOwnership(deadMesh)==3&&!deadMesh.released,"count shrink overflow or exact slot drift never closes ownership");
        }
        passed("monotonic count admission preserves shrink overflow chunk table pointer item and serial rejection");
        resetExtinct();require(extinct.stageFieldRetirement(deadMesh,extinctMemory.proof),"read-only retirement before selected slot race");
        const auto beforeDrift=deadMesh.fields;extinctMemory.proof.item[16]^=1;
        require(!extinctionRaw()&&extinct.retryExtinctionClosure(true,17)&&extinct.fieldRetirement.pending&&
            Service::Impl::sameFields(beforeDrift,deadMesh.fields)&&!deadMesh.released&&!extinct.terminal&&!extinct.cleanupOnly,
            "only failed slot witness with closed view retries unchanged without poisoning camera cleanup");
        require(!extinct.retryExtinctionClosure(false,17),"actual selected-view failure cannot become inert retry");
        passed("a changed read-only extinction witness preserves camera cleanup and exact owned fields after independently closed view");
        for(unsigned fault=0;fault<12;++fault){resetExtinct();require(extinct.stageFieldRetirement(deadMesh,extinctMemory.proof),"stage before inert retry guard failure");
            if(fault==0)extinct.pendingMutation=true;if(fault==1)extinct.hasReceipt=true;if(fault==2)extinct.hostDebt=true;
            if(fault==3)extinct.cleanupOnly=true;if(fault==4)extinct.terminal=true;if(fault==5)++extinct.sequence;
            if(fault==6)++extinct.generation;if(fault==7)++extinct.entryView.thread;if(fault==8)extinct.inspectionEpoch.fetch_add(1);
            if(fault==9)++deadMesh.fields[0].written;if(fault==10)extinct.fieldRetirement.proof.extinct=false;
            if(fault==11)deadMesh.slots[0].owned=true;
            require(!extinct.retryExtinctionClosure(true,17)&&extinct.fieldOwnership(deadMesh)==3,
                "mutation holder Host owner scope epoch ledger or material debt cannot be reclassified as witness-only retry");
        }
        passed("inert extinction retry rejects every mutation receipt Host epoch scope thread ledger and material uncertainty");
        for(unsigned fault=0;fault<8;++fault){resetExtinct();auto proof=extinctMemory.proof;
            if(fault==0)proof.extinct=false;if(fault==1)++proof.token.value;if(fault==2)++proof.root.value;if(fault==3)++proof.generation;
            if(fault==4)++proof.component.serial;if(fault==5)++proof.world.serial;if(fault==6)++proof.selectedPlayerController.serial;if(fault==7)deadMesh.slots[0].owned=true;
            require(!extinct.stageFieldRetirement(deadMesh,proof)&&extinct.fieldOwnership(deadMesh)==3,"foreign or material-owned record cannot acquire extinction acknowledgment");}
        passed("extinction staging rejects foreign token root generation full IDs and material slot ownership");
        for(unsigned fault=0;fault<9;++fault){resetExtinct();require(extinct.stageFieldRetirement(deadMesh,extinctMemory.proof),"stage before closing drift");
            if(fault==0)++extinct.sequence;if(fault==1)++extinct.generation;if(fault==2)extinct.inspectionEpoch.fetch_add(1);if(fault==3)++extinct.entryView.thread;
            if(fault==4)++deadMesh.handle;if(fault==5)++deadMesh.captured.token.value;if(fault==6)++deadMesh.fields[1].written;
            if(fault==7)extinct.selected.objects[static_cast<std::size_t>(cv::Object::World)].serial++;if(fault==8)extinct.terminal=true;
            require(!extinct.commitFieldRetirement(true,17)&&extinct.fieldOwnership(deadMesh)==3,"closing authority or ledger drift cannot relinquish fields");}
        passed("extinction commit binds final epoch selection thread native token and unchanged exact field ledger");
        resetExtinct();require(extinct.stageFieldRetirement(deadMesh,extinctMemory.proof)&&extinctionRaw(),"pre-closing exact raw slot");
        const auto priorItem=extinctMemory.proof.item;std::memcpy(extinctMemory.proof.item.data(),&deadMesh.captured.component.address,8);
        require(!extinctionRaw()&&!extinct.commitFieldRetirement(false,17)&&extinct.fieldOwnership(deadMesh)==3,"old pointer returning during final proof rejects acknowledgment");extinctMemory.proof.item=priorItem;
        passed("raw weak-slot closure rejects replacement drift without old component or replacement UObject reads");
        resetExtinct();extinct.cleanupOnly=true;extinct.hostDebt=true;extinct.cells[8].debt=true;extinct.meshes[1].fields[0].owned=true;
        require(extinctionRaw()&&extinct.stageFieldRetirement(deadMesh,extinctMemory.proof)&&extinctionRaw()&&extinct.commitFieldRetirement(true,17),"closed extinct identity logically releases exact fields");
        require(!extinct.fieldOwnership(deadMesh)&&deadMesh.occupied&&deadMesh.handle==71&&deadMesh.captured.token.value==42&&deadMesh.fields[1].original==18,
            "logical acknowledgment retains old token and originals for repeat delivery");
        require(extinct.cleanupOnly&&extinct.hostDebt&&extinct.cells[8].debt&&extinct.meshes[1].fields[0].owned&&!extinct.emptyGeneration()&&extinctMemory.otherReads==0,
            "other/global/material debt remains and no old UObject read is needed");
        passed("extinction closes only exact fields while preserving token originals and every unrelated debt");
        resetExtinct();require(extinct.stageFieldRetirement(deadMesh,extinctMemory.proof)&&extinctionRaw()&&extinct.commitFieldRetirement(true,17),"first closed acknowledgment");
        Service::Impl::delivered(&extinct,false);++extinct.sequence;extinct.entryView.sequence=extinct.sequence;
        require(!extinct.cleanupOnly&&!extinct.fieldOwnership(deadMesh)&&extinct.stageFieldRetirement(deadMesh,extinctMemory.proof)&&extinctionRaw()&&extinct.commitFieldRetirement(true,17),
            "lost read-only reply keeps exact empty ledger retryable without constructing a new token");
        require(deadMesh.occupied&&deadMesh.captured.token.value==42&&extinctMemory.otherReads==0,"retry does not retire storage or adopt replacement");
        passed("lost extinction acknowledgment delivery is idempotent with retained exact empty ledger");
        resetExtinct();const Address nullSlot=0;std::memcpy(extinctMemory.proof.item.data(),&nullSlot,8);
        require(extinctionRaw()&&extinct.stageFieldRetirement(deadMesh,extinctMemory.proof)&&extinct.fieldOwnership(deadMesh)==3,
            "stable null pointer with invalidated zero serial stages only the acquired field ledger");
        require(!extinct.commitFieldRetirement(false,17)&&extinct.fieldOwnership(deadMesh)==3,"null-slot observation cannot bypass final closure");
        require(extinctionRaw()&&extinct.commitFieldRetirement(true,17)&&!extinct.fieldOwnership(deadMesh)&&extinctMemory.otherReads==0,
            "closed free weak slot clears only obsolete logical field ownership without reading or writing its former UObject");
        Service::Impl::delivered(&extinct,false);++extinct.sequence;extinct.entryView.sequence=extinct.sequence;
        require(extinctionRaw()&&extinct.stageFieldRetirement(deadMesh,extinctMemory.proof)&&extinct.commitFieldRetirement(true,17),
            "lost null-slot acknowledgment keeps the same exact empty token retryable");
        passed("free-slot extinction retains staged final gates old-object isolation and idempotent lost delivery");
        const auto resetRetire=[&]{resetExtinct();extinct.scopeName.assign("epoch");extinct.generationName.assign("gen");
            extinct.componentRetirement={};extinct.retiredComponents={};extinct.retiredCursor=0;extinct.retireDeliveryDebt=0;extinct.retireDeliveryHandle=0;};
        resetRetire();for(auto& field:deadMesh.fields)field.owned=false;
        require(!deadMesh.released&&!extinct.stageComponentRetirement(deadMesh),"ordinary no-op owned0 is not release authority");
        require(extinct.stageFieldRelease(deadMesh)&&!deadMesh.released&&!extinct.commitFieldRetirement(false,17),"release closure remains staged");
        require(extinct.commitFieldRetirement(true,17)&&deadMesh.released&&extinct.stageComponentRetirement(deadMesh),"closed release mints exact retirement authority");
        unsigned retireCalls=0;const auto retireCallback=[&](tc::Token token,std::uint64_t gen){++retireCalls;return token.value==42&&gen==12;};
        require(!extinct.commitComponentRetirement(false,17,retireCallback)&&deadMesh.occupied&&!retireCalls,"failed final closure cannot free native capacity");
        require(extinct.commitComponentRetirement(true,17,retireCallback)&&!deadMesh.occupied&&retireCalls==1&&extinct.retiredComponent(71),
            "only final closed exact retirement clears record and retains loss-safe receipt");
        Service::Impl::delivered(&extinct,false);require(extinct.retireDeliveryDebt==71&&!extinct.emptyGeneration(),"lost C delivery fences new capacity and generation end");
        deadMesh.occupied=true;deadMesh.released=true;require(!extinct.stageComponentRetirement(deadMesh),"unacknowledged retirement blocks another eviction");deadMesh={};
        extinct.retireDeliveryHandle=71;Service::Impl::delivered(&extinct,true);require(!extinct.retireDeliveryDebt&&extinct.retiredComponent(71),"exact repeated receipt delivery clears only its delivery fence");
        passed("component retirement requires closed release and final gates with bounded lost-delivery fencing");
        const auto resetBatch=[&]{resetRetire();extinct.batchFieldCount=extinct.batchComponentCount=0;
            const auto base=deadMesh.captured;for(std::size_t n=0;n<3;++n){auto& mesh=extinct.meshes[n];mesh={};mesh.occupied=true;mesh.handle=71+n;mesh.captured=base;
                mesh.captured.token.value+=n;mesh.captured.component.address+=n*0x1000;mesh.fields[0]={true,true,0,1};mesh.fields[1]={true,true,18,241};}
        };
        resetBatch();for(std::size_t n=0;n<3;++n)require(extinct.stageBatchRelease(extinct.meshes[n]),"exact restored batch item stages private receipts");
        require(extinct.batchFieldCount==3&&extinct.batchComponentCount==3&&!extinct.meshes[0].released&&!extinct.meshes[1].released&&!extinct.meshes[2].released,"batch logical release waits for common final closure");
        unsigned batchRetires=0;const auto retireBatch=[&](tc::Token,std::uint64_t gen){++batchRetires;return gen==12;};
        require(!extinct.commitBatchRelease(false,17,retireBatch)&&batchRetires==0&&extinct.meshes[0].occupied&&extinct.meshes[2].occupied&&extinct.fieldOwnership(extinct.meshes[0])==3&&extinct.fieldOwnership(extinct.meshes[2])==3,"failed final closure commits no batch retirement and retains all original owned field intents");
        require(extinct.commitBatchRelease(true,17,retireBatch)&&batchRetires==3&&!extinct.meshes[0].occupied&&!extinct.meshes[2].occupied&&extinct.retiredComponent(71)&&extinct.retiredComponent(72)&&extinct.retiredComponent(73),"exact closed batch retires all3 and keeps independent exact receipts");
        require(extinct.retireDeliveryHandle==71,"one exact first receipt fences indivisible batch delivery");Service::Impl::delivered(&extinct,false);
        require(extinct.retireDeliveryDebt==71&&extinct.retiredComponent(72)&&extinct.retiredComponent(73),"lost batch delivery keeps one blocking marker and every per-item replay receipt");
        extinct.retireDeliveryHandle=71;Service::Impl::delivered(&extinct,true);require(!extinct.retireDeliveryDebt,"exact batch retry acknowledgment closes only its known delivery fence");
        passed("three-item batch physical release and retirement wait for common closure and retain exact lost-delivery receipts");
        for(unsigned fault=0;fault<13;++fault){resetBatch();for(std::size_t n=0;n<3;++n)require(extinct.stageBatchRelease(extinct.meshes[n]),"batch negative staging");
            if(fault==0)++extinct.sequence;if(fault==1)++extinct.generation;if(fault==2)extinct.inspectionEpoch.fetch_add(1);if(fault==3)++extinct.entryView.thread;
            if(fault==4)++extinct.meshes[2].handle;if(fault==5)++extinct.meshes[2].captured.token.value;if(fault==6)++extinct.meshes[2].fields[1].written;
            if(fault==7)extinct.meshes[1].slots[0].owned=true;if(fault==8)extinct.terminal=true;batchRetires=0;
            if(fault==9)extinct.scopeName.assign("foreign");if(fault==10)extinct.generationName.assign("foreign");
            if(fault==11)++extinct.meshes[2].captured.actor.serial;if(fault==12)++extinct.meshes[2].captured.rootComponent.serial;
            require(!extinct.commitBatchRelease(true,17,retireBatch)&&batchRetires==0&&!extinct.meshes[0].released&&extinct.meshes[0].occupied&&extinct.meshes[2].occupied&&extinct.fieldOwnership(extinct.meshes[0])==3,"every batch ledger is preflighted before any record or original field intent is logically released");
        }
        passed("batch final gate rejects owner sequence epoch thread late-item token ledger slot and terminal drift before logical release");
        resetBatch();require(extinct.stageBatchRelease(extinct.meshes[0])&&!extinct.stageBatchRelease(extinct.meshes[0]),"same batch cannot stage one component twice");
        resetBatch();extinct.retireDeliveryDebt=71;require(!extinct.stageBatchRelease(extinct.meshes[0]),"unacknowledged delivery prevents new batch retirement");
        require(cleanup("componentFieldsBatch 10000 20000 30000 release 0 1 c0000000000000001")&&!cleanup("componentFieldsBatch 10000 20000 30000 arm 241 1 c0000000000000001"),"only exact release batch is cleanup authority");
        passed("duplicate staging and unacknowledged retirement cannot free capacity through batch opcode");
        for(unsigned fault=0;fault<12;++fault){resetRetire();for(auto& field:deadMesh.fields)field.owned=false;deadMesh.released=true;
            require(extinct.stageComponentRetirement(deadMesh),"stage exact closed retirement before drift");
            if(fault==0)++extinct.sequence;if(fault==1)++extinct.generation;if(fault==2)extinct.scopeName.assign("other");
            if(fault==3)extinct.inspectionEpoch.fetch_add(1);if(fault==4)deadMesh.fields[0].owned=true;if(fault==5)deadMesh.slots[0].owned=true;
            if(fault==6)++deadMesh.captured.component.serial;if(fault==7)++deadMesh.captured.token.value;if(fault==8)deadMesh.released=false;if(fault==9)extinct.terminal=true;
            if(fault==10)++deadMesh.captured.actor.serial;if(fault==11)++deadMesh.captured.rootComponent.serial;
            retireCalls=0;require(!extinct.commitComponentRetirement(true,17,retireCallback)&&deadMesh.occupied&&!retireCalls,
                "scope identity ledger and final-gate drift preserve exact old record");}
        passed("component retirement denies foreign scope stale tokens new ownership and failed closing gates");
        resetRetire();const auto baseCapture=deadMesh.captured;std::uint64_t priorHandle=0;
        for(unsigned n=0;n<600;++n){deadMesh={};deadMesh.occupied=true;deadMesh.released=true;deadMesh.handle=1000+n;deadMesh.captured=baseCapture;deadMesh.captured.token.value=2000+n;
            ++extinct.sequence;extinct.entryView.sequence=extinct.sequence;require(extinct.stageComponentRetirement(deadMesh),"sequential closed component can stage");
            const auto exactToken=deadMesh.captured.token.value;require(extinct.commitComponentRetirement(true,17,[&](tc::Token token,std::uint64_t gen){return token.value==exactToken&&gen==12;}),"sequential record retires after final closure");
            require(!deadMesh.occupied&&extinct.retiredComponent(1000+n)&&1000+n>priorHandle,"reused storage never reuses a handle or token");
            priorHandle=1000+n;Service::Impl::delivered(&extinct,true);}
        unsigned retained=0;for(const auto& receipt:extinct.retiredComponents)if(receipt.valid)++retained;
        require(retained==512&&!extinct.retiredComponent(1000)&&extinct.retiredComponent(1599)&&!extinct.retireDeliveryDebt,
            "600 sequential closures retain at most512 receipts and evicted stale handles cannot alias newest record");
        passed("six hundred closed native records recycle fixed storage with monotonic tokens and bounded receipts");
        Service entryService;auto& entry=*entryService.impl_;require(entry.enter(),"first native entry owns gate");
        const auto beforeEntry=entry.inspectionEpoch.load();
        require(entryService.invoke(reinterpret_cast<void*>(0x440000))==0,"same-thread nested entry rejected");
        int otherResult=-1;std::thread concurrent([&]{otherResult=entryService.invoke(reinterpret_cast<void*>(0x450000));});concurrent.join();
        require(otherResult==0&&entry.inspectionEpoch.load()==beforeEntry+2,"foreign concurrent entry only cancels scalar inspection epoch");
        require(!entry.initialized&&!entry.ownerState&&!entry.ownerThread&&!entry.incoming&&!entry.terminal,"no pre-initialize non-atomic owner state touched");
        require(!entry.enter(),"nested return cannot release outer entry gate");entry.leave();require(entry.enter(),"outer explicit completion releases gate");entry.leave();
        require(entryService.invoke(nullptr)==0,"normal initialization rejection exits guard");require(entry.enter(),"all normal failure exits release entry gate");entry.leave();
        passed("actual entry gate rejects nested/concurrent calls before initialization and preserves outer ownership");
        Service reasonService;auto& reason=*reasonService.impl_;std::fill_n(reason.nonce.begin(),32,'a');
        for(unsigned n=0;n<=static_cast<unsigned>(Service::Impl::Failure::Count);++n){reason.failure=static_cast<Service::Impl::Failure>(n);reason.failureStatus=UINT32_MAX;
            reason.failureCounts=true;reason.failureCalls=reason.failureReads=SIZE_MAX;
            const auto text=reason.failureText(th::Status::Deadline);require(!text.empty()&&text.size()<128,"finite failure label bound");
            for(unsigned char c:text)require(c>=33&&c<=126&&c!='\"'&&c!='\\',"failure label safe ASCII only");
            thermal_rpc::Output packet{};tw::Json j(packet);reason.envelope(j,1);reason.reject(j,text);
            const std::string_view encoded(packet.bytes,packet.size);require(j.good()&&encoded.find("\"result\":[null,")!=encoded.npos&&encoded.size()<thermal_rpc::outputLimit,"failure keeps existing result[2] envelope");}
        reason.failureCounts=false;reason.failure=Service::Impl::Failure::None;reason.failedProvider(Service::Impl::Failure::HolderPrepare,hn::Status::ObjectUnavailable,3,0);
        require(reason.failureText().find(";calls=3;reads=0")!=std::string_view::npos,"existing provider counters are preserved without another target read");
        reason.failure=Service::Impl::Failure::None;reason.failed(Service::Impl::Failure::ComponentCapture,tc::Status::Identity);
        reason.failed(Service::Impl::Failure::Camera,ca::Status::Context);
        require(reason.failure==Service::Impl::Failure::ComponentCapture&&reason.failureStatus==static_cast<std::uint32_t>(tc::Status::Identity),"first precise native failure survives cleanup callbacks");
        passed("finite native provider reason/status stays ASCII128 and preserves existing result second element");
        reason.failure=Service::Impl::Failure::View;reason.failureStatus=5;reason.failureCounts=false;
        reason.hostCallCounts.reads=14336;reason.hostCallCounts.readsReserved=16384;reason.hostControlCounts.callReads=60000;
        const auto budgetText=reason.failureText(th::Status::Budget);
        require(budgetText.find(";host=11;quota=budget;data=14336/16384;control=60000")!=std::string_view::npos,
            "budget diagnosis must name symbolic cause and report already measured native counters");
        require(reason.failureText(th::Status::FrameChanged).find("quota=budget")==std::string_view::npos,
            "frame change must not be mislabeled budget");
        passed("native Budget reason is named distinctly from FrameChanged with bounded measured counters");
        Service rowService;auto& row=*rowService.impl_;require(row.canClearCell(2177)&&row.emptyGeneration(),"initial row empty");
        row.beginCamera(ca::Action::Stage);require(!row.canClearCell(2177)&&!row.emptyGeneration(),"pre-dispatch Stage intent blocks PP release and generation reset");
        row.finishCamera(ca::Action::Stage,{ca::Status::Verified,0,0,true,true,false});
        require(row.rowPresence&&!row.rowActive&&!row.canClearCell(2177),"weightzero owned row is still a live PP dependency");
        row.finishCamera(ca::Action::Remove,{ca::Status::Postcheck,0,0,true,false,true});
        require(row.rowPresence&&row.cleanupOnly&&!row.canClearCell(2177),"uncertain removal preserves PP and row intent");
        row.finishCamera(ca::Action::Remove,{ca::Status::Verified,0,0,true,true,false});require(row.rowPresence,"contradictory still-owned result cannot release dependency");
        row.finishCamera(ca::Action::Remove,{ca::Status::Verified,0,0,true,false,false});
        require(!row.rowPresence&&!row.rowActive&&row.canClearCell(2177)&&row.emptyGeneration(),"only verified no-owned-row/no-debt Remove releases PP");
        passed("native camera row intent and stagedzero/debt retain PP until exact verified removal");
        row.beginCamera(ca::Action::Stage);row.finishCamera(ca::Action::Stage,{ca::Status::Mode,0,0,false,false,false});
        require(!row.rowPresence&&!row.rowActive,"known prewrite Stage failure cannot create permanent row ownership");
        row.beginCamera(ca::Action::Remove);require(!row.canClearCell(2177),"empty removal proof must complete before its dependency closes");
        row.finishCamera(ca::Action::Remove,{ca::Status::Verified,0,0,false,false,false});require(row.canClearCell(2177),"actual provider's empty-row proof releases PP without a fabricated setter");
        passed("prewrite Stage failure can finish cleanup through native verified empty-row removal");
        Service slotService;auto& slots=*slotService.impl_;auto& source=slots.cells[0];source.held=true;source.acquisition=31;require(mp::project(original,source.descriptor),"slot original descriptor");
        auto& tier=slots.mids[0];tier.occupied=true;tier.configured=true;tier.root=91;tier.index=2049;tier.identity=encoder;
        auto& one=slots.meshes[0];one.occupied=true;one.captured.root={91};const Service::Impl::SlotLease noSlot{};
        require(slots.beginSlotLease(one,0,1,31,original,encoder,false),"native intent before setter");
        require(slots.assignments==1&&source.assignmentRefs==1&&tier.assignmentRefs==1&&!slots.canClearCell(1),"original acquisition cannot clear while mesh may be encoded");
        tier.neutralized=true;require(!slots.canClearCell(2049),"even neutralized encoder ledger retained while restore requires it");tier.neutralized=false;
        slots.finishSlotLease(one.slots[0],noSlot,false,tc::Status::SourceChanged);
        require(!one.slots[0].owned&&!slots.assignments&&!source.assignmentRefs&&!tier.assignmentRefs&&slots.canClearCell(1),"known prewrite rejection rolls back native intent counts");
        require(slots.beginSlotLease(one,0,1,31,original,encoder,false),"second fresh verified attempt");slots.finishSlotLease(one.slots[0],noSlot,false,tc::Status::WriteUncertain);
        require(slots.cleanupOnly&&one.slots[0].owned&&source.assignmentRefs==1&&!slots.canClearCell(1),"applied-unknown setter cannot release original");
        require(!slots.beginSlotLease(one,0,1,32,encoder,original,true)&&!slots.beginSlotLease(one,0,1,31,foreign,original,true),"restore requires exact acquisition and written source");
        tier.neutralized=true;const auto uncertainSlot=one.slots[0];require(slots.beginSlotLease(one,0,1,31,encoder,original,true),"exact cleanup restore allowed after neutralization");
        slots.finishSlotLease(one.slots[0],uncertainSlot,true,tc::Status::Ready);
        require(!slots.assignments&&!source.assignmentRefs&&!tier.assignmentRefs&&slots.canClearCell(1)&&slots.canClearCell(2049),"verified restore alone releases both native dependencies");
        passed("actual slot intent preserves original/MID holds on uncertainty and releases only exact successful restore");
        tier.neutralized=false;auto& two=slots.meshes[1];two.occupied=true;two.captured.root={91};
        require(slots.beginSlotLease(one,0,1,31,original,encoder,false)&&slots.beginSlotLease(two,0,1,31,original,encoder,false),"two meshes share retained original and private root MID");
        require(source.assignmentRefs==2&&tier.assignmentRefs==2&&slots.assignments==2,"two independent slot references counted");
        tier.neutralized=true;const auto firstSlot=one.slots[0];slots.finishSlotLease(one.slots[0],firstSlot,true,tc::Status::Ready);
        require(source.assignmentRefs==1&&tier.assignmentRefs==1&&!slots.canClearCell(1)&&!slots.canClearCell(2049),"first restore cannot release another mesh's dependencies");
        const auto secondSlot=two.slots[0];slots.finishSlotLease(two.slots[0],secondSlot,true,tc::Status::Ready);
        require(!slots.assignments&&slots.canClearCell(1)&&slots.canClearCell(2049),"last verified restore permits exact clear");
        Service fieldsService;auto& fields=*fieldsService.impl_;fields.meshes[0].fields[1].owned=true;require(!fields.emptyGeneration(),"unrestored stencil lease blocks generation reset");
        fields.meshes[0].fields[1].owned=false;require(fields.emptyGeneration(),"verified field release permits empty generation");
        passed("shared native slot references and owned field leases cannot be forgotten by generationEnd");
        for(unsigned at:{1u,2u}){allocationAttempts.store(0);failAllocationAt.store(at);
            require(zonefpv_thermal_rpc(nullptr)==0,"failed native processService/Impl allocation returns zero across C boundary");
            require(!failAllocationAt.load()&&allocationAttempts.load()==at,"failure occurred at exact selected allocation before native owner/binding acquisition");}
        require(zonefpv_thermal_rpc(nullptr)==0,"fresh process service can initialize after pre-authority allocation failures");
        passed("actual exported boundary catches Service and Impl allocation failures without termination or native acquisition");
        // initialize must reject prior-owner mismatch before ensureResident,
        // module resolution, bindings or a single Lua API. The injected Host
        // has no valid platform, so touching it first would return without the
        // required terminal owner-loss state and fail these assertions.
        Service changedState;auto& state=*changedState.impl_;state.ownerState=reinterpret_cast<void*>(0x410000);state.ownerThread=GetCurrentThreadId();
        require(!state.initialize(reinterpret_cast<void*>(0x420000))&&state.terminal,"different genuine state rejected before native/Lua binding");
        Service changedThread;auto& thread=*changedThread.impl_;thread.ownerState=reinterpret_cast<void*>(0x430000);thread.ownerThread=GetCurrentThreadId()+1ull;
        require(!thread.initialize(reinterpret_cast<void*>(0x430000))&&thread.terminal,"different native thread rejected before native/Lua binding");
        passed("changed genuine state/thread fail terminally before any Lua or target binding access");
        Service coldService;auto& cold=*coldService.impl_;using Bootstrap=Service::Impl::Bootstrap;
        for(const auto step:{Bootstrap::Assets,Bootstrap::HolderMetadata,Bootstrap::Materials,Bootstrap::Components,Bootstrap::Camera}){cold.stage=step;require(cold.coldStage(),"metadata stage uses cold inspection");}
        for(const auto step:{Bootstrap::View,Bootstrap::HolderCreate,Bootstrap::HolderFinish,Bootstrap::HolderPrepare,Bootstrap::Complete}){cold.stage=step;require(!cold.coldStage(),"object/holder stages require separate writer path");}
        require(cold.afterAssetsStage()==Bootstrap::HolderMetadata&&cold.afterMetadataStage()==Bootstrap::HolderCreate,"fresh holder requires preflight before real construction");
        cold.holderCreated=true;require(cold.afterMetadataStage()==Bootstrap::HolderFinish,"constructed rooted holder must finalize without another constructor");
        cold.holderFinalized=true;require(cold.afterMetadataStage()==Bootstrap::HolderPrepare,"only finalized holder can prepare cells");
        cold.holderReady=true;require(cold.afterMetadataStage()==Bootstrap::Complete,"verified zero cells complete bootstrap");
        passed("actual bootstrap partitions five metadata stages from construction and retained holder preparation");
        for(unsigned terminalAt=1;terminalAt<=4;++terminalAt)for(const auto terminal:{hn::Status::Ready,hn::Status::WrongContext,hn::Status::ForeignCell}){
            unsigned units=0;const auto result=Service::Impl::prepareHolderBatch([&]{++units;hn::Report report;report.status=units==terminalAt?terminal:hn::Status::Pending;
                report.checkedCells=units*hn::prepareBatchCells;report.calls=3;report.reads=17;return report;});
            require(units==terminalAt&&result.status==terminal&&result.calls==3*units&&result.reads==17*units,"holder batch stops on first Ready/error and reports all unit work");}
        passed("holder bootstrap batches stop immediately on Ready or failed existing unit and aggregate diagnostics");
        unsigned pendingUnits=0;const auto pendingBatch=Service::Impl::prepareHolderBatch([&]{++pendingUnits;hn::Report report;report.status=hn::Status::Pending;report.checkedCells=pendingUnits*hn::prepareBatchCells;return report;});
        require(pendingUnits==4&&pendingBatch.status==hn::Status::Pending&&pendingBatch.checkedCells==1024,"holder batch has exact four-unit bound");
        unsigned rpcBatches=0,cellUnits=0;hn::Report batched;
        do{batched=Service::Impl::prepareHolderBatch([&]{++cellUnits;hn::Report report;report.checkedCells=(std::min)(hn::capacity,static_cast<std::size_t>(cellUnits)*hn::prepareBatchCells);
            report.status=report.checkedCells==hn::capacity?hn::Status::Ready:hn::Status::Pending;return report;});++rpcBatches;}while(batched.status==hn::Status::Pending);
        require(rpcBatches==3&&cellUnits==9&&batched.checkedCells==hn::capacity,"all2177 private cells retained across3 RPC batches");
        passed("four guarded256-cell units per RPC complete2177 initial cells in3 calls without raising Host quotas");
        using Resume=hn::BootstrapResume;using HolderResume=Service::Impl::HolderResume;using Frame=Service::Impl::BootstrapFrame;
        Service resumeService;auto& resume=*resumeService.impl_;resume.generation=4;
        const auto resetResume=[&]{resume.bootstrapWait={};resume.hostDebt=false;resume.cleanupOnly=false;resume.ready=false;
            resume.holderProof.reset();resume.hasReceipt=false;resume.pendingMutation=false;resume.stage=Bootstrap::HolderCreate;};
        const std::array<Resume,7> checkpoints{{Resume::EmptyPreIntent,Resume::ConstructorReturned,Resume::RootDebt,
            Resume::SerialKnown,Resume::SchemaPending,Resume::Preparing,Resume::ReadyUnpublished}};
        for(const auto checkpoint:checkpoints){resetResume();resume.ready=true;resume.holderProof.emplace();
            require(resume.deferBootstrapDeadline(th::Status::Deadline,true,true,5,{checkpoint,64,true}),"known private checkpoint may wait after closed Deadline");
            require(!resume.ready&&!resume.holderProof&&resume.bootstrapWait.pending&&!resume.hostDebt,"Pending cannot retain readiness or invent host debt");
            const auto expected=checkpoint==Resume::EmptyPreIntent||checkpoint==Resume::ConstructorReturned?Bootstrap::HolderCreate:
                checkpoint==Resume::Preparing||checkpoint==Resume::ReadyUnpublished?Bootstrap::HolderPrepare:Bootstrap::HolderFinish;
            require(resume.stage==expected&&!resume.holderReady,"resume routes fresh proof without accepting expired Ready");}
        resetResume();require(resume.deferBootstrapDeadline(th::Status::Deadline,true,true,5,{Resume::ConstructorReturned,0,true})&&resume.holderCreated,
            "known returned allocation remains process-owned even before root finalization");
        resume.endEmptyGeneration(0x10000,0x20000,0x30000);
        require(resume.holderCreated&&!resume.bootstrapWait.pending&&resume.afterAssetsStage()==Bootstrap::Materials,
            "empty flight end preserves the known allocation and never schedules holder preflight or construction again");resume.generation=4;
        passed("bootstrap deadline maps all seven private checkpoints and always discards unpublished readiness and holder proof");
        for(const auto final:{th::Status::Ok,th::Status::Budget,th::Status::FrameChanged,th::Status::ReadFault,th::Status::Reentry,th::Status::Cancelled,th::Status::ClockFault}){
            resetResume();require(!resume.deferBootstrapDeadline(final,true,true,5,{Resume::RootDebt,0,true})&&!resume.bootstrapWait.pending,"only Deadline can defer");}
        for(const HolderResume point:std::array<HolderResume,3>{{{Resume::None,0,false},{Resume::None,0,true},{Resume::ReadyUnpublished,hn::capacity,false}}}){
            resetResume();require(!resume.deferBootstrapDeadline(th::Status::Deadline,true,true,5,point),"unknown constructor serial or committed state cannot defer");}
        resetResume();require(!resume.deferBootstrapDeadline(th::Status::Deadline,false,true,5,{Resume::Preparing,32,true}),"changed entry cannot defer");
        require(!resume.deferBootstrapDeadline(th::Status::Deadline,true,false,5,{Resume::Preparing,32,true}),"changed selected view or stack cannot defer");
        require(!resume.deferBootstrapDeadline(th::Status::Deadline,true,true,0,{Resume::Preparing,32,true}),"missing native frame cannot defer");
        passed("unknown factory or serial outcomes committed bootstrap and every non-Deadline failure reject deferred work");
        for(unsigned debtAt=0;debtAt<9;++debtAt){resetResume();switch(debtAt){case 0:resume.hostDebt=true;break;case 1:resume.cleanupOnly=true;break;
            case 2:resume.hasReceipt=true;break;case 3:resume.pendingMutation=true;break;case 4:resume.rowPresence=true;break;
            case 5:resume.cells[0].debt=true;break;case 6:resume.mids[0].occupied=true;break;case 7:resume.meshes[0].fields[0].owned=true;break;
            default:resume.meshes[0].slots[0].owned=true;break;}
            require(!resume.deferBootstrapDeadline(th::Status::Deadline,true,true,5,{Resume::RootDebt,0,true}),"owned mutable or unknown debt cannot become retryable");
            resume.rowPresence=false;resume.cells[0]={};resume.mids[0]={};resume.meshes[0]={};}
        passed("receipts mutation intents row and field material or retention debt block bootstrap resumption");
        resetResume();require(resume.deferBootstrapDeadline(th::Status::Deadline,true,true,5,{Resume::Preparing,32,true}),"initial frame wait");
        for(unsigned n=0;n<20;++n)require(resume.bootstrapFrame({5,GetCurrentThreadId()})==Frame::Wait,"same frame stays inert Pending");
        require(resume.bootstrapWait.total==1&&resume.bootstrapWait.stalled==1,"same frame wait does not spend a new retry");
        require(!resume.deferBootstrapDeadline(th::Status::Deadline,true,true,5,{Resume::Preparing,32,true}),"one deferred attempt per native frame");
        require(resume.bootstrapFrame({4,GetCurrentThreadId()})==Frame::Reject&&resume.bootstrapFrame({6,GetCurrentThreadId()+1ull})==Frame::Reject,"regressed frame and foreign thread rejected");
        ++resume.generation;require(resume.bootstrapFrame({6,GetCurrentThreadId()})==Frame::Reject,"different generation cannot adopt wait");--resume.generation;
        require(resume.bootstrapFrame({6,GetCurrentThreadId()})==Frame::Proceed&&!resume.bootstrapWait.pending,"later native frame permits fresh entry only");
        passed("same-frame waiting is inert and exact native generation thread and monotonic frame bind each retry");
        resetResume();for(unsigned n=1;n<=Service::Impl::maximumBootstrapStalls;++n){
            require(resume.deferBootstrapDeadline(th::Status::Deadline,true,true,n,{Resume::Preparing,32,true}),"bounded unchanged checkpoint retry");
            require(resume.bootstrapFrame({n+1,GetCurrentThreadId()})==Frame::Proceed,"new frame before retry");}
        require(!resume.deferBootstrapDeadline(th::Status::Deadline,true,true,4,{Resume::Preparing,32,true}),"unchanged checkpoint has finite retry bound");
        resetResume();for(unsigned n=1;n<=Service::Impl::maximumBootstrapDeadlines;++n){
            require(resume.deferBootstrapDeadline(th::Status::Deadline,true,true,n,{Resume::Preparing,n*32,true}),"bounded advancing checkpoint retry");
            require(resume.bootstrapFrame({n+1,GetCurrentThreadId()})==Frame::Proceed,"later frame before advancing retry");}
        require(!resume.deferBootstrapDeadline(th::Status::Deadline,true,true,9,{Resume::Preparing,300,true}),"whole bootstrap deadline bound remains finite despite progress");
        passed("three no-progress deferrals and eight total deferrals bound bootstrap recovery without changing Host caps");
        BootstrapClock clock;th::Limits deadlineLimits;deadlineLimits.callNanoseconds=16000000;deadlineLimits.frameNanoseconds=16000000;
        th::Host deadlineHost({&clock,&BootstrapClock::acquire,&BootstrapClock::release,&BootstrapClock::thread,&BootstrapClock::time},
            {&clock,&BootstrapClock::sample},deadlineLimits);
        require(deadlineHost.ensureResident()==th::Status::Ok,"actual isolated Host acquired");
        const auto deadlineOwner=deadlineHost.attachOwner(reinterpret_cast<void*>(0x710000));require(static_cast<bool>(deadlineOwner),"actual Host owner");
        auto expired=deadlineHost.beginCall(deadlineOwner,reinterpret_cast<void*>(0x710000),{&clock,&BootstrapClock::read,&BootstrapClock::thread});require(static_cast<bool>(expired),"actual Host call");
        th::EpochView expiredContext{};{auto proofPhase=expired.reserve(1);require(static_cast<bool>(proofPhase),"actual phase for unpublished snapshot");expiredContext=proofPhase.context();}
        resetResume();resume.ready=true;resume.holderProof.emplace();clock.now+=16000001;
        const auto expiredStatus=expired.finish();require(expiredStatus==th::Status::Deadline&&expiredContext.epoch->load()!=expiredContext.expectedEpoch,"actual deadline revokes old epoch");
        resetExtinct();require(extinct.stageFieldRetirement(deadMesh,extinctMemory.proof)&&extinctionRaw(),"stage extinction around actual expired Host result");
        require(!extinct.commitFieldRetirement(expiredStatus==th::Status::Ok,17)&&extinct.fieldOwnership(deadMesh)==3,
            "actual Host Deadline cannot commit even an unchanged extinct weak slot");
        passed("actual Host deadline prevents staged extinction acknowledgment from clearing owned fields");
        Service deadlineReplyService;auto& deadlineReply=*deadlineReplyService.impl_;
        deadlineReply.nonce.fill('a');deadlineReply.failed(Service::Impl::Failure::View,cv::Status::WrongContext);
        auto& heldDeadlineMesh=deadlineReply.meshes[0];heldDeadlineMesh.occupied=true;
        heldDeadlineMesh.fields[0]={true,true,0,1};heldDeadlineMesh.fields[1]={true,true,18,241};
        const auto heldDeadlineFields=heldDeadlineMesh.fields;
        const auto hostReply=[&](std::string_view tail,th::Status status){
            const std::string request="ZTW1 "+std::string(32,'a')+" 2 epoch gen "+std::string(tail);
            tw::Request parsed;require(parsed.parse(request),"parse actual release rejection request");
            thermal_rpc::Output output{};tw::Json json(output);deadlineReply.envelope(json,2);
            require(deadlineReply.rejectHost(json,parsed,status),"serialize actual native Host rejection");
            require(Service::Impl::sameFields(heldDeadlineFields,heldDeadlineMesh.fields)&&!heldDeadlineMesh.released,
                "retry reply never releases original owned fields");
            return std::string(output.bytes,output.size);
        };
        const auto envelopePrefix="{\"nonce\":\""+std::string(32,'a')+"\",\"seq\":2,\"result\":[";
        for(const auto request:{"componentFields 10000 20000 30000 c0000000000000001 release 0",
                "componentFieldsBatch 10000 20000 30000 release 0 1 c0000000000000001"}){
            require(hostReply(request,expiredStatus)==envelopePrefix+"false,\"view:status=3;host=12\"]}",
                "actual expired Host emits exact two-value false Deadline expected by authenticated Lua retry");
            for(unsigned status=0;status<=static_cast<unsigned>(th::Status::Quarantined);++status){
                if(status==static_cast<unsigned>(th::Status::Deadline))continue;
                require(hostReply(request,static_cast<th::Status>(status)).find(envelopePrefix+"null,")==0,
                    "non-Deadline cannot mint release retry hint");
            }
        }
        for(const auto request:{"componentFields 10000 20000 30000 c0000000000000001 arm 241",
                "componentFields 10000 20000 30000 c0000000000000001 refresh 241",
                "componentFields 10000 20000 30000 c0000000000000001 release 241",
                "componentFields 10000 20000 30000 c0000000000000001 release",
                "componentFieldsBatch 10000 20000 30000 arm 241 1 c0000000000000001",
                "componentFieldsBatch 10000 20000 30000 release 241 1 c0000000000000001",
                "componentSettleExtinct 10000 20000 30000 c0000000000000001",
                "camera 10000 20000 30000 remove o0000000000000001 0"})
            require(hostReply(request,expiredStatus).find(envelopePrefix+"null,")==0,
                "ordinary write malformed release and other cleanup Deadline remain non-retry rejections");
        passed("actual Host Deadline release JSON matches authenticated Lua retry without relinquishing identity or field debt");
        const auto samplesAfterExpiry=clock.samples;
        require(resume.deferBootstrapDeadline(expiredStatus,true,true,clock.frame,{Resume::ReadyUnpublished,hn::capacity,true}),"expired successful snapshot deferred");
        thermal_rpc::Output pendingOutput{};tw::Json pendingJson(pendingOutput);resume.pending(pendingJson);
        const std::string_view pendingText(pendingOutput.bytes,pendingOutput.size);
        require(!resume.ready&&!resume.holderProof&&pendingText.find("Pending")!=pendingText.npos&&pendingText.find("ready")==pendingText.npos&&clock.samples==samplesAfterExpiry,"expired Ready only serializes inert Pending without Host/provider work");
        th::NativeFrame waiting{};const auto readsBeforeWait=clock.rawReads;
        require(th::sampleFrameCounter(nullptr,0x140000000,{&clock,&BootstrapClock::read,&BootstrapClock::thread},waiting)&&resume.bootstrapFrame(waiting)==Frame::Wait&&clock.rawReads==readsBeforeWait+1,"wait uses one actual raw native-frame sample");
        ++clock.frame;++clock.now;require(th::sampleFrameCounter(nullptr,0x140000000,{&clock,&BootstrapClock::read,&BootstrapClock::thread},waiting)&&resume.bootstrapFrame(waiting)==Frame::Proceed,"later real frame sampled");
        auto fresh=deadlineHost.beginCall(deadlineOwner,reinterpret_cast<void*>(0x710000),{&clock,&BootstrapClock::read,&BootstrapClock::thread});require(static_cast<bool>(fresh),"later frame has fresh actual Host call");
        {auto freshPhase=fresh.reserve(1);const auto freshContext=freshPhase.context();require(freshContext.expectedEpoch!=expiredContext.expectedEpoch&&freshContext.epoch->load()==freshContext.expectedEpoch,"new proof cannot reuse expired epoch");}
        require(fresh.finish()==th::Status::Ok,"fresh real Host phase closes within unchanged deadline");
        passed("actual Host expiry after unpublished Ready revokes old context and defers to a separately scoped later-frame proof");
        cold.inspectionID=7;cold.inspectionEpoch.store(7);cold.objects.epoch=&cold.inspectionEpoch;cold.objects.expectedEpoch=7;cold.objects.expectedThread=GetCurrentThreadId();
        require(cold.coldInspectionCurrent(),"exact native inspection scope admitted");
        cold.objects.epoch=&epoch;require(!cold.coldInspectionCurrent(),"foreign epoch cannot adopt cold cache");cold.objects.epoch=&cold.inspectionEpoch;
        cold.objects.expectedEpoch=8;require(!cold.coldInspectionCurrent(),"wrong inspection ID rejected");cold.objects.expectedEpoch=7;
        ++cold.objects.expectedThread;require(!cold.coldInspectionCurrent(),"foreign native thread rejected");cold.objects.expectedThread=GetCurrentThreadId();
        cold.phase=reinterpret_cast<th::Phase*>(1);require(!cold.coldInspectionCurrent(),"writer phase cannot overlap inspection");cold.phase=nullptr;
        cold.inspectionEpoch.fetch_add(1);require(!cold.coldInspectionCurrent(),"nested entry cancels inspection");cold.inspectionEpoch.store(7);
        passed("actual cold scope rejects foreign epoch/ID/thread, writer overlap and reentry revocation");
        Service preparedService;auto& prepared=*preparedService.impl_;
        prepared.sequence=41;prepared.generation=9;prepared.inspectionEpoch.store(17);
        prepared.entryView.sequence=41;prepared.entryView.generation=9;prepared.entryView.thread=GetCurrentThreadId();
        prepared.entryView.inspection=17;prepared.entryView.snapshot=prepared.selected;
        require(!prepared.preparedScopeCurrent(),"unminted private closure rejected");prepared.entryView.valid=true;
        require(prepared.preparedScopeCurrent(),"exact same-entry closure admitted");
        ++prepared.sequence;require(!prepared.preparedScopeCurrent(),"next RPC cannot reuse closure");--prepared.sequence;
        ++prepared.generation;require(!prepared.preparedScopeCurrent(),"next generation cannot reuse closure");--prepared.generation;
        ++prepared.entryView.thread;require(!prepared.preparedScopeCurrent(),"foreign thread cannot reuse closure");--prepared.entryView.thread;
        prepared.inspectionEpoch.fetch_add(1);require(!prepared.preparedScopeCurrent(),"nested entry cancels closure");prepared.inspectionEpoch.store(17);
        prepared.selected.currentTarget=0x100000;require(!prepared.preparedScopeCurrent(),"selected target drift invalidates closure");prepared.selected.currentTarget=0;
        const auto changedSelection=[&]{prepared.selected.currentTarget=0x100000;};changedSelection();
        require(!prepared.deferBootstrapDeadline(th::Status::Deadline,prepared.preparedScopeCurrent(),true,5,{Resume::RootDebt,0,true})&&
            !prepared.bootstrapWait.pending,"callback-changing selection cannot turn Deadline into Pending");prepared.selected.currentTarget=0;
        prepared.inspectionEpoch.fetch_add(1);
        require(!prepared.deferBootstrapDeadline(th::Status::Deadline,prepared.preparedScopeCurrent(),true,5,{Resume::RootDebt,0,true})&&
            !prepared.bootstrapWait.pending,"callback-changing inspection scope cannot defer work");prepared.inspectionEpoch.store(17);
        prepared.entryView.valid=false;require(!prepared.preparedScopeCurrent(),"entry end expires closure");
        passed("private prepared view is bound to native entry, sequence, generation, thread, inspection epoch and exact selection");
        cold.viewReady=true;cold.hostDebt=true;cold.cells[9].debt=true;cold.quarantineCold();
        require(cold.terminal&&!cold.viewReady&&!cold.coldInspectionCurrent()&&cold.hostDebt&&cold.cells[9].debt,"failed closing proof quarantines all tentative metadata without discarding ownership debt");
        passed("cold closing failure revokes future authority and preserves native ownership/debt");
        std::cout<<"PASS all "<<groups<<" actual native Service ledger/protocol contracts\n";
    }
};
}
int main(){try{zonefpv::thermal_runtime::TestAccess::run();return 0;}catch(const std::exception& e){std::cerr<<"FAIL "<<e.what()<<'\n';return 1;}}
