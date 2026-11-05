#include "native_thermal_service.h"
#include "native_thermal_wire.h"
#include "native_thermal_host.h"
#include "native_thermal_identity.h"
#include "native_thermal_materials.h"
#include "native_thermal_components.h"
#include "native_thermal_camera.h"
#include "native_thermal_anchors.h"
#include "native_thermal_init_status.h"
#include "native-proof/archive_reclaim.h"
#include "../tools/thermal-material/prototype/native/native_camera_view_provider.h"
#include "../tools/thermal-material/prototype/native/native_camera_stack_attestation.h"
#include "../tools/thermal-material/prototype/native/native_lua_probe_binding.h"
#include <bcrypt.h>
#include <psapi.h>
#include <string>
#pragma comment(lib,"bcrypt.lib")
#pragma comment(lib,"psapi.lib")

namespace zonefpv::thermal_runtime {
namespace cr=camera_reflection;namespace cp=camera_prototype;namespace cv=camera_view;
namespace hn=holder_native;namespace mp=material_pool_port;namespace tm=thermal_materials;
namespace tc=thermal_components;namespace ca=thermal_camera;namespace th=thermal_host;
namespace tw=thermal_wire;namespace ti=thermal_identity;namespace ar=thermal_archive_reclaim;
using Address=cr::Address;
namespace {
// Historical Lua reflection/schema compatibility ID, not executable identity.
// Actual binary authority remains the private exact PE/code/type bindings.
constexpr std::string_view profile="game-2.0.6-ue4ss-d7e7826d";
bool supported(unsigned mode)noexcept{return mode==3||mode==4||mode==5||mode==6||mode==7||mode==8||mode==9||mode==11||mode==13||mode==14||mode==15;}
bool executable(void*,Address module,Address at,std::size_t size){
    if(!size||size>32||at>UINT64_MAX-size)return false;
    MEMORY_BASIC_INFORMATION page{};
    if(VirtualQuery(reinterpret_cast<const void*>(at),&page,sizeof(page))!=sizeof(page)||page.State!=MEM_COMMIT||
       page.Type!=MEM_IMAGE||reinterpret_cast<Address>(page.AllocationBase)!=module||page.Protect&(PAGE_GUARD|PAGE_NOACCESS))return false;
    const auto access=page.Protect&255u;const auto start=reinterpret_cast<Address>(page.BaseAddress);
    return (access==PAGE_EXECUTE||access==PAGE_EXECUTE_READ||access==PAGE_EXECUTE_READWRITE||access==PAGE_EXECUTE_WRITECOPY)&&
        start<=at&&page.RegionSize>=size&&at-start<=page.RegionSize-size;
}
enum class ResourceUse {ReadOnly,BoundedThermal,GenericAllocation};
constexpr std::uint64_t resourceFloor(ResourceUse use){return use==ResourceUse::ReadOnly?256:use==ResourceUse::BoundedThermal?512:2048;}
bool resourceValues(ResourceUse use,std::uint64_t ram,std::uint64_t commit,std::int32_t maximum,std::int32_t used){
    const bool physical=ram>=256ull*1024*1024||(use!=ResourceUse::GenericAllocation&&commit>=2048ull*1024*1024);
    const bool objects=maximum>=65536&&maximum<=32000000&&used>=0&&used<=maximum&&
        (use==ResourceUse::GenericAllocation?static_cast<std::uint64_t>(used)*5<static_cast<std::uint64_t>(maximum)*4:
            static_cast<std::uint64_t>(used)*100<static_cast<std::uint64_t>(maximum)*97&&
                (use!=ResourceUse::BoundedThermal||maximum-used>=32768));
    return physical&&commit>=resourceFloor(use)*1024*1024&&maximum>=65536&&maximum<=32000000&&
        objects;
}
bool resourceObjects(cr::Memory memory,Address game,std::int32_t& maximum,std::int32_t& used,bool updated=false){
    // Same pinned GUObjectArray initializer/layout as native_resources.h.
    constexpr std::array<unsigned char,24> resourceProfile{{0x56,0x53,0x48,0x83,0xec,0x28,0x44,0x89,0xc3,0x89,0xce,0x89,0x15,0x23,0x2e,0xfb,0x06,0x31,0xc0,0x85,0xd2,0x0f,0x9f,0xc0}};
    constexpr std::array<unsigned char,24> updatedResourceProfile{{0x56,0x53,0x48,0x83,0xec,0x28,0x44,0x89,0xc3,0x89,0xce,0x89,0x15,0x55,0x22,0x66,0x06,0x31,0xc0,0x85,0xd2,0x0f,0x9f,0xc0}};
    std::array<unsigned char,24> observed{};
    struct Objects {Address chunks=0,preallocated=0;std::int32_t maximum=0,used=0,maxChunks=0,numChunks=0;}objects{};
    if(!cp::pointer(game)||!cr::rawRead(memory,game+(updated?0x3a72722:0x3133a94),observed)||observed!=(updated?updatedResourceProfile:resourceProfile)||
        !cr::rawRead(memory,game+(updated?thermal_updated::objectChunks:0xa0e68d0),objects)||!cp::pointer(objects.chunks)||objects.maxChunks<1||objects.maxChunks>512||
        objects.numChunks<1||objects.numChunks>objects.maxChunks||objects.maximum<65536||objects.maximum>32000000||
        objects.used<0||objects.used>objects.maximum||objects.maximum>objects.maxChunks*65536||objects.used>objects.numChunks*65536)return false;
    maximum=objects.maximum;used=objects.used;return true;
}
bool fixedCompositor(const tw::Request& r){return r.count==16&&r.at(5)=="materialCreateAndHold"&&r.at(9)=="2177"&&
    r.at(10)=="compositor"&&r.at(11)=="-"&&r.at(12)=="-"&&r.at(13)=="-";}
bool resources(ResourceUse use,Address game,cr::Memory resourceMemory={nullptr,&cr::windowsRead,&cr::windowsThread},bool updated=false){
    MEMORYSTATUSEX memory{};memory.dwLength=sizeof(memory);PERFORMANCE_INFORMATION info{};info.cb=sizeof(info);
    if(!GlobalMemoryStatusEx(&memory)||!GetPerformanceInfo(&info,sizeof(info))||!info.PageSize||info.CommitLimit<info.CommitTotal)return false;
    const auto remaining=info.CommitLimit-info.CommitTotal;
    std::int32_t maximum=0,used=0;
    return remaining<=UINT64_MAX/info.PageSize&&resourceObjects(resourceMemory,game,maximum,used,updated)&&
        resourceValues(use,memory.ullAvailPhys,static_cast<std::uint64_t>(remaining)*info.PageSize,maximum,used);
}
template<std::size_t N>bool tokenText(std::string_view s,mp::Text<N>& out){return out.assign(s)&&s.find(' ')==s.npos;}
void identity(tw::Json& j,const mp::Identity4& id,std::string_view object={}){
    j.raw("{\"address\":").number(id.address).raw(",\"class\":").number(id.klass).raw(",\"name\":").text(id.name.view()).raw(",\"serial\":").number(id.serial);
    if(!object.empty())j.raw(",\"object\":").text(object);j.raw("}");
}
void descriptor(tw::Json& j,const mp::Descriptor& d,std::string_view object={}){
    j.raw("{\"key\":").text(d.key.view()).raw(",\"identity\":");identity(j,d.identity,object);
    if(!object.empty())j.raw(",\"object\":").text(object);j.raw("}");
}
void proof(tw::Json& j,const mp::RawProof& p){
    j.raw("{\"verified\":").boolean(p.verified).raw(",\"current\":").boolean(p.current).raw(",\"private\":").boolean(p.privateHolder)
        .raw(",\"rootOwned\":").boolean(p.rootOwned).raw(",\"transient\":").boolean(p.transient).raw(",\"schema\":").number(p.schema)
        .raw(",\"capacity\":").number(p.capacity).raw(",\"holderClass\":").text(p.holderClass.view()).raw(",\"property\":").text(p.property.view())
        .raw(",\"arrayClass\":").text(p.arrayClass.view()).raw(",\"innerClass\":").text(p.innerClass.view()).raw(",\"holderKey\":").text(p.token.holderKey.view())
        .raw(",\"generation\":").text(p.token.generation.view()).raw(",\"rootLease\":").text(p.token.rootLease.view()).raw(",\"identity\":");identity(j,p.token.identity);j.raw("}");
}
tc::Field field(std::string_view s,bool& ok){ok=true;if(s=="bRenderCustomDepth")return tc::Field::RenderCustomDepth;
    if(s=="CustomDepthStencilValue")return tc::Field::StencilValue;if(s=="CustomDepthStencilWriteMask")return tc::Field::StencilWriteMask;
    ok=false;return tc::Field::RenderCustomDepth;
}
}

struct Service::Impl {
    std::atomic_flag entryBusy=ATOMIC_FLAG_INIT;std::atomic<bool> recoveryReentryPoison{false};
    th::Host& host=th::processHost();th::Owner owner{};void* incoming=nullptr;void* ownerState=nullptr;std::uint64_t ownerThread=0;
    Address game=0,runtime=0;lua_string_boundary::Api lua{};hn::Bindings bindings{};cv::Bindings viewBindings{};
    std::unique_ptr<cv::Provider> view;std::unique_ptr<hn::Provider> holder;std::unique_ptr<mp::Port> pool;
    std::unique_ptr<tm::Factory> materials;std::unique_ptr<tc::Provider> components;std::unique_ptr<ca::Provider> camera;
    std::unique_ptr<thermal_anchors::Provider> anchors;bool anchorAdvanced=false;
    cr::Memory route{};th::Phase* phase=nullptr;cr::Context objects{};cv::Snapshot selected{};
    std::atomic<std::uint64_t> inspectionEpoch{1};std::uint64_t inspectionID=0;
    // Minted only by this incoming native entry's complete selected-view
    // proof. It cannot be supplied by the wire or survive another entry.
    struct EntryView {bool valid=false;std::uint64_t sequence=0,generation=0,thread=0,inspection=0;
        cv::Snapshot snapshot{};camera_stack::Observation stack{};};
    EntryView entryView{};
    std::size_t preparedViewReads=0;bool coldRawView=false;
    std::array<char,33> nonce{};std::uint64_t sequence=0,generation=0,generationSequence=0,handleSequence=0;
    mp::Text<64> generationName{},scopeName{};bool initialized=false,terminal=false,cleanupOnly=false,viewReady=false,ready=false,rowActive=false,rowPresence=false;
    // Scalar acknowledgement only: lost delivery must not make an already
    // empty generation look live. This never renews native scope.
    struct Ended {bool valid=false;mp::Text<64> scope{},generation{};Address camera=0,actor=0,world=0;std::size_t quarantined=0;};
    Ended ended{};
    struct GenerationEnd {bool pending=false;std::uint64_t sequence=0,generation=0;Ended tuple{};};
    GenerationEnd generationEnd{};
    enum class Bootstrap {View,Assets,HolderMetadata,Materials,Components,Camera,HolderCreate,HolderFinish,HolderPrepare,Complete};
    Bootstrap stage=Bootstrap::View;std::size_t progress=0,materialStep=0;bool holderCreated=false,holderFinalized=false,holderReady=false,hostDebt=false;
    struct HolderResume {hn::BootstrapResume state=hn::BootstrapResume::None;std::size_t cursor=0;bool permitted=false;};
    // No epoch, UObject capability or authority survives a deadline. This is
    // only a bounded scheduling checkpoint for the same private bootstrap.
    struct BootstrapWait {bool pending=false;std::uint64_t frame=0,generation=0;HolderResume point{};unsigned total=0,stalled=0;};
    BootstrapWait bootstrapWait{};
    unsigned assetWaits=0;
    static constexpr unsigned maximumBootstrapDeadlines=8,maximumBootstrapStalls=3;
    cp::Identity parentPP{},parentEncoder{};std::optional<mp::RawProof> holderProof{};
    tm::AssetQualification ppQualification{},encoderQualification{};
    struct Object {bool occupied=false;std::uint64_t id=0;cp::Identity identity{};};
    std::array<Object,4096> objectsLedger{};
    struct FieldLease {bool captured=false,owned=false;std::int32_t original=0,written=0;};
    struct SlotLease {bool owned=false;std::uint32_t index=0;std::uint64_t acquisition=0;cp::Identity original{},written{};};
    struct Mesh {bool occupied=false;std::uint64_t handle=0;tc::Capture captured{};std::array<FieldLease,3> fields{};std::array<SlotLease,128> slots{};bool released=false;std::uint64_t fieldMutationSequence=0;};
    std::array<Mesh,512> meshes{};
    enum CleanupCause : unsigned {OtherCleanup=1,FieldCleanup=2};
    unsigned cleanupCauses=0,mutationKinds=0;std::uint64_t cleanupRevision=0;
    struct FieldDebtKey {bool valid=false;std::uint64_t handle=0,token=0,generation=0;};
    std::array<FieldDebtKey,512> fieldRecoveryDebt{};
    struct FieldRecoveryAck {bool valid=false;std::uint64_t sequence=0,generation=0,revision=0,inspection=0,thread=0;
        mp::Text<64> scope{},name{};cv::Snapshot snapshot{};std::array<FieldDebtKey,3> keys{};std::size_t count=0;};
    FieldRecoveryAck fieldRecoveryAck{};
    struct CaptureItem {tc::Capture captured{};bool created=false,newMesh=false;Mesh* mesh=nullptr;
        std::uint64_t handle=0;std::array<std::uint64_t,3> objects{};};
    struct CaptureObject {Object* target=nullptr;Object value{};};
    std::array<CaptureItem,4> captureItems{};std::size_t captureCount=0;
    std::array<CaptureObject,12> captureObjects{};std::size_t captureObjectCount=0;
    std::uint64_t captureSequence=0,captureGeneration=0;mp::Text<64> captureScope{},captureName{};
    // A terminal field-only handoff preserves debt rather than pretending to
    // restore a departed object. No saved pointer is queried by this ledger.
    struct QuarantinedFields {bool valid=false;std::uint64_t handle=0,generation=0;mp::Text<64> scope{},name{};
        tc::Capture captured{};cp::Identity player{};std::array<FieldLease,3> fields{};};
    std::array<QuarantinedFields,512> quarantinedFields{},pendingQuarantine{};std::size_t quarantinedCount=0,pendingQuarantineCount=0;
    std::uint64_t archiveRevision=0,archiveReclaimedTotal=0;std::size_t archiveCursor=0;
    struct QuarantineDiagnostic {bool requested=false;const char* stage="not_entered";const char* closure="not_checked";};
    QuarantineDiagnostic quarantineDiagnostic{};
    std::size_t ownedFieldMeshes()const noexcept{
        std::size_t n=0;for(const auto& mesh:meshes)if(fieldOwnership(mesh))++n;return n;
    }
    bool canOwnFields(const Mesh& mesh)const noexcept{
        if(quarantinedCount>quarantinedFields.size())return false;
        if(fieldOwnership(mesh))return true;
        return ownedFieldMeshes()<quarantinedFields.size()-quarantinedCount;
    }
    std::string fieldCapacityReason()const{
        return "native archive capacity reserved;archived="+std::to_string(quarantinedCount)+";active_owned="+std::to_string(ownedFieldMeshes());
    }
    bool quarantineBlocked(const char* reason)noexcept{quarantineDiagnostic.stage=reason;return false;}
    std::string quarantineFailure(std::string_view reason)const{
        if(!quarantineDiagnostic.requested)return std::string(reason);
        return "quarantine stage="+std::string(quarantineDiagnostic.stage)+";archived="+std::to_string(quarantinedCount)+
            ";active_owned="+std::to_string(ownedFieldMeshes())+";reclaimed="+std::to_string(archiveReclaimedTotal)+
            ";closure="+quarantineDiagnostic.closure+";"+std::string(reason.substr(0,64));
    }
    struct ArchiveReclaimRequest {
        bool entered=false,reclaimed=false;std::size_t count=0,index=0;
        std::uint64_t revision=0,sequence=0,generation=0,thread=0;
        mp::Text<64> scope{},name{};cv::Snapshot selected{};QuarantinedFields original{};
        ar::Pending<QuarantinedFields> witness{};
    } archiveReclaim{};
    static bool sameArchive(const QuarantinedFields& a,const QuarantinedFields& b)noexcept{
        const auto& x=a.captured;const auto& y=b.captured;
        return a.valid==b.valid&&a.handle==b.handle&&a.generation==b.generation&&
            a.scope.view()==b.scope.view()&&a.name.view()==b.name.view()&&a.player==b.player&&
            x.status==y.status&&x.token.value==y.token.value&&x.root.value==y.root.value&&
            x.component==y.component&&x.actor==y.actor&&x.rootComponent==y.rootComponent&&x.world==y.world&&
            sameFields(a.fields,b.fields);
    }
    bool stageArchiveReclaim(cr::Memory memory){
        if(archiveReclaim.entered||terminal||!generation||quarantinedCount>quarantinedFields.size()||
            archiveRevision==UINT64_MAX||!preparedScopeCurrent()||!passive())return false;
        const auto index=quarantinedCount?archiveCursor%quarantinedCount:0;
        archiveReclaim.entered=true;archiveReclaim.count=quarantinedCount;archiveReclaim.index=index;
        archiveReclaim.revision=archiveRevision;archiveReclaim.sequence=sequence;archiveReclaim.generation=generation;
        archiveReclaim.thread=GetCurrentThreadId();archiveReclaim.scope=scopeName;archiveReclaim.name=generationName;
        archiveReclaim.selected=selected;
        if(!quarantinedCount)return true;
        archiveReclaim.original=quarantinedFields[index];
        archiveReclaim.witness=ar::stage(quarantinedFields,quarantinedCount,archiveRevision,index,
            ar::RegistryCells{bindings.reflection().objectCount(),bindings.reflection().objectChunks()},memory,
            [this]()noexcept{return preparedScopeCurrent()&&passive()&&!recoveryReentryPoison.load(std::memory_order_acquire);});
        return true;
    }
    bool commitArchiveReclaim(bool closed,std::uint64_t closingEpoch,cr::Memory memory){
        auto& request=archiveReclaim;
        const auto current=[&]()noexcept{
            return closed&&request.entered&&!terminal&&!phase&&!inspectionID&&
                !recoveryReentryPoison.load(std::memory_order_acquire)&&
                request.sequence==sequence&&request.generation==generation&&
                request.thread==GetCurrentThreadId()&&closingEpoch==inspectionEpoch.load(std::memory_order_acquire)&&
                request.scope.view()==scopeName.view()&&request.name.view()==generationName.view()&&
                cv::same(request.selected,selected)&&cv::same(entryView.snapshot,selected);
        };
        if(!current()||request.count!=quarantinedCount||request.revision!=archiveRevision)return false;
        if(!request.count)return true;
        if(request.index>=quarantinedCount||!sameArchive(quarantinedFields[request.index],request.original))return false;
        if(request.witness.valid){
            request.reclaimed=ar::commit(quarantinedFields,quarantinedCount,archiveRevision,archiveCursor,
                request.witness,memory,&sameArchive,current);
            if(request.reclaimed){++archiveReclaimedTotal;return true;}
            // Unstable/uncertain old-slot evidence retains the complete journal.
            if(!current()||request.count!=quarantinedCount||request.revision!=archiveRevision||
                !sameArchive(quarantinedFields[request.index],request.original))return false;
        }
        archiveCursor=(request.index+1)%quarantinedCount;return true;
    }

    struct FieldRetirement {bool pending=false;Mesh* mesh=nullptr;std::uint64_t handle=0,sequence=0,generation=0;
        std::array<FieldLease,3> fields{};tc::ExtinctionProof proof{};};
    FieldRetirement fieldRetirement{};
    std::array<FieldRetirement,3> batchFieldRetirements{};std::size_t batchFieldCount=0,batchConsumed=0;
    struct RetiredComponent {bool valid=false;std::uint64_t handle=0,generation=0;mp::Text<64> scope{},name{};
        tc::Capture captured{};cp::Identity player{};};
    struct ComponentRetirement {bool pending=false;Mesh* mesh=nullptr;std::uint64_t sequence=0;RetiredComponent receipt{};
        std::array<FieldLease,3> fields{};};
    ComponentRetirement componentRetirement{};std::array<RetiredComponent,512> retiredComponents{};std::size_t retiredCursor=0;
    std::array<ComponentRetirement,3> batchComponentRetirements{};std::size_t batchComponentCount=0;
    std::uint64_t retireDeliveryHandle=0,retireDeliveryDebt=0;
    struct Material {bool occupied=false,configured=false,compositor=false;std::uint64_t handle=0,root=0,acquisition=0;
        std::size_t index=0,step=0;tm::Tier tier=tm::Tier::Skin;tm::Handle native{};cp::Identity identity{};mp::Descriptor descriptor{};mp::Text<64> ticket{};bool neutralized=false;std::uint32_t assignmentRefs=0;};
    std::array<Material,129> mids{};
    struct Cell {bool held=false,debt=false;std::uint64_t acquisition=0,root=0;mp::Descriptor descriptor{};mp::Text<64> ticket{};std::uint32_t assignmentRefs=0;};
    std::array<Cell,2177> cells{};std::uint64_t acquisitionSequence=0;std::uint32_t assignments=0;
    mp::Receipt pendingReceipt{};bool hasReceipt=false,pendingMutation=false;
    enum class Failure : unsigned {None,Operation,Host,View,ViewChanged,NativeThread,Assets,HolderCreate,HolderPrepare,
        MaterialPrepare,ComponentPrepare,CameraPrepare,Pool,MaterialCreate,MaterialConfigure,Neutralize,
        ComponentCapture,ComponentCurrent,ComponentRead,ComponentInvoke,ComponentField,ComponentMaterial,Camera,Count};
    Failure failure=Failure::None;std::uint32_t failureStatus=0;std::array<char,128> failureBuffer{};
    bool failureCounts=false;std::size_t failureCalls=0,failureReads=0;
    th::Counts hostCallCounts{};th::ControlCounts hostControlCounts{};
#ifdef ZFPV_THERMAL_SERVICE_TEST
    void* testCellUser=nullptr;bool(*testCellVerifier)(void*,std::size_t,std::uint64_t)=nullptr;
#endif

    bool enter()noexcept{
        if(!entryBusy.test_and_set(std::memory_order_acquire))return true;
        // No owner/binding/Lua fields are touched by a concurrent/nested entry.
        // Revoke the active writer Call or cold inspection, retaining outer
        // busy ownership until its genuine native/Lua boundary has completed.
        recoveryReentryPoison.store(true,std::memory_order_release);
        host.reentryObserved();inspectionEpoch.fetch_add(1,std::memory_order_acq_rel);return false;
    }
    void leave()noexcept{entryBusy.clear(std::memory_order_release);}
    void failed(Failure source,std::uint32_t status)noexcept{if(failure==Failure::None){failure=source;failureStatus=status;}}
    template<class T>void failed(Failure source,T status)noexcept{failed(source,static_cast<std::uint32_t>(status));}
    template<class T>void failedProvider(Failure source,T status,std::size_t calls,std::size_t reads)noexcept{
        failed(source,status);if(failure==source){failureCounts=true;failureCalls=calls;failureReads=reads;}}
    std::string_view failureText(th::Status hostStatus=th::Status::Ok)noexcept{
        constexpr std::array<const char*,static_cast<unsigned>(Failure::Count)> labels{{"operation","operation","host","view","view_changed","native_thread","assets","holder_create","holder_prepare",
            "material_prepare","component_prepare","camera_prepare","pool","material_create","material_configure","neutralize","component_capture","component_current","component_read","component_invoke","component_field","component_material","camera"}};
        const auto index=static_cast<unsigned>(failure);const char* label=index<labels.size()?labels[index]:"operation";
        if(failureCounts)std::snprintf(failureBuffer.data(),failureBuffer.size(),"%s:status=%u;host=%u;calls=%zu;reads=%zu",label,failureStatus,static_cast<unsigned>(hostStatus),failureCalls,failureReads);
        else if(failure==Failure::ComponentPrepare&&components)
            std::snprintf(failureBuffer.data(),failureBuffer.size(),"%s:status=%u;host=%u;stage=%zu",label,failureStatus,static_cast<unsigned>(hostStatus),components->preparationStage());
        else if(failure==Failure::CameraPrepare&&camera)
            std::snprintf(failureBuffer.data(),failureBuffer.size(),"%s:status=%u;host=%u;stage=%zu",label,failureStatus,static_cast<unsigned>(hostStatus),camera->preparationStage());
        else std::snprintf(failureBuffer.data(),failureBuffer.size(),"%s:status=%u;host=%u",label,failureStatus,static_cast<unsigned>(hostStatus));
        if(hostStatus==th::Status::Budget){
            const auto used=std::strlen(failureBuffer.data());
            std::snprintf(failureBuffer.data()+used,failureBuffer.size()-used,
                ";quota=budget;data=%u/%u;control=%llu",hostCallCounts.reads,hostCallCounts.readsReserved,
                static_cast<unsigned long long>(hostControlCounts.callReads));
        }
        return {failureBuffer.data(),std::strlen(failureBuffer.data())};
    }
    cr::Memory memory(){return {this,&read,&thread};}
    static bool read(void* u,Address at,void* out,std::size_t size){auto& s=*static_cast<Impl*>(u);
        return !s.terminal&&s.route.read&&cr::rawRead(s.route,at,out,size);}
    static std::uint64_t thread(void* u){auto& s=*static_cast<Impl*>(u);return !s.terminal&&s.route.thread?s.route.thread(s.route.user):0;}
    bool nativeGT(){bool allowed=false;const bool good=bindings.ready()&&cr::callGetter(bindings.get(hn::Entry::GameThread),allowed)&&allowed;
        if(!good)failed(Failure::NativeThread,1u);return good;}
    bool passive()const{return !terminal&&objects.epoch&&objects.expectedEpoch&&objects.expectedThread&&
        objects.epoch->load(std::memory_order_acquire)==objects.expectedEpoch&&GetCurrentThreadId()==objects.expectedThread;}
    void latchCleanup(unsigned cause=OtherCleanup)noexcept{
        // An old/unclassified latch can never be upgraded to recoverable.
        if(cleanupOnly&&!cleanupCauses)cleanupCauses|=OtherCleanup;
        cleanupOnly=true;cleanupCauses|=cause;fieldRecoveryAck.valid=false;
        if(cleanupRevision==UINT64_MAX)cleanupCauses|=OtherCleanup;else ++cleanupRevision;
    }
    void fieldMutation(Mesh& mesh)noexcept{
        if(pendingMutation&&!mutationKinds)mutationKinds|=OtherCleanup;
        pendingMutation=true;mutationKinds|=FieldCleanup;mesh.fieldMutationSequence=sequence;
    }
    void latchFieldCleanup()noexcept{
        if(recoveryReentryPoison.load(std::memory_order_acquire)||(components&&components->reentryObserved())||(mutationKinds&OtherCleanup)){latchCleanup();return;}
        latchCleanup(FieldCleanup);bool implicated=false;
        for(const auto& mesh:meshes)if(mesh.occupied&&mesh.fieldMutationSequence==sequence){
            FieldDebtKey* empty=nullptr;bool found=false;
            for(auto& debt:fieldRecoveryDebt){if(!debt.valid){if(!empty)empty=&debt;continue;}
                if(debt.handle==mesh.handle&&debt.token==mesh.captured.token.value&&debt.generation==generation){found=true;break;}}
            if(!found){if(!empty){latchCleanup();return;}*empty={true,mesh.handle,mesh.captured.token.value,generation};}
            implicated=true;}
        if(!implicated)latchCleanup(); // no exact native target provenance
    }
    void latchPendingCleanup(bool reentry=false)noexcept{
        if(!reentry&&mutationKinds==FieldCleanup&&!hasReceipt)latchFieldCleanup();else latchCleanup();
    }
    void stageFieldRecoveryAck()noexcept{
        fieldRecoveryAck={};if(!cleanupOnly||cleanupCauses!=FieldCleanup)return;
        auto& ack=fieldRecoveryAck;ack.sequence=sequence;ack.generation=generation;ack.revision=cleanupRevision;
        ack.scope=scopeName;ack.name=generationName;ack.snapshot=selected;ack.thread=GetCurrentThreadId();
        const auto add=[&](const FieldRetirement& release){if(!release.pending||release.proof.extinct||ack.count==ack.keys.size())return;
            for(const auto& debt:fieldRecoveryDebt)if(debt.valid&&debt.generation==generation&&debt.handle==release.handle&&debt.token==release.proof.token.value){
                for(std::size_t i=0;i<ack.count;++i)if(ack.keys[i].handle==debt.handle)return;ack.keys[ack.count++]=debt;return;}};
        add(fieldRetirement);for(std::size_t i=0;i<batchFieldCount;++i)add(batchFieldRetirements[i]);
    }
    void sealFieldRecoveryAck(bool closed,std::uint64_t closingEpoch)noexcept{
        auto& ack=fieldRecoveryAck;
        ack.valid=ack.count&&closed&&!phase&&!inspectionID&&!terminal&&closingEpoch==inspectionEpoch.load()&&
            ack.sequence==sequence&&ack.generation==generation&&ack.revision==cleanupRevision&&cleanupCauses==FieldCleanup&&
            ack.thread==GetCurrentThreadId()&&ack.scope.view()==scopeName.view()&&ack.name.view()==generationName.view()&&cv::same(ack.snapshot,selected);
        if(ack.valid)ack.inspection=closingEpoch;
    }
    void acknowledgeFieldRecovery()noexcept{
        const auto& ack=fieldRecoveryAck;
        if(!ack.valid||terminal||recoveryReentryPoison.load(std::memory_order_acquire)||phase||inspectionID||pendingMutation||hasReceipt||hostDebt||retireDeliveryDebt||fieldRetirement.pending||componentRetirement.pending||
            batchFieldCount||batchComponentCount||generationEnd.pending||pendingQuarantineCount||cleanupCauses!=FieldCleanup||
            ack.sequence!=sequence||ack.generation!=generation||ack.revision!=cleanupRevision||ack.inspection!=inspectionEpoch.load()||
            ack.thread!=GetCurrentThreadId()||ack.scope.view()!=scopeName.view()||ack.name.view()!=generationName.view()||!cv::same(ack.snapshot,selected))return;
        for(const auto& mesh:meshes)for(const auto& slot:mesh.slots)if(slot.owned)return;
        for(const auto& cell:cells)if(cell.debt)return;
        if(pool){const auto status=pool->stats();if(!status.available||status.poisoned)return;}
        for(std::size_t i=0;i<ack.count;++i){const auto& key=ack.keys[i];bool live=false;
            for(const auto& mesh:meshes)if(mesh.occupied&&mesh.handle==key.handle&&mesh.captured.token.value==key.token){
                if(fieldOwnership(mesh)||!mesh.released)return;live=true;break;}
            if(!live){const auto* receipt=retiredComponent(key.handle);if(!receipt||receipt->captured.token.value!=key.token)return;}}
        // Only the exact RELEASE keys committed under this closed entry can
        // leave the debt set. Healthy unrelated field leases remain owned.
        for(std::size_t i=0;i<ack.count;++i)for(auto& debt:fieldRecoveryDebt)if(debt.valid&&debt.handle==ack.keys[i].handle&&
            debt.token==ack.keys[i].token&&debt.generation==ack.keys[i].generation)debt={};
        for(const auto& debt:fieldRecoveryDebt)if(debt.valid)return;
        cleanupOnly=false;cleanupCauses=0;
    }
    hn::Context context()const{return {objects.epoch,objects.expectedEpoch,objects.expectedThread};}
    tc::Context componentContext()const{return {objects.epoch,objects.expectedEpoch,objects.expectedThread,generation,objects.world,
        selected.objects[static_cast<std::size_t>(cv::Object::PlayerController)]};}
    ca::Context cameraContext()const{return {objects,selected.objects[static_cast<std::size_t>(cv::Object::PlayerController)],
        selected.objects[static_cast<std::size_t>(cv::Object::Manager)],generation};}
    bool coldInspectionCurrent()const noexcept{return !phase&&inspectionID&&objects.epoch==&inspectionEpoch&&
        objects.expectedEpoch==inspectionID&&objects.expectedThread==GetCurrentThreadId()&&passive();}
    bool preparedScopeCurrent()const noexcept{return entryView.valid&&entryView.sequence==sequence&&entryView.generation==generation&&
        entryView.thread==GetCurrentThreadId()&&entryView.inspection==inspectionEpoch.load(std::memory_order_acquire)&&
        cv::same(entryView.snapshot,selected);}
    bool current(){if(!passive()||(!phase&&!coldInspectionCurrent())||!viewReady||(phase&&!preparedScopeCurrent())){failed(Failure::View,cv::Status::WrongContext);return false;}
        const auto observed=(phase||coldRawView)?view->renewPreparedRaw(objects):view->renewCached(objects);
        if(observed.status!=cv::Status::Observed){failed(Failure::View,observed.status);return false;}
        if(!cv::same(observed.snapshot,selected)||!passive()||(preparedViewReads&&observed.reads>preparedViewReads)){failed(Failure::ViewChanged,1u);return false;}
        if(phase&&!preparedViewReads)preparedViewReads=observed.reads;return true;}
    static bool componentCurrent(void* u,const tc::Context& c){auto& s=*static_cast<Impl*>(u);
        return c.epoch==s.objects.epoch&&c.expectedEpoch==s.objects.expectedEpoch&&c.expectedThread==s.objects.expectedThread&&
            c.generation==s.generation&&c.world==s.objects.world&&
            c.selectedPlayerController==s.selected.objects[static_cast<std::size_t>(cv::Object::PlayerController)]&&s.current();}
    static bool cameraCurrent(void* u,const ca::Context& c){auto& s=*static_cast<Impl*>(u);const auto own=s.cameraContext();
        return c.generation==s.generation&&c.objects.epoch==own.objects.epoch&&c.objects.expectedEpoch==own.objects.expectedEpoch&&
            c.objects.expectedThread==own.objects.expectedThread&&
            c.objects.camera==own.objects.camera&&c.objects.cameraActor==own.objects.cameraActor&&c.objects.world==own.objects.world&&
            c.controller==own.controller&&c.manager==own.manager&&s.current();}
    bool validCell(std::size_t index,std::uint64_t acquisition){
        if(!passive()||index<1||index>cells.size())return false;const auto& c=cells[index-1];
        if(!c.held||c.debt||!acquisition||c.acquisition!=acquisition||!c.ticket.present())return false;
#ifdef ZFPV_THERMAL_SERVICE_TEST
        if(testCellVerifier)return testCellVerifier(testCellUser,index,acquisition)&&passive();
#endif
        if(!pool)return false;
        return pool->verifyCell(context(),index,c.ticket.view()).status==mp::Status::Verified&&passive();
    }
    static bool acquisition(void* u,const tc::Context& ctx,tc::RootToken root,std::uint32_t slot,
        const cp::Identity& before,const cp::Identity& wanted,const tc::Acquisition& a){
        auto& s=*static_cast<Impl*>(u);if(ctx.generation!=s.generation||slot>=128||a.index>2048||!s.validCell(a.index,a.ticket))return false;
        auto& c=s.cells[a.index-1];mp::Descriptor source{},destination;
        if(!mp::project(before,source)||!mp::project(wanted,destination))return false;
        const bool restore=destination==c.descriptor;
        if(restore&&source==c.descriptor)return true; // an exact original no-op
        if(!restore&&source!=c.descriptor)return false;
        const auto& encoder=restore?before:wanted;
        for(const auto& m:s.mids)if(m.occupied&&!m.compositor&&m.root==root.value&&m.configured&&m.identity==encoder&&
            (restore||!m.neutralized)&&s.validCell(m.index,m.acquisition))return true;
        return false;
    }
    static bool verifyPP(void* u,const ca::Context& c,const cp::Identity& id,std::uint64_t ticket){auto& s=*static_cast<Impl*>(u);
        const auto* m=s.pp();return c.generation==s.generation&&m&&m->configured&&m->identity==id&&m->acquisition==ticket&&s.validCell(2177,ticket);}
    static bool setMode(void* u,const ca::Context& c,const cp::Identity& id,std::uint64_t ticket,unsigned mode){auto& s=*static_cast<Impl*>(u);
        auto* m=s.pp();if(c.generation!=s.generation||!m||m->identity!=id||m->acquisition!=ticket||(!supported(mode)&&mode!=0)||!s.phase)return false;
        const auto root=Service::materialRoot(s.context(),s.objects.world,s.parentPP,s.ppQualification,true);
        return s.materials->configure(*s.phase,root,*s.pool,m->native,tm::Parameter::ThermalMode,static_cast<float>(mode)).status==tm::Status::Configured;
    }
    Material* pp(){for(auto& m:mids)if(m.occupied&&m.compositor)return &m;return nullptr;}
    bool encodersSafeToRemove()const noexcept{for(const auto& m:mids)if(m.occupied&&!m.compositor&&!m.neutralized)return false;return true;}
    bool canClearCell(std::size_t index)const noexcept{
        if(index<1||index>cells.size()||cells[index-1].assignmentRefs)return false;
        if(index==2177&&(rowPresence||rowActive))return false;
        for(const auto& m:mids)if(m.occupied&&m.index==index&&(!m.compositor&&(!m.neutralized||m.assignmentRefs)))return false;
        return true;
    }
    Material* encoder(const cp::Identity& id)noexcept{for(auto& m:mids)if(m.occupied&&!m.compositor&&m.identity==id)return &m;return nullptr;}
    bool replaceSlotLease(SlotLease& lease,const SlotLease& next)noexcept{
        if(lease.owned==next.owned&&(!lease.owned||(lease.index==next.index&&lease.acquisition==next.acquisition&&lease.original==next.original&&lease.written==next.written)))return true;
        Cell* oldCell=nullptr;Material* oldMID=nullptr;Cell* newCell=nullptr;Material* newMID=nullptr;
        if(lease.owned){
            if(!lease.index||lease.index>2048)return false;oldCell=&cells[lease.index-1];oldMID=encoder(lease.written);
            if(!oldCell->held||oldCell->acquisition!=lease.acquisition||!oldCell->assignmentRefs||!oldMID||!oldMID->assignmentRefs||!assignments)return false;
        }
        if(next.owned){
            if(!next.index||next.index>2048||assignments>=65536)return false;newCell=&cells[next.index-1];newMID=encoder(next.written);
            if(!newCell->held||newCell->debt||newCell->acquisition!=next.acquisition||!newMID||newCell->assignmentRefs>=65536||newMID->assignmentRefs>=65536)return false;
        }
        if(oldCell){--oldCell->assignmentRefs;--oldMID->assignmentRefs;--assignments;}
        if(newCell){++newCell->assignmentRefs;++newMID->assignmentRefs;++assignments;}
        lease=next;return true;
    }
    bool beginSlotLease(Mesh& mesh,std::size_t slot,std::size_t index,std::uint64_t acquisition,
        const cp::Identity& before,const cp::Identity& wanted,bool restoring)noexcept{
        if(slot>=mesh.slots.size()||index<1||index>2048)return false;auto& lease=mesh.slots[slot];const auto& c=cells[index-1];
        if(!c.held||c.debt||c.acquisition!=acquisition)return false;
        if(restoring)return lease.owned&&lease.index==index&&lease.acquisition==acquisition&&lease.original==wanted&&lease.written==before;
        if(lease.owned)return false;
        mp::Descriptor source{};auto* mid=encoder(wanted);
        if(!mp::project(before,source)||source!=c.descriptor||!mid||!mid->configured||mid->neutralized||mid->root!=mesh.captured.root.value)return false;
        return replaceSlotLease(lease,{true,static_cast<std::uint32_t>(index),acquisition,before,wanted});
    }
    void finishSlotLease(SlotLease& lease,const SlotLease& prior,bool restoring,tc::Status status)noexcept{
        if(status==tc::Status::WriteUncertain){latchCleanup();return;}
        if(status!=tc::Status::Ready||(restoring&&status==tc::Status::Ready)){
            if(!replaceSlotLease(lease,restoring&&status==tc::Status::Ready?SlotLease{}:prior)){hostDebt=true;latchCleanup();}
        }
    }
    void beginCamera(ca::Action action)noexcept{if(action==ca::Action::Stage||action==ca::Action::Remove)rowPresence=true;}
    void finishCamera(ca::Action action,const ca::Result& result)noexcept{
        if(result.rowOwned||result.cleanupDebt||result.dispatched)rowPresence=true;
        else if(action==ca::Action::Stage&&result.status!=ca::Status::Verified)rowPresence=false;
        if(result.status==ca::Status::DispatchUncertain||result.status==ca::Status::Postcheck)latchCleanup();
        if(result.status==ca::Status::Verified){
            if(action==ca::Action::Activate)rowActive=true;
            else if(action==ca::Action::Remove&&!result.rowOwned&&!result.cleanupDebt){rowPresence=false;rowActive=false;}
        }
    }
    bool dependenciesReleased()const noexcept{
        if(hostDebt||retireDeliveryDebt||rowPresence||rowActive||hasReceipt||assignments)return false;
        for(const auto& m:meshes)for(const auto& slot:m.slots)if(slot.owned)return false;
        for(const auto& m:mids)if(m.occupied)return false;
        for(const auto& c:cells)if(c.held||c.debt)return false;
        if(pool){const auto st=pool->stats();if(!st.available||st.poisoned)return false;
            for(std::size_t i=1;i<static_cast<std::size_t>(mp::State::Count);++i)
                if(i!=static_cast<std::size_t>(mp::State::Cleared)&&st.states[i])return false;}
        return true;
    }
    bool emptyGeneration()noexcept{
        if(!dependenciesReleased())return false;
        for(const auto& m:meshes)for(const auto& f:m.fields)if(f.owned)return false;
        return true;
    }
    bool quarantinedIdentity(const cp::Identity& value)const noexcept{
        for(std::size_t i=0;i<quarantinedCount;++i)if(quarantinedFields[i].valid&&quarantinedFields[i].captured.component==value)return true;
        return false;
    }
    static bool sameFields(const std::array<FieldLease,3>& a,const std::array<FieldLease,3>& b)noexcept{
        for(std::size_t i=0;i<a.size();++i)if(a[i].captured!=b[i].captured||a[i].owned!=b[i].owned||a[i].original!=b[i].original||a[i].written!=b[i].written)return false;
        return true;
    }
    bool quarantineCurrent()const noexcept{
        if(terminal||pendingMutation||fieldRetirement.pending||componentRetirement.pending||!dependenciesReleased()||!pendingQuarantineCount||
            quarantinedCount>quarantinedFields.size()||pendingQuarantineCount>quarantinedFields.size()-quarantinedCount)return false;
        std::size_t n=0;
        for(const auto& mesh:meshes)if(fieldOwnership(mesh)){
            if(n>=pendingQuarantineCount)return false;const auto& old=pendingQuarantine[n++];
            if(!old.valid||!mesh.occupied||old.handle!=mesh.handle||old.generation!=generation||old.scope.view()!=scopeName.view()||
                old.name.view()!=generationName.view()||old.captured.token.value!=mesh.captured.token.value||old.captured.root.value!=mesh.captured.root.value||
                old.captured.component!=mesh.captured.component||old.captured.actor!=mesh.captured.actor||old.captured.rootComponent!=mesh.captured.rootComponent||
                old.captured.world!=mesh.captured.world||old.player!=selected.objects[static_cast<std::size_t>(cv::Object::PlayerController)]||
                !sameFields(old.fields,mesh.fields))return false;
        }
        return n==pendingQuarantineCount;
    }
    void endEmptyGeneration(Address cameraAddress,Address actorAddress,Address worldAddress)noexcept{
        // Process holder/cold schema preparations remain process-owned. No UE
        // callback, saved-object query or per-flight holder allocation occurs.
        ended={true,scopeName,generationName,cameraAddress,actorAddress,worldAddress};
        if(components)components->retireGeneration(generation);
        generationName={};scopeName={};generation=0;ready=false;viewReady=false;selected={};
        bootstrapWait={};assetWaits=0;
        // Per-record clearing avoids a multi-megabyte aggregate temporary on
        // the native/Lua thread stack. All cells remain fixed process storage.
        for(auto& item:objectsLedger)item={};for(auto& item:meshes)item={};
        for(auto& item:mids)item={};for(auto& item:cells)item={};assignments=0;cleanupOnly=false;cleanupCauses=mutationKinds=0;cleanupRevision=0;
        for(auto& debt:fieldRecoveryDebt)debt={};fieldRecoveryAck={};
        recoveryReentryPoison.store(false,std::memory_order_release);
        for(auto& item:retiredComponents)item={};retiredCursor=0;
    }
    bool stageGenerationEnd()noexcept{
        if(generationEnd.pending||fieldRetirement.pending||hasReceipt||pendingMutation||!generation||
            !emptyGeneration()||!preparedScopeCurrent()||!passive())return false;
        generationEnd={true,sequence,generation,{true,scopeName,generationName,objects.camera.address,objects.cameraActor.address,objects.world.address}};
        return true;
    }
    bool stageGenerationQuarantine()noexcept{
        // cleanupOnly is a sticky scheduling latch, including a deadline
        // AFTER an owned field setter. It cannot erase that field debt, but
        // must not defeat its explicit nonclean archive after every OTHER
        // row/material/slot/holder/receipt/Host dependency is closed. Preserve
        // the complete original journals through the common closing proof.
        quarantineDiagnostic.stage="intent";
        if(generationEnd.pending||fieldRetirement.pending||componentRetirement.pending||!generation||terminal||pendingMutation)return false;
        if(quarantinedCount>quarantinedFields.size())return quarantineBlocked("archive_invalid");
        if(!dependenciesReleased())return quarantineBlocked("dependencies");
        if(!preparedScopeCurrent()||!passive())return quarantineBlocked("current_view");
        pendingQuarantineCount=0;
        for(const auto& mesh:meshes)if(fieldOwnership(mesh)){
            if(!mesh.occupied||!cp::identity(mesh.captured.component,true)||!cp::identity(mesh.captured.actor,true)||mesh.captured.world!=objects.world){
                pendingQuarantineCount=0;return quarantineBlocked("capture_invalid");}
            if(pendingQuarantineCount>=quarantinedFields.size()-quarantinedCount){pendingQuarantineCount=0;return quarantineBlocked("capacity");}
            for(const auto& field:mesh.fields)if(field.owned&&!field.captured){pendingQuarantineCount=0;return quarantineBlocked("journal_invalid");}
            pendingQuarantine[pendingQuarantineCount++]={true,mesh.handle,generation,scopeName,generationName,mesh.captured,
                selected.objects[static_cast<std::size_t>(cv::Object::PlayerController)],mesh.fields};
        }
        if(archiveRevision==UINT64_MAX)return quarantineBlocked("revision_exhausted");
        if(!quarantineCurrent())return quarantineBlocked("journal_changed_or_empty");
        quarantineDiagnostic.stage="staged";
        generationEnd={true,sequence,generation,{true,scopeName,generationName,objects.camera.address,objects.cameraActor.address,objects.world.address,pendingQuarantineCount}};
        return true;
    }
    bool commitGenerationEnd(bool closed,std::uint64_t closingEpoch)noexcept{
        if(!generationEnd.pending)return true;
        const auto& pending=generationEnd;const auto& tuple=pending.tuple;
        if(!closed||terminal||phase||inspectionID||closingEpoch!=inspectionEpoch.load(std::memory_order_acquire)||
            pending.sequence!=sequence||pending.generation!=generation||entryView.thread!=GetCurrentThreadId()||
            tuple.scope.view()!=scopeName.view()||tuple.generation.view()!=generationName.view()||
            !cv::same(entryView.snapshot,selected)||(tuple.quarantined?!quarantineCurrent():!emptyGeneration())||
            tuple.camera!=selected.objects[static_cast<std::size_t>(cv::Object::Camera)].address||
            tuple.actor!=selected.objects[static_cast<std::size_t>(cv::Object::Actor)].address||
            tuple.world!=selected.objects[static_cast<std::size_t>(cv::Object::World)].address)return false;
        // Keep the live generation and selected view intact through the final
        // Host/stack/view gates. Resetting them inside operation invalidates
        // that same entry's closing proof and permanently quarantines Service.
        const auto archived=tuple.quarantined;
        if(archived){
            if(archived!=pendingQuarantineCount||archiveRevision==UINT64_MAX)return false;
            ++archiveRevision;
            for(std::size_t i=0;i<archived;++i)quarantinedFields[quarantinedCount++]=pendingQuarantine[i];
        }
        endEmptyGeneration(tuple.camera,tuple.actor,tuple.world);ended.quarantined=archived;pendingQuarantineCount=0;generationEnd={};return true;
    }
    Bootstrap afterAssetsStage()const noexcept{
        return !holderCreated?Bootstrap::HolderMetadata:(materialStep<5?Bootstrap::Materials:Bootstrap::Components);
    }
    bool coldStage()const noexcept{return stage==Bootstrap::Assets||stage==Bootstrap::HolderMetadata||
        stage==Bootstrap::Materials||stage==Bootstrap::Components||stage==Bootstrap::Camera;}
    Bootstrap afterMetadataStage()const noexcept{
        // An explicitly ended empty flight may retain a known private
        // constructor/serial/schema checkpoint owned by this process.
        Bootstrap next{};if(resumeStage(holderResume(),next))return next;
        return holderReady?Bootstrap::Complete:
            (holderCreated?(holderFinalized?Bootstrap::HolderPrepare:Bootstrap::HolderFinish):Bootstrap::HolderCreate);}
    HolderResume holderResume()const noexcept{return holder?HolderResume{holder->bootstrapResumeState(),holder->bootstrapResumeCursor(),holder->canResumeBootstrap()}:HolderResume{};}
    static bool resumeStage(HolderResume point,Bootstrap& next)noexcept{
        if(!point.permitted)return false;
        switch(point.state){
        case hn::BootstrapResume::EmptyPreIntent:case hn::BootstrapResume::ConstructorReturned:next=Bootstrap::HolderCreate;return true;
        case hn::BootstrapResume::RootDebt:case hn::BootstrapResume::SerialKnown:case hn::BootstrapResume::SchemaPending:next=Bootstrap::HolderFinish;return true;
        case hn::BootstrapResume::Preparing:case hn::BootstrapResume::ReadyUnpublished:next=Bootstrap::HolderPrepare;return true;
        default:return false;}
    }
    bool bootstrapLedgerClean()const noexcept{
        if(terminal||cleanupOnly||hostDebt||retireDeliveryDebt||rowPresence||rowActive||assignments||hasReceipt||pendingMutation)return false;
        for(const auto& m:mids)if(m.occupied)return false;
        for(const auto& c:cells)if(c.held||c.debt)return false;
        for(const auto& m:meshes){for(const auto& f:m.fields)if(f.owned)return false;for(const auto& slot:m.slots)if(slot.owned)return false;}
        return true;
    }
    enum class BootstrapFrame {Proceed,Wait,Reject};
    BootstrapFrame bootstrapFrame(const th::NativeFrame& sample)noexcept{
        if(!bootstrapWait.pending)return BootstrapFrame::Proceed;
        if(bootstrapWait.generation!=generation||!sample.sequence||sample.sequence==UINT64_MAX||
            sample.thread!=GetCurrentThreadId()||sample.sequence<bootstrapWait.frame)return BootstrapFrame::Reject;
        if(sample.sequence==bootstrapWait.frame)return BootstrapFrame::Wait;
        bootstrapWait.pending=false;return BootstrapFrame::Proceed;
    }
    bool deferBootstrapDeadline(th::Status final,bool intact,bool closed,std::uint64_t frame,HolderResume point)noexcept{
        // Callers must already have ended the Host and freshly closed the
        // saved view using raw reads only. No ordinary operation reaches here.
        Bootstrap next{};
        if(final!=th::Status::Deadline||!intact||!closed||!frame||frame==UINT64_MAX||!generation||
            !bootstrapLedgerClean()||!resumeStage(point,next))return false;
        if(bootstrapWait.total&&frame<=bootstrapWait.frame)return false;
        const bool same=bootstrapWait.total&&bootstrapWait.generation==generation&&
            bootstrapWait.point.state==point.state&&bootstrapWait.point.cursor==point.cursor;
        const unsigned stalled=same?bootstrapWait.stalled+1:1;
        if(bootstrapWait.total>=maximumBootstrapDeadlines||stalled>maximumBootstrapStalls)return false;
        bootstrapWait={true,frame,generation,point,bootstrapWait.total+1,stalled};
        ready=false;holderProof.reset();stage=next;
        holderCreated=point.state!=hn::BootstrapResume::EmptyPreIntent;
        holderFinalized=point.state==hn::BootstrapResume::Preparing||point.state==hn::BootstrapResume::ReadyUnpublished;
        holderReady=false;return true;
    }
    void quarantineCold()noexcept{
        // A provider may already hold speculative metadata. Never adopt it
        // after a failed closing witness, or erase existing ownership debt.
        terminal=true;viewReady=false;entryView.valid=false;if(view)view->invalidatePreparedRaw();host.ownerLost();
    }
    bool beginFieldLease(FieldLease& lease,tc::Field field,std::int32_t expected,std::int32_t wanted,
        bool restoring,std::uint8_t defaultMask)noexcept{
        if(restoring)return lease.captured&&wanted==lease.original&&expected==lease.written;
        if(!rowActive||cleanupOnly)return false;
        bool allowed=false;
        switch(field){
        case tc::Field::RenderCustomDepth:allowed=wanted==1;break;
        // These four component tiers are the fixed contract of the distinct
        // stencil compositor asset. No arbitrary stencil becomes a writer tag.
        case tc::Field::StencilValue:allowed=wanted>=241&&wanted<=244;break;
        case tc::Field::StencilWriteMask:allowed=wanted==defaultMask;break;
        }
        if(!allowed)return false;
        if(!lease.captured||expected!=lease.written){lease.original=expected;lease.captured=true;}
        lease.written=wanted;lease.owned=expected!=wanted;return true;
    }
    void finishFieldLease(FieldLease& lease,const FieldLease& prior,bool restoring,tc::Status status)noexcept{
        if(status==tc::Status::WriteUncertain)latchFieldCleanup();
        else if(status!=tc::Status::Ready)lease=prior;
        if(restoring&&status==tc::Status::Ready)lease.owned=false;
    }
    struct FieldTupleResult {tc::Status status=tc::Status::Ready;bool changed=false;};
    static std::uint8_t fieldOwnership(const Mesh& mesh)noexcept{
        std::uint8_t result=0;for(std::size_t i=0;i<mesh.fields.size();++i)if(mesh.fields[i].owned)result|=static_cast<std::uint8_t>(1u<<i);return result;
    }
    static bool renderRefreshOwned(const Mesh& mesh,std::uint8_t tag)noexcept{
        const auto& depth=mesh.fields[0];const auto& stencil=mesh.fields[1];
        return depth.captured&&depth.owned&&depth.original==0&&depth.written==1&&
            stencil.captured&&stencil.owned&&stencil.written==tag;
    }
    bool retryableFieldRelease(const Mesh& mesh,tc::Status status)const noexcept{
        // Scheduling only: an identity observation can precede a later stable
        // weak-slot extinction proof. No lease is relinquished here and no
        // unknown writer/Host outcome may acquire this retry permission.
        return status==tc::Status::Identity&&fieldOwnership(mesh)&&!cleanupOnly&&!hostDebt&&!pendingMutation;
    }
    bool stageFieldCompletion(Mesh& mesh,const tc::ExtinctionProof& proof,bool absent)noexcept{
        if(fieldRetirement.pending||proof.extinct!=absent||hasReceipt||(!absent&&fieldOwnership(mesh))||proof.status!=tc::Status::Ready||
            !preparedScopeCurrent()||!passive()||!mesh.occupied||proof.token.value!=mesh.captured.token.value||
            proof.root.value!=mesh.captured.root.value||proof.generation!=generation||proof.component!=mesh.captured.component||
            proof.world!=mesh.captured.world||proof.world!=objects.world||
            proof.selectedPlayerController!=selected.objects[static_cast<std::size_t>(cv::Object::PlayerController)])return false;
        for(const auto& slot:mesh.slots)if(slot.owned)return false;
        fieldRetirement={true,&mesh,mesh.handle,sequence,generation,mesh.fields,proof};return true;
    }
    bool stageFieldRetirement(Mesh& mesh,const tc::ExtinctionProof& proof)noexcept{
        return !pendingMutation&&stageFieldCompletion(mesh,proof,true);
    }
    bool stageFieldRelease(Mesh& mesh)noexcept{
        tc::ExtinctionProof proof;proof.status=tc::Status::Ready;proof.token=mesh.captured.token;proof.root=mesh.captured.root;
        proof.generation=generation;proof.component=mesh.captured.component;proof.world=mesh.captured.world;
        proof.selectedPlayerController=selected.objects[static_cast<std::size_t>(cv::Object::PlayerController)];
        return stageFieldCompletion(mesh,proof,false);
    }
    bool fieldRetirementCurrent(bool closed,std::uint64_t closingEpoch)const noexcept{
        if(!fieldRetirement.pending)return false;
        const auto& pending=fieldRetirement;auto* mesh=pending.mesh;
        if(!closed||terminal||phase||inspectionID||closingEpoch!=inspectionEpoch.load(std::memory_order_acquire)||
            pending.sequence!=sequence||pending.generation!=generation||entryView.thread!=GetCurrentThreadId()||
            !cv::same(entryView.snapshot,selected)||pending.proof.world!=selected.objects[static_cast<std::size_t>(cv::Object::World)]||
            pending.proof.selectedPlayerController!=selected.objects[static_cast<std::size_t>(cv::Object::PlayerController)]||
            !mesh||!mesh->occupied||mesh->handle!=pending.handle||mesh->captured.token.value!=pending.proof.token.value||
            mesh->captured.root.value!=pending.proof.root.value||mesh->captured.component!=pending.proof.component||
            mesh->captured.world!=pending.proof.world)return false;
        for(const auto& slot:mesh->slots)if(slot.owned)return false;
        for(std::size_t i=0;i<mesh->fields.size();++i){const auto& a=mesh->fields[i];const auto& b=pending.fields[i];
            if(a.captured!=b.captured||a.owned!=b.owned||a.original!=b.original||a.written!=b.written)return false;}
        return true;
    }
    bool retryExtinctionClosure(bool closed,std::uint64_t closingEpoch)const noexcept{
        // A failed READ-ONLY old-slot witness never grants a write or clears a
        // lease. It is distinct from loss of the independently closed selected
        // camera/view/stack proof. Unknown mutations still fail terminally.
        return fieldRetirement.pending&&fieldRetirement.proof.extinct&&!pendingMutation&&!hasReceipt&&
            !hostDebt&&!cleanupOnly&&fieldRetirementCurrent(closed,closingEpoch);
    }
    bool commitFieldRetirement(bool closed,std::uint64_t closingEpoch)noexcept{
        if(!fieldRetirement.pending)return true;
        if(!fieldRetirementCurrent(closed,closingEpoch))return false;
        auto* mesh=fieldRetirement.mesh;
        // Logical acknowledgment only. Preserve token, originals and all other
        // debt so a lost delivery can re-prove the same extinct identity.
        for(auto& field:mesh->fields)field.owned=false;mesh->released=true;fieldRetirement={};return true;
    }
    const RetiredComponent* retiredComponent(std::uint64_t handle)const noexcept{
        for(const auto& receipt:retiredComponents)if(receipt.valid&&receipt.handle==handle&&receipt.generation==generation&&
            receipt.scope.view()==scopeName.view()&&receipt.name.view()==generationName.view())return &receipt;return nullptr;
    }
    bool stageComponentRetirement(Mesh& mesh)noexcept{
        if(componentRetirement.pending||fieldRetirement.pending||hasReceipt||pendingMutation||retireDeliveryDebt||!mesh.occupied||
            !mesh.released||fieldOwnership(mesh)||!preparedScopeCurrent()||!passive())return false;
        for(const auto& slot:mesh.slots)if(slot.owned)return false;
        componentRetirement={true,&mesh,sequence,{true,mesh.handle,generation,scopeName,generationName,mesh.captured,
            selected.objects[static_cast<std::size_t>(cv::Object::PlayerController)]},mesh.fields};return true;
    }
    void releaseMeshObjects(const tc::Capture& capture)noexcept{
        for(auto& object:objectsLedger){if(!object.occupied||(object.identity!=capture.component&&object.identity!=capture.actor&&object.identity!=capture.rootComponent))continue;
            bool used=false;for(const auto& mesh:meshes)if(mesh.occupied&&(object.identity==mesh.captured.component||object.identity==mesh.captured.actor||object.identity==mesh.captured.rootComponent)){used=true;break;}
            for(const auto& mid:mids)if(mid.occupied&&mid.identity==object.identity)used=true;
            for(const auto& selectedObject:selected.objects)if(selectedObject==object.identity)used=true;
            mp::Identity4 projected{};if(mp::project(object.identity,projected))for(const auto& cell:cells)if((cell.held||cell.debt)&&cell.descriptor.identity==projected)used=true;
            if(!used)object={};}
    }
    template<class Retire>
    bool commitComponentRetirement(bool closed,std::uint64_t closingEpoch,Retire&& retire)noexcept{
        if(!componentRetirement.pending)return true;
        const auto& pending=componentRetirement;auto* mesh=pending.mesh;const auto receipt=pending.receipt;
        if(!closed||terminal||phase||inspectionID||closingEpoch!=inspectionEpoch.load(std::memory_order_acquire)||
            sequence!=pending.sequence||generation!=receipt.generation||scopeName.view()!=receipt.scope.view()||generationName.view()!=receipt.name.view()||
            entryView.thread!=GetCurrentThreadId()||!cv::same(entryView.snapshot,selected)||retireDeliveryDebt||
            receipt.captured.world!=selected.objects[static_cast<std::size_t>(cv::Object::World)]||
            receipt.player!=selected.objects[static_cast<std::size_t>(cv::Object::PlayerController)]||!mesh||!mesh->occupied||!mesh->released||
            mesh->handle!=receipt.handle||mesh->captured.token.value!=receipt.captured.token.value||mesh->captured.component!=receipt.captured.component||
            mesh->captured.root.value!=receipt.captured.root.value||mesh->captured.actor!=receipt.captured.actor||
            mesh->captured.rootComponent!=receipt.captured.rootComponent||mesh->captured.world!=receipt.captured.world)return false;
        for(std::size_t i=0;i<mesh->fields.size();++i){const auto& a=mesh->fields[i];const auto& b=pending.fields[i];
            if(a.owned||a.captured!=b.captured||a.owned!=b.owned||a.original!=b.original||a.written!=b.written)return false;}
        for(const auto& slot:mesh->slots)if(slot.owned)return false;
        if(!retire(receipt.captured.token,generation))return false;
        retiredComponents[retiredCursor]=receipt;retiredCursor=(retiredCursor+1)%retiredComponents.size();
        *mesh={};releaseMeshObjects(receipt.captured);
        // One debt marker fences this entire indivisible batch delivery. Every
        // item has its own exact immutable receipt; retrying the same prefix
        // replays those receipts without querying a retired UObject.
        if(!retireDeliveryHandle)retireDeliveryHandle=receipt.handle;componentRetirement={};return true;
    }
    bool stageBatchRelease(Mesh& mesh,const tc::ExtinctionProof* extinct=nullptr)noexcept{
        // A restored tuple or an exact old-slot extinction proof may stage
        // this same indivisible field/token retirement. Ownership remains
        // intact until the common Host/view/stack closure commits it.
        if(retireDeliveryDebt||fieldRetirement.pending||componentRetirement.pending||hasReceipt||!mesh.occupied||
            !preparedScopeCurrent()||!passive()||batchFieldCount>=batchFieldRetirements.size()||batchComponentCount>=batchComponentRetirements.size())return false;
        for(std::size_t i=0;i<batchFieldCount;++i)if(batchFieldRetirements[i].mesh==&mesh)return false;
        for(const auto& slot:mesh.slots)if(slot.owned)return false;
        tc::ExtinctionProof proof;proof.status=tc::Status::Ready;proof.token=mesh.captured.token;proof.root=mesh.captured.root;
        proof.generation=generation;proof.component=mesh.captured.component;proof.world=mesh.captured.world;
        proof.selectedPlayerController=selected.objects[static_cast<std::size_t>(cv::Object::PlayerController)];
        if(extinct){if(!stageFieldRetirement(mesh,*extinct))return false;}
        else fieldRetirement={true,&mesh,mesh.handle,sequence,generation,mesh.fields,proof};
        batchFieldRetirements[batchFieldCount++]=fieldRetirement;fieldRetirement={};
        // No physical write is needed for an extinct object. Both paths
        // publish released/token retirement only after the common closure.
        auto releasedFields=mesh.fields;for(auto& field:releasedFields)field.owned=false;
        batchComponentRetirements[batchComponentCount++]={true,&mesh,sequence,{true,mesh.handle,generation,scopeName,generationName,mesh.captured,
            selected.objects[static_cast<std::size_t>(cv::Object::PlayerController)]},releasedFields};return true;
    }
    bool batchReleaseCurrent(bool closed,std::uint64_t closingEpoch)noexcept{
        // Validate every field receipt before committing any logical release.
        for(std::size_t i=0;i<batchFieldCount;++i){fieldRetirement=batchFieldRetirements[i];if(!fieldRetirementCurrent(closed,closingEpoch)){fieldRetirement={};return false;}}
        fieldRetirement={};
        // Component retirement has additional full-capture/name witnesses.
        // Preflight these too while every original field intent is still
        // owned; no late-item ledger mismatch may clear an earlier one.
        for(std::size_t i=0;i<batchComponentCount;++i){const auto& pending=batchComponentRetirements[i];const auto& receipt=pending.receipt;auto* mesh=pending.mesh;
            if(!closed||terminal||phase||inspectionID||closingEpoch!=inspectionEpoch.load(std::memory_order_acquire)||
                sequence!=pending.sequence||generation!=receipt.generation||scopeName.view()!=receipt.scope.view()||generationName.view()!=receipt.name.view()||
                entryView.thread!=GetCurrentThreadId()||!cv::same(entryView.snapshot,selected)||retireDeliveryDebt||
                receipt.captured.world!=selected.objects[static_cast<std::size_t>(cv::Object::World)]||
                receipt.player!=selected.objects[static_cast<std::size_t>(cv::Object::PlayerController)]||!mesh||!mesh->occupied||
                mesh->handle!=receipt.handle||mesh->captured.token.value!=receipt.captured.token.value||mesh->captured.component!=receipt.captured.component||
                mesh->captured.root.value!=receipt.captured.root.value||mesh->captured.actor!=receipt.captured.actor||
                mesh->captured.rootComponent!=receipt.captured.rootComponent||mesh->captured.world!=receipt.captured.world)return false;
            for(std::size_t f=0;f<mesh->fields.size();++f){const auto& current=mesh->fields[f];const auto& after=pending.fields[f];
                if(after.owned||current.captured!=after.captured||current.original!=after.original||current.written!=after.written)return false;}
            for(const auto& slot:mesh->slots)if(slot.owned)return false;}
        return true;
    }
    bool fieldExtinctionCurrent(cr::Memory memory)const noexcept{
        if(fieldRetirement.pending&&fieldRetirement.proof.extinct&&
            !tc::Provider::extinctionCurrentRaw(memory,fieldRetirement.proof))return false;
        for(std::size_t i=0;i<batchFieldCount;++i)if(batchFieldRetirements[i].proof.extinct&&
            !tc::Provider::extinctionCurrentRaw(memory,batchFieldRetirements[i].proof))return false;
        return true;
    }
    bool retryExtinctionSettlement(bool closed,std::uint64_t closingEpoch)noexcept{
        return batchFieldCount==1&&batchComponentCount==1&&batchFieldRetirements[0].proof.extinct&&
            !pendingMutation&&!hasReceipt&&!hostDebt&&!cleanupOnly&&batchReleaseCurrent(closed,closingEpoch);
    }
    template<class Retire>bool commitBatchRelease(bool closed,std::uint64_t closingEpoch,Retire&& retire)noexcept{
        if(!batchReleaseCurrent(closed,closingEpoch))return false;
        for(std::size_t i=0;i<batchFieldCount;++i){fieldRetirement=batchFieldRetirements[i];if(!commitFieldRetirement(closed,closingEpoch))return false;}
        for(std::size_t i=0;i<batchComponentCount;++i){componentRetirement=batchComponentRetirements[i];
            if(!commitComponentRetirement(closed,closingEpoch,retire))return false;}
        batchFieldCount=batchComponentCount=0;return true;
    }
    template<class Reader,class Writer>
    FieldTupleResult transactFields(Mesh& mesh,std::uint8_t tag,bool restoring,std::uint8_t mask,Reader&& read,Writer&& write,bool refresh=false){
        FieldTupleResult out;
        if(refresh&&restoring){out.status=tc::Status::Schema;return out;}
        if(!restoring&&(!rowActive||cleanupOnly||tag<241||tag>244)){out.status=tc::Status::Context;return out;}
        if(!restoring&&!canOwnFields(mesh)){out.status=tc::Status::Capacity;return out;}
        // The grouped observation shares one complete proof without reducing
        // real Host accounting. Each entered CAS keeps its own complete proof,
        // exact intent and readback; a final tuple closes even a no-op audit.
        const auto baseline=read(restoring);if(baseline.status!=tc::Status::Ready){out.status=baseline.status;return out;}
        const auto& before=baseline.values;auto after=before;std::array<bool,3> relinquish{};
        constexpr std::array<tc::Field,3> arm{{tc::Field::StencilWriteMask,tc::Field::StencilValue,tc::Field::RenderCustomDepth}};
        for(std::size_t n=0;n<arm.size();++n){const auto field=arm[restoring?arm.size()-1-n:n];const auto index=static_cast<std::size_t>(field);
            auto& lease=mesh.fields[index];const auto expected=before[index];
            if(restoring&&!lease.owned)continue;
            const auto wanted=restoring?lease.original:(field==tc::Field::RenderCustomDepth?1:field==tc::Field::StencilValue?tag:mask);
            if((restoring&&expected!=lease.written)||(!restoring&&expected==wanted&&lease.owned&&expected!=lease.written)){
                // Do not overwrite a foreign scalar or relinquish its old
                // debt until the mandatory complete final tuple confirms it.
                relinquish[index]=true;continue;
            }
            if(expected==wanted){if(restoring)relinquish[index]=true;continue;}
            const auto prior=lease;
            if(!restoring&&!canOwnFields(mesh)){out.status=tc::Status::Capacity;return out;}
            if(!beginFieldLease(lease,field,expected,wanted,restoring,mask)){out.status=tc::Status::Schema;return out;}
            fieldMutation(mesh);const auto result=write(field,expected,wanted,restoring);
            finishFieldLease(lease,prior,restoring,result.status);
            if(result.status!=tc::Status::Ready){out.status=result.status;return out;}after[index]=wanted;out.changed=true;
        }
        if(refresh&&!out.changed&&after==std::array<std::int32_t,3>{{1,tag,mask}}&&renderRefreshOwned(mesh,tag)){
            // Preserve the exact original lease around one pinned engine
            // dirty callback. A deadline cannot leave depth temporarily off.
            fieldMutation(mesh);
            const auto result=components->refreshRenderState(componentContext(),memory(),mesh.captured.token,after);
            if(result.status!=tc::Status::Ready){out.status=result.status;if(out.status==tc::Status::WriteUncertain)latchFieldCleanup();return out;}out.changed=true;
        }
        const auto closing=read(restoring);if(closing.status!=tc::Status::Ready){out.status=closing.status;return out;}
        if(closing.values!=after){out.status=tc::Status::SourceChanged;return out;}
        for(std::size_t i=0;i<relinquish.size();++i)if(relinquish[i])mesh.fields[i].owned=false;
        return out;
    }
    bool cleanupOperation(const tw::Request& r)const noexcept{
        const auto op=r.at(5);
        if((op=="componentRetire"||op=="componentSettleExtinct")&&r.count==10)return true;
        return op=="contextCurrent"||op=="holderSnapshot"||op=="identityCurrent"||op=="generationEnd"||op=="generationQuarantine"||op=="quarantineReclaim"||op=="neutralizeEncoder"||
            (op=="holderTransact"&&(r.at(10)=="clear"||r.at(10)=="verify"))||
            (op=="componentCurrent"&&r.at(10)=="1")||op=="componentRead"||op=="componentInvoke"||
            (op=="componentReplaceField"&&r.at(13)=="1")||(op=="componentReplaceMaterial"&&r.at(13)=="1")||
            (op=="componentFields"&&r.count==12&&r.at(10)=="release"&&r.at(11)=="0")||
            (op=="componentFieldsBatch"&&r.count>=13&&r.count<=20&&r.at(9)=="release"&&r.at(10)=="0")||
            (op=="camera"&&(r.at(9)=="verify"||r.at(9)=="remove"));
    }
    template<class ReadAdmission>bool readAdmitted(const tw::Request& r,bool allocationRequested,ReadAdmission&& check)const{
        // Existing exact cleanup is never denied by an allocation reserve.
        // Its selected-view/Host/ledger/final gates still execute normally.
        return allocationRequested||cleanupOperation(r)||check();
    }
    static std::string handle(char prefix,std::uint64_t n){char b[24]{};std::snprintf(b,sizeof(b),"%c%016llx",prefix,static_cast<unsigned long long>(n));return b;}
    static bool handleNumber(std::string_view text,char kind,std::uint64_t& n){n=0;if(text.size()!=17||text[0]!=kind)return false;
        const auto r=std::from_chars(text.data()+1,text.data()+text.size(),n,16);return r.ec==std::errc{}&&r.ptr==text.data()+text.size()&&n;}
    Object* object(std::string_view name){std::uint64_t n=0;if(!handleNumber(name,'o',n))return nullptr;for(auto& o:objectsLedger)if(o.occupied&&o.id==n)return &o;return nullptr;}
    Object* remember(const cp::Identity& id){if(!cp::identity(id,true))return nullptr;
        for(auto& o:objectsLedger)if(o.occupied&&o.identity==id)return &o;
        for(auto& o:objectsLedger)if(!o.occupied&&handleSequence<UINT64_MAX){o={true,++handleSequence,id};return &o;}return nullptr;}
    void discardCaptures()noexcept{
        for(std::size_t i=0;i<captureCount;++i)if(captureItems[i].created&&components)
            components->retireToken(captureItems[i].captured.token,captureGeneration);
        captureItems={};captureObjects={};captureCount=captureObjectCount=0;captureSequence=captureGeneration=0;captureScope={};captureName={};
    }
    std::uint64_t stageCaptureObject(const cp::Identity& id){
        if(!cp::identity(id,true))return 0;
        for(const auto& o:objectsLedger)if(o.occupied&&o.identity==id)return o.id;
        for(std::size_t i=0;i<captureObjectCount;++i)if(captureObjects[i].value.identity==id)return captureObjects[i].value.id;
        if(captureObjectCount==captureObjects.size()||handleSequence==UINT64_MAX)return 0;
        for(auto& o:objectsLedger)if(!o.occupied){bool reserved=false;
            for(std::size_t i=0;i<captureObjectCount;++i)reserved=reserved||captureObjects[i].target==&o;
            if(!reserved){const auto idValue=++handleSequence;captureObjects[captureObjectCount++]={&o,{true,idValue,id}};return idValue;}}
        return 0;
    }
    bool stageCapture(CaptureItem& item){
        if(captureCount==1){captureSequence=sequence;captureGeneration=generation;captureScope=scopeName;captureName=generationName;}
        for(auto& m:meshes)if(m.occupied&&m.captured.token.value==item.captured.token.value){item.mesh=&m;item.handle=m.handle;break;}
        if(!item.mesh){if(handleSequence==UINT64_MAX)return false;
            for(auto& m:meshes)if(!m.occupied){bool reserved=false;
                for(std::size_t i=0;i+1<captureCount;++i)reserved=reserved||captureItems[i].mesh==&m;
                if(!reserved){item.mesh=&m;item.newMesh=true;item.handle=++handleSequence;break;}}
            if(!item.mesh)return false;}
        item.objects={stageCaptureObject(item.captured.component),stageCaptureObject(item.captured.actor),stageCaptureObject(item.captured.rootComponent)};
        return item.objects[0]&&item.objects[1]&&item.objects[2];
    }
    bool commitCaptures(bool closed,std::uint64_t closingEpoch)noexcept{
        if(!captureCount)return true;
        if(!closed||terminal||phase||inspectionID||closingEpoch!=inspectionEpoch.load(std::memory_order_acquire)||
            entryView.thread!=GetCurrentThreadId()||!cv::same(entryView.snapshot,selected)||sequence!=captureSequence||generation!=captureGeneration||
            captureScope.view()!=scopeName.view()||captureName.view()!=generationName.view())return false;
        for(std::size_t i=0;i<captureObjectCount;++i)if(!captureObjects[i].target||captureObjects[i].target->occupied)return false;
        for(std::size_t i=0;i<captureCount;++i){const auto& item=captureItems[i];if(!item.mesh)return false;
            if(item.newMesh){if(item.mesh->occupied)return false;}
            else if(!item.mesh->occupied||item.mesh->handle!=item.handle||item.mesh->captured.token.value!=item.captured.token.value||
                item.mesh->captured.component!=item.captured.component||item.mesh->captured.actor!=item.captured.actor||
                item.mesh->captured.rootComponent!=item.captured.rootComponent||item.mesh->captured.world!=item.captured.world)return false;}
        for(std::size_t i=0;i<captureObjectCount;++i)*captureObjects[i].target=captureObjects[i].value;
        for(std::size_t i=0;i<captureCount;++i){auto& item=captureItems[i];if(item.newMesh)*item.mesh={true,item.handle,item.captured};item.created=false;}
        captureItems={};captureObjects={};captureCount=captureObjectCount=0;captureSequence=captureGeneration=0;captureScope={};captureName={};return true;
    }
    static void captureRecord(tw::Json& j,const CaptureItem& item){
        mp::Identity4 id{},ownerID{},worldID{};mp::project(item.captured.component,id);mp::project(item.captured.actor,ownerID);mp::project(item.captured.world,worldID);
        j.raw("{\"mesh\":").text(handle('o',item.objects[0])).raw(",\"ownership\":{\"identity\":");identity(j,id,handle('o',item.objects[0]));
        j.raw(",\"owner\":");identity(j,ownerID,handle('o',item.objects[1]));j.raw(",\"root\":").text(handle('o',item.objects[2])).raw(",\"world\":");identity(j,worldID);
        j.raw(",\"path\":[],\"nativeToken\":").text(handle('c',item.handle)).raw(",\"rootToken\":").text(handle('r',item.captured.root.value)).raw("}}");
    }
    Mesh* mesh(std::string_view name){std::uint64_t n=0;if(!handleNumber(name,'c',n))return nullptr;for(auto& m:meshes)if(m.occupied&&m.handle==n)return &m;return nullptr;}
    Material* mid(std::string_view name){auto* o=object(name);if(!o)return nullptr;for(auto& m:mids)if(m.occupied&&m.handle==o->id&&m.identity==o->identity)return &m;return nullptr;}
    bool find(const wchar_t* path,cp::Identity& id){const void* result=nullptr;
        return passive()&&cr::callGetter(bindings.reflection().getter(cr::Role::FindObject),result,static_cast<const void*>(nullptr),static_cast<const void*>(nullptr),path,false,static_cast<const void*>(nullptr))&&
            passive()&&ti::capture(memory(),bindings.reflection(),objects,reinterpret_cast<Address>(result),id,false);}
    bool qualificationCurrent(const cp::Identity& parent,const tm::AssetQualification& q){
        if(!passive()||parent.klass!=q.materialClass.address)return false;
        for(const auto& id:{parent,q.materialClass,q.parentPackage,q.enginePackage})
            if(!ti::same(memory(),bindings.reflection(),objects,id,false))return false;
        const std::array<Address,4> references{{q.parentOuterCell,q.parentPackageOuterCell,q.classOuterCell,q.engineOuterCell}};
        const std::array<Address,4> wanted{{q.parentPackage.address,0,q.enginePackage.address,0}};
        for(std::size_t i=0;i<references.size();++i){Address value=0;
            if(!cp::pointer(references[i])||!passive()||!cr::rawRead(memory(),references[i],value)||value!=wanted[i])return false;}
        return passive();
    }
    bool coldLiteral(const wchar_t* text,std::uint64_t& name){
        const auto r=bindings.reflection().runtime();Address constructor=0,closingConstructor=0;
        std::uint8_t readyByte=0,closingReady=0;
        if(!passive()||!cr::rawRead(memory(),r+camera_owner::constructorReadyRva,readyByte)||readyByte!=1||
            !cr::rawRead(memory(),r+camera_owner::constructorPointerRva,constructor)||!cp::codePointer(constructor))return false;
        camera_owner::NameStorage storage{};void* returned=nullptr;
        if(!cr::callGetter(bindings.reflection().ownerGetter(camera_owner::Role::NameFindConstructor),returned,
            &storage,text,std::int32_t{0},static_cast<void*>(nullptr))||returned!=&storage||!passive())return false;
        name=camera_owner::word(storage);
        return camera_owner::plain(name)&&cr::rawRead(memory(),r+camera_owner::constructorReadyRva,closingReady)&&closingReady==1&&
            cr::rawRead(memory(),r+camera_owner::constructorPointerRva,closingConstructor)&&closingConstructor==constructor&&passive();
    }
    bool qualifyAsset(const cp::Identity& parent,const cp::Identity& materialClass,const wchar_t* parentPackageName,tm::AssetQualification& q){
        q={};q.materialClass=materialClass;Address package=0,enginePackage=0,root=0;
        const auto outer=[&](Address object,Address& cell,Address& value){return passive()&&
            cr::callGetter(bindings.reflection().getter(cr::Role::Outer),cell,reinterpret_cast<const void*>(object))&&passive()&&cp::pointer(cell)&&
            cr::rawRead(memory(),cell,value)&&passive();};
        if(parent.klass!=materialClass.address||!outer(parent.address,q.parentOuterCell,package)||
            !ti::capture(memory(),bindings.reflection(),objects,package,q.parentPackage,false)||
            !outer(package,q.parentPackageOuterCell,root)||root||
            !outer(materialClass.address,q.classOuterCell,enginePackage)||
            !ti::capture(memory(),bindings.reflection(),objects,enginePackage,q.enginePackage,false)||
            !outer(enginePackage,q.engineOuterCell,root)||root)return false;
        // The fixed path is sealed by its exact full FNames and real UPackage
        // class too. A callback cannot move an earlier lookup to a different
        // root package and have that new Outer silently become qualification.
        Address packageType=0;std::uint64_t parentName=0,engineName=0;
        if(!passive()||!cr::callGetter(bindings.get(hn::Entry::PackageType),packageType)||!passive()||
            q.parentPackage.klass!=packageType||q.enginePackage.klass!=packageType||
            !coldLiteral(parentPackageName,parentName)||q.parentPackage.name!=parentName||
            !coldLiteral(L"/Script/Engine",engineName)||q.enginePackage.name!=engineName)return false;
        return qualificationCurrent(parent,q);
    }

    bool initialize(void* state){
        namespace log=thermal_init_status;using S=log::Stage;
        if(ownerState&&(ownerState!=state||ownerThread!=GetCurrentThreadId())){log::finish(S::OwnerChanged);terminal=true;host.ownerLost();return false;}
        if(terminal){log::finish(S::Terminal);return false;}
        if(!state){log::finish(S::NullState);return false;}
        log::stage(S::HostResident);const auto resident=host.ensureResident();
        if(resident!=th::Status::Ok){log::finish(S::HostResident,static_cast<unsigned>(resident));return false;}
        log::stage(S::AttachOwner);
        if(!owner){owner=host.attachOwner(state);if(owner){ownerState=state;ownerThread=GetCurrentThreadId();}}if(!owner){log::finish(S::AttachOwner);return false;}
        if(initialized)return true;
        log::stage(S::Modules);
        game=reinterpret_cast<Address>(GetModuleHandleW(nullptr));runtime=reinterpret_cast<Address>(GetModuleHandleW(L"UE4SS.dll"));
        const cr::Memory raw{nullptr,&cr::windowsRead,&cr::windowsThread};
        log::stage(S::HolderBinding);
        const auto bound=hn::bindModules(raw,game,runtime,&cr::windowsResolve,nullptr);
        if(!bound.bindings.ready()){log::binding(bound.observation);log::finish(S::HolderBinding,static_cast<unsigned>(bound.status));return false;}
        log::stage(S::LuaProfile);
        if(!lua_probe::exact_entry_profiles({nullptr,&cr::windowsRead,&executable},runtime)){log::finish(S::LuaProfile);return false;}
        bindings=bound.bindings;log::stage(S::ViewBinding);viewBindings=cv::Bindings::bind(bindings.reflection(),raw,&cr::windowsResolve,nullptr);
        log::stage(S::MaterialBinding);
        const auto mb=tm::Bindings::bind(bindings.reflection(),raw,&cr::windowsResolve,nullptr);
        log::stage(S::ComponentBinding);
        const auto cb=tc::bindModules(raw,game,runtime,&cr::windowsResolve,nullptr);
        log::stage(S::CameraBinding);
        const auto ab=ca::bindModules(raw,game,runtime,&cr::windowsResolve,nullptr);
        if(!viewBindings.ready()){log::finish(S::ViewBinding);return false;}
        if(!mb.ready()){log::finish(S::MaterialBinding);return false;}
        if(!cb.bindings.ready()){log::finish(S::ComponentBinding,static_cast<unsigned>(cb.status));return false;}
        if(!ab.bindings.ready()){log::finish(S::CameraBinding,static_cast<unsigned>(ab.status));return false;}
        log::stage(S::Random);std::array<unsigned char,16> random{};
        const auto rng=BCryptGenRandom(nullptr,random.data(),static_cast<ULONG>(random.size()),BCRYPT_USE_SYSTEM_PREFERRED_RNG);
        if(rng<0){log::finish(S::Random,static_cast<unsigned>(rng));return false;}
        constexpr char digits[]="0123456789abcdef";for(std::size_t i=0;i<random.size();++i){nonce[i*2]=digits[random[i]>>4];nonce[i*2+1]=digits[random[i]&15];}
#define LUA_ENTRY(member,rva) lua.member=reinterpret_cast<decltype(lua.member)>(runtime+rva)
        LUA_ENTRY(gettop,0x938580);LUA_ENTRY(type,0x939b50);LUA_ENTRY(tolstring,0x939950);LUA_ENTRY(pushlstring,0x938cd0);LUA_ENTRY(pcallk,0x938980);
        LUA_ENTRY(checkstack,0x937bd0);LUA_ENTRY(pushcclosure,0x938b30);LUA_ENTRY(pushlightuserdata,0x938c90);LUA_ENTRY(touserdata,0x939af0);
#undef LUA_ENTRY
        log::stage(S::ViewAllocation);view=std::make_unique<cv::Provider>(bindings.reflection(),viewBindings,memory());
        log::stage(S::HolderAllocation);holder=std::make_unique<hn::Provider>(bindings,memory());
        log::stage(S::AnchorAllocation);
        anchors=std::make_unique<thermal_anchors::Provider>(bindings.reflection(),bindings);
        log::stage(S::PoolAllocation);pool=std::make_unique<mp::Port>(*holder,true);
        log::stage(S::MaterialAllocation);materials=std::make_unique<tm::Factory>(mb);
        log::stage(S::ComponentAllocation);
        components=std::make_unique<tc::Provider>(cb.bindings,tc::Ports{this,&componentCurrent,&acquisition});
        log::stage(S::CameraAllocation);
        camera=std::make_unique<ca::Provider>(ab.bindings,ca::Ports{this,&cameraCurrent,&verifyPP,&setMode});
        initialized=true;log::stage(S::Ready);return true;
    }
    // The stack observation is made here in the genuine incoming native call,
    // never accepted from the earlier JSON diagnostic. No writer uses this
    // inspection epoch. Its only persistent product is Provider's own cache.
    bool inspect(Address cameraCandidate,Address actorCandidate,Address worldCandidate){
        anchorAdvanced=false;
        camera_stack::ReadBudget budget{{nullptr,&cr::windowsRead,&cr::windowsThread}};
        route=budget.memory();if(inspectionEpoch.load()==UINT64_MAX)return false;inspectionID=inspectionEpoch.fetch_add(1)+1;
        objects={};objects.epoch=&inspectionEpoch;objects.expectedEpoch=inspectionID;objects.expectedThread=GetCurrentThreadId();
        struct End {Impl& s;~End(){s.inspectionEpoch.fetch_add(1);s.inspectionID=0;s.route={};s.objects={};}}end{*this};
        const auto before=camera_stack::captureWindows(runtime,budget);
        if(before.status!=camera_stack::Status::Observed||!nativeGT()||!ti::capture(memory(),bindings.reflection(),objects,cameraCandidate,objects.camera)||
            !ti::capture(memory(),bindings.reflection(),objects,actorCandidate,objects.cameraActor)||!ti::capture(memory(),bindings.reflection(),objects,worldCandidate,objects.world))return false;
        const auto observed=view->observe(objects,before.nativeEngineCandidate);
        if(observed.status==cv::Status::BadIdentity&&observed.field==cv::Field::ControllerManager){
            const auto acquired=anchors->acquireManager(memory(),objects,observed);
            anchorAdvanced=acquired.status==thermal_anchors::Status::Allocated;
        }
        const auto after=camera_stack::captureWindows(runtime,budget);
        if(!camera_stack::same(before,after)||!nativeGT()||!passive()){anchorAdvanced=false;return false;}
        if(observed.status!=cv::Status::Observed){failed(Failure::View,observed.status);return false;}
        selected=observed.snapshot;viewReady=true;return true;
    }
    bool coldBootstrap(camera_stack::ReadBudget* shared=nullptr){
        if(!coldStage()||!viewReady||phase||inspectionID||coldRawView||inspectionEpoch.load()==UINT64_MAX)return false;
        // Lookup/FName/reflection callbacks may initialize internal caches.
        // This grants no object writer/root/ProcessEvent capability. One
        // shared budget brackets the entire unit, including both witnesses.
        camera_stack::ReadBudget local{{nullptr,&cr::windowsRead,&cr::windowsThread}};
        auto& budget=shared?*shared:local;
        route=budget.memory();inspectionID=inspectionEpoch.fetch_add(1)+1;
        objects={selected.objects[static_cast<std::size_t>(cv::Object::Camera)],
            selected.objects[static_cast<std::size_t>(cv::Object::Actor)],
            selected.objects[static_cast<std::size_t>(cv::Object::World)],
            &inspectionEpoch,inspectionID,GetCurrentThreadId()};
        struct End {Impl& s;~End(){s.coldRawView=false;if(s.view)s.view->invalidatePreparedRaw();s.inspectionEpoch.fetch_add(1);s.inspectionID=0;s.route={};s.objects={};}}end{*this};
        const auto before=camera_stack::captureWindows(runtime,budget);
        if(before.status!=camera_stack::Status::Observed||
            before.nativeEngineCandidate!=selected.objects[static_cast<std::size_t>(cv::Object::Engine)].address||
            !nativeGT()||!current()){quarantineCold();return false;}
        // The FULL opening renewal just armed this Provider's exact raw
        // closure. Its replay remains fresh after every callback, but cannot
        // escape this single inspection unit or become writer permission.
        coldRawView=true;
        auto next=stage;auto nextMaterial=materialStep;bool good=false;
        cp::Identity pp=parentPP,encoder=parentEncoder;auto ppQ=ppQualification,encoderQ=encoderQualification;
        if(stage==Bootstrap::Assets){cp::Identity materialClass{};
            good=find(L"/Script/Engine.Material",materialClass)&&
                find(L"/ZoneFPVThermal/Thermal/M_PP_ThermalStencilComposite.M_PP_ThermalStencilComposite",pp)&&
                find(L"/ZoneFPVThermal/Thermal/M_ThermalEncoder.M_ThermalEncoder",encoder)&&
                pp.klass==materialClass.address&&encoder.klass==materialClass.address&&
                qualifyAsset(pp,materialClass,L"/ZoneFPVThermal/Thermal/M_PP_ThermalStencilComposite",ppQ)&&
                qualifyAsset(encoder,materialClass,L"/ZoneFPVThermal/Thermal/M_ThermalEncoder",encoderQ);
            if(good)next=afterAssetsStage();else failed(Failure::Assets,1u);
        }else if(stage==Bootstrap::HolderMetadata){
            const auto r=holder->preflight(context());good=r.status==hn::Status::Ready;
            if(good)next=materialStep<5?Bootstrap::Materials:Bootstrap::Components;
            else failedProvider(Failure::HolderPrepare,r.status,r.calls,r.reads);
        }else if(stage==Bootstrap::Materials){
            if(materialStep<5){const auto r=materials->prepareCold(memory(),context(),static_cast<tm::Function>(materialStep));
                good=r==tm::Status::Ready;if(good){++nextMaterial;if(nextMaterial==5)next=Bootstrap::Components;}
                else {const auto counts=materials->lastCounts();failedProvider(Failure::MaterialPrepare,r,counts.calls,counts.reads);}}
        }else if(stage==Bootstrap::Components){const auto r=components->prepareStep(componentContext(),memory());
            good=r==tc::Status::Pending||r==tc::Status::Ready;if(r==tc::Status::Ready)next=Bootstrap::Camera;
            if(!good)failed(Failure::ComponentPrepare,r);
        }else if(stage==Bootstrap::Camera){const auto r=camera->prepareStep(cameraContext(),memory());
            good=r.status==ca::Status::Pending||r.status==ca::Status::Ready;if(r.status==ca::Status::Ready)next=afterMetadataStage();
            if(!good)failed(Failure::CameraPrepare,r.status);
        }
        // Providers may already have tentative metadata. A failed closing
        // witness quarantines the Service; those caches cannot be adopted by
        // a later request. Existing process ownership/debt is never erased.
        coldRawView=false; // FULL closing reflection renewal and stack witness
        const bool selectedCurrent=(good||stage==Bootstrap::Assets)&&passive()&&nativeGT()&&current();
        const auto after=selectedCurrent?camera_stack::captureWindows(runtime,budget):camera_stack::Observation{};
        if(stage==Bootstrap::Assets&&!good&&selectedCurrent&&camera_stack::same(before,after)&&passive()){
            // A missing package on a verified view has not created a holder or changed any render state.
            // Yield to subsequent game-thread pumps, then let generationEnd release this empty generation.
            return ++assetWaits<=3;
        }
        const bool assetsCurrent=stage!=Bootstrap::Assets||(good&&selectedCurrent&&
            qualificationCurrent(pp,ppQ)&&qualificationCurrent(encoder,encoderQ));
        if(!good||!selectedCurrent||!assetsCurrent||!camera_stack::same(before,after)||!passive()){
            if(failure==Failure::None)failed(Failure::ViewChanged,2u);
            quarantineCold();return false;
        }
        parentPP=pp;parentEncoder=encoder;ppQualification=ppQ;encoderQualification=encoderQ;
        stage=next;materialStep=nextMaterial;++progress;return true;
    }
    // Reflection getter work is a read-only preparation, not a writer phase.
    // The real Host phase replays the exact raw dependency closure before
    // every current() callback; all object writes remain metered there.
    bool proveEntryView(const cv::Snapshot& expected,camera_stack::Observation& witness,std::uint64_t& closingEpoch,bool* extinctionCurrent=nullptr){
        if(phase||inspectionID||inspectionEpoch.load()==UINT64_MAX)return false;
        camera_stack::ReadBudget budget{{nullptr,&cr::windowsRead,&cr::windowsThread}};
        route=budget.memory();inspectionID=inspectionEpoch.fetch_add(1)+1;
        objects={expected.objects[static_cast<std::size_t>(cv::Object::Camera)],
            expected.objects[static_cast<std::size_t>(cv::Object::Actor)],
            expected.objects[static_cast<std::size_t>(cv::Object::World)],
            &inspectionEpoch,inspectionID,GetCurrentThreadId()};
        struct End {Impl& s;~End(){s.inspectionEpoch.fetch_add(1);s.inspectionID=0;s.route={};s.objects={};}}end{*this};
        const bool extinctBefore=fieldExtinctionCurrent(budget.memory());
        const auto before=camera_stack::captureWindows(runtime,budget);
        if(before.status!=camera_stack::Status::Observed||
            before.nativeEngineCandidate!=expected.objects[static_cast<std::size_t>(cv::Object::Engine)].address||!nativeGT())return false;
        const auto observed=view->renewCached(objects);
        if(observed.status!=cv::Status::Observed){failed(Failure::View,observed.status);return false;}
        const auto after=camera_stack::captureWindows(runtime,budget);
        if(!cv::same(observed.snapshot,expected)||!passive()||!nativeGT()||!camera_stack::same(before,after)){
            failed(Failure::ViewChanged,3u);return false;
        }
        const bool extinctAfter=fieldExtinctionCurrent(budget.memory());
        if(!passive())return false;
        if(extinctionCurrent)*extinctionCurrent=extinctBefore&&extinctAfter;
        else if(!extinctBefore||!extinctAfter)return false;
        // This is the only expected closing value. Do not adopt a newer
        // epoch sampled after return: it may belong to a rejected reentry.
        closingEpoch=inspectionID+1;witness=after;return true;
    }
    bool closeDeadlineView(){
        // The expired Host context is gone. Replay only the already armed raw
        // closure under a separate bounded inspection scope. This permits an
        // inert Pending response, never a writer proof or provider operation.
        if(phase||inspectionID||!view||!entryView.valid||inspectionEpoch.load()>=UINT64_MAX-1)return false;
        camera_stack::ReadBudget budget{{nullptr,&cr::windowsRead,&cr::windowsThread}};
        route=budget.memory();inspectionID=inspectionEpoch.fetch_add(1)+1;
        objects={entryView.snapshot.objects[static_cast<std::size_t>(cv::Object::Camera)],
            entryView.snapshot.objects[static_cast<std::size_t>(cv::Object::Actor)],
            entryView.snapshot.objects[static_cast<std::size_t>(cv::Object::World)],
            &inspectionEpoch,inspectionID,GetCurrentThreadId()};
        struct End {Impl& s;~End(){s.inspectionEpoch.fetch_add(1);s.inspectionID=0;s.route={};s.objects={};}}end{*this};
        const auto before=camera_stack::captureWindows(runtime,budget);
        if(!camera_stack::same(entryView.stack,before))return false;
        const auto observed=view->renewPreparedRaw(objects);
        if(observed.status!=cv::Status::Observed||!cv::same(observed.snapshot,entryView.snapshot)||!passive())return false;
        const auto after=camera_stack::captureWindows(runtime,budget);
        return passive()&&camera_stack::same(before,after);
    }
    void envelope(tw::Json& j,std::uint64_t seq){j.raw("{\"nonce\":").text({nonce.data(),32}).raw(",\"seq\":").number(seq).raw(",\"result\":[");}
    bool reject(tw::Json& j,std::string_view reason){j.raw("null,").text(quarantineFailure(reason)).raw("]}");return j.good();}
    bool rejectHost(tw::Json& j,const tw::Request& r,th::Status status){
        const auto op=r.at(5);
        const bool release=(op=="componentFields"&&r.count==12&&r.at(10)=="release"&&r.at(11)=="0")||
            (op=="componentFieldsBatch"&&r.count>=13&&r.count<=20&&r.at(9)=="release"&&r.at(10)=="0");
        // The authenticated Lua release retry contract requires false, not
        // JSON null (Lua nil). Keep the same failed outcome and exact owned
        // ledger; this only permits its bounded, individually re-proved
        // restore retry. Other operations and failures remain ordinary null
        // rejections and can never acquire that retry hint.
        if(status==th::Status::Deadline&&release){
            j.boolean(false).raw(",").text(failureText(status)).raw("]}");return j.good();
        }
        return reject(j,failureText(status));
    }
    void pending(tw::Json& j){j.raw("{\"contract\":\"ZoneFPV.ThermalWriter/1\",\"status\":\"Pending\",\"scheduleBurst\":2,\"step\":").number(progress).raw("}");}
    void prepareReply(tw::Json& j,bool eligible){j.raw("{\"contract\":\"ZoneFPV.ThermalWriter/1\",\"status\":\"Pending\",\"step\":").number(progress)
        .raw(",\"scheduleBurst\":2,\"prepareOnly\":").boolean(eligible).raw("}]}");}
    template<class Resource,class Step>
    bool prepareGeneration(const tw::Request& r,tw::Json& j,Resource&& admitted,Step&& step){
        if(r.count!=9||progress>256)return reject(j,"native preparation schema");
        if(generation){
            if(scopeName.view()!=r.at(3)||generationName.view()!=r.at(4))return reject(j,"scope or generation changed");
            if(viewReady){std::uint64_t cameraCandidate=0,actorCandidate=0,worldCandidate=0;
                if(!r.number(6,cameraCandidate,16)||!r.number(7,actorCandidate,16)||!r.number(8,worldCandidate,16)||
                    cameraCandidate!=selected.objects[static_cast<std::size_t>(cv::Object::Camera)].address||
                    actorCandidate!=selected.objects[static_cast<std::size_t>(cv::Object::Actor)].address||
                    worldCandidate!=selected.objects[static_cast<std::size_t>(cv::Object::World)].address)return reject(j,"native selected view changed");}
        }
        // This verb never creates a generation, discovers its selected view,
        // enters Host, or crosses into any holder/writer stage. False is only
        // a scheduling boundary; even Ready cannot publish readiness here.
        if(!generation||!viewReady||ready||!coldStage()){prepareReply(j,false);return true;}
        if(terminal||cleanupOnly||hostDebt||phase||inspectionID||progress>=256)return reject(j,"native preparation unavailable");
        for(unsigned unit=0;unit<16&&coldStage()&&!ready;++unit){
            if(progress>=256)return reject(j,"native preparation unavailable");
            if(!admitted())break;
            const auto previous=progress;
            if(!step())return reject(j,failureText());
            if(progress==previous)break;
        }
        prepareReply(j,coldStage()&&!ready);return true;
    }
    void rawResult(tw::Json& j,const mp::RawResult& r,std::string_view created={}){
        j.raw("{\"proof\":");proof(j,r.proof);j.raw(",\"index\":").number(r.index).raw(",\"nativeTicket\":").text(r.nativeTicket.view())
            .raw(",\"readback\":").boolean(r.readback).raw(",\"matched\":").boolean(r.matched).raw(",\"writeAttempted\":").boolean(r.writeAttempted).raw(",\"setterOK\":").boolean(r.setterOK);
        if(r.before){j.raw(",\"before\":");descriptor(j,*r.before);}if(r.after){j.raw(",\"after\":");descriptor(j,*r.after);}
        if(!created.empty())j.raw(",\"created\":true,\"object\":").text(created);j.raw("}");
    }
    void rememberOutcome(const mp::Outcome& outcome,std::size_t index,std::uint64_t root=0){
        hasReceipt=outcome.raw.has_value()||outcome.nativeBudgetKnown;pendingReceipt=outcome.receipt;pendingMutation=outcome.raw&&outcome.raw->writeAttempted;mutationKinds=pendingMutation?OtherCleanup:0;
        if(!outcome.raw||index<1||index>cells.size())return;auto& c=cells[index-1];const auto& r=*outcome.raw;
        if(outcome.status==mp::Status::Applied&&r.after&&acquisitionSequence<UINT64_MAX){c.held=true;c.debt=false;c.acquisition=++acquisitionSequence;c.descriptor=*r.after;c.ticket=r.nativeTicket;c.root=root;}
        else if(outcome.status==mp::Status::Cleared)c.held=false;
        else if(outcome.status!=mp::Status::Verified)c.debt=true;
    }
    template<class Step>static hn::Report prepareHolderBatch(Step&& step){
        hn::Report result;std::size_t calls=0,reads=0;
        // Reuse at most four bounded256-cell units in this same reserved Host
        // phase. Every unit retains its complete guards, double zero read and
        // final whole-array sweep; all raw work shares the unchanged quotas.
        for(unsigned i=0;i<4;++i){result=step();calls+=result.calls;reads+=result.reads;
            if(result.status!=hn::Status::Pending)break;}
        result.calls=calls;result.reads=reads;return result;
    }
    bool bootstrap(th::Call& call,tw::Json& j,bool allocationAdmitted){
        if(progress>=256)return false;
        auto p=call.reserve(7);if(!p)return false;phase=&p;route=p.memory();const auto e=p.context();objects.epoch=e.epoch;objects.expectedEpoch=e.expectedEpoch;objects.expectedThread=e.expectedThread;
        bool done=false;
        if(stage==Bootstrap::HolderCreate){if(holder->bootstrapResumeState()!=hn::BootstrapResume::ConstructorReturned&&!allocationAdmitted){failed(Failure::Assets,2u);return false;}const auto r=holder->create(context(),true);if(r.status!=hn::Status::Pending){failedProvider(Failure::HolderCreate,r.status,r.calls,r.reads);return false;}holderCreated=true;stage=Bootstrap::HolderFinish;done=true;
        }else if(stage==Bootstrap::HolderFinish){const auto r=holder->reconcileRoot(context(),true);if(r.status!=hn::Status::Pending){failedProvider(Failure::HolderPrepare,r.status,r.calls,r.reads);return false;}
            if(holder->bootstrapResumeState()==hn::BootstrapResume::Preparing){holderFinalized=true;stage=Bootstrap::HolderPrepare;}done=true;
        }else if(stage==Bootstrap::HolderPrepare){const auto r=prepareHolderBatch([&]{return holder->prepareStep(context(),hn::prepareBatchCells);});if(r.status!=hn::Status::Pending&&r.status!=hn::Status::Ready){failedProvider(Failure::HolderPrepare,r.status,r.calls,r.reads);return false;}
            if(r.status==hn::Status::Ready){holderReady=true;stage=Bootstrap::Complete;}done=true;
        }else if(stage==Bootstrap::Complete){holderProof=pool->snapshot(context());if(!holderProof)return false;ready=true;return true;}
        if(done){++progress;pending(j);}return done;
    }
    void readyReply(tw::Json& j){
        std::uint8_t mask=0;if(!components->defaultWriteMask(mask)){j.raw("null");return;}mp::Identity4 guard{};mp::project(objects.world,guard);
        j.raw("{\"contract\":\"ZoneFPV.ThermalWriter/1\",\"writerPermission\":\"Verified\",\"ready\":true,\"componentFieldsBatch\":true,\"componentSettleExtinct\":true,\"componentCaptureBatch\":true,\"componentCaptureBatchMax\":4,\"componentRenderRefresh\":true,\"componentRenderRefreshNoToggle\":true,\"holderCapacity\":2177,\"encoderParameter\":\"EncodedTemperature\",\"system\":\"@system\",\"systemIdentity\":");identity(j,guard,"@system");
        j.raw(",\"quarantineReclaim\":true,\"quarantineArchiveCount\":").number(quarantinedCount).raw(",\"binaryProfile\":").text(bindings.reflection().updated()?"shipping-2bd3f115-ue4ss-d7e7826d":"shipping-61bc1e03-ue4ss-d7e7826d");
        j.raw(",\"reflection\":{\"trusted\":true,\"epoch\":").text(scopeName.view()).raw(",\"targetProfile\":").text(profile).raw(",\"functions\":{");
        const std::array<const char*,7> names{{"SetRenderCustomDepth","SetCustomDepthStencilValue","SetCustomDepthStencilWriteMask","GetNumMaterials","GetMaterial","SetMaterial","GetConsoleVariableIntValue"}};
        const std::array<const char*,7> args{{"[\"bool\"]","[\"int32\"]","[\"ERendererStencilMask\"]","[]","[\"int32\"]","[\"int32\",\"UMaterialInterface*\"]","[\"FString\"]"}};
        const std::array<const char*,7> result{{"void","void","void","int32","UMaterialInterface*","void","int32"}};
        for(std::size_t i=0;i<names.size();++i){if(i)j.raw(",");j.text(names[i]).raw(":{\"source\":\"target_reflection\",\"path\":");
            j.text(std::string(i==6?"/Script/Engine.KismetSystemLibrary:":"/Script/Engine.PrimitiveComponent:")+names[i]).raw(",\"args\":").raw(args[i]).raw(",\"result\":").text(result[i]).raw("}");}
        j.raw("},\"stencilMask\":{\"source\":\"target_reflection\",\"path\":\"/Script/Engine.ERendererStencilMask\",\"name\":\"ERSM_Default\",\"representation\":\"integer\",\"bindingVerified\":true,\"value\":").number(mask).raw(",\"validValues\":{");
        bool first=true;for(unsigned n=0;n<256;++n)if(components->enumValue(static_cast<std::uint8_t>(n))){if(!first)j.raw(",");first=false;j.text(std::to_string(n)).raw(":true");}j.raw("}}}}");
    }
    bool execute(std::string_view input,thermal_rpc::Output& out);
    bool operation(const tw::Request&,th::Call&,tw::Json&,bool allocationAdmitted);
    static bool executeThunk(void* u,std::string_view input,thermal_rpc::Output& out){return static_cast<Impl*>(u)->execute(input,out);}
    static void delivered(void* u,bool ok)noexcept{auto& s=*static_cast<Impl*>(u);
        if(s.recoveryReentryPoison.load(std::memory_order_acquire))s.latchCleanup();
        if(!ok){if(s.hasReceipt&&s.pool)s.pool->deliveryUncertain(s.pendingReceipt);if(s.pendingMutation||s.fieldRecoveryAck.valid)s.latchCleanup();}
        if(s.retireDeliveryHandle){if(!ok)s.retireDeliveryDebt=s.retireDeliveryHandle;
            else if(s.retireDeliveryDebt==s.retireDeliveryHandle)s.retireDeliveryDebt=0;s.retireDeliveryHandle=0;}
        s.hasReceipt=false;s.pendingMutation=false;s.mutationKinds=0;
        if(ok)s.acknowledgeFieldRecovery();s.fieldRecoveryAck={};}
};

// Only Service can mint the providers' private capabilities. The data came
// from this process's live selected view/typed pool, never the wire decoder.
tm::RootToken Service::materialRoot(hn::Context c,cp::Identity w,cp::Identity p,const tm::AssetQualification& q,bool pp){return {c,w,p,q,pp};}

bool Service::Impl::execute(std::string_view input,thermal_rpc::Output& out){
    discardCaptures();archiveReclaim={};quarantineDiagnostic={};
    fieldRetirement={};componentRetirement={};generationEnd={};fieldRecoveryAck={};retireDeliveryHandle=0;preparedViewReads=0;batchFieldCount=batchComponentCount=batchConsumed=0;
    struct ClearRetirement {Impl& s;~ClearRetirement(){s.discardCaptures();s.fieldRetirement={};s.componentRetirement={};s.generationEnd={};s.pendingQuarantineCount=0;s.archiveReclaim={};s.batchFieldCount=s.batchComponentCount=s.batchConsumed=0;}}clearRetirement{*this};
    tw::Request r;tw::Json j(out);failure=Failure::None;failureStatus=0;failureCounts=false;failureCalls=failureReads=0;hostCallCounts={};hostControlCounts={};if(!r.parse(input))return false;hasReceipt=false;pendingMutation=false;mutationKinds=0;
    if(r.count==2&&r.at(1)=="HELLO"){if(sequence)return false;envelope(j,0);j.raw("true]}");return j.good();}
    std::uint64_t seq=0,cameraCandidate=0,actorCandidate=0,worldCandidate=0;
    if(r.count<9||r.at(1)!=std::string_view(nonce.data(),32)||!r.number(2,seq)||seq!=sequence+1||!seq||
        !r.number(6,cameraCandidate,16)||!r.number(7,actorCandidate,16)||!r.number(8,worldCandidate,16)||
        !cp::pointer(cameraCandidate)||!cp::pointer(actorCandidate)||!cp::pointer(worldCandidate))return false;
    sequence=seq;envelope(j,seq);
    const auto op=r.at(5);quarantineDiagnostic.requested=op=="generationQuarantine";
    if(op=="generationPrepare"){
        camera_stack::ReadBudget budget{{nullptr,&cr::windowsRead,&cr::windowsThread}};
        LARGE_INTEGER started{},frequency{};const bool clock=QueryPerformanceFrequency(&frequency)&&frequency.QuadPart>0&&QueryPerformanceCounter(&started);
        return prepareGeneration(r,j,[&]{LARGE_INTEGER now{};
            return clock&&QueryPerformanceCounter(&now)&&now.QuadPart>=started.QuadPart&&
                static_cast<double>(now.QuadPart-started.QuadPart)/static_cast<double>(frequency.QuadPart)<.016&&
                !budget.exhausted&&resources(ResourceUse::ReadOnly,game,budget.memory(),bindings.reflection().updated());},[&]{return coldBootstrap(&budget);})&&j.good();
    }
    if(!generation&&(op=="generationEnd"||op=="generationQuarantine")){
        // The genuine owner/nonce/sequence were checked at the existing entry.
        // Exact completed tuple only; no Host, UObject or saved-pointer query.
        const bool quarantine=op=="generationQuarantine";
        if((quarantine?r.count!=9:r.count!=10)||(quarantine?!ended.quarantined:(r.at(9)!="0"&&r.at(9)!="1")||ended.quarantined)||!ended.valid||ended.scope.view()!=r.at(3)||ended.generation.view()!=r.at(4)||
            ended.camera!=cameraCandidate||ended.actor!=actorCandidate||ended.world!=worldCandidate)return reject(j,"completed generation changed");
        if(quarantine)j.raw("{\"closed\":true,\"quarantined\":true,\"fieldDebt\":").number(ended.quarantined).raw("}");else j.boolean(true);
        j.raw("]}");return j.good();
    }
    if(!generation){if(op!="generationBegin"||generationSequence==UINT64_MAX||!tokenText(r.at(3),scopeName)||!tokenText(r.at(4),generationName))return reject(j,"generation required");
        generation=++generationSequence;progress=0;bootstrapWait={};stage=viewReady?Bootstrap::Assets:Bootstrap::View;
    }else if(scopeName.view()!=r.at(3)||generationName.view()!=r.at(4))return reject(j,"scope or generation changed");
    if(op=="generationEnd"&&!ready&&r.count==10&&(r.at(9)=="0"||r.at(9)=="1")){
        const bool empty=emptyGeneration();if(empty)endEmptyGeneration(cameraCandidate,actorCandidate,worldCandidate);j.boolean(empty).raw("]}");return j.good();
    }
    if(!viewReady){
        if(op!="generationBegin")return reject(j,"native selected view unavailable");
        if(!inspect(cameraCandidate,actorCandidate,worldCandidate)){
            if(anchorAdvanced){++progress;pending(j);j.raw("]}");return j.good();}
            return reject(j,failureText());
        }
        stage=Bootstrap::Assets;++progress;pending(j);j.raw("]}");return j.good();
    }
    const auto& oldCamera=selected.objects[static_cast<std::size_t>(cv::Object::Camera)];
    const auto& oldActor=selected.objects[static_cast<std::size_t>(cv::Object::Actor)];
    const auto& oldWorld=selected.objects[static_cast<std::size_t>(cv::Object::World)];
    if(cameraCandidate!=oldCamera.address||actorCandidate!=oldActor.address||worldCandidate!=oldWorld.address)return reject(j,"native selected view changed");
    if(op=="generationBegin"&&coldStage()){
        if(progress>=256)return reject(j,"native metadata progress exhausted");
        // No allocation-capable writer has started. Keep the same queued
        // metadata unit when current resource floors temporarily deny it.
        camera_stack::ReadBudget budget{{nullptr,&cr::windowsRead,&cr::windowsThread}};
        if(!resources(ResourceUse::ReadOnly,game,budget.memory(),bindings.reflection().updated())){pending(j);j.raw("]}");return j.good();}
        if(!coldBootstrap(&budget))return reject(j,failureText());
        pending(j);j.raw("]}");return j.good();
    }
    const bool bootstrapAttempt=op=="generationBegin"&&!ready;
    if(bootstrapAttempt&&bootstrapWait.pending){
        // The pinned native frame counter is a scheduling scalar only. One
        // bounded raw sample avoids getters, resource queries and another
        // Host/provider attempt while the failed frame is still current.
        th::NativeFrame frame{};
        if(!th::sampleFrameCounterForProfile(bindings.reflection().updated(),game,{nullptr,&cr::windowsRead,&cr::windowsThread},frame)){
            hostDebt=true;return reject(j,"bootstrap frame unavailable");}
        const auto next=bootstrapFrame(frame);
        if(next==BootstrapFrame::Reject){hostDebt=true;return reject(j,"bootstrap frame changed");}
        if(next==BootstrapFrame::Wait){pending(j);j.raw("]}");return j.good();}
    }
    // The same-entry resource snapshot is an allocation admission check, not
    // a UObject writer proof. Query the OS before the timed Host call so its
    // latency cannot consume the native mutation/check budget. All selected
    // view, epoch/thread and writer checks still run inside the real phase.
    const bool allocationRequested=(op=="generationBegin"&&stage==Bootstrap::HolderCreate&&
        (!holder||holder->bootstrapResumeState()!=hn::BootstrapResume::ConstructorReturned))||
        (op=="materialCreateAndHold"&&r.count==16);
    const bool bounded=op=="generationBegin"||fixedCompositor(r);
    const bool allocationAdmitted=allocationRequested&&resources(bounded?ResourceUse::BoundedThermal:ResourceUse::GenericAllocation,game,{nullptr,&cr::windowsRead,&cr::windowsThread},bindings.reflection().updated());
    if(allocationRequested&&!allocationAdmitted){
        if(op=="generationBegin"){pending(j);j.raw("]}");return j.good();}
        if(fixedCompositor(r)){j.raw("{\"status\":\"Deferred\",\"index\":2177,\"allocationAttempted\":false}]}");return j.good();}
        failed(Failure::Assets,2u);return reject(j,failureText());
    }
    if(!readAdmitted(r,allocationRequested,[&]{return resources(ResourceUse::ReadOnly,game,{nullptr,&cr::windowsRead,&cr::windowsThread},bindings.reflection().updated());})){failed(Failure::Assets,2u);return reject(j,failureText());}
    entryView={};entryView.snapshot=selected;
    if(!proveEntryView(entryView.snapshot,entryView.stack,entryView.inspection)||
        entryView.inspection!=inspectionEpoch.load(std::memory_order_acquire)){quarantineCold();return reject(j,failureText());}
    entryView.sequence=sequence;entryView.generation=generation;entryView.thread=GetCurrentThreadId();
    entryView.valid=true;
    struct EntryViewEnd {Impl& s;~EntryViewEnd(){s.entryView.valid=false;if(s.view)s.view->invalidatePreparedRaw();}}entryViewEnd{*this};
    auto call=host.beginCall(owner,incoming,{nullptr,&cr::windowsRead,&cr::windowsThread});if(!call){
        const auto status=call.status();hostControlCounts=host.controlCounts(owner);failed(Failure::Host,status);
        if((op=="componentFieldsBatch"||op=="componentCaptureBatch")&&(status==th::Status::Deadline||status==th::Status::Budget)&&!pendingMutation&&!hasReceipt&&closeDeadlineView()){
            j.raw("{\"consumed\":0,\"items\":[],\"deferred\":true}]}");return j.good();}
        const auto point=holderResume();
        if(bootstrapAttempt&&status==th::Status::Deadline&&bootstrapLedgerClean()&&point.permitted&&preparedScopeCurrent()&&
            deferBootstrapDeadline(status,true,closeDeadlineView(),hostControlCounts.frameSequence,point)){
            pending(j);j.raw("]}");return j.good();}
        if(bootstrapAttempt)hostDebt=true;
        return rejectHost(j,r,status);}
    bool good=false;
    {
        auto p=call.reserve(1);if(p){phase=&p;route=p.memory();const auto e=p.context();objects={oldCamera,oldActor,oldWorld,e.epoch,e.expectedEpoch,e.expectedThread};
            good=nativeGT()&&current();}
        phase=nullptr;route={};
    }
    if(good&&op=="generationBegin"){
        if(!ready){good=bootstrap(call,j,allocationAdmitted);if(good&&ready)readyReply(j);}else readyReply(j);
    }else if(good&&ready)good=operation(r,call,j,allocationAdmitted);else good=false;
    phase=nullptr;route={};objects={};
    hostCallCounts=call.counts();
    const auto final=call.finish();hostControlCounts=host.controlCounts(owner);
    if(final!=th::Status::Ok)quarantineDiagnostic.closure="host_failed";
    if(bootstrapAttempt&&(!good||final!=th::Status::Ok)){ready=false;holderProof.reset();}
    // Never publish a mutation as successful if a callback changed the
    // selected view or native entry stack. Existing intent/debt stays owned.
    const bool entryIntact=preparedScopeCurrent();
    if(bootstrapAttempt&&final==th::Status::Deadline){
        const auto point=holderResume();
        if(bootstrapLedgerClean()&&point.permitted&&entryIntact&&
            deferBootstrapDeadline(final,true,closeDeadlineView(),hostControlCounts.frameSequence,point)){
            out.size=0;tw::Json response(out);envelope(response,seq);pending(response);response.raw("]}");return response.good();}
    }
    if((op=="componentCaptureBatch"||(op=="componentFieldsBatch"&&!batchConsumed&&!batchFieldCount&&!batchComponentCount))&&
        (final==th::Status::Deadline||final==th::Status::Budget)&&!pendingMutation&&!hasReceipt&&entryIntact&&closeDeadlineView()){
        out.size=0;tw::Json response(out);envelope(response,seq);response.raw("{\"consumed\":0,\"items\":[],\"deferred\":true}]}");return response.good();}
    entryView.valid=false;camera_stack::Observation closing{};std::uint64_t closingEpoch=0;bool extinctionCurrent=true;
    const bool closed=good&&final==th::Status::Ok&&entryIntact&&proveEntryView(entryView.snapshot,closing,closingEpoch,&extinctionCurrent)&&
        closingEpoch==inspectionEpoch.load(std::memory_order_acquire)&&camera_stack::same(entryView.stack,closing);
    if(good&&final==th::Status::Ok)quarantineDiagnostic.closure=closed?"verified":"failed";
    if(!extinctionCurrent&&retryExtinctionClosure(closed,closingEpoch)){
        const auto owned=fieldOwnership(*fieldRetirement.mesh);fieldRetirement={};
        // No setter/holder dispatch occurred. Report the still-owned ledger,
        // rather than the speculative zero-debt result staged by operation().
        out.size=0;tw::Json response(out);envelope(response,seq);
        response.raw("{\"ok\":false,\"reason\":\"component extinction witness changed; camera view remains verified\",\"owned\":").number(owned)
            .raw(",\"changed\":false,\"retryable\":true}]}");return response.good();
    }
    if(!extinctionCurrent&&op=="componentSettleExtinct"&&retryExtinctionSettlement(closed,closingEpoch)){
        const auto owned=fieldOwnership(*batchFieldRetirements[0].mesh);batchFieldCount=batchComponentCount=0;
        out.size=0;tw::Json response(out);envelope(response,seq);
        response.raw("{\"settled\":false,\"owned\":").number(owned).raw(",\"retired\":false,\"reason\":\"component extinction witness changed; camera view remains verified\"}]}");
        return response.good();
    }
    if(closed&&extinctionCurrent)stageFieldRecoveryAck();
    const bool retired=extinctionCurrent&&commitFieldRetirement(closed,closingEpoch);
    if(good&&final==th::Status::Ok&&(!closed||!retired)){failed(Failure::ViewChanged,4u);quarantineCold();}
    if(!good||final!=th::Status::Ok||!closed||!retired){
        // Do not deliver an apparently successful applied result after budget,
        // cancellation or an uncertain callback. Native debt remains owned.
        if(hasReceipt){pool->deliveryUncertain(pendingReceipt);latchCleanup();}
        else if(pendingMutation)latchPendingCleanup(final==th::Status::Reentry||!entryIntact||(final==th::Status::Ok&&!closed));
        if(bootstrapAttempt){ready=false;holderProof.reset();hostDebt=true;}
        out.size=0;tw::Json response(out);envelope(response,seq);return rejectHost(response,r,final);
    }
    if(!commitCaptures(closed,closingEpoch)){failed(Failure::ViewChanged,4u);quarantineCold();
        out.size=0;tw::Json response(out);envelope(response,seq);return reject(response,failureText());}
    if(!commitComponentRetirement(closed,closingEpoch,[&](tc::Token token,std::uint64_t gen){return components&&components->retireToken(token,gen);})){failed(Failure::ViewChanged,4u);quarantineCold();
        out.size=0;tw::Json response(out);envelope(response,seq);return reject(response,failureText());}
    if(!commitBatchRelease(closed,closingEpoch,[&](tc::Token token,std::uint64_t gen){return components&&components->retireToken(token,gen);})){failed(Failure::ViewChanged,4u);quarantineCold();
        out.size=0;tw::Json response(out);envelope(response,seq);return reject(response,failureText());}
    if(!commitGenerationEnd(closed,closingEpoch)){failed(Failure::ViewChanged,4u);quarantineCold();
        out.size=0;tw::Json response(out);envelope(response,seq);return reject(response,failureText());}
    if(op=="quarantineReclaim"){
        camera_stack::ReadBudget archiveClosing{{nullptr,&cr::windowsRead,&cr::windowsThread}};
        if(!commitArchiveReclaim(closed,closingEpoch,archiveClosing.memory())){
            out.size=0;tw::Json response(out);envelope(response,seq);return reject(response,"archive reclaim closure changed");
        }
        j.raw("{\"inspected\":").number(archiveReclaim.count?1:0).raw(",\"reclaimed\":").boolean(archiveReclaim.reclaimed)
            .raw(",\"before\":").number(archiveReclaim.count).raw(",\"remaining\":").number(quarantinedCount)
            .raw(",\"activeOwned\":").number(ownedFieldMeshes()).raw(",\"reclaimedTotal\":").number(archiveReclaimedTotal).raw(",\"capacity\":512}");
    }
    sealFieldRecoveryAck(closed,closingEpoch);
    if(bootstrapAttempt&&ready&&holder)holder->commitBootstrap();
    j.raw("]}");return j.good();
}

bool Service::Impl::operation(const tw::Request& r,th::Call& call,tw::Json& j,bool allocationAdmitted){
    if((cleanupOnly||retireDeliveryDebt)&&!cleanupOperation(r))return false;
    const auto op=r.at(5);auto p=op=="quarantineReclaim"?call.reserve(1):(op=="componentFieldsBatch"||op=="componentCaptureBatch")?call.reserveShared(7):call.reserve(7);if(!p)return false;phase=&p;route=p.memory();const auto e=p.context();objects.epoch=e.epoch;objects.expectedEpoch=e.expectedEpoch;objects.expectedThread=e.expectedThread;
    const auto arg=[&](std::size_t n){return r.at(9+n);};
    const auto number=[&](std::size_t n,std::uint64_t& v,int base=10){return r.number(9+n,v,base);};
    if(op=="contextCurrent"&&r.count==9){j.boolean(current());return true;}
    if(op=="quarantineReclaim"&&r.count==9)return stageArchiveReclaim(memory());
    if(op=="holderSnapshot"&&r.count==9){const auto result=pool->snapshot(context());if(!result)return false;holderProof=result;proof(j,*result);return true;}
    if(op=="materialCandidate"&&r.count==10){auto* o=object(arg(0));if(!o||!ti::same(memory(),bindings.reflection(),objects,o->identity))return false;
        const auto result=pool->capture(context(),o->identity.address);if(!result)return false;descriptor(j,result->descriptor,arg(0));return true;}
    if(op=="identityCandidate"&&r.count==10){mp::Identity4 id{};
        if(arg(0)=="@system"){if(!mp::project(objects.world,id))return false;identity(j,id,"@system");return true;}
        auto* o=object(arg(0));if(!o||!ti::same(memory(),bindings.reflection(),objects,o->identity)||!mp::project(o->identity,id))return false;identity(j,id,arg(0));return true;}
    if(op=="identityCurrent"&&r.count==14){mp::Identity4 id{};cp::Identity actual{};
        if(arg(0)=="@system")actual=objects.world;else{auto* o=object(arg(0));if(!o)return false;actual=o->identity;}
        std::uint64_t address=0,klass=0,serial=0;
        const bool same=number(1,address,16)&&number(2,klass,16)&&number(4,serial)&&mp::project(actual,id)&&
            id.address==address&&id.klass==klass&&id.name.view()==arg(3)&&id.serial==serial&&ti::same(memory(),bindings.reflection(),objects,actual);
        j.boolean(same);return true;}
    if(op=="holderTransact"&&r.count==17){std::uint64_t index=0;if(!number(0,index)||index<1||index>2177||!holderProof||
        arg(5)!="-"||arg(6)!=holderProof->token.generation.view()||arg(7)!=holderProof->token.rootLease.view())return false;
        const auto which=arg(1);mp::Outcome result;
        if(which=="hold"){
            if(cells[static_cast<std::size_t>(index)-1].held||cells[static_cast<std::size_t>(index)-1].debt)return false;
            auto* o=object(arg(3));if(!o)return false;const auto captured=pool->capture(context(),o->identity.address);
            if(!captured||captured->descriptor.key.view()!=arg(2)||!ti::same(memory(),bindings.reflection(),objects,o->identity)||arg(4)!="-")return false;
            result=pool->transact(context(),captured->proof.token,static_cast<std::size_t>(index),"hold",captured->descriptor,&*captured);
        }else{
            auto& c=cells[static_cast<std::size_t>(index)-1];if(!c.held||c.descriptor.key.view()!=arg(2)||arg(3)!="-"||c.ticket.view()!=arg(4))return false;
            if(which=="clear"&&!canClearCell(static_cast<std::size_t>(index)))return false;
            result=pool->transact(context(),holderProof->token,static_cast<std::size_t>(index),which,c.descriptor,nullptr,c.ticket.view());
        }
        rememberOutcome(result,static_cast<std::size_t>(index));if(!result.raw)return false;
        if(result.status==mp::Status::Cleared)for(auto& m:mids)if(m.occupied&&m.index==index){if(!materials->released(m.native,result))return false;m={};}
        rawResult(j,*result.raw);return true;
    }
    if(op=="materialCreateAndHold"&&r.count==16){std::uint64_t index=0,root=0;if(!number(0,index)||!holderProof||arg(4)!="-"||arg(5)!=holderProof->token.generation.view()||arg(6)!=holderProof->token.rootLease.view())return false;
        const bool compositor=arg(1)=="compositor";tm::Tier tier=tm::Tier::Skin;
        if(compositor){if(index!=2177||arg(2)!="-"||arg(3)!="-")return false;}
        else{if(arg(1)!="encoder"||index<2049||index>2176||!handleNumber(arg(3),'r',root))return false;
            bool found=false;for(const auto& m:meshes)if(m.occupied&&m.captured.root.value==root){found=true;break;}if(!found)return false;
            if(arg(2)=="clothing")tier=tm::Tier::Clothing;else if(arg(2)=="gear")tier=tm::Tier::Gear;else if(arg(2)=="metal")tier=tm::Tier::Metal;else if(arg(2)!="skin")return false;}
        if(cells[static_cast<std::size_t>(index)-1].held||!allocationAdmitted)return false;
        Material* record=nullptr;for(auto& m:mids)if(!m.occupied){record=&m;break;}if(!record)return false;
        const auto capability=Service::materialRoot(context(),objects.world,compositor?parentPP:parentEncoder,compositor?ppQualification:encoderQualification,compositor);
        const auto result=materials->createAndHold(p,capability,*pool,static_cast<std::size_t>(index));pendingMutation=result.creationAttempted;mutationKinds=pendingMutation?OtherCleanup:0;
        if(result.holdOutcome)rememberOutcome(*result.holdOutcome,static_cast<std::size_t>(index),root);
        if(result.status!=tm::Status::Held||!result.holdOutcome||!result.holdOutcome->raw){failed(Failure::MaterialCreate,result.status);if(result.creationAttempted)hostDebt=true;return false;}
        auto* o=remember(result.material);if(!o)return false;
        *record={true,false,compositor,o->id,root,cells[static_cast<std::size_t>(index)-1].acquisition,static_cast<std::size_t>(index),0,tier,result.handle,result.material,result.descriptor,result.nativeTicket};
        rawResult(j,*result.holdOutcome->raw,handle('o',o->id));return true;
    }
    if(op=="materialConfigure"&&r.count==10){auto* m=mid(arg(0));if(!m||m->configured)return false;
        const auto capability=Service::materialRoot(context(),objects.world,m->compositor?parentPP:parentEncoder,m->compositor?ppQualification:encoderQualification,m->compositor);tm::Result result;
        if(m->compositor){constexpr std::array<tm::Parameter,6> parameters{{tm::Parameter::ThermalMode,tm::Parameter::StencilID,tm::Parameter::VolumeStrength,tm::Parameter::WorldFloor,tm::Parameter::WorldCeiling,tm::Parameter::ThermalMode}};
            constexpr std::array<float,6> values{{0,241,.35f,.08f,.5f,0}};if(m->step>=parameters.size())return false;result=materials->configure(p,capability,*pool,m->native,parameters[m->step],values[m->step]);
            if(result.status==tm::Status::Configured&&++m->step==parameters.size())m->configured=true;
        }else{result=materials->configure(p,capability,*pool,m->native,m->tier);if(result.status==tm::Status::Configured){++m->step;m->configured=true;}}
        pendingMutation=true;mutationKinds=OtherCleanup;if(result.status!=tm::Status::Configured){failed(Failure::MaterialConfigure,result.status);return false;}
        j.raw("{\"status\":").text(m->configured?"Verified":"Pending").raw(",\"step\":").number(m->step).raw("}");return true;
    }
    if(op=="neutralizeEncoder"&&r.count==10){auto* m=mid(arg(0));if(!m||m->compositor)return false;
        const auto capability=Service::materialRoot(context(),objects.world,parentEncoder,encoderQualification,false);pendingMutation=true;mutationKinds=OtherCleanup;
        const auto status=materials->neutralize(p,capability,*pool,m->native).status;m->neutralized=status==tm::Status::Configured;j.boolean(m->neutralized);
        if(!m->neutralized){failed(Failure::Neutralize,status);j.raw(",").text(failureText());}return true;}
    if(op=="componentCaptureBatch"){
        std::uint64_t count=0;if(!number(0,count)||!count||count>8||r.count!=10+2*count||!preparedViewReads)return false;
        std::array<Address,8> candidates{},actors{};
        for(std::size_t i=0;i<count;++i){std::uint64_t component=0,actor=0;
            if(!number(1+2*i,component,16)||!number(2+2*i,actor,16)||!cp::pointer(component)||!cp::pointer(actor)||
                actor==objects.cameraActor.address||component==objects.camera.address)return false;
            for(std::size_t n=0;n<i;++n)if(candidates[n]==component)return false;candidates[i]=component;actors[i]=actor;}
        struct Result {tc::Status status=tc::Status::Unbound;bool fallback=false;CaptureItem* item=nullptr;};
        std::array<Result,4> results{};std::array<tc::Token,4> tokens{};std::size_t consumed=0;
        LARGE_INTEGER started{},frequency{};if(!QueryPerformanceFrequency(&frequency)||frequency.QuadPart<=0||!QueryPerformanceCounter(&started))return false;
        for(std::size_t i=0;i<count&&i<results.size();++i){bool created=false;
            LARGE_INTEGER now{};if(i&&(!QueryPerformanceCounter(&now)||now.QuadPart<started.QuadPart||
                static_cast<double>(now.QuadPart-started.QuadPart)/static_cast<double>(frequency.QuadPart)>.004))break;
            if(i>=2){
                // Extra positive siblings reserve their entire worst-case
                // local/schema/class work, all full view renewals and the
                // complete final prefix. No Host/frame cap changes.
                const auto closing=components->verifyCapturesWork(tokens.data(),captureCount,true);
                const auto work=components->positiveSiblingWork();
                const auto charge=work.reads+work.scopeChecks*preparedViewReads+closing.reads+closing.scopeChecks*preparedViewReads;
                const auto used=call.counts();const auto control=host.controlCounts(owner);
                if(!work.bounded||!closing.bounded||charge>16384-used.reads||charge*64>1048576-used.bytes||
                    charge*4+1024>69632-control.callReads||charge*32+8192>557056-control.callBytes)break;
            }
            // One shallow candidate may qualify a missing weak serial inside
            // this same bounded call. The Provider closes the entire source
            // graph before/after the pinned primitive; common prefix proof
            // and staged handle publication remain mandatory below.
            const auto result=components->capture(componentContext(),memory(),candidates[i],actors[i],true,&created,true,i>=2);
            if(i>=2&&result.status==tc::Status::Pending)break;
            results[i].status=result.status;results[i].fallback=result.status==tc::Status::UnsupportedSource;
            if(result.status==tc::Status::Ready){
                if(quarantinedIdentity(result.component)){if(created)components->retireToken(result.token,generation);results[i].status=tc::Status::Quarantined;}
                else{auto& item=captureItems[captureCount++];item.captured=result;item.created=created;
                    if(!stageCapture(item)){failed(Failure::ComponentCapture,tc::Status::Capacity);return false;}
                    results[i].item=&item;tokens[captureCount-1]=result.token;}}
            ++consumed;
        }
        if(captureCount){const auto status=components->verifyCaptures(componentContext(),memory(),tokens,captureCount);
            if(status!=tc::Status::Ready){failed(Failure::ComponentCapture,status);return false;}}
        j.raw("{\"consumed\":").number(consumed).raw(",\"items\":[");
        for(std::size_t i=0;i<consumed;++i){const auto& result=results[i];if(i)j.raw(",");
            j.raw("{\"index\":").number(i+1).raw(",\"ok\":").boolean(result.item!=nullptr).raw(",\"providerStatus\":").number(static_cast<unsigned>(result.status))
                .raw(",\"fallback\":").boolean(result.fallback);
            if(result.item){j.raw(",\"record\":");captureRecord(j,*result.item);}j.raw("}");}
        j.raw("],\"deferred\":").boolean(consumed<count).raw("}");return true;
    }
    if(op=="componentCapture"&&r.count==11){std::uint64_t component=0,actor=0;if(!number(0,component,16)||!number(1,actor,16))return false;
        // Never capture the player or the owned FPV camera as a thermal target.
        if(actor==objects.cameraActor.address||component==objects.camera.address)return false;
        const auto result=components->capture(componentContext(),memory(),component,actor);if(result.status!=tc::Status::Ready){failed(Failure::ComponentCapture,result.status);return false;}
        if(quarantinedIdentity(result.component)){components->retireToken(result.token,generation);failed(Failure::ComponentCapture,tc::Status::Quarantined);return false;}
        Mesh* saved=nullptr;for(auto& m:meshes)if(m.occupied&&m.captured.token.value==result.token.value){saved=&m;break;}
        if(!saved)for(auto& m:meshes)if(!m.occupied&&handleSequence<UINT64_MAX){m={true,++handleSequence,result};saved=&m;break;}if(!saved)return false;
        auto* meshObject=remember(result.component);auto* actorObject=remember(result.actor);auto* rootObject=remember(result.rootComponent);if(!meshObject||!actorObject||!rootObject)return false;
        mp::Identity4 id{},ownerID{},worldID{};if(!mp::project(result.component,id)||!mp::project(result.actor,ownerID)||!mp::project(result.world,worldID))return false;
        j.raw("{\"mesh\":").text(handle('o',meshObject->id)).raw(",\"ownership\":{\"identity\":");identity(j,id,handle('o',meshObject->id));j.raw(",\"owner\":");identity(j,ownerID,handle('o',actorObject->id));
        j.raw(",\"root\":").text(handle('o',rootObject->id)).raw(",\"world\":");identity(j,worldID);j.raw(",\"path\":[],\"nativeToken\":").text(handle('c',saved->handle)).raw(",\"rootToken\":").text(handle('r',result.root.value)).raw("}}");return true;
    }
    if(op=="componentSettleExtinct"&&r.count==10){std::uint64_t handle=0;if(!handleNumber(arg(0),'c',handle))return false;
        if(retireDeliveryDebt&&retireDeliveryDebt!=handle)return false;
        if(retiredComponent(handle)){retireDeliveryHandle=handle;
            j.raw("{\"settled\":true,\"owned\":0,\"retired\":true,\"reason\":\"exact retirement already acknowledged\"}");return true;}
        auto* m=mesh(arg(0));if(!m)return false;
        // This operation never falls back to live tuple restoration. An
        // uncertain or still-live old weak slot retains its exact ownership.
        const auto proof=components->extinction(componentContext(),memory(),m->captured.token);
        if(proof.status!=tc::Status::Ready||!proof.extinct){j.raw("{\"settled\":false,\"owned\":").number(fieldOwnership(*m))
                .raw(",\"retired\":false,\"reason\":\"old component extinction is not proven\"}");return true;}
        if(!stageBatchRelease(*m,&proof))return false;
        j.raw("{\"settled\":true,\"owned\":0,\"retired\":true,\"reason\":\"old component identity is extinct\"}");return true;
    }
    if(op=="componentRetire"&&r.count==10){std::uint64_t handle=0;if(!handleNumber(arg(0),'c',handle))return false;
        if(retireDeliveryDebt&&retireDeliveryDebt!=handle)return false;
        if(retiredComponent(handle)){retireDeliveryHandle=handle;j.boolean(true);return true;}
        auto* m=mesh(arg(0));if(!m||!stageComponentRetirement(*m))return false;
        j.boolean(true);return true;
    }
    if(op=="componentCurrent"&&r.count==11){auto* m=mesh(arg(0));if(!m)return false;const auto status=components->current(componentContext(),memory(),m->captured.token,arg(1)=="1");j.boolean(status==tc::Status::Ready);
        if(status!=tc::Status::Ready){failed(Failure::ComponentCurrent,status);j.raw(",").text(failureText());}return true;}
    if(op=="componentRead"&&r.count==11){auto* m=mesh(arg(0));bool valid=false;const auto f=field(arg(1),valid);if(!m||!valid)return false;
        const auto result=components->field(componentContext(),memory(),m->captured.token,f,true);j.boolean(result.status==tc::Status::Ready).raw(",");
        if(result.status!=tc::Status::Ready){failed(Failure::ComponentRead,result.status);j.text(failureText());return true;}
        if(f==tc::Field::RenderCustomDepth)j.boolean(result.value!=0);else j.integer(result.value);return true;}
    if(op=="componentInvoke"&&r.count==12){tc::Read result;
        if(arg(0)=="@system"){if(arg(1)!="GetConsoleVariableIntValue"||arg(2)!="r.CustomDepth")return false;result=components->customDepthMode(componentContext(),memory());}
        else{auto* m=mesh(arg(0));if(!m)return false;if(arg(1)=="GetNumMaterials"&&arg(2)=="-")result=components->numMaterials(componentContext(),memory(),m->captured.token,true);
            else if(arg(1)=="GetMaterial"){std::uint64_t slot=0;if(!number(2,slot)||slot>=128)return false;result=components->material(componentContext(),memory(),m->captured.token,static_cast<std::uint32_t>(slot),true);}else return false;}
        j.boolean(result.status==tc::Status::Ready).raw(",");if(result.status!=tc::Status::Ready){failed(Failure::ComponentInvoke,result.status);j.text(failureText());return true;}
        if(arg(1)=="GetMaterial"){if(!result.material.address)j.raw("null");else{auto* o=remember(result.material);if(!o)return false;j.text(handle('o',o->id));}}else j.integer(result.value);return true;
    }
    if(op=="componentReplaceField"&&r.count==14){auto* m=mesh(arg(0));bool valid=false;const auto f=field(arg(1),valid);std::int32_t expected=0,wanted=0;
        if(!m||!valid||!r.integer(11,expected)||!r.integer(12,wanted)||(arg(4)!="0"&&arg(4)!="1"))return false;
        const bool restoring=arg(4)=="1";auto& lease=m->fields[static_cast<std::size_t>(f)];const auto priorLease=lease;
        std::uint8_t mask=0;if(!restoring&&(!rowActive||cleanupOnly||!components->defaultWriteMask(mask)))return false;
        if(!restoring&&!canOwnFields(*m)){failed(Failure::ComponentField,tc::Status::Capacity);return false;}
        if(!beginFieldLease(lease,f,expected,wanted,restoring,mask))return false;
        if(!restoring)m->released=false;
        fieldMutation(*m);
        const auto result=components->replaceField(componentContext(),memory(),m->captured.token,f,expected,wanted,restoring);
        finishFieldLease(lease,priorLease,restoring,result.status);
        if(result.status!=tc::Status::Ready)failed(Failure::ComponentField,result.status);
        j.raw("{\"ok\":").boolean(result.status==tc::Status::Ready).raw(",\"reason\":").text(result.status==tc::Status::Ready?std::string_view{"verified"}:failureText()).raw(",\"actual\":");
        if(f==tc::Field::RenderCustomDepth)j.boolean(result.value!=0);else j.integer(result.value);j.raw("}");if(result.status!=tc::Status::Ready)j.raw(",").text(failureText());return true;
    }
    if(op=="componentFieldsBatch"){
        const bool restoring=arg(0)=="release",refresh=arg(0)=="refresh";std::uint64_t tag=0,count=0;
        if((!restoring&&!refresh&&arg(0)!="arm")||!number(1,tag)||!number(2,count)||!count||count>8||r.count!=12+count||
            (restoring?tag!=0:(tag<241||tag>244))||(!restoring&&(!rowActive||cleanupOnly))||!preparedViewReads)return false;
        std::array<Mesh*,8> selectedMeshes{};std::array<std::uint64_t,8> handles{};
        for(std::size_t i=0;i<count;++i){if(!handleNumber(arg(3+i),'c',handles[i]))return false;
            for(std::size_t n=0;n<i;++n)if(handles[n]==handles[i])return false;
            selectedMeshes[i]=mesh(arg(3+i));if(!selectedMeshes[i]&&(!restoring||!retiredComponent(handles[i])))return false;}
        if(retireDeliveryDebt){bool replay=false;for(std::size_t i=0;i<count;++i){if(selectedMeshes[i])return false;if(handles[i]==retireDeliveryDebt)replay=true;}if(!replay)return false;}
        std::uint8_t mask=0;if(!components->defaultWriteMask(mask))return false;
        LARGE_INTEGER started{},frequency{};
        const bool clock=QueryPerformanceFrequency(&frequency)&&frequency.QuadPart>0&&QueryPerformanceCounter(&started);if(!clock)return false;
        if(!restoring){const auto mode=components->customDepthMode(componentContext(),memory());
            if(mode.status!=tc::Status::Ready||mode.value!=3){failed(Failure::ComponentInvoke,mode.status);return false;}}
        const auto freshOverhead=call.counts();const auto freshControl=host.controlCounts(owner);
        struct Result {Mesh* mesh=nullptr;std::uint64_t handle=0;bool ok=false,changed=false,retired=false,fallback=false;
            std::uint8_t owned=0;std::string_view reason{};std::array<bool,3> relinquish{};tc::Status status=tc::Status::Ready;};std::array<Result,3> results{};
        std::array<tc::Token,3> verifyTokens{};std::array<std::array<std::int32_t,3>,3> verifyValues{};
        std::array<std::size_t,3> verifyIndices{};std::size_t verifyCount=0;
        for(std::size_t i=0;i<count&&i<3;++i){auto* m=selectedMeshes[i];
            if(!m){results[batchConsumed]={nullptr,handles[i],true,false,true,false,0,"retired receipt replay"};
                if(!retireDeliveryHandle)retireDeliveryHandle=handles[i];++batchConsumed;continue;}
            if(!restoring&&!canOwnFields(*m)){
                results[batchConsumed]={m,handles[i],false,false,false,false,fieldOwnership(*m),"native archive capacity reserved"};
                results[batchConsumed].status=tc::Status::Capacity;++batchConsumed;continue;
            }
            const auto work=components->fieldsWork(m->captured.token,restoring);
            const auto charge=work.reads+work.scopeChecks*preparedViewReads;
            std::array<tc::Token,3> soloTokens{{m->captured.token,{},{}}};const auto soloWork=components->verifyFieldsWork(soloTokens,1,restoring);
            const auto soloCharge=charge+soloWork.reads+soloWork.scopeChecks*preparedViewReads;
            const bool fast=work.bounded&&soloWork.bounded&&soloCharge<=16384-freshOverhead.reads&&
                soloCharge*64<=1048576-freshOverhead.bytes&&soloCharge*4+1024<=69632-freshControl.callReads&&
                soloCharge*32+8192<=557056-freshControl.callBytes;
            auto futureTokens=verifyTokens;futureTokens[verifyCount]=m->captured.token;
            const auto finalWork=components->verifyFieldsWork(futureTokens,verifyCount+1,restoring);
            const auto finalCharge=finalWork.reads+finalWork.scopeChecks*preparedViewReads;
            const auto total=charge+finalCharge;
            const auto used=call.counts();const auto control=host.controlCounts(owner);LARGE_INTEGER now{};
            if(fast&&(!finalWork.bounded||total>16384-used.reads||total*64>1048576-used.bytes||
                total*4+1024>69632-control.callReads||total*32+8192>557056-control.callBytes||
                !QueryPerformanceCounter(&now)||now.QuadPart<started.QuadPart||
                static_cast<double>(now.QuadPart-started.QuadPart)/static_cast<double>(frequency.QuadPart)>.012))break;
            struct Journal {Impl* service;Mesh* mesh;std::uint8_t tag,mask;bool restoring,changed=false,entered=false;
                std::array<FieldLease,3> prior{};std::array<bool,3> relinquish{};bool capacityDenied=false;}journal{this,m,static_cast<std::uint8_t>(tag),mask,restoring};
            tc::FieldsJournal hooks{&journal,
                [](void* u,const std::array<std::int32_t,3>& before,std::array<std::int32_t,3>& wanted,std::uint8_t& changes){auto& state=*static_cast<Journal*>(u);changes=0;
                    for(std::size_t f=0;f<3;++f){auto& lease=state.mesh->fields[f];const auto field=static_cast<tc::Field>(f);
                        if(state.restoring&&!lease.owned)continue;
                        const auto next=state.restoring?lease.original:(field==tc::Field::RenderCustomDepth?1:field==tc::Field::StencilValue?state.tag:state.mask);
                        if((state.restoring&&before[f]!=lease.written)||(!state.restoring&&before[f]==next&&lease.owned&&before[f]!=lease.written)){
                            state.relinquish[f]=true;continue;}
                        if(before[f]==next){if(state.restoring)state.relinquish[f]=true;continue;}
                        wanted[f]=next;changes|=static_cast<std::uint8_t>(1u<<f);}
                    return true;},
                [](void* u,tc::Field field,std::int32_t expected,std::int32_t wanted){auto& state=*static_cast<Journal*>(u);const auto f=static_cast<std::size_t>(field);
                    if(!state.restoring&&!state.service->canOwnFields(*state.mesh)){state.capacityDenied=true;return false;}
                    state.prior[f]=state.mesh->fields[f];if(!state.service->beginFieldLease(state.mesh->fields[f],field,expected,wanted,state.restoring,state.mask))return false;
                    if(!state.restoring)state.mesh->released=false;state.entered=true;state.service->fieldMutation(*state.mesh);return true;},
                [](void* u,tc::Field field,tc::Status status){auto& state=*static_cast<Journal*>(u);const auto f=static_cast<std::size_t>(field);
                    // A successful individual restore cannot relinquish the
                    // original batch intent before the common final sweep.
                    if(!state.restoring||status!=tc::Status::Ready)state.service->finishFieldLease(state.mesh->fields[f],state.prior[f],state.restoring,status);
                    if(status==tc::Status::Ready)state.changed=true;},
                [](void* u){auto& state=*static_cast<Journal*>(u);if(!renderRefreshOwned(*state.mesh,state.tag))return false;
                    state.entered=true;state.service->fieldMutation(*state.mesh);return true;},
                [](void* u,tc::Status status){auto& state=*static_cast<Journal*>(u);if(status==tc::Status::WriteUncertain)state.service->latchFieldCleanup();
                    if(status==tc::Status::Ready)state.changed=true;}};
            tc::FieldsRead result;if(fast)result=components->transactFields(componentContext(),memory(),m->captured.token,restoring,hooks,refresh);else result.status=tc::Status::UnsupportedSource;
            if(journal.capacityDenied)result.status=tc::Status::Capacity;
            const bool fallback=!journal.entered&&(result.status==tc::Status::UnsupportedSource||result.status==tc::Status::Identity||result.status==tc::Status::Owner||result.status==tc::Status::World||result.status==tc::Status::Path||result.status==tc::Status::Token);
            results[batchConsumed]={m,handles[i],result.status==tc::Status::Ready,journal.changed,false,fallback,fieldOwnership(*m),
                result.status==tc::Status::Ready?"verified":journal.capacityDenied?"native archive capacity reserved":fallback?"single guarded lane required":"guarded tuple failed",journal.relinquish};
            results[batchConsumed].status=result.status;
            if(!restoring&&result.status==tc::Status::Ready&&std::any_of(journal.relinquish.begin(),journal.relinquish.end(),[](bool value){return value;})){
                // Foreign scalar relinquishment uses the existing individual
                // transaction; batch never clears such an old lease early.
                results[batchConsumed].ok=false;results[batchConsumed].fallback=!journal.entered;results[batchConsumed].reason="single guarded lane required";}
            if(result.status==tc::Status::Ready){verifyTokens[verifyCount]=m->captured.token;verifyValues[verifyCount]=result.values;verifyIndices[verifyCount]=batchConsumed;++verifyCount;}
            ++batchConsumed;if(cleanupOnly)break;
        }
        if(verifyCount){const auto closed=components->verifyFields(componentContext(),memory(),verifyTokens,verifyValues,verifyCount,restoring);
            if(closed!=tc::Status::Ready)for(std::size_t n=0;n<verifyCount;++n){auto& result=results[verifyIndices[n]];result.ok=result.retired=false;
                // A later engine setter may have altered any earlier item.
                // Preserve every Lua/native intent; this is never the explicit
                // pre-intent fallback permission of the short guarded lane.
                result.fallback=false;
                result.status=closed;
                result.reason="batch final tuple or path changed";}}
        for(std::size_t n=0;n<batchConsumed;++n){auto& result=results[n];if(!result.ok||!result.mesh)continue;
            result.retired=restoring;result.owned=restoring?0:fieldOwnership(*result.mesh);
            if(result.retired&&!stageBatchRelease(*result.mesh))return false;}
        j.raw("{\"consumed\":").number(batchConsumed).raw(",\"items\":[");
        for(std::size_t n=0;n<batchConsumed;++n){const auto& result=results[n];if(n)j.raw(",");j.raw("{\"handle\":").text(handle('c',result.handle)).raw(",\"ok\":").boolean(result.ok)
            .raw(",\"reason\":").text(result.reason).raw(",\"owned\":").number(result.owned).raw(",\"changed\":").boolean(result.changed)
            .raw(",\"retired\":").boolean(result.retired).raw(",\"fallback\":").boolean(result.fallback)
            .raw(",\"providerStatus\":").number(static_cast<unsigned>(result.status))
            .raw(",\"retryable\":").boolean(restoring&&!result.ok&&!result.fallback&&result.mesh&&retryableFieldRelease(*result.mesh,result.status)).raw("}");}
        j.raw("],\"deferred\":").boolean(batchConsumed<count).raw("}");return true;
    }
    if(op=="componentFields"&&r.count==12){auto* m=mesh(arg(0));std::uint64_t tag=0;
        const bool restoring=arg(1)=="release",refresh=arg(1)=="refresh";
        if(!m||(!restoring&&!refresh&&arg(1)!="arm")||!number(2,tag)||(restoring?tag!=0:(tag<241||tag>244)))return false;
        if(!restoring&&(!rowActive||cleanupOnly))return false;
        if(!restoring&&!canOwnFields(*m)){
            j.raw("{\"ok\":false,\"reason\":").text(fieldCapacityReason()).raw(",\"owned\":").number(fieldOwnership(*m)).raw(",\"changed\":false,\"retryable\":false}");return true;
        }
        if(!restoring)m->released=false;
        if(restoring){
            const auto proof=components->extinction(componentContext(),memory(),m->captured.token);
            if(proof.status!=tc::Status::Ready){failed(Failure::ComponentField,proof.status);
                if(!fieldOwnership(*m)&&!stageFieldRelease(*m))return false;
                j.raw("{\"ok\":false,\"reason\":").text(failureText()).raw(",\"owned\":").number(fieldOwnership(*m))
                    .raw(",\"retryable\":").boolean(retryableFieldRelease(*m,proof.status)).raw("}");return true;}
            if(proof.extinct){
                if(!stageFieldRetirement(*m,proof))return false;
                j.raw("{\"ok\":false,\"reason\":\"component identity extinct; no object restoration performed\",\"owned\":0,\"changed\":false}");return true;
            }
        }
        std::uint8_t mask=0;if(!components->defaultWriteMask(mask))return false;
        if(!restoring){const auto mode=components->customDepthMode(componentContext(),memory());
            if(mode.status!=tc::Status::Ready){failed(Failure::ComponentInvoke,mode.status);j.raw("{\"ok\":false,\"reason\":").text(failureText()).raw(",\"owned\":").number(fieldOwnership(*m)).raw("}");return true;}
            if(mode.value!=3){j.raw("{\"ok\":false,\"reason\":\"custom depth3 required\",\"owned\":").number(fieldOwnership(*m)).raw("}");return true;}}
        // At most six bounded provider units inside the existing seven-unit
        // reservation: console + initial tuple + three CAS + final tuple.
        const auto result=transactFields(*m,static_cast<std::uint8_t>(tag),restoring,mask,
            [&](bool restore){return components->fields(componentContext(),memory(),m->captured.token,restore);},
            [&](tc::Field f,std::int32_t expected,std::int32_t wanted,bool restore){return components->replaceField(componentContext(),memory(),m->captured.token,f,expected,wanted,restore);},refresh);
        if(result.status!=tc::Status::Ready)failed(Failure::ComponentField,result.status);
        if(restoring&&!fieldOwnership(*m)&&!stageFieldRelease(*m))return false;
        j.raw("{\"ok\":").boolean(result.status==tc::Status::Ready).raw(",\"reason\":").text(result.status==tc::Status::Ready?std::string_view{"verified"}:failureText())
            .raw(",\"owned\":").number(fieldOwnership(*m)).raw(",\"changed\":").boolean(result.changed)
            .raw(",\"retryable\":").boolean(restoring&&retryableFieldRelease(*m,result.status)).raw("}");return true;
    }
    if(op=="componentReplaceMaterial"&&r.count==17){auto* m=mesh(arg(0));std::uint64_t slot=0,index=0;if(!m||!number(1,slot)||slot>=128||!number(5,index)||index>2048)return false;
        cp::Identity before{},wanted{};if(arg(2)!="-"){auto* o=object(arg(2));if(!o)return false;before=o->identity;}if(arg(3)!="-"){auto* o=object(arg(3));if(!o)return false;wanted=o->identity;}
        tc::Acquisition acquired{};if(arg(4)!="0"&&arg(4)!="1")return false;
        if(arg(4)=="0"&&(!rowActive||cleanupOnly))return false;
        // Null and unresolved fallback source witnesses are unsupported by the
        // native writer. Never expose a partially implemented null restore.
        if(arg(7)=="1")return false;
        else{if(!index)return false;const auto& c=cells[static_cast<std::size_t>(index)-1];if(c.ticket.view()!=arg(6))return false;acquired={static_cast<std::uint32_t>(index),c.acquisition};}
        const bool restoring=arg(4)=="1";auto& lease=m->slots[static_cast<std::size_t>(slot)];const auto priorLease=lease;
        if(!beginSlotLease(*m,static_cast<std::size_t>(slot),static_cast<std::size_t>(index),acquired.ticket,before,wanted,restoring))return false;
        pendingMutation=true;mutationKinds=OtherCleanup;const auto result=components->replaceMaterial(componentContext(),memory(),m->captured.token,static_cast<std::uint32_t>(slot),before,wanted,acquired,restoring);
        finishSlotLease(lease,priorLease,restoring,result.status);
        if(result.status!=tc::Status::Ready)failed(Failure::ComponentMaterial,result.status);
        j.raw("{\"ok\":").boolean(result.status==tc::Status::Ready).raw(",\"reason\":").text(result.status==tc::Status::Ready?std::string_view{"verified"}:failureText()).raw(",\"actual\":");
        if(result.material.address){auto* o=remember(result.material);if(!o)return false;j.text(handle('o',o->id));}else j.raw("null");j.raw("}");if(result.status!=tc::Status::Ready)j.raw(",").text(failureText());return true;
    }
    if(op=="camera"&&r.count==12){auto* m=mid(arg(1));std::uint64_t mode=0;if(!m||!m->compositor||!m->configured||!number(2,mode)||mode>255)return false;
        ca::Action action;if(arg(0)=="stage")action=ca::Action::Stage;else if(arg(0)=="activate")action=ca::Action::Activate;else if(arg(0)=="verify")action=ca::Action::Audit;else if(arg(0)=="remove")action=ca::Action::Remove;else return false;
        if(action==ca::Action::Remove&&!encodersSafeToRemove())return false;
        pendingMutation=action!=ca::Action::Audit;mutationKinds=pendingMutation?OtherCleanup:0;const auto capability=Service::cameraMaterial(m->identity,m->acquisition,generation);
        beginCamera(action);
        const auto result=camera->operate(cameraContext(),memory(),capability,action,static_cast<unsigned>(mode));
        finishCamera(action,result);
        j.boolean(result.status==ca::Status::Verified);if(result.status!=ca::Status::Verified){failed(Failure::Camera,result.status);j.raw(",").text(failureText());}return true;
    }
    if(op=="generationEnd"&&r.count==10&&(arg(0)=="0"||arg(0)=="1")){const bool empty=emptyGeneration();if(empty&&!stageGenerationEnd())return false;
        j.boolean(empty);return true;
    }
    if(op=="generationQuarantine"&&r.count==9){if(!stageGenerationQuarantine())return false;
        j.raw("{\"closed\":true,\"quarantined\":true,\"fieldDebt\":").number(pendingQuarantineCount).raw("}");return true;
    }
    return false;
}

ca::Material Service::cameraMaterial(cp::Identity id,std::uint64_t ticket,std::uint64_t generation){return {id,ticket,generation};}
Service::Service():impl_(std::make_unique<Impl>()){}
Service::~Service()=default;
int Service::invoke(void* incoming)noexcept{
    if(!impl_->enter())return 0;
    struct EntryEnd{Impl& s;~EntryEnd(){s.leave();}}entry{*impl_};
    try{
        if(!impl_->initialize(incoming))return 0;impl_->incoming=incoming;thermal_rpc::Trace trace{};
        thermal_init_status::stage(thermal_init_status::Stage::RpcOutput);
        const auto count=thermal_rpc::exchange(impl_->lua,reinterpret_cast<lua_string_boundary::State*>(incoming),
            {impl_.get(),&Impl::executeThunk,&Impl::delivered},&trace);
        thermal_init_status::finish(thermal_init_status::Stage::RpcOutput,static_cast<unsigned>(trace.status),static_cast<unsigned>(count));
        if(trace.status==thermal_rpc::Status::Busy){impl_->host.reentryObserved();if(impl_->inspectionID)impl_->inspectionEpoch.fetch_add(1);}
        if(trace.status==thermal_rpc::Status::Exception){impl_->terminal=true;impl_->host.ownerLost();}
        impl_->incoming=nullptr;return count;
    }catch(...){thermal_init_status::exception();impl_->terminal=true;impl_->host.ownerLost();return 0;}
}
Service& processService(){static Service* service=new Service();return *service;}
}

extern "C" __declspec(dllexport) int zonefpv_thermal_rpc(void* incoming)noexcept{
    // Construction can fail before invoke() exists. No C++ exception or
    // noexcept termination may cross the genuine Lua C boundary on low RAM.
    if(incoming&&zonefpv::thermal_init_status::begin())zonefpv::thermal_init_status::stage(zonefpv::thermal_init_status::Stage::ServiceAllocation);
    try{return zonefpv::thermal_runtime::processService().invoke(incoming);}catch(...){zonefpv::thermal_init_status::exception();return 0;}
}
