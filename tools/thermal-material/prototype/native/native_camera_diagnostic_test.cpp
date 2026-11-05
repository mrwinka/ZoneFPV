// Reuse the versioned provider's injected typed-getter/byte-memory fixture.
// Its test main is renamed, not run. No target module factory is invoked.
#define main frozen_reflection_fixture_main
#include "native_camera_reflection_test.cpp"
#undef main
#include "native_camera_diagnostic_windows.h"
#include <fstream>
namespace cd = zonefpv::camera_diagnostic;
namespace {
struct ClockFixture {
    std::uint64_t now = 500;
    bool throws = false;
    static std::uint64_t read(void* user) {
        auto& c = *static_cast<ClockFixture*>(user);
        if (c.throws) throw std::runtime_error("clock fault");
        return c.now;
    }
    cd::Clock api() { return {this, &read}; }
};
cd::Session nonce{0x1234567890abcdef, 0xfedcba0987654321};
cd::Request request(const Fixture& f, std::uint64_t sequence = 1) {
    return {nonce, sequence, f.context.camera.address, f.context.cameraActor.address, f.context.world.address};
}
struct Pins {
    unsigned held = 0, attempts = 0;
    unsigned failAt = 0;
    std::vector<Address> released;
    static bool retain(void* user, const wchar_t* name, Address& value) {
        auto& self = *static_cast<Pins*>(user); ++self.attempts;
        CHECK(std::wstring(name) == (self.attempts == 1 ? L"Stalker2-Win64-Shipping.exe" : L"UE4SS.dll"));
        value = 0; if (self.failAt == self.attempts) return false;
        value = self.attempts == 1 ? Fixture::game : Fixture::runtime; ++self.held; return true;
    }
    static void release(void* user, Address value) { auto& self = *static_cast<Pins*>(user); CHECK(self.held); --self.held; self.released.push_back(value); }
    cd::ModuleApi api() { return {this, &retain, &release}; }
};
void noMetadata(const cd::Report& r) {
    CHECK(!r.metadataComplete && !r.strictSignatureValidated && r.add.fieldCount == 0 && r.remove.fieldCount == 0 && r.classCount == 0);
    const auto text = cd::encodeReport(r);
    CHECK(text.find("\"add\":") == text.npos && text.find("\"remove\":") == text.npos);
    CHECK(text.find("\"mutation_allowed\":false") != text.npos);
}
}
int main() {
    const std::vector<std::pair<const char*, std::function<void()>>> tests{
        {"strict bounded protocol has no caller epoch or signature policy", [] {
            cd::Request parsed; const std::string valid = "ZFPVCD1 1234567890abcdef fedcba0987654321 1 10001000 10002000 10003000\n";
            CHECK(cd::parseRequest(valid, parsed) && parsed.session == nonce && parsed.sequence == 1 && parsed.cameraActor == 0x10002000);
            const std::vector<std::string> bad{"", valid + "x", " " + valid, "ZFPVCD1 1 2 0 10000 20000 30000", "ZFPVCD1 0 2 1 10000 20000 30000", "ZFPVCD1 1 2 +1 10000 20000 30000", "ZFPVCD1 1 2 1 -10000 20000 30000", "ZFPVCD1 1 2 1 10001 20000 30000", "ZFPVCD1 1 2 1 800000000000 20000 30000", "ZFPVCD1 1 2 18446744073709551616 10000 20000 30000", "ZFPVCD1 1 2 1 0x10000 20000 30000", "ZFPVCD1 1 2 1 10000 20000 30000 policy", "ZFPVCD1 1 2 1 10000\t20000 30000", std::string(257, 'a'), valid.substr(0, 20) + std::string(1, '\0') + valid.substr(20)};
            for (const auto& input : bad) { parsed.sequence = 99; CHECK(!cd::parseRequest(input, parsed) && parsed.sequence == 0); }
        }},
        {"portable host defaults to no native stack authority and exact unavailable status", [] {
            cd::Report r;CHECK(!r.nativeTickStackVerified&&r.stackBefore.status==zonefpv::camera_stack::Status::Unavailable);
            r.status=cd::Status::NativeStackUnavailable;const auto text=cd::encodeReport(r);
            CHECK(text.find("\"status\":\"native_stack_unavailable\"")!=text.npos);
            CHECK(text.find("\"native_tick_stack_verified\":false")!=text.npos&&text.find("unavailable_calling_thread_only")!=text.npos);
            CHECK(text.find("\"mutation_allowed\":false")!=text.npos&&text.find("\"current_camera_authority\":\"unavailable\"")!=text.npos);
        }},
        {"host acquires real provider Add and Remove raw metadata with NO policy or mutation capability", [] {
            Fixture f; ClockFixture clock; cd::CandidateHost host(f.bindings(), f.memoryApi(), clock.api(), nonce);
            const auto r = host.inspect(request(f));
            CHECK(r.status == cd::Status::MetadataObserved && r.metadataComplete && r.candidatesComplete);
            CHECK(r.addStatus == Status::SignaturePolicyUnavailable && r.removeStatus == Status::SignaturePolicyUnavailable);
            CHECK(r.addTrace.stage == cr::AcquisitionStage::SignaturePolicy && r.removeTrace.stage == cr::AcquisitionStage::SignaturePolicy);
            CHECK(r.addTrace.cameraClass == Fixture::obj(7) && r.removeTrace.blendableClass == Fixture::obj(9));
            CHECK(r.add.fields[0].offset == 4 && r.add.fields[1].offset == 24 && r.remove.fields[0].offset == 48);
            CHECK(r.getterCalls == f.calls && r.getterCalls > 100 && r.memoryReads < 140000);
            CHECK(r.queryEpoch == 2 && r.callingThread == f.thread && r.candidates[0].identity == f.context.camera);
            const auto text = cd::encodeReport(r);
            CHECK(text.size() < 65536 && text.find("\"current_camera_authority\":\"unavailable\"") != text.npos);
            CHECK(text.find("unavailable_calling_thread_only") != text.npos && text.find("\"mutation_allowed\":false") != text.npos);
            CHECK(text.find("\"query_epoch_is_world_epoch\":false") != text.npos);
            std::ofstream sample("injected-candidate-report.json", std::ios::binary); sample << text; CHECK(sample.good());
        }},
        {"explicit strict host validates one acquisition per function and exports only boolean metadata", [] {
            Fixture f;f.strictFlags();ClockFixture clock;
            cd::CandidateHost host(f.bindings(),f.memoryApi(),clock.api(),nonce,cd::MetadataMode::StrictLiteralSignature);
            const auto r=host.inspect(request(f));
            CHECK(r.status==cd::Status::MetadataObserved&&r.metadataComplete&&r.strictSignatureValidated);
            CHECK(r.addStatus==Status::ReadyReflectionOnly&&r.removeStatus==Status::ReadyReflectionOnly);
            CHECK(f.roleCalls[static_cast<std::size_t>(Role::FunctionByName)]==2&&f.roleCalls[static_cast<std::size_t>(Role::FunctionFlags)]==4);
            CHECK(r.getterCalls==f.calls&&r.memoryReads<140000&&r.addTrace.literalWords[5]==501&&r.removeTrace.literalWords[6]==502);
            const auto text=cd::encodeReport(r);CHECK(text.size()<65536&&text.find("\"strict_signature_validated\":true")!=text.npos);
            CHECK(text.find("\"mutation_allowed\":false")!=text.npos&&text.find("\"validated\":true")==text.npos);
            CHECK(text.find("unavailable_calling_thread_only")!=text.npos&&text.find("\"current_camera_authority\":\"unavailable\"")!=text.npos);
            std::ofstream sample("injected-strict-report.json",std::ios::binary);sample<<text;CHECK(sample.good());
            std::cout<<"METRIC injected strict pair getters="<<r.getterCalls<<" memoryReads="<<r.memoryReads<<" (not native timings)\n";
        }},
        {"strict host never publishes partial validated Add when Remove flags reject", [] {
            Fixture f;f.strictFlags();f.ref(Role::PropertyFlags,Fixture::removeField,std::uint64_t{0x001c001040000280}|(1ull<<63));ClockFixture clock;
            cd::CandidateHost host(f.bindings(),f.memoryApi(),clock.api(),nonce,cd::MetadataMode::StrictLiteralSignature);
            const auto r=host.inspect(request(f));CHECK(r.status==cd::Status::ProviderRejected&&r.addStatus==Status::ReadyReflectionOnly&&r.removeStatus==Status::SignatureRejected);
            CHECK(r.removeTrace.first.complete&&r.removeTrace.second.complete&&r.removeTrace.stage==cr::AcquisitionStage::SignatureValidation);noMetadata(r);
            const auto calls=f.calls;CHECK(host.inspect(request(f)).status==cd::Status::WrongSequence&&f.calls==calls);
        }},
        {"strict parameter literal failure stops Add before lookup and never queries Remove", [] {
            Fixture f;f.strictFlags();f.literalWords.erase(L"InWeight");ClockFixture clock;
            cd::CandidateHost host(f.bindings(),f.memoryApi(),clock.api(),nonce,cd::MetadataMode::StrictLiteralSignature);
            const auto r=host.inspect(request(f));CHECK(r.status==cd::Status::ProviderRejected&&r.addStatus==Status::LiteralUnavailable&&r.removeStatus==Status::Unbound);
            CHECK(f.lookupRequests.empty()&&r.addTrace.literalWords[5]==501&&r.addTrace.literalWords[6]==0);noMetadata(r);
        }},
        {"strict callback cancellation cannot publish metadata or use another query epoch", [] {
            Fixture f;f.strictFlags();ClockFixture clock;
            cd::CandidateHost host(f.bindings(),f.memoryApi(),clock.api(),nonce,cd::MetadataMode::StrictLiteralSignature);unsigned stopped=0;
            f.onOwnerGetter=[&](Fixture& g,zonefpv::camera_owner::Role){if(g.ownerCalls==6){stopped=g.calls;host.close();}};
            const auto r=host.inspect(request(f));CHECK(r.status==cd::Status::Cancelled&&stopped&&f.calls==stopped);noMetadata(r);
        }},
        {"missing global CameraComponent lookup no longer blocks complete owned metadata", [] {
            Fixture f;ClockFixture clock;f.qualifiedObjects.erase(L"/Script/Engine.CameraComponent");
            cd::CandidateHost host(f.bindings(),f.memoryApi(),clock.api(),nonce);const auto r=host.inspect(request(f));
            CHECK(r.status==cd::Status::MetadataObserved&&r.candidatesComplete&&r.metadataComplete);
            CHECK(r.addTrace.ownerQualified&&r.removeTrace.ownerQualified&&r.addTrace.ownerPackage==r.removeTrace.ownerPackage);
            CHECK(f.lookupRequests==std::vector<std::wstring>({L"/Script/Engine.BlendableInterface",L"/Script/Engine.BlendableInterface"}));
            const auto text=cd::encodeReport(r);CHECK(text.find("\"validated\":false")!=text.npos&&text.find("\"expected_literal_words\":[\"3ef\",\"3f6\",\"3f1\",\"3f2\",\"3f3\",\"0\",\"0\"]")!=text.npos);
            CHECK(text.size()<65536&&r.getterCalls==f.calls&&r.memoryReads<140000);
        }},
        {"lookup exception trace is diagnostic-only and no Remove query or retry follows", [] {
            Fixture f;ClockFixture clock;f.onGetter=[](Fixture&,Role role,Address){if(role==Role::FindObject)throw std::runtime_error("lookup failed");};
            cd::CandidateHost host(f.bindings(),f.memoryApi(),clock.api(),nonce);const auto r=host.inspect(request(f));
            CHECK(r.status==cd::Status::ProviderRejected&&r.addStatus==Status::GetterUnavailable);
            CHECK(r.addTrace.stage==cr::AcquisitionStage::BlendableClassLookup&&r.removeTrace.stage==cr::AcquisitionStage::NotStarted);
            CHECK(r.getterCalls==f.calls&&f.roleCalls[static_cast<std::size_t>(Role::FunctionByName)]==0);noMetadata(r);
            const auto reads=f.reads,calls=f.calls;CHECK(host.inspect(request(f)).status==cd::Status::WrongSequence&&f.reads==reads&&f.calls==calls);
        }},
        {"rejected arity serializes available function scalars as incomplete observations only", [] {
            Fixture f;ClockFixture clock;f.ref(Role::NumParms,Fixture::obj(10),std::uint8_t{255});
            cd::CandidateHost host(f.bindings(),f.memoryApi(),clock.api(),nonce);const auto r=host.inspect(request(f));noMetadata(r);
            CHECK(r.addStatus==Status::BadShape&&r.addTrace.first.mask==63&&!r.addTrace.first.complete&&r.removeStatus==Status::Unbound);
            const auto text=cd::encodeReport(r);CHECK(text.find("\"num_parms\":255")!=text.npos&&text.find("\"read_mask\":63")!=text.npos);
            CHECK(text.find("\"complete\":false")!=text.npos&&text.find("\"validated\":true")==text.npos&&text.size()<65536);
        }},
        {"failed first field preserves signed raw offset flags and mask despite zero completed field count", [] {
            Fixture f;ClockFixture clock;f.ref(Role::PropertyOffset,Fixture::weightField,std::int32_t{-1});
            cd::CandidateHost host(f.bindings(),f.memoryApi(),clock.api(),nonce);const auto r=host.inspect(request(f));noMetadata(r);
            CHECK(r.addStatus==Status::BadShape&&r.addTrace.first.value.fieldCount==0&&r.addTrace.first.attemptedFields==1);
            const auto text=cd::encodeReport(r);CHECK(text.find("\"raw_offset\":-1")!=text.npos&&text.find("\"fname_word\":\"1f6\"")!=text.npos);
            CHECK(text.find("\"flags\":\"80\"")!=text.npos&&text.find("\"read_mask\":2047")!=text.npos&&text.find("\"validated\":true")==text.npos);
            std::ofstream sample("injected-partial-field-report.json",std::ios::binary);sample<<text;CHECK(sample.good());
        }},
        {"pair cannot combine individually qualified metadata from different package identities", [] {
            Fixture f;ClockFixture clock;auto other=f.object(12,Fixture::obj(13));f.memory.put(other.address+0x18,std::uint64_t{1014});f.ref(Role::Outer,other.address,Address{0});
            unsigned lookups=0;f.onGetter=[&](Fixture& g,Role role,Address){if(role==Role::FindObject&&++lookups==2){g.ref(Role::Outer,Fixture::obj(7),Fixture::obj(12));g.ref(Role::Outer,Fixture::obj(9),Fixture::obj(12));}};
            cd::CandidateHost host(f.bindings(),f.memoryApi(),clock.api(),nonce);const auto r=host.inspect(request(f));
            CHECK(r.status==cd::Status::PairChanged&&r.addTrace.ownerPackage!=r.removeTrace.ownerPackage);noMetadata(r);
        }},
        {"unbound factory inputs never read native memory", [] {
            Fixture f; ClockFixture clock; cd::CandidateHost host({}, f.memoryApi(), clock.api(), nonce);
            CHECK(!host.open()); const auto r = host.inspect(request(f)); CHECK(r.status == cd::Status::NotOpen && !f.reads && !f.calls); noMetadata(r);
        }},
        {"wrong thread session replay skip and old-session requests reject before getters", [] {
            Fixture f; ClockFixture clock; cd::CandidateHost host(f.bindings(), f.memoryApi(), clock.api(), nonce);
            auto req = request(f); req.session.low++; CHECK(host.inspect(req).status == cd::Status::WrongSession && !f.reads && !f.calls);
            req = request(f, 2); CHECK(host.inspect(req).status == cd::Status::WrongSequence && !f.reads);
            f.thread++; CHECK(host.inspect(request(f)).status == cd::Status::WrongThread && !f.reads); f.thread--;
            CHECK(host.inspect(request(f)).metadataComplete); const auto reads = f.reads;
            CHECK(host.inspect(request(f)).status == cd::Status::WrongSequence && f.reads == reads);
            CHECK(host.inspect(request(f, 2)).metadataComplete);
            cd::CandidateHost replacement(f.bindings(), f.memoryApi(), clock.api(), {nonce.high, nonce.low + 1});
            CHECK(replacement.inspect(request(f)).status == cd::Status::WrongSession);
        }},
        {"invalid accepted candidate consumes sequence and exposes no partial descriptors", [] {
            Fixture f; ClockFixture clock; cd::CandidateHost host(f.bindings(), f.memoryApi(), clock.api(), nonce);
            auto req = request(f); req.cameraActor = req.camera;
            const auto r = host.inspect(req); CHECK(r.status == cd::Status::CandidateRejected && !f.calls && !f.reads); noMetadata(r);
            CHECK(host.inspect(request(f)).status == cd::Status::WrongSequence);
            CHECK(host.inspect(request(f, 2)).metadataComplete);
        }},
        {"host lease clock rollback exception expiry and explicit cancellation fail closed", [] {
            Fixture f; ClockFixture clock; cd::CandidateHost a(f.bindings(), f.memoryApi(), clock.api(), nonce);
            clock.now--; CHECK(a.inspect(request(f)).status == cd::Status::Expired && !f.calls); clock.now++;
            CHECK(a.inspect(request(f)).status == cd::Status::NotOpen && !f.calls);
            cd::CandidateHost b(f.bindings(), f.memoryApi(), clock.api(), nonce); clock.throws = true;
            CHECK(b.inspect(request(f)).status == cd::Status::MemoryUnavailable && !f.calls); clock.throws = false;
            CHECK(b.inspect(request(f)).status == cd::Status::NotOpen && !f.calls);
            cd::CandidateHost c(f.bindings(), f.memoryApi(), clock.api(), nonce); clock.now += cd::CandidateHost::lifetimeMilliseconds;
            CHECK(c.inspect(request(f)).status == cd::Status::Expired && !f.calls);
            cd::CandidateHost d(f.bindings(), f.memoryApi(), clock.api(), nonce); d.close(); CHECK(d.inspect(request(f)).status == cd::Status::NotOpen);
        }},
        {"eight-query budget is enforced before a ninth memory access", [] {
            Fixture f; ClockFixture clock; cd::CandidateHost host(f.bindings(), f.memoryApi(), clock.api(), nonce);
            for (std::uint64_t i = 1; i <= 8; ++i) CHECK(host.inspect(request(f, i)).metadataComplete);
            const auto reads = f.reads; CHECK(host.inspect(request(f, 9)).status == cd::Status::QueryLimit && f.reads == reads);
        }},
        {"serial zero is reported as observed unavailable without allocating or invoking getters", [] {
            Fixture f; ClockFixture clock; f.memory.put(Fixture::chunk + 24 + 16, std::int32_t{0});
            cd::CandidateHost host(f.bindings(), f.memoryApi(), clock.api(), nonce); const auto r = host.inspect(request(f));
            CHECK(r.status == cd::Status::SerialUnavailable && r.candidatesComplete && r.candidates[0].identity.serial == 0 && !f.calls); noMetadata(r);
        }},
        {"dead template slot and absent memory reject without getters", [] {
            for (unsigned kind = 0; kind < 4; ++kind) {
                Fixture f; ClockFixture clock;
                if (kind == 0) f.memory.put(f.context.camera.address + 8, std::uint32_t{0x10});
                if (kind == 1) f.memory.put(Fixture::chunk + 24 + 8, std::uint32_t{0x10000000});
                if (kind == 2) f.memory.put(Fixture::chunk + 24, Address{0x99999000});
                if (kind == 3) f.memory.cells.erase(f.context.camera.address);
                cd::CandidateHost host(f.bindings(), f.memoryApi(), clock.api(), nonce); const auto r = host.inspect(request(f));
                CHECK(!r.metadataComplete && !f.calls); noMetadata(r);
            }
        }},
        {"identity changes between native capture passes cannot be adopted", [] {
            Fixture f; ClockFixture clock; unsigned seen = 0;
            f.onRead = [&](Fixture& g, Address at) { if (at == g.context.camera.address && ++seen == 2) g.memory.put(at + 0x18, std::uint64_t{99999}); };
            cd::CandidateHost host(f.bindings(), f.memoryApi(), clock.api(), nonce); const auto r = host.inspect(request(f));
            CHECK(r.status == cd::Status::IdentityChanged && !f.calls); noMetadata(r);
        }},
        {"late provider getter cancellation stops remaining getters and exposes no pair", [] {
            Fixture f; ClockFixture clock; cd::CandidateHost host(f.bindings(), f.memoryApi(), clock.api(), nonce); unsigned stopped = 0;
            f.onGetter = [&](Fixture& g, Role role, Address) { if (role == Role::FunctionFlags) { stopped = g.calls; host.close(); } };
            const auto r = host.inspect(request(f)); CHECK(r.status == cd::Status::Cancelled && stopped && f.calls == stopped); noMetadata(r);
        }},
        {"late clock expiry stops every further provider getter", [] {
            Fixture f; ClockFixture clock; cd::CandidateHost host(f.bindings(), f.memoryApi(), clock.api(), nonce); unsigned stopped = 0;
            f.onGetter = [&](Fixture& g, Role role, Address) { if (role == Role::FunctionFlags) { stopped = g.calls; clock.now += cd::CandidateHost::lifetimeMilliseconds; } };
            const auto r = host.inspect(request(f)); CHECK(r.status == cd::Status::Expired && stopped && f.calls == stopped); noMetadata(r);
        }},
        {"reentry cannot overwrite native query epoch or consumed sequence", [] {
            Fixture f; ClockFixture clock; cd::CandidateHost host(f.bindings(), f.memoryApi(), clock.api(), nonce);
            f.onGetter = [&](Fixture&, Role role, Address) { if (role == Role::FunctionFlags) CHECK(host.inspect(request(f, 2)).status == cd::Status::Reentry); };
            CHECK(host.inspect(request(f)).metadataComplete); f.onGetter = {}; CHECK(host.inspect(request(f, 2)).metadataComplete);
        }},
        {"throwing reflection getter rejects no retry and incomplete pair not published", [] {
            Fixture f; ClockFixture clock; cd::CandidateHost host(f.bindings(), f.memoryApi(), clock.api(), nonce); unsigned stopped = 0;
            f.onGetter = [&](Fixture& g, Role role, Address object) { if (role == Role::FunctionFlags && object == Fixture::obj(11)) { stopped = g.calls; throw std::runtime_error("remove offset map missing"); } };
            const auto r = host.inspect(request(f)); CHECK(r.status == cd::Status::ProviderRejected && r.addStatus == Status::SignaturePolicyUnavailable && r.removeStatus == Status::GetterUnavailable && stopped && f.calls == stopped); noMetadata(r);
            CHECK(host.inspect(request(f)).status == cd::Status::WrongSequence && f.calls == stopped);
        }},
        {"camera owner world or identity mutations inside getters cannot publish metadata", [] {
            for (unsigned kind = 0; kind < 3; ++kind) {
                Fixture f; ClockFixture clock; cd::CandidateHost host(f.bindings(), f.memoryApi(), clock.api(), nonce);
                f.onGetter = [kind](Fixture& g, Role role, Address) {
                    if (role != Role::FunctionFlags) return;
                    if (kind == 0) g.ref(Role::Outer, g.context.camera.address, Fixture::obj(9));
                    if (kind == 1) g.pointers[{Role::World, g.context.camera.address}] = Fixture::obj(9);
                    if (kind == 2) g.memory.put(Fixture::chunk + 24 + 16, std::int32_t{999});
                };
                const auto r = host.inspect(request(f)); CHECK(r.status == cd::Status::ProviderRejected); noMetadata(r);
            }
        }},
        {"module references balance partial failure and release runtime before game", [] {
            Pins ok; { cd::RetainedModules modules(ok.api()); CHECK(modules.acquire() && ok.held == 2); CHECK(!modules.acquire() && ok.attempts == 2); }
            CHECK(ok.held == 0 && ok.released == std::vector<Address>({Fixture::runtime, Fixture::game}));
            Pins first; first.failAt = 1; { cd::RetainedModules modules(first.api()); CHECK(!modules.acquire() && first.held == 0); } CHECK(first.released.empty());
            Pins second; second.failAt = 2; { cd::RetainedModules modules(second.api()); CHECK(!modules.acquire() && second.held == 0); } CHECK(second.released == std::vector<Address>({Fixture::game}));
        }},
        {"JSON protocol ignores embedded host global numeric locale", [] {
            struct Grouping : std::numpunct<char> {
                std::string do_grouping() const override { return "\3"; }
                char do_thousands_sep() const override { return ','; }
            };
            struct Restore { std::locale previous{}; ~Restore() { std::locale::global(previous); } } restore;
            std::locale::global(std::locale(restore.previous, new Grouping));
            cd::Report r; r.session = nonce; r.sequence = 4096; r.queryEpoch = 65536; r.memoryReads = 123456;
            const auto text = cd::encodeReport(r);
            CHECK(text.find("\"sequence\":4096,") != text.npos && text.find("\"native_query_epoch\":65536,") != text.npos);
            CHECK(text.find("\"memory_reads\":123456,") != text.npos && text.find("\"session_hi\":\"1234567890abcdef\"") != text.npos);
            std::ofstream sample("injected-locale-report.json", std::ios::binary); sample << text; CHECK(sample.good());
        }}
    };
    unsigned passed = 0;
    for (const auto& test : tests) {
        try { test.second(); ++passed; std::cout << "PASS " << test.first << '\n'; }
        catch (const std::exception& e) { std::cerr << "FAIL " << test.first << ": " << e.what() << '\n'; return 1; }
    }
    std::cout << "PASS " << passed << " native diagnostic host contracts using versioned Provider and injected memory/getters; Windows target factory compile-only, no target DLL/game/editor execution; cold target lookups may intern metadata.\n";
    return 0;
}
