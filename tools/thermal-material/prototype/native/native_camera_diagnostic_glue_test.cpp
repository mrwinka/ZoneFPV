#include "native_camera_diagnostic_glue_windows.h"
#include "native_camera_diagnostic_thread_gate.h"
#include <filesystem>
#include <fstream>
#include <functional>
#include <iostream>
#include <stdexcept>
#include <vector>
namespace cg = zonefpv::camera_diagnostic::glue;
namespace cd = zonefpv::camera_diagnostic;
#define CHECK(x) do { if (!(x)) throw std::runtime_error(std::string("CHECK ") + #x + " line " + std::to_string(__LINE__)); } while (false)
namespace {
struct Fixture;
struct FakeHost final : cg::Host {
    Fixture& f; cd::Session nonce;
    FakeHost(Fixture&, cd::Session);
    ~FakeHost() override;
    cd::Session session() const override { return nonce; }
    cd::Report inspect(cd::Request) override;
    void close() noexcept override;
};
struct Fixture final : cg::Files, cg::Factory {
    cg::Server server; std::string request, response; std::uint64_t now = 100, thread = 10;
    unsigned opens = 0, inspections = 0, closes = 0, live = 0, refs = 0, publishes = 0;
    bool failOpen = false, throwOpen = false, throwInspect = false, badReply = false;
    bool failPublish = false, throwPublish = false, failReset = false, throwRead = false;
    std::function<void()> onOpen, onInspect;
    cd::Request last{};
    cg::Opened open() override {
        ++opens; if (onOpen) onOpen(); if (throwOpen) throw std::runtime_error("factory");
        cg::Opened out; if (failOpen) return out;
        out.host = std::make_unique<FakeHost>(*this, cd::Session{0x100 + opens, 0x200 + opens}); return out;
    }
    bool clearStatus() override { if (failReset) return false; response.clear(); return true; }
    bool consume(std::string& out) override {
        if (throwRead) throw std::runtime_error("read"); out = request; request.clear(); return !out.empty();
    }
    bool publish(std::string_view text) override {
        CHECK(live == 0 && refs == 0); ++publishes;
        if (throwPublish) throw std::runtime_error("publish"); if (failPublish) return false;
        response.assign(text); return true;
    }
    bool call(cg::Operation op, std::string text) { request = std::move(text); return server.invoke(op, *this, *this, now, thread); }
    void opened(std::uint64_t token = 1) { CHECK(call(cg::Operation::Open, "ZFPVCG1 OPEN " + std::to_string(token))); has("\"status\":\"opened\""); CHECK(live == 0); }
    std::string nonce() const {
        const auto begin = response.find("\"outer_session_hi\":\""); CHECK(begin != std::string::npos);
        const auto hiBegin = begin + 20; const auto hiEnd = response.find('"', hiBegin);
        const auto loBegin = response.find("\"outer_session_lo\":\"", hiEnd) + 20; const auto loEnd = response.find('"', loBegin);
        return response.substr(hiBegin, hiEnd - hiBegin) + " " + response.substr(loBegin, loEnd - loBegin);
    }
    void has(const std::string& value) const { CHECK(response.find(value) != std::string::npos); }
    bool query(const std::string& nonceValue, unsigned sequence) {
        return call(cg::Operation::Query, "ZFPVCG1 QUERY 2 " + nonceValue + " " + std::to_string(sequence) + " 10000 20000 30000");
    }
    bool close(const std::string& nonceValue) { return call(cg::Operation::Close, "ZFPVCG1 CLOSE 3 " + nonceValue); }
};
FakeHost::FakeHost(Fixture& fixture, cd::Session value) : f(fixture), nonce(value) { ++f.live; f.refs += 2; }
FakeHost::~FakeHost() { if (!f.live || f.refs < 2) std::terminate(); --f.live; f.refs -= 2; }
void FakeHost::close() noexcept { ++f.closes; }
cd::Report FakeHost::inspect(cd::Request request) {
    ++f.inspections; f.last = request; if (f.onInspect) f.onInspect();
    if (f.throwInspect) throw std::runtime_error("inspect");
    cd::Report result; result.status = cd::Status::MetadataObserved; result.session = request.session;
    result.sequence = f.badReply ? 2 : request.sequence; return result;
}
unsigned passed = 0;
unsigned gateCalls = 0; bool gateAnswer = false, gateThrows = false;
bool gateInvoke(std::uintptr_t, bool& allowed) { ++gateCalls; if(gateThrows)throw std::runtime_error("raw bool");allowed=gateAnswer;return true; }
struct GateMemory {
    std::array<unsigned char,32> bytes = cg::rawThreadBytes;
    static bool read(void* user,std::uintptr_t,void* out,std::size_t size) { if(size!=32)return false;std::memcpy(out,static_cast<GateMemory*>(user)->bytes.data(),size);return true; }
};
void test(const char* name, const std::function<void()>& function) { function(); ++passed; std::cout << "PASS " << name << '\n'; }
void write(const std::filesystem::path& path, std::string_view text) {
    std::ofstream stream(path, std::ios::binary | std::ios::trunc); stream.write(text.data(), static_cast<std::streamsize>(text.size())); CHECK(stream.good());
}
std::string read(const std::filesystem::path& path) { std::ifstream stream(path, std::ios::binary); return {std::istreambuf_iterator<char>(stream), {}}; }
}
int main() {
    try {
        test("profiled raw game-thread bool rejects wrong entry bytes uninitialized cache and exceptions", [] {
            GateMemory bytes;zonefpv::camera_reflection::Memory memory{&bytes,&GateMemory::read,nullptr};constexpr std::uintptr_t module=0x10000000;
            gateCalls=0;gateAnswer=true;CHECK(!cg::rawThreadAllowed(memory,module,module+cg::rawThreadRva+1,&gateInvoke));CHECK(gateCalls==0);
            bytes.bytes[31]^=1;CHECK(!cg::rawThreadAllowed(memory,module,module+cg::rawThreadRva,&gateInvoke));CHECK(gateCalls==0);bytes.bytes=cg::rawThreadBytes;
            gateAnswer=false;CHECK(!cg::rawThreadAllowed(memory,module,module+cg::rawThreadRva,&gateInvoke));gateAnswer=true;CHECK(cg::rawThreadAllowed(memory,module,module+cg::rawThreadRva,&gateInvoke));
            gateThrows=true;CHECK(!cg::rawThreadAllowed(memory,module,module+cg::rawThreadRva,&gateInvoke));gateThrows=false;
        });
        test("bounded runtime inventory rejects missing duplicate foreign or overflowing basename", [] {
            cg::RuntimeInventory good{0x10000000};good.observe(L"other.dll",0x20000000);good.observe(L"UE4SS.DLL",0x10000000);CHECK(good.unique());
            auto duplicate=good;duplicate.observe(L"ue4ss.dll",0x30000000);CHECK(!duplicate.unique());
            cg::RuntimeInventory wrong{0x10000000};wrong.observe(L"ue4ss.dll",0x20000000);CHECK(!wrong.unique());
            cg::RuntimeInventory missing{0x10000000};missing.observe(L"other.dll",0x20000000);CHECK(!missing.unique());
            for(std::size_t i=0;i<cg::RuntimeInventory::maximumModules;++i)good.observe(L"other.dll",0x20000000);CHECK(!good.unique());
        });
        test("strict bounded operation-specific parsing", [] {
            cg::Command command; CHECK(cg::parse("ZFPVCG1 OPEN 1\n", cg::Operation::Open, command));
            CHECK(cg::parse("ZFPVCG1 QUERY 2 123 abc 1 10000 20000 30000", cg::Operation::Query, command));
            CHECK(cg::parse("ZFPVCG1 CLOSE 3 123 abc", cg::Operation::Close, command));
            for (const auto& value : std::vector<std::string>{"", "ZFPVCG1 OPEN 0", "ZFPVCG1 OPEN +1", "ZFPVCG1 OPEN 1 ", "ZFPVCG1 OPEN 1\r\n", "ZFPVCG1 OPEN 9007199254740992", "ZFPVCG1 CLOSE 1 a b", std::string(385,'a'), std::string("ZFPVCG1 OPEN 1\0",15)})
                CHECK(!cg::parse(value, cg::Operation::Open, command));
        });
        test("OPEN probe releases both fake native refs before publication", [] { Fixture f; f.opened(); CHECK(f.closes == 1 && f.refs == 0); f.has("\"mutation_allowed\":false"); f.has("fresh_host_per_export"); });
        test("QUERY fresh inner nonce and sequence stay distinct from outer session", [] {
            Fixture f; f.opened(); const auto nonce = f.nonce(); CHECK(f.query(nonce,1)); f.has("query_complete");
            CHECK(f.last.sequence == 1 && f.last.session.high == 0x102 && f.inspections == 1 && f.refs == 0 && f.closes == 2);
            f.has("\"outer_sequence\":1"); f.has("\"session_hi\":\"102\""); CHECK(f.close(nonce));
        });
        test("wrong nonce replay skip and wrong thread do not invoke factory", [] {
            Fixture f; f.opened(); const auto nonce=f.nonce(); CHECK(f.query("a b",1)); f.has("wrong_session");
            CHECK(f.query(nonce,2)); f.has("wrong_sequence"); CHECK(f.opens==1);
            CHECK(f.query(nonce,1)); CHECK(f.opens==2); CHECK(f.query(nonce,1)); f.has("wrong_sequence"); CHECK(f.opens==2);
            f.thread=11; CHECK(f.query(nonce,2)); f.has("wrong_thread"); CHECK(f.opens==2);
        });
        test("stale CLOSE cannot close a newer outer nonce", [] {
            Fixture f; f.opened(); const auto old=f.nonce(); CHECK(f.close(old)); f.opened(4); const auto fresh=f.nonce(); CHECK(old!=fresh);
            CHECK(f.close(old)); f.has("wrong_session"); CHECK(f.query(fresh,1)); f.has("query_complete"); CHECK(f.close(fresh));
        });
        test("eight accepted attempts cap excludes a ninth factory", [] {
            Fixture f; f.opened();const auto nonce=f.nonce();for(unsigned i=1;i<=8;++i)CHECK(f.query(nonce,i));
            CHECK(f.opens==9);CHECK(f.query(nonce,9));f.has("query_limit");CHECK(f.opens==9&&f.refs==0);
        });
        test("outer expiry and clock rollback reject before native factory", [] {
            for(bool rollback:{false,true}) {Fixture f;f.opened();const auto nonce=f.nonce();f.now=rollback?99:60100;CHECK(f.query(nonce,1));f.has("expired_or_closed");CHECK(f.opens==1);CHECK(f.close(nonce));}
        });
        test("failed factory consumes accepted attempt without automatic retry", [] {
            Fixture f;f.opened();const auto nonce=f.nonce();f.failOpen=true;CHECK(f.query(nonce,1));f.has("host_unavailable");f.failOpen=false;
            CHECK(f.query(nonce,1));f.has("wrong_sequence");CHECK(f.query(nonce,2));CHECK(f.last.sequence==1&&f.opens==3);
        });
        test("factory inspection and publication exceptions keep zero native refs", [] {
            for(unsigned mode=0;mode<3;++mode){Fixture f;f.opened();const auto nonce=f.nonce();f.throwOpen=mode==0;f.throwInspect=mode==1;f.throwPublish=mode==2;
                f.query(nonce,1);CHECK(f.refs==0&&f.live==0);f.throwOpen=f.throwInspect=f.throwPublish=false;CHECK(f.query(nonce,1));f.has("wrong_sequence");}
        });
        test("failed OPEN publication does not leave a ghost active session", [] {
            for(bool throws:{false,true}){Fixture f;f.failPublish=!throws;f.throwPublish=throws;CHECK(!f.call(cg::Operation::Open,"ZFPVCG1 OPEN 1"));CHECK(f.refs==0);
                f.failPublish=f.throwPublish=false;f.opened(2);CHECK(f.opens==2);}
        });
        test("failed QUERY publication consumes the exact attempt", [] {
            Fixture f;f.opened();const auto nonce=f.nonce();f.failPublish=true;CHECK(!f.query(nonce,1));CHECK(f.response.empty()&&f.refs==0);
            f.failPublish=false;CHECK(f.query(nonce,1));f.has("wrong_sequence");CHECK(f.opens==2);
        });
        test("reset and malformed control failures never invoke native factory", [] {
            Fixture f;f.failReset=true;CHECK(!f.call(cg::Operation::Open,"ZFPVCG1 OPEN 1"));CHECK(f.opens==0);
            f.failReset=false;CHECK(f.call(cg::Operation::Open,"ZFPVCG1 OPEN 1 extra"));f.has("invalid_request");CHECK(f.opens==0);
            f.throwRead=true;CHECK(f.call(cg::Operation::Open,"ZFPVCG1 OPEN 2"));f.has("operation_exception");CHECK(f.opens==0);
        });
        test("synchronous callback reentry cannot touch files or another host", [] {
            Fixture f;bool rejected=false;f.onOpen=[&]{rejected=!f.server.invoke(cg::Operation::Close,f,f,f.now,f.thread);};f.opened();CHECK(rejected&&f.opens==1);
            f.onOpen={};const auto nonce=f.nonce();f.onInspect=[&]{CHECK(!f.server.invoke(cg::Operation::Query,f,f,f.now,f.thread));};CHECK(f.query(nonce,1));CHECK(f.opens==2);
        });
        test("mismatched inner report is not published as query complete", [] {Fixture f;f.opened();const auto nonce=f.nonce();f.badReply=true;CHECK(f.query(nonce,1));f.has("host_reply_mismatch");CHECK(f.refs==0);});
        test("Windows bounded one-shot files and atomic status use fixed directory", [] {
            namespace fs=std::filesystem;const auto parent=fs::current_path();const auto dir=parent/(L"glue-fixture-"+std::to_wstring(GetCurrentProcessId()));CHECK(fs::create_directory(dir));
            {
                auto files=cg::WindowsFiles::forDirectory(dir.wstring());CHECK(files);std::string text;
                write(dir/L"native-camera-diagnostic-control.txt","ZFPVCG1 OPEN 1\n");CHECK(files->consume(text));CHECK(text=="ZFPVCG1 OPEN 1\n");CHECK(!files->consume(text));
                write(dir/L"native-camera-diagnostic-control.txt",std::string(385,'x'));CHECK(!files->consume(text));CHECK(!fs::exists(dir/L"native-camera-diagnostic-control.txt"));
                write(dir/L"native-camera-diagnostic-control.txt",std::string_view("a\0b",3));CHECK(!files->consume(text));CHECK(!fs::exists(dir/L"native-camera-diagnostic-control.txt"));
                CHECK(files->publish("first"));CHECK(read(dir/L"native-camera-diagnostic-status.json")=="first");CHECK(files->clearStatus());CHECK(read(dir/L"native-camera-diagnostic-status.json").empty());
                CHECK(files->publish("second"));CHECK(!files->publish(std::string(cg::Server::maximumStatusBytes+1,'x')));CHECK(read(dir/L"native-camera-diagnostic-status.json")=="second");
                HANDLE locked=CreateFileW((dir/L"native-camera-diagnostic-status.json").c_str(),GENERIC_READ,0,nullptr,OPEN_EXISTING,0,nullptr);CHECK(locked!=INVALID_HANDLE_VALUE);
                CHECK(!files->publish("must not replace"));CloseHandle(locked);CHECK(read(dir/L"native-camera-diagnostic-status.json")=="second");
                const auto target=dir/L"other.txt";write(target,"foreign");CHECK(CreateHardLinkW((dir/L"native-camera-diagnostic-control.txt").c_str(),target.c_str(),nullptr));CHECK(!files->consume(text));CHECK(read(target)=="foreign");
                for(const auto& file:fs::directory_iterator(dir))CHECK(file.path().extension()!=L".tmp");
            }
            CHECK(dir.parent_path()==parent&&dir.filename().wstring().find(L"glue-fixture-")==0);fs::remove_all(dir);
            CHECK(cg::WindowsFiles::forModule(GetModuleHandleW(nullptr))!=nullptr); // OWN test EXE only; no target factory
        });
        test("compiled native encoder publishes a standalone Lua parser fixture", [] {
            cg::Envelope sample;sample.operation=cg::Operation::Query;sample.token=37;sample.status="query_complete";
            sample.outer={0x123,0x456};sample.sequence=2;sample.next=3;sample.active=true;
            cd::Report inner;inner.session={0xabc,0xdef};inner.sequence=1;inner.status=cd::Status::CandidateRejected;
            sample.report=cd::encodeReport(inner);write(std::filesystem::current_path()/L"lua-envelope-fixture.json",cg::encode(sample));
        });
        std::cout<<"PASS all "<<passed<<" operational glue contracts; fake factory and owned test files only, actual Windows adapter compiled, target factory NEVER called\n";
        return 0;
    } catch(const std::exception& error){std::cerr<<error.what()<<'\n';return 1;}
}
