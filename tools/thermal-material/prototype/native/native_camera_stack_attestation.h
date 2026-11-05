#pragma once
// Read-only, one-query stack observation. No callback/hook, dynamic function
// table lookup, name constructor, persistent module reference or mutation API.
#include "native_camera_reflection_provider.h"
#include "native_camera_diagnostic_thread_gate.h"
#include <algorithm>

namespace zonefpv::camera_stack {
namespace cr = camera_reflection;
namespace cp = camera_prototype;
using Address = cr::Address;
constexpr Address dispatcherBegin=0x3dac70, dispatcherEnd=0x3dad1f, acceptedReturn=0x3dacca;
constexpr Address capabilityRva=0x337be0, dispatcherUnwind=0xdcfdc8;
constexpr char capabilityExport[]="?IsEngineTickAvailable@UE4SSRuntime@RC@@SA_NXZ";
constexpr char dispatcherHex[]="48895c24084889742410574883ec700f29742460410fb6f80f28f1488bf1e86d08feff488d542430488bd8488d4c24400f10000f29442430e8233e03004c8bce40887c24284c8d442440f30f1174242033d2488bcbe8265fffff488d4c2440e84c42030084c07510488b4320440fb6c70f28ce488bceffd040887c24284c8d4424404c8bcef30f11742420ba01000000488bcbe8e85effff0f287424604c8d5c2470498b5b10498b7318498be35fc3";
constexpr std::array<unsigned char,8> capabilityBytes{{0x0f,0xb6,0x05,0x61,0x2b,0xc3,0x00,0xc3}};
constexpr std::array<unsigned char,20> unwindBytes{{0x01,0x14,0x08,0x00,0x14,0x68,0x06,0x00,0x0f,0x64,0x11,0x00,0x0f,0x34,0x10,0x00,0x0f,0xd2,0x0b,0x70}};
constexpr std::size_t maximumFrames=256,maximumModules=16,maximumReads=65536,maximumChain=8;
constexpr Address maximumStackSpan=8*1024*1024;
enum class Status { Unavailable, Observed, ProfileRejected, WrongThread, BadStack, BadImage,
    BadFunction, BadUnwind, ReadFault, UnwindFault, Budget, NoTick, WrongTickPhase, RecursiveTick, Changed, BadEngineCandidate };
inline const char* statusName(Status value) {
    switch(value){
    case Status::Unavailable:return "unavailable";case Status::Observed:return "observed";
    case Status::ProfileRejected:return "profile_rejected";case Status::WrongThread:return "wrong_thread";
    case Status::BadStack:return "bad_stack";case Status::BadImage:return "bad_image";
    case Status::BadFunction:return "bad_function";case Status::BadUnwind:return "bad_unwind";
    case Status::ReadFault:return "read_fault";case Status::UnwindFault:return "unwind_fault";
    case Status::Budget:return "budget";case Status::NoTick:return "no_tick";
    case Status::WrongTickPhase:return "wrong_tick_phase";case Status::RecursiveTick:return "recursive_tick";
    case Status::Changed:return "changed";
    case Status::BadEngineCandidate:return "bad_engine_candidate";
    }return "unavailable";
}
// RSI comes from the backend's complete restored CPU context, not a guessed
// saved-register stack offset. Its value matters only at the exact pre-Tick
// frame: dispatcher3dac8b preserves RCX in RSI and3dacad passes it to pre work.
struct Cursor {Address pc=0,sp=0,rsi=0;};
struct Function {std::uint32_t begin=0,end=0,unwind=0;};
static_assert(sizeof(Function)==12);
struct Observation {
    Status status=Status::Unavailable;Address runtime=0,thread=0,low=0,high=0,tickSP=0,tickPC=0;
    Address nativeEngineCandidate=0; // scalar argument only, no UObject/class proof
    Address failurePC=0,failureModule=0;
    std::size_t frames=0,modules=0,reads=0,unwinds=0,leaves=0;
};
inline bool same(const Observation& a,const Observation& b) {
    return a.status==Status::Observed&&b.status==Status::Observed&&a.runtime==b.runtime&&a.thread==b.thread&&
        a.low==b.low&&a.high==b.high&&a.tickSP==b.tickSP&&a.tickPC==b.tickPC&&
        cp::pointer(a.nativeEngineCandidate)&&a.nativeEngineCandidate==b.nativeEngineCandidate;
}
// module() must retain/deduplicate exact static MEM_IMAGE modules for the
// complete walk. unwind() preserves the backend's full captured CPU context.
struct Machine {
    void* user=nullptr;
    bool(*module)(void*,Address,Address&)=nullptr;
    bool(*unwind)(void*,Address,const Function&,Cursor&)=nullptr;
};
// One explicit memory budget for the entire diagnostic query, including both
// stack captures, runtime gate byte reads and the real CandidateHost provider.
// OS-internal reads made by kernel/native bool/unwind APIs are not observable.
struct ReadBudget {
    static constexpr std::size_t limit=140000;
    cr::Memory source{};std::size_t used=0;bool exhausted=false;
    explicit ReadBudget(cr::Memory value={}):source(value){}
    ReadBudget(const ReadBudget&)=delete;ReadBudget& operator=(const ReadBudget&)=delete;
    void reset(){used=0;exhausted=false;}
    cr::Memory memory(){return {this,&read,&thread};}
    static bool read(void* user,Address at,void* out,std::size_t size){auto& self=*static_cast<ReadBudget*>(user);
        if(self.used>=limit){self.exhausted=true;return false;}++self.used;return cr::rawRead(self.source,at,out,size);}
    static std::uint64_t thread(void* user){auto& self=*static_cast<ReadBudget*>(user);
        if(!self.source.thread)return 0;try{return self.source.thread(self.source.user);}catch(...){return 0;}}
};
class Reader {
public:
    Reader(cr::Memory memory,Machine machine):memory_(memory),machine_(machine){}
    Observation walk(Cursor cursor,Address runtime,Address thread,Address low,Address high) {
        out_={};out_.runtime=runtime;out_.thread=thread;out_.low=low;out_.high=high;images_=0;
        if(!machine_.module||!machine_.unwind||!thread||!cp::pointer(runtime))return out_;
        if(!cp::pointer(low)||!cp::pointer(high)||high<=low||high-low>maximumStackSpan){out_.status=Status::BadStack;return out_;}
        if(!profile(runtime)){if(out_.status==Status::Unavailable)out_.status=Status::ProfileRejected;return out_;}
        std::size_t ticks=0;
        for(;out_.frames<maximumFrames;++out_.frames){
            if(!cursor.pc){out_.status=ticks==1?Status::Observed:Status::NoTick;return out_;}
            out_.failurePC=cursor.pc;
            if(!cp::codePointer(cursor.pc)||!cp::pointer(cursor.sp)||cursor.sp<low||cursor.sp>high-8){out_.status=Status::BadStack;return out_;}
            Address base=0;
            try{if(!machine_.module(machine_.user,cursor.pc,base)){out_.failureModule=base;out_.status=out_.modules==maximumModules?Status::Budget:Status::BadImage;return out_;}}
            catch(...){out_.status=Status::BadImage;return out_;}
            out_.failureModule=base;
            Image* image=getImage(base);if(!image)return out_;
            if(!executable(*image,cursor.pc-base,1)){out_.status=Status::BadImage;return out_;}
            Function function{};bool found=false;
            if(!find(*image,cursor.pc-base,function,found))return out_;
            if(base==runtime&&cursor.pc>=runtime+dispatcherBegin&&cursor.pc<runtime+dispatcherEnd){
                if(++ticks!=1){out_.status=Status::RecursiveTick;return out_;}
                if(cursor.pc!=runtime+acceptedReturn){out_.status=Status::WrongTickPhase;return out_;}
                if(!found||function.begin!=dispatcherBegin||function.end!=dispatcherEnd||function.unwind!=dispatcherUnwind){out_.status=Status::ProfileRejected;return out_;}
                std::array<unsigned char,20> bytes{};
                if(!read(runtime+dispatcherUnwind,bytes.data(),bytes.size())||bytes!=unwindBytes){if(out_.status==Status::Unavailable)out_.status=Status::ProfileRejected;return out_;}
                if(!cp::pointer(cursor.rsi)){out_.status=Status::BadEngineCandidate;return out_;}
                out_.tickSP=cursor.sp;out_.tickPC=cursor.pc;
                out_.nativeEngineCandidate=cursor.rsi;
            }
            const auto old=cursor;
            if(found){
                if(!validateUnwind(*image,function))return out_;
                ++out_.unwinds;
                try{if(!machine_.unwind(machine_.user,base,function,cursor)){out_.status=Status::UnwindFault;return out_;}}
                catch(...){out_.status=Status::UnwindFault;return out_;}
            }else{
                // Official x64 leaf rule, only for a retained static image.
                ++out_.leaves;if(!read(cursor.sp,cursor.pc))return out_;cursor.sp+=8;
                try{if(!machine_.unwind(machine_.user,base,Function{},cursor)){out_.status=Status::UnwindFault;return out_;}}
                catch(...){out_.status=Status::UnwindFault;return out_;}
            }
            if(cursor.sp<=old.sp||cursor.sp>high||cursor.sp<low||cursor.sp-old.sp>maximumStackSpan){out_.status=Status::BadStack;return out_;}
            if(!cursor.pc){++out_.frames;out_.status=ticks==1?Status::Observed:Status::NoTick;return out_;}
        }
        out_.status=Status::Budget;return out_;
    }
private:
    struct Section {std::uint32_t begin=0,size=0,flags=0;};
    struct Image {Address base=0;std::uint32_t size=0,pdata=0,count=0;std::array<Section,96> sections{};std::size_t sectionCount=0;};
    cr::Memory memory_{};Machine machine_{};Observation out_{};
    std::array<Image,maximumModules> imagesData_{};std::size_t images_=0;
    bool read(Address at,void* value,std::size_t size){
        if(++out_.reads>maximumReads){out_.status=Status::Budget;return false;}
        if(!cr::rawRead(memory_,at,value,size)){out_.status=Status::ReadFault;return false;}return true;
    }
    template<class T>bool read(Address at,T& value){return read(at,&value,sizeof(value));}
    static bool profileRead(void* user,Address at,void* value,std::size_t size){return static_cast<Reader*>(user)->read(at,value,size);}
    static bool region(const Image& image,std::uint64_t rva,std::uint64_t size){return size&&rva<image.size&&size<=image.size-rva;}
    static bool executable(const Image& image,Address rva,std::size_t size){
        if(!region(image,rva,size))return false;
        for(std::size_t i=0;i<image.sectionCount;++i){const auto& section=image.sections[i];
            if((section.flags&0x20000000)&&rva>=section.begin&&rva-section.begin<section.size&&size<=section.size-(rva-section.begin))return true;}
        return false;
    }
    bool profile(Address runtime){
        if(!cr::peIdentity({this,&profileRead,nullptr},runtime,0x6a880a94,0xfca000))return false;
        std::array<unsigned char,175> actual{};
        if(!read(runtime+dispatcherBegin,actual.data(),actual.size()))return false;
        const auto digit=[](char c)->unsigned{return c>='0'&&c<='9'?static_cast<unsigned>(c-'0'):static_cast<unsigned>(c-'a'+10);};
        static_assert(sizeof(dispatcherHex)==351,"Exact175-byte dispatcher profile");
        for(std::size_t i=0;i<actual.size();++i)if(actual[i]!=(digit(dispatcherHex[i*2])*16+digit(dispatcherHex[i*2+1])))return false;
        return true;
    }
    Image* getImage(Address base){
        for(std::size_t i=0;i<images_;++i)if(imagesData_[i].base==base)return &imagesData_[i];
        if(images_==maximumModules){out_.status=Status::Budget;return nullptr;}
        if(!cp::pointer(base)){out_.status=Status::BadImage;return nullptr;}
        Image value{};value.base=base;std::uint16_t mz=0,machine=0,sections=0,optionalSize=0,magic=0;
        std::uint32_t signature=0,size=0,headers=0,directories=0,pdataSize=0;std::int32_t nt=0;
        if(!read(base,mz)||!read(base+0x3c,nt))return nullptr;
        if(mz!=0x5a4d||nt<64||nt>4096){out_.status=Status::BadImage;return nullptr;}
        const auto header=base+static_cast<Address>(nt);
        if(!read(header,signature)||!read(header+4,machine)||!read(header+6,sections)||!read(header+20,optionalSize)||
            !read(header+24,magic)||!read(header+80,size)||!read(header+84,headers)||!read(header+132,directories))return nullptr;
        if(signature!=0x4550||machine!=0x8664||magic!=0x20b||!sections||sections>96||optionalSize<0xf0||optionalSize>0x400||
            directories<4||directories>16||size<4096||size>0x40000000||base>0x800000000000ull-size||
            headers<static_cast<std::uint32_t>(nt)+24+optionalSize+sections*40||headers>size||headers>0x100000){out_.status=Status::BadImage;return nullptr;}
        value.size=size;value.sectionCount=sections;
        if(!read(header+160,value.pdata)||!read(header+164,pdataSize))return nullptr;
        if((value.pdata==0)!=(pdataSize==0)||pdataSize%12||pdataSize>12*1000000u||
            (pdataSize&&(!region(value,value.pdata,pdataSize)||(value.pdata&3)))){out_.status=Status::BadImage;return nullptr;}
        value.count=pdataSize/12;
        const auto table=header+24+optionalSize;
        for(std::size_t i=0;i<sections;++i){std::uint32_t virtualSize=0,rawSize=0;auto& section=value.sections[i];
            if(!read(table+i*40+8,virtualSize)||!read(table+i*40+12,section.begin)||!read(table+i*40+16,rawSize)||!read(table+i*40+36,section.flags))return nullptr;
            section.size=(std::max)(virtualSize,rawSize);
            if(!region(value,section.begin,section.size)||section.begin<headers){out_.status=Status::BadImage;return nullptr;}
            for(std::size_t j=0;j<i;++j){const auto& previous=value.sections[j];
                if(section.begin<static_cast<std::uint64_t>(previous.begin)+previous.size&&previous.begin<static_cast<std::uint64_t>(section.begin)+section.size){out_.status=Status::BadImage;return nullptr;}}
        }
        imagesData_[images_]=value;out_.modules=++images_;return &imagesData_[images_-1];
    }
    bool function(const Image& image,std::uint32_t index,Function& value){
        if(index>=image.count||!read(image.base+image.pdata+static_cast<Address>(index)*12,value))return false;
        if(value.begin>=value.end||!executable(image,value.begin,value.end-value.begin)||!region(image,value.unwind,4)||(value.unwind&3)){
            out_.status=Status::BadFunction;return false;}return true;
    }
    bool find(const Image& image,Address pc,Function& value,bool& found){
        found=false;std::uint32_t low=0,high=image.count;
        while(low<high){const auto middle=low+(high-low)/2;Function current{};if(!function(image,middle,current))return false;
            if(current.begin<=pc)low=middle+1;else high=middle;}
        if(!low)return true;const auto index=low-1;
        if(!function(image,index,value))return false;
        if(index){Function previous{};if(!function(image,index-1,previous))return false;
            if(previous.begin>=value.begin||previous.end>value.begin){out_.status=Status::BadFunction;return false;}}
        if(index+1<image.count){Function next{};if(!function(image,index+1,next))return false;
            if(next.begin<=value.begin||value.end>next.begin){out_.status=Status::BadFunction;return false;}}
        found=pc<value.end;return true;
    }
    static bool nonvolatile(unsigned reg){return reg==3||reg==5||reg==6||reg==7||reg>=12;}
    bool validateUnwind(const Image& image,Function value){
        std::array<std::uint32_t,maximumChain> visited{};unsigned expectedFrame=0xff;
        for(std::size_t depth=0;depth<maximumChain;++depth){
            for(std::size_t i=0;i<depth;++i)if(visited[i]==value.unwind){out_.status=Status::BadUnwind;return false;}
            visited[depth]=value.unwind;std::array<std::uint8_t,4> header{};
            if(!region(image,value.unwind,4)||!read(image.base+value.unwind,header))return false;
            const auto version=header[0]&7u,flags=static_cast<unsigned>(header[0]>>3),frame=header[3]&15u;
            const auto tail=(4u+header[2]*2u+3u)&~3u;
            if(version!=1||flags>7||((flags&4)&&(flags&3))||header[1]>value.end-value.begin||
                (frame&&!nonvolatile(frame))||(!frame&&(header[3]>>4))||!region(image,value.unwind,tail+(flags&4?12u:flags&3?4u:0u))||
                (expectedFrame!=0xff&&expectedFrame!=header[3])){out_.status=Status::BadUnwind;return false;}
            expectedFrame=header[3];unsigned previousOffset=256;
            for(unsigned slot=0;slot<header[2];){std::array<std::uint8_t,2> code{};
                if(!read(image.base+value.unwind+4+slot*2,code))return false;
                const auto op=code[1]&15u,info=static_cast<unsigned>(code[1]>>4);unsigned slots=1;
                if(code[0]>header[1]||code[0]>previousOffset){out_.status=Status::BadUnwind;return false;}previousOffset=code[0];
                switch(op){
                case 0:if(!nonvolatile(info))slots=0;break;
                case 1:slots=info==0?2u:info==1?3u:0u;break;
                case 2:break;case 3:if(info||!frame)slots=0;break;
                case 4:slots=nonvolatile(info)?2u:0u;break;case 5:slots=nonvolatile(info)?3u:0u;break;
                case 8:slots=info>=6?2u:0u;break;case 9:slots=info>=6?3u:0u;break;
                default:slots=0;break; // unsupported epilog/machine-frame encodings
                }
                if(!slots||slots>header[2]-slot){out_.status=Status::BadUnwind;return false;}slot+=slots;
            }
            if(!(flags&4)){
                if(flags&3){std::uint32_t handler=0;if(!read(image.base+value.unwind+tail,handler))return false;
                    if(!executable(image,handler,1)){out_.status=Status::BadUnwind;return false;}}
                return true;
            }
            if(!read(image.base+value.unwind+tail,value))return false;
            if(value.begin>=value.end||!executable(image,value.begin,value.end-value.begin)||!region(image,value.unwind,4)||(value.unwind&3)){
                out_.status=Status::BadUnwind;return false;}
        }
        out_.status=Status::BadUnwind;return false;
    }
};

#ifdef _WIN32
// Concrete Windows backend; only kernel APIs execute. No function-table
// provider lookup or language handler invocation is used.
struct WindowsWalk {
    WindowsWalk()=default;
    WindowsWalk(const WindowsWalk&)=delete;
    WindowsWalk& operator=(const WindowsWalk&)=delete;
    CONTEXT context{};
    std::array<HMODULE,maximumModules> modules{};std::size_t count=0;
    ~WindowsWalk(){while(count)FreeLibrary(modules[--count]);}
    static bool module(void* user,Address pc,Address& base){
        auto& self=*static_cast<WindowsWalk*>(user);MEMORY_BASIC_INFORMATION memory{};
        if(VirtualQuery(reinterpret_cast<const void*>(pc),&memory,sizeof(memory))!=sizeof(memory)||memory.State!=MEM_COMMIT||
            memory.Type!=MEM_IMAGE||(memory.Protect&(PAGE_GUARD|PAGE_NOACCESS))||
            !(memory.Protect&(PAGE_EXECUTE|PAGE_EXECUTE_READ|PAGE_EXECUTE_READWRITE|PAGE_EXECUTE_WRITECOPY)))return false;
        const auto candidate=reinterpret_cast<HMODULE>(memory.AllocationBase);
        for(std::size_t i=0;i<self.count;++i)if(self.modules[i]==candidate){base=reinterpret_cast<Address>(candidate);return true;}
        if(self.count==maximumModules)return false;HMODULE retained=nullptr;
        if(!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS,reinterpret_cast<LPCWSTR>(pc),&retained)||!retained)return false;
        if(retained!=candidate){FreeLibrary(retained);return false;}
        self.modules[self.count++]=retained;base=reinterpret_cast<Address>(retained);return true;
    }
    static bool unwind(void* user,Address image,const Function& function,Cursor& cursor){
        auto& self=*static_cast<WindowsWalk*>(user);
        if(!function.begin&&!function.end&&!function.unwind){
            if(self.context.Rsi!=cursor.rsi)return false;
            self.context.Rip=cursor.pc;self.context.Rsp=cursor.sp;return true;
        }
        if(self.context.Rip!=cursor.pc||self.context.Rsp!=cursor.sp||self.context.Rsi!=cursor.rsi)return false;
        if(!unwindSeh(image,function,self.context))return false;
        cursor={self.context.Rip,self.context.Rsp,self.context.Rsi};return true;
    }
    static bool unwindSeh(Address image,const Function& function,CONTEXT& context){
        RUNTIME_FUNCTION entry{function.begin,function.end,function.unwind};void* handler=nullptr;DWORD64 establisher=0;
        __try{RtlVirtualUnwind(UNW_FLAG_NHANDLER,image,context.Rip,&entry,&context,&handler,&establisher,nullptr);return true;}
        __except(cr::getterExceptionFilter(GetExceptionCode())){return false;}
    }
};
inline bool boolSeh(Address entry,bool& result){
    using Function=bool(__fastcall*)();
    __try{result=reinterpret_cast<Function>(entry)();return true;}
    __except(cr::getterExceptionFilter(GetExceptionCode())){return false;}
}
inline bool runtimeGate(Address runtime,cr::Memory memory){
    const auto module=reinterpret_cast<HMODULE>(runtime);
    if(GetModuleHandleW(L"UE4SS.dll")!=module||!cr::peIdentity(memory,runtime,0x6a880a94,0xfca000))return false;
    const auto raw=reinterpret_cast<Address>(GetProcAddress(module,camera_diagnostic::glue::rawThreadExport));
    if(!camera_diagnostic::glue::rawThreadAllowed(memory,runtime,raw,&boolSeh))return false;
    const auto entry=reinterpret_cast<Address>(GetProcAddress(module,capabilityExport));std::array<unsigned char,8> bytes{};bool available=false;
    return entry==runtime+capabilityRva&&cr::rawRead(memory,entry,bytes.data(),bytes.size())&&
        bytes==capabilityBytes&&boolSeh(entry,available)&&available;
}
__declspec(noinline) inline Observation captureWindows(Address runtime,ReadBudget& budget){
    Observation out;out.runtime=runtime;const auto started=budget.used;const auto memory=budget.memory();
    if(!runtimeGate(runtime,memory)){out.status=budget.exhausted?Status::Budget:Status::ProfileRejected;out.reads=budget.used-started;return out;}
    WindowsWalk machine;ULONG_PTR low=0,high=0;GetCurrentThreadStackLimits(&low,&high);
    const auto thread=GetCurrentThreadId();RtlCaptureContext(&machine.context);
    Reader reader(memory,{&machine,&WindowsWalk::module,&WindowsWalk::unwind});
    out=reader.walk({machine.context.Rip,machine.context.Rsp,machine.context.Rsi},runtime,thread,low,high);
    ULONG_PTR finalLow=0,finalHigh=0;GetCurrentThreadStackLimits(&finalLow,&finalHigh);
    if(GetCurrentThreadId()!=thread||low!=finalLow||high!=finalHigh||!runtimeGate(runtime,memory))out.status=Status::Changed;
    if(budget.exhausted)out.status=Status::Budget;
    out.reads=budget.used-started;
    return out;
}
#endif
} // namespace zonefpv::camera_stack
