// Reuse frozen fake-memory/getter fixture, never its main or real target DLL.
#define main frozen_reflection_fixture_main
#include "native_camera_reflection_test.cpp"
#undef main
#include "native_camera_cold_signature.h"
namespace cs = zonefpv::camera_cold_signature;
namespace {
std::function<Address(Fixture&, Address, const wchar_t*)> lookupHook;
const void* lookupProperty(const void* object, const wchar_t* text) {
    auto& f = *active;
    const auto function = reinterpret_cast<Address>(object);
    Address result = 0;
    if (std::wstring(text) == L"InBlendableObject")
        result = function == Fixture::obj(10) ? Fixture::interfaceField : Fixture::removeField;
    else { CHECK(std::wstring(text) == L"InWeight" && function == Fixture::obj(10)); result = Fixture::weightField; }
    if (lookupHook) result = lookupHook(f, result, text);
    return reinterpret_cast<const void*>(result);
}
void flagsForCandidate(Fixture& f) {
    lookupHook = {};
    f.memory.put(Fixture::runtime + 0xf66808, std::uint8_t{1});
    f.memory.put(Fixture::runtime + 0xf667f0, Address{Fixture::game + 0x350010});
    f.ref(Role::PropertyFlags, Fixture::interfaceField, std::uint64_t{0x001c001040000280});
    f.ref(Role::PropertyFlags, Fixture::removeField, std::uint64_t{0x001c001040000280});
    f.ref(Role::PropertyFlags, Fixture::weightField, std::uint64_t{0x0018001040000280});
}
cs::LookupBinding lookupBinding() { return cs::LookupBinding::fixture(reinterpret_cast<Address>(&lookupProperty), Fixture::runtime); }
cs::Result run(Fixture& f, cp::Kind kind = cp::Kind::Add) {
    cs::Provider p(f.bindings(), lookupBinding(), f.memoryApi());
    return p.acquire(f.context, kind);
}
void rejected(const cs::Result& r, cs::Status status) {
    CHECK(r.status == status && !r.policy.present && !r.metadata.validated && !r.mutationAllowed);
}
Address lookupResolver(void* opaque, Address module, const char* name) {
    auto& f = *static_cast<Fixture*>(opaque);
    CHECK(module == Fixture::runtime && std::string(name) == cs::lookupExport);
    return f.wrongExport ? Fixture::runtime + cs::lookupRva + 1 : Fixture::runtime + cs::lookupRva;
}
}
int main() {
    unsigned tests = 0;
    const auto test = [&](const char* label, const std::function<void()>& body) {
        body(); ++tests; std::cout << "PASS " << label << '\n';
    };
    try {
        test("exact extra export/byte binding; no target load", [] {
            Fixture f; f.memory.putBytes(Fixture::runtime + cs::lookupRva, cs::lookupBytes.data(), cs::lookupBytes.size());
            auto b = cs::bind(f.bindings(), f.memoryApi(), &lookupResolver, &f);
            CHECK(b.binding.ready() && b.status == cs::Status::ReadyStrictMetadataOnly);
            f.wrongExport = true; CHECK(cs::bind(f.bindings(), f.memoryApi(), &lookupResolver, &f).status == cs::Status::WrongExport);
            f.wrongExport = false; f.memory.put(Fixture::runtime + cs::lookupRva, std::uint8_t{0});
            CHECK(cs::bind(f.bindings(), f.memoryApi(), &lookupResolver, &f).status == cs::Status::WrongBytes);
        });
        test("add independent literals reverse-order gapped params; metadata only", [] {
            Fixture f; flagsForCandidate(f); auto r = run(f);
            CHECK(r.status == cs::Status::ReadyStrictMetadataOnly && r.policy.present && r.metadata.validated);
            CHECK(r.policy.blendableName == 501 && r.policy.weightName == 502);
            CHECK(r.lookupCalls == 2 && r.acquisitionCalls == 2 && r.coldNameInterningMayHaveOccurred && !r.mutationAllowed);
            CHECK(r.metadata.validated->interfaceOffset() == 24 && r.metadata.validated->weightOffset() == 4);
        });
        test("remove single independent literal; no weight lookup", [] {
            Fixture f; flagsForCandidate(f); auto r = run(f, cp::Kind::Remove);
            CHECK(r.status == cs::Status::ReadyStrictMetadataOnly && r.metadata.validated);
            CHECK(r.lookupCalls == 1 && r.acquisitionCalls == 2 && r.policy.weightName == 0);
        });
        test("unavailable binding cannot call lookup", [] {
            Fixture f; flagsForCandidate(f); cs::Provider p(f.bindings(), {}, f.memoryApi());
            auto r = p.acquire(f.context, cp::Kind::Add); rejected(r, cs::Status::Unavailable); CHECK(r.lookupCalls == 0);
        });
        test("lookup binding from a different runtime cannot be paired", [] {
            Fixture f; flagsForCandidate(f);
            cs::Provider p(f.bindings(), cs::LookupBinding::fixture(reinterpret_cast<Address>(&lookupProperty), Fixture::runtime + 0x1000000), f.memoryApi());
            auto r = p.acquire(f.context, cp::Kind::Add); rejected(r, cs::Status::Unavailable); CHECK(r.lookupCalls == 0 && r.acquisitionCalls == 0);
        });
        test("unready/absent constructor cannot fall back to NAME_None lookup", [] {
            Fixture f; flagsForCandidate(f); f.memory.put(Fixture::runtime + 0xf66808, std::uint8_t{0});
            auto r = run(f); rejected(r, cs::Status::ConstructorUnavailable); CHECK(r.lookupCalls == 0 && r.acquisitionCalls == 0 && !r.coldNameInterningMayHaveOccurred);
            flagsForCandidate(f); f.memory.put(Fixture::runtime + 0xf667f0, Address{0});
            r = run(f); rejected(r, cs::Status::ConstructorUnavailable); CHECK(r.lookupCalls == 0 && r.acquisitionCalls == 0);
        });
        test("constructor replacement inside lookup invalidates candidate", [] {
            Fixture f; flagsForCandidate(f); lookupHook = [](Fixture& self, Address field, const wchar_t*) {
                self.memory.put(Fixture::runtime + 0xf667f0, Address{Fixture::game + 0x350020}); return field;
            }; auto r = run(f); rejected(r, cs::Status::ConstructorUnavailable); CHECK(r.lookupCalls == 1 && r.acquisitionCalls == 1);
        });
        test("wrong literal field excluded from independent snapshot", [] {
            Fixture f; flagsForCandidate(f); lookupHook = [](Fixture&, Address, const wchar_t*) { return Address{0x71111000}; };
            rejected(run(f), cs::Status::NameCollision); // Both lookups aliased.
            lookupHook = [](Fixture&, Address field, const wchar_t* text) { return std::wstring(text) == L"InBlendableObject" ? Address{0x71111000} : field; };
            rejected(run(f), cs::Status::LiteralFieldMismatch);
        });
        test("same-owner wrong-type literal mapping rejected", [] {
            Fixture f; flagsForCandidate(f); lookupHook = [](Fixture&, Address field, const wchar_t*) {
                return field == Fixture::interfaceField ? Fixture::weightField : Fixture::interfaceField;
            }; rejected(run(f), cs::Status::LiteralFieldMismatch);
        });
        test("nonzero FName Number rejected despite comparison-index match", [] {
            Fixture f; flagsForCandidate(f);
            f.memory.put(f.references.at({Role::FieldName, Fixture::interfaceField}), std::uint64_t{501ull | (1ull << 32)});
            rejected(run(f), cs::Status::NumberedName);
        });
        test("distinct fields with equal full name are not independent literals", [] {
            Fixture f; flagsForCandidate(f); f.memory.put(f.references.at({Role::FieldName, Fixture::weightField}), std::uint64_t{501});
            rejected(run(f), cs::Status::NameCollision);
        });
        test("lookup exception is uncertain cold init without policy", [] {
            Fixture f; flagsForCandidate(f); lookupHook = [](Fixture&, Address, const wchar_t*) -> Address { throw std::runtime_error("lookup failure"); };
            auto r = run(f); rejected(r, cs::Status::LookupFailed); CHECK(r.lookupCalls == 1 && r.coldNameInterningMayHaveOccurred);
        });
        test("epoch loss in lookup stops further native lookups", [] {
            Fixture f; flagsForCandidate(f); lookupHook = [](Fixture& self, Address field, const wchar_t*) { self.epoch.fetch_add(1); return field; };
            auto r = run(f); rejected(r, cs::Status::WrongContext); CHECK(r.lookupCalls == 1 && r.acquisitionCalls == 1);
        });
        test("function slot serial change in lookup rejected", [] {
            Fixture f; flagsForCandidate(f); lookupHook = [](Fixture& self, Address field, const wchar_t*) {
                self.memory.put(Fixture::chunk + 10 * 24 + 16, std::int32_t{999}); return field;
            }; rejected(run(f), cs::Status::WrongContext);
        });
        test("descriptor mutation during cold lookup rejected by second full acquisition", [] {
            Fixture f; flagsForCandidate(f); lookupHook = [](Fixture& self, Address field, const wchar_t*) {
                self.ref(Role::PropertyOffset, Fixture::interfaceField, std::int32_t{40}); return field;
            }; rejected(run(f), cs::Status::MetadataChanged);
        });
        test("unexpected final flags never widen candidate", [] {
            Fixture f; flagsForCandidate(f); f.ref(Role::PropertyFlags, Fixture::interfaceField, std::uint64_t{0x001c001040000280 | 0x1000000});
            rejected(run(f), cs::Status::StrictFlagsRejected);
        });
        test("function flag candidate mismatch rejected", [] {
            Fixture f; flagsForCandidate(f); f.ref(Role::FunctionFlags, Fixture::obj(10), std::uint32_t{0x04020401 | 0x10000000});
            rejected(run(f), cs::Status::StrictFlagsRejected);
        });
        test("dynamic pending or template context cannot begin cold lookup", [] {
            for (auto flags : {0x20u, 0x10000u}) {
                Fixture f; flagsForCandidate(f); f.memory.put(f.context.camera.address + 8, flags);
                auto r = run(f); rejected(r, cs::Status::WrongContext); CHECK(r.lookupCalls == 0 && r.acquisitionCalls == 0);
            }
        });
        test("unreachable native slot rejected before lookup", [] {
            Fixture f; flagsForCandidate(f); f.memory.put(Fixture::chunk + 24 + 8, std::uint32_t{0x200000u});
            auto r = run(f); rejected(r, cs::Status::WrongContext); CHECK(r.lookupCalls == 0);
        });
        test("lookup reentry denied; outer acquisition remains exact", [] {
            Fixture f; flagsForCandidate(f); cs::Provider p(f.bindings(), lookupBinding(), f.memoryApi());
            unsigned reentries = 0;
            lookupHook = [&](Fixture&, Address field, const wchar_t*) { rejected(p.acquire(f.context, cp::Kind::Add), cs::Status::Reentry); ++reentries; return field; };
            auto r = p.acquire(f.context, cp::Kind::Add); CHECK(r.status == cs::Status::ReadyStrictMetadataOnly && reentries == 2);
        });
        lookupHook = {};
        std::cout << tests << " cold-signature contracts PASS; no live UE4SS/game call or mutation\n";
        return 0;
    } catch (const std::exception& e) { std::cerr << "FAIL " << e.what() << '\n'; return 1; }
}
