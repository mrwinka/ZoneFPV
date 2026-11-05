#include "native_thermal_host.h"
#include <limits>
#include <utility>

namespace zonefpv::thermal_host {
namespace {
constexpr std::uint32_t unitCalls=128,unitReads=2048;
bool valid(const Limits& x) noexcept {
    return x.callCalls>=unitCalls&&x.callCalls<=1024&&x.frameCalls>=x.callCalls&&x.frameCalls<=4096&&
        x.callReads>=unitReads&&x.callReads<=16384&&x.frameReads>=x.callReads&&x.frameReads<=65536&&
        x.callBytes&&x.frameBytes>=x.callBytes&&x.frameBytes<=8388608&&
        x.callNanoseconds&&x.frameNanoseconds>=x.callNanoseconds&&x.frameNanoseconds<=1000000000&&
        x.controlCallReads&&x.controlCallReads<=131072&&x.controlFrameReads>=x.controlCallReads&&x.controlFrameReads<=262144&&
        x.controlCallBytes>=8&&x.controlCallBytes<=1048576&&x.controlFrameBytes>=x.controlCallBytes&&x.controlFrameBytes<=2097152;
}
}
bool validateFrameProfile(Address game,cr::Memory memory,ReadCost& cost,bool updated) noexcept {
    const auto& profile=frameProfileFor(updated);
    cost={};if(!camera_prototype::pointer(game)||game>=0x800000000000ull-profile.imageSize)return false;
    std::array<unsigned char,27> a{};std::array<unsigned char,17>b{};
    ++cost.reads;cost.bytes+=a.size();if(!cr::rawRead(memory,game+profile.exec,a.data(),a.size())||a!=profile.execBytes)return false;
    ++cost.reads;cost.bytes+=b.size();return cr::rawRead(memory,game+profile.increment,b.data(),b.size())&&b==profile.incrementBytes;
}
bool sampleFrameCounterForProfile(bool updated,Address game,cr::Memory memory,NativeFrame& out) noexcept {
    const auto& profile=frameProfileFor(updated);
    out={};if(!camera_prototype::pointer(game)||game>=0x800000000000ull-profile.imageSize||!memory.thread)return false;
    try{out.thread=memory.thread(memory.user);}catch(...){return false;}
    return out.thread&&cr::rawRead(memory,game+profile.counter,out.sequence);
}
bool sampleFrameCounter(void*,Address game,cr::Memory memory,NativeFrame& out) noexcept {return sampleFrameCounterForProfile(false,game,memory,out);}
Host::Host(Platform p,FrameSource f,Limits l) noexcept:platform_(p),frames_(f),limits_(l){}
bool Host::advanceEpoch() noexcept {
    auto value=epoch_.load();
    while(value<UINT64_MAX){if(epoch_.compare_exchange_weak(value,value+1))return true;}
    state_.store(State::Quarantined);reason_.store(Status::Quarantined);return false;
}
void Host::quarantine(Status why) noexcept {
    reason_.store(why);state_.store(State::Quarantined);callStatus_.store(why);advanceEpoch();
}
void Host::ownerLost() noexcept {quarantine(Status::OwnerLost);}
void Host::reentryObserved() noexcept {
    if(activeEpoch_.load())failCall(Status::Reentry);
}
Status Host::ensureResident() noexcept {
    const auto acquisitionEpoch=epoch_.load();
    if(busy_.test_and_set()){failCall(Status::Reentry);return Status::Reentry;}
    struct Unlock{std::atomic_flag& flag;~Unlock(){flag.clear();}}unlock{busy_};
    if(epoch_.load()!=acquisitionEpoch)return Status::Reentry;
    if(state_.load()==State::Resident)return Status::Ok;
    if(state_.load()!=State::Empty)return reason_.load();
    if(!platform_.acquire||!platform_.releaseFailed||!platform_.thread||!platform_.nowNanoseconds||!valid(limits_)){
        quarantine(Status::BadPlatform);return Status::BadPlatform;
    }
    auto empty=State::Empty;
    if(!state_.compare_exchange_strong(empty,State::Starting))return reason_.load();
    Acquisition acquired=Acquisition::Ambiguous;bool threw=false;
    try{acquired=platform_.acquire(platform_.user,lease_);}catch(...){threw=true;}
    control_.coldReads=lease_.frameProfileCost.reads;control_.coldBytes=lease_.frameProfileCost.bytes;
    control_.totalReads+=control_.coldReads;control_.totalBytes+=control_.coldBytes;
    if(threw){quarantine(Status::BadPlatform);return Status::BadPlatform;}
    if(acquired!=Acquisition::Acquired||!lease_.self||!lease_.runtime||!lease_.game||!lease_.claim||lease_.self==lease_.runtime){
        // A fresh claim or unknown outcome cannot be released for a later owner.
        if(!lease_.claim&&acquired!=Acquisition::Ambiguous)platform_.releaseFailed(platform_.user,lease_);
        quarantine(acquired==Acquisition::Duplicate?Status::Duplicate:Status::BadPlatform);return reason_.load();
    }
    if(epoch_.load()!=acquisitionEpoch){quarantine(Status::Cancelled);return Status::Cancelled;}
    auto expected=State::Starting;
    if(!state_.compare_exchange_strong(expected,State::Resident)){quarantine(Status::Cancelled);return Status::Cancelled;}
    if(epoch_.load()!=acquisitionEpoch){quarantine(Status::Cancelled);return Status::Cancelled;}
    return state_.load()==State::Resident?Status::Ok:reason_.load();
}
Owner Host::attachOwner(void* incoming) noexcept {
    const auto attachmentEpoch=epoch_.load();
    // An explicit repeated attachment is owner loss even if a VM reused its
    // address. beginCall never adopts a state or silently reattaches it.
    if(attached_.exchange(true)){quarantine(Status::OwnerReattached);return {};}
    if(busy_.test_and_set()){quarantine(Status::Reentry);return {};}
    struct Unlock{std::atomic_flag& flag;~Unlock(){flag.clear();}}unlock{busy_};
    if(epoch_.load()!=attachmentEpoch){quarantine(Status::Reentry);return {};}
    if(state_.load()!=State::Resident||!camera_prototype::pointer(reinterpret_cast<Address>(incoming))){quarantine(Status::WrongOwner);return {};}
    std::uint64_t tid=0;
    try{tid=platform_.thread(platform_.user);}catch(...){quarantine(Status::BadPlatform);return {};}
    if(!tid||state_.load()!=State::Resident||epoch_.load()!=attachmentEpoch){quarantine(Status::WrongThread);return {};}
    ownerState_=reinterpret_cast<Address>(incoming);ownerThread_=tid;ownerNonce_=1;
    Owner result;result.host_=this;result.nonce_=ownerNonce_;return result;
}
Call Host::beginCall(const Owner& owner,void* incoming,cr::Memory backing) noexcept {
    const auto preflightEpoch=epoch_.load();
    if(busy_.test_and_set()){failCall(Status::Reentry);return Call(Status::Reentry);}
    const auto reject=[&](Status why){sampling_.store(false);backing_={};busy_.clear();return Call(why==Status::Ok?Status::Cancelled:why);};
    if(epoch_.load()!=preflightEpoch)return reject(Status::Reentry);
    if(state_.load()!=State::Resident)return reject(Status::Quarantined);
    if(owner.host_!=this||owner.nonce_!=ownerNonce_||!ownerNonce_||reinterpret_cast<Address>(incoming)!=ownerState_){quarantine(Status::WrongOwner);return reject(Status::WrongOwner);}
    if(!backing.read||!backing.thread)return reject(Status::BadPlatform);
    control_.callReads=control_.callBytes=0;backing_=backing;
    const auto cancelled=[&](){return state_.load()!=State::Resident||epoch_.load()!=preflightEpoch;};
    const auto cancellation=[&](){return state_.load()==State::Resident?callStatus_.load():Status::Cancelled;};
    NativeFrame frame{};std::uint64_t now=0,started=0,tid=0;
    try{
        tid=platform_.thread(platform_.user);
        if(cancelled())return reject(cancellation());
        if(tid!=ownerThread_){quarantine(Status::WrongThread);return reject(Status::WrongThread);}
        if(!platform_.nowNanoseconds(platform_.user,started))return reject(Status::ClockFault);
        if(cancelled())return reject(cancellation());
        if(!sample(preflightEpoch,true,frame))return reject(samplingStatus_);
        if(cancelled())return reject(cancellation());
        if(!platform_.nowNanoseconds(platform_.user,now))return reject(Status::ClockFault);
    }catch(...){quarantine(Status::BadPlatform);return reject(Status::BadPlatform);}
    if(cancelled())return reject(cancellation());
    if(!frame.sequence||frame.sequence==UINT64_MAX||frame.thread!=ownerThread_||frame.sequence<frameSequence_){quarantine(Status::FrameChanged);return reject(Status::FrameChanged);}
    if(started<lastClock_||now<started){quarantine(Status::ClockFault);return reject(Status::ClockFault);}lastClock_=now;
    if(frame.sequence!=frameSequence_){frameSequence_=frame.sequence;frameStarted_=started;frame_={};control_.frameReads=control_.frameBytes=control_.frameBootstrapReads=0;}
    control_.frameSequence=frameSequence_;control_.frameBootstrapReads+=sampleReads_;
    control_.unassignedBootstrapReads-=sampleReads_;
    if(now-started>limits_.callNanoseconds||now-frameStarted_>limits_.frameNanoseconds)return reject(Status::Deadline);
    if(preflightEpoch==UINT64_MAX){quarantine(Status::Quarantined);return reject(Status::Quarantined);}
    // Publish only OUR next epoch, never adopt a concurrent cancellation epoch.
    // Ok is stored before the compare; a later nested entry revokes the epoch
    // and cannot be erased by a trailing initializing status store.
    callStatus_.store(Status::Ok);auto expectedEpoch=preflightEpoch;
    if(!epoch_.compare_exchange_strong(expectedEpoch,preflightEpoch+1))return reject(state_.load()==State::Resident?Status::Reentry:reason_.load());
    const auto callEpoch=preflightEpoch+1;
    activeEpoch_.store(callEpoch);callStarted_=started;call_={};backing_=backing;phaseActive_.store(false);
    if(!active(callEpoch)){
        activeEpoch_.store(0);backing_={};const auto status=state_.load()==State::Resident?callStatus_.load():reason_.load();
        return reject(status==Status::Ok?Status::Cancelled:status);
    }
    return Call(this,callEpoch);
}
bool Host::active(std::uint64_t epoch) const noexcept {
    return epoch&&epoch_.load()==epoch&&state_.load()==State::Resident&&callStatus_.load()==Status::Ok;
}
void Host::failCall(Status why) noexcept {callStatus_.store(why);advanceEpoch();}
bool Host::checkpoint(std::uint64_t epoch) noexcept {
    if(!active(epoch))return false;
    NativeFrame frame{};std::uint64_t now=0;
    try{
        if(platform_.thread(platform_.user)!=ownerThread_){quarantine(Status::WrongThread);return false;}
        if(!active(epoch))return false;
        ++call_.checks;++frame_.checks;
        if(!sample(epoch,false,frame)){if(active(epoch))failCall(samplingStatus_);return false;}
        if(!active(epoch))return false;
        if(!frame.sequence||frame.sequence==UINT64_MAX||frame.sequence<frameSequence_||frame.thread!=ownerThread_){quarantine(Status::FrameChanged);return false;}
        if(frame.sequence!=frameSequence_){failCall(Status::FrameChanged);return false;}
        if(!platform_.nowNanoseconds(platform_.user,now)){failCall(Status::ClockFault);return false;}
        if(!active(epoch))return false;
        if(now<lastClock_){quarantine(Status::ClockFault);return false;}lastClock_=now;
        if(now-callStarted_>limits_.callNanoseconds||now-frameStarted_>limits_.frameNanoseconds){failCall(Status::Deadline);return false;}
    }catch(...){quarantine(Status::BadPlatform);return false;}
    return active(epoch);
}
bool Host::sample(std::uint64_t epoch,bool bootstrap,NativeFrame& frame) noexcept {
    if(sampling_.exchange(true)){failCall(Status::Reentry);samplingStatus_=Status::Reentry;return false;}
    struct Clear{std::atomic<bool>& value;~Clear(){value.store(false);}}clear{sampling_};
    samplingEpoch_=epoch;bootstrap_=bootstrap;sampleReads_=0;samplingStatus_=Status::FrameUnavailable;
    bool ok=false;
    try{
        ok=frames_.sample&&frames_.sample(frames_.user,lease_.game,cr::Memory{this,&controlRead,&controlThread},frame);
    }catch(...){samplingStatus_=Status::ReadFault;return false;}
    if(epoch_.load()!=epoch||state_.load()!=State::Resident){const auto status=callStatus_.load();samplingStatus_=status==Status::Ok?Status::Cancelled:status;return false;}
    return ok;
}
std::uint64_t Host::controlThread(void* user){auto& h=*static_cast<Host*>(user);
    if(!h.sampling_.load())return 0;
    try{if(h.platform_.thread(h.platform_.user)!=h.ownerThread_){h.quarantine(Status::WrongThread);h.samplingStatus_=Status::WrongThread;return 0;}}
    catch(...){h.samplingStatus_=Status::BadPlatform;return 0;}
    return h.state_.load()==State::Resident&&h.epoch_.load()==h.samplingEpoch_?h.ownerThread_:0;
}
bool Host::controlRead(void* user,Address at,void* out,std::size_t size){auto& h=*static_cast<Host*>(user);
    if(!controlThread(user)||at!=h.lease_.game+h.lease_.frameCounterOffset||size!=8||!out)return false;
    if(h.sampleReads_||h.control_.callReads>=h.limits_.controlCallReads||size>h.limits_.controlCallBytes-h.control_.callBytes||
        (!h.bootstrap_&&(h.control_.frameReads>=h.limits_.controlFrameReads||size>h.limits_.controlFrameBytes-h.control_.frameBytes))){h.samplingStatus_=Status::Budget;return false;}
    ++h.sampleReads_;++h.control_.callReads;h.control_.callBytes+=size;++h.control_.totalReads;h.control_.totalBytes+=size;
    if(h.bootstrap_){++h.control_.bootstrapReads;h.control_.bootstrapBytes+=size;++h.control_.unassignedBootstrapReads;}
    else{++h.control_.frameReads;h.control_.frameBytes+=size;}
    bool ok=false;
    try{if(h.backing_.thread(h.backing_.user)!=h.ownerThread_){h.quarantine(Status::WrongThread);h.samplingStatus_=Status::WrongThread;return false;}
        if(!controlThread(user))return false;ok=h.backing_.read(h.backing_.user,at,out,size);}
    catch(...){h.samplingStatus_=Status::ReadFault;return false;}
    if(!controlThread(user))return false;if(!ok)h.samplingStatus_=Status::ReadFault;return ok;
}
ControlCounts Host::controlCounts(const Owner& owner) noexcept {
    if(owner.host_!=this||owner.nonce_!=ownerNonce_||!ownerNonce_)return {};
    try{if(platform_.thread(platform_.user)!=ownerThread_)return {};}catch(...){return {};}
    return control_;
}
Phase Host::reserve(std::uint64_t epoch,std::uint32_t units,bool shared) noexcept {
    if(!checkpoint(epoch))return {};
    if(phaseActive_)return {}; // no overlapping Provider unit groups
    if(!units||units>8){failCall(Status::Budget);return {};}
    const auto calls=units*unitCalls,reads=units*unitReads;
    if(calls>limits_.callCalls-call_.callsReserved||calls>limits_.frameCalls-frame_.callsReserved||
        reads>limits_.callReads-call_.readsReserved||reads>limits_.frameReads-frame_.readsReserved){failCall(Status::Budget);return {};}
    call_.units+=units;frame_.units+=units;call_.callsReserved+=calls;frame_.callsReserved+=calls;
    call_.readsReserved+=reads;frame_.readsReserved+=reads;phaseReads_=0;phaseReadsLimit_=shared?call_.readsReserved-call_.reads:reads;phaseActive_=true;
    return Phase(this,epoch);
}
EpochView Host::context(std::uint64_t epoch) const noexcept {return active(epoch)&&phaseActive_.load()?EpochView{&epoch_,epoch,ownerThread_}:EpochView{};}
cr::Memory Host::memory(std::uint64_t epoch) noexcept {return checkpoint(epoch)&&phaseActive_.load()?cr::Memory{this,&read,&thread}:cr::Memory{};}
bool Host::read(void* user,Address address,void* output,std::size_t size){
    auto& host=*static_cast<Host*>(user);const auto epoch=host.activeEpoch_.load();
    if(!host.checkpoint(epoch)||!host.phaseActive_||!output||!size||size>4096)return false;
    if(host.phaseReads_>=host.phaseReadsLimit_||host.call_.reads>=host.call_.readsReserved||host.frame_.reads>=host.frame_.readsReserved||
        size>host.limits_.callBytes-host.call_.bytes||size>host.limits_.frameBytes-host.frame_.bytes){host.failCall(Status::Budget);return false;}
    ++host.phaseReads_;++host.call_.reads;++host.frame_.reads;host.call_.bytes+=size;host.frame_.bytes+=size;
    bool ok=false;
    try{
        if(host.backing_.thread(host.backing_.user)!=host.ownerThread_){host.quarantine(Status::WrongThread);return false;}
        if(!host.active(epoch))return false;
        ok=host.backing_.read(host.backing_.user,address,output,size);
    }catch(...){host.failCall(Status::ReadFault);return false;}
    if(!host.checkpoint(epoch))return false;
    if(!ok)host.failCall(Status::ReadFault);
    return ok;
}
std::uint64_t Host::thread(void* user){auto& host=*static_cast<Host*>(user);return host.phaseActive_.load()&&host.checkpoint(host.activeEpoch_.load())?host.ownerThread_:0;}
void Host::endPhase(std::uint64_t epoch) noexcept {
    if(activeEpoch_.load()!=epoch)return;
    if(!checkpoint(epoch)){auto ok=Status::Ok;callStatus_.compare_exchange_strong(ok,Status::Cancelled);}
    phaseActive_.store(false);
}
Status Host::endCall(std::uint64_t epoch) noexcept {
    if(activeEpoch_.load()!=epoch)return Status::Cancelled;
    try{if(platform_.thread(platform_.user)!=ownerThread_){quarantine(Status::WrongThread);return Status::WrongThread;}}
    catch(...){quarantine(Status::BadPlatform);return Status::BadPlatform;}
    if(!checkpoint(epoch)){auto ok=Status::Ok;callStatus_.compare_exchange_strong(ok,Status::Cancelled);}
    // Native scope ends before any later error-capable Lua output allocation.
    // Compare our exact accepted epoch; never turn a raced cancellation into a
    // successful close by incrementing/adopting the latest epoch instead.
    auto expected=epoch;
    if(epoch==UINT64_MAX||!epoch_.compare_exchange_strong(expected,epoch+1)){
        auto ok=Status::Ok;callStatus_.compare_exchange_strong(ok,Status::Cancelled);
    }
    const auto result=callStatus_.load();
    phaseActive_.store(false);backing_={};activeEpoch_.store(0);busy_.clear();return result;
}
Phase::Phase(Host* h,std::uint64_t e) noexcept:host_(h),epoch_(e){}
Phase::Phase(Phase&& x) noexcept:host_(std::exchange(x.host_,nullptr)),epoch_(x.epoch_){}
Phase& Phase::operator=(Phase&& x) noexcept {if(this!=&x){if(host_)host_->endPhase(epoch_);host_=std::exchange(x.host_,nullptr);epoch_=x.epoch_;}return *this;}
Phase::~Phase(){if(host_)host_->endPhase(epoch_);}
Phase::operator bool() const noexcept {return host_&&host_->active(epoch_)&&host_->phaseActive_.load();}
EpochView Phase::context() const noexcept {return host_?host_->context(epoch_):EpochView{};}
cr::Memory Phase::memory() const noexcept {return host_?host_->memory(epoch_):cr::Memory{};}
Call::Call(Host* h,std::uint64_t e) noexcept:host_(h),epoch_(e),failure_(Status::Ok){}
Call::Call(Status s) noexcept:failure_(s){}
Call::Call(Call&& x) noexcept:host_(std::exchange(x.host_,nullptr)),epoch_(x.epoch_),failure_(std::exchange(x.failure_,Status::Unavailable)){}
Call& Call::operator=(Call&& x) noexcept {if(this!=&x){if(host_)host_->endCall(epoch_);host_=std::exchange(x.host_,nullptr);epoch_=x.epoch_;failure_=std::exchange(x.failure_,Status::Unavailable);}return *this;}
Call::~Call(){if(host_)host_->endCall(epoch_);}
Call::operator bool() const noexcept {return host_&&host_->active(epoch_);}
Status Call::status() const noexcept {
    if(!host_)return failure_;const auto status=host_->callStatus_.load();
    return status==Status::Ok&&!host_->active(epoch_)?Status::Cancelled:status;
}
Status Call::finish() noexcept {
    if(host_){failure_=host_->endCall(epoch_);host_=nullptr;}
    return failure_;
}
Phase Call::reserve(std::uint32_t units) noexcept {return host_?host_->reserve(epoch_,units):Phase{};}
Phase Call::reserveShared(std::uint32_t units) noexcept {return host_?host_->reserve(epoch_,units,true):Phase{};}
Counts Call::counts() const noexcept {
    if(!host_)return {};
    try{if(host_->platform_.thread(host_->platform_.user)!=host_->ownerThread_){host_->quarantine(Status::WrongThread);return {};}}
    catch(...){host_->quarantine(Status::BadPlatform);return {};}
    return host_->call_;
}
} // namespace zonefpv::thermal_host
