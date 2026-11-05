// Reuse the actual setjmp/OOM/reentry fixture; do not substitute a Lua mock
// that cannot model allocation's nonlocal return.
#define ZFPV_LUA_FIXTURE_OUTPUT_CAP 4096
#define main boundary_baseline_main
#include "../tools/thermal-material/prototype/native/native_lua_string_boundary_test.cpp"
#undef main
#include "native_thermal_rpc.h"
namespace rpc = zonefpv::thermal_rpc;
namespace {
struct Operation {
    int calls=0, acknowledgements=0, nativeScopes=0;
    bool acknowledged=false, failure=false, exception=false, nul=false;
    std::size_t bytes=32;
};
bool execute(void* user,std::string_view input,rpc::Output& out) {
    auto& op=*static_cast<Operation*>(user);
    struct Scope { Operation& op;Scope(Operation& o):op(o){++op.nativeScopes;}~Scope(){--op.nativeScopes;} } scope(op);
    ++op.calls;
    require(input=="ZTH1 status","copied exact input");
    if(op.exception)throw 17;
    out.size=op.bytes;
    if(out.size<=rpc::outputLimit)std::memset(out.bytes,'x',out.size);
    if(op.nul&&out.size)out.bytes[0]=0;
    return !op.failure;
}
void acknowledge(void* user,bool success) noexcept {
    auto& op=*static_cast<Operation*>(user);
    require(op.nativeScopes==0,"native handler RAII ended before delivery callback");
    ++op.acknowledgements;op.acknowledged=success;
}
Fake request(){return fresh("ZTH1 status",11);}
rpc::Handler handler(Operation& op){return {&op,&execute,&acknowledge};}
void good_rpc() {
    for(auto length:{std::size_t(1),std::size_t(512),rpc::outputLimit}) {
        auto x=request();Operation op;op.bytes=length;rpc::Trace trace;
        require(rpc::exchange(api,l(x),handler(op),&trace)==1&&trace.status==rpc::Status::Ok&&
            trace.handlerCalls==1&&op.calls==1&&op.acknowledgements==1&&op.acknowledged&&
            trace.outputBytes==length&&x.slots[1].length==length,"bounded output exact length");
    }
    pass("RPC copies input, closes native scope, and emits1/512/4096 bytes once");
}
void bad_inputs_rpc() {
    for(int mode=0;mode<6;++mode) {
        auto x=request();Operation op;rpc::Trace trace;
        char data[513]{};std::memset(data,'a',sizeof(data));
        if(mode==0)x.top=0;
        if(mode==1)x.top=2;
        if(mode==2)x.slots[0].tag=3;
        if(mode==3)x.slots[0].length=0;
        if(mode==4){x.slots[0].text=data;x.slots[0].length=sizeof(data);}
        if(mode==5){data[3]=0;x.slots[0].text=data;x.slots[0].length=10;}
        require(rpc::exchange(api,l(x),handler(op),&trace)==0&&op.calls==0&&op.acknowledgements==0,
            "invalid input never executes native handler");
    }
    pass("RPC rejects arity/type/empty/oversize/NUL before native work");
}
void bad_handlers_rpc() {
    for(int mode=0;mode<5;++mode) {
        auto x=request();Operation op;rpc::Trace trace;
        op.failure=mode==0;op.exception=mode==1;op.bytes=mode==2?0:mode==3?rpc::outputLimit+1:32;op.nul=mode==4;
        require(rpc::exchange(api,l(x),handler(op),&trace)==0&&op.calls==1&&op.acknowledgements==1&&
            !op.acknowledged&&x.pushes==0&&op.nativeScopes==0,"handler failures acknowledge uncertain without output/retry");
    }
    pass("RPC handlerthrow/failure/invalid output closes RAII and acknowledges uncertainty");
}
void output_failures_rpc() {
    for(int mode=0;mode<11;++mode) {
        auto x=request();Operation op;rpc::Trace trace;
        x.no_stack=mode==0;x.oom=mode==1;x.cpp_throw=mode==2;x.wrong_result_type=mode==3;
        x.wrong_result_bytes=mode==4;x.wrong_result_length=mode==5;x.skip_callback=mode==6;
        x.null_result=mode==7;x.extra_result=mode==8;x.replay=mode==9;x.wrong_token=mode==10;
        require(rpc::exchange(api,l(x),handler(op),&trace)==0&&op.calls==1&&op.acknowledgements==1&&
            !op.acknowledged&&op.nativeScopes==0,"protected output failure does not rerun native transaction");
        const int before=x.calls;
        if(x.saved_shim)require(x.saved_shim(l(x))==0&&x.calls==before,"stale RPC shim inert");
    }
    pass("RPC11 output/ERRMEM/replay failures never repeat native operation");
}
void reentry_rpc() {
    auto x=request();x.reenter=true;Operation op;rpc::Trace trace;
    require(rpc::exchange(api,l(x),handler(op),&trace)==1&&op.calls==1&&x.nested_count==0&&
        x.nested_trace.status==b::Status::Busy&&x.nested_api_delta==0,"cross export reentry denied before Lua");
    auto y=request();Operation next;
    require(rpc::exchange(api,l(y),handler(next))==1,"RPC recovery after all rejected outputs");
    pass("RPC shares gate with echo and recovers after protected failures");
}
}
int main(){
    require(boundary_baseline_main()==0,"original echo boundary regression suite");
    good_rpc();bad_inputs_rpc();bad_handlers_rpc();output_failures_rpc();reentry_rpc();
    std::puts("PASS all native thermal RPC contracts");return 0;
}
