#include "native_camera_descriptor.h"
#include <functional>
#include <iostream>
#include <limits>
#include <stdexcept>
#include <string>
#include <vector>

using namespace zonefpv::camera_prototype;
#define REQUIRE(value) do { if (!(value)) throw std::runtime_error(std::string("line ") + std::to_string(__LINE__) + ": " #value); } while (false)

namespace {
Identity makeIdentity(unsigned n) {
    return {0x10000000ull + n * 0x100ull, 0x20000000, 0x30000000, n + 100ull,
        static_cast<std::int32_t>(n), static_cast<std::int32_t>(n + 100)};
}
struct Fixture {
    Contract contract{};
    FunctionSnapshot function{};
    ScopeSnapshot current{};
    Lease lease{};
    InterfaceValue value{};
    Request request{Action::Add, 1, .625f};
    State state{};
    PostSnapshot after{};
    unsigned calls = 0, postCalls = 0;
    std::uint32_t expectedInterfaceOffset = 24, expectedWeightOffset = 4;
    std::function<void(Fixture&, const DispatchCall&)> duringDispatch{};
    std::function<void(Fixture&)> duringPostcheck{};
    unsigned char* dispatchedParameters = nullptr;
    bool observedIntent = false;

    Fixture() {
        current.camera = makeIdentity(1); current.mid = makeIdentity(2);
        current.cameraActor = makeIdentity(3); current.world = makeIdentity(4);
        current.midOuter = current.world;
        current.cameraOwner = current.cameraActor.address; current.cameraWorld = current.world.address;
        current.materialOuter = current.midOuter.address;
        current.leaseToken = 41; current.epoch = 2; current.generation = 3; current.thread = 900;
        current.now = 100; current.engineTick = true; current.worldTearingDown = false;
        current.cameraTemplate = false; current.midTemplate = false;
        current.classCount = 2; current.cameraClasses[0] = makeIdentity(11);
        current.cameraClasses[1] = makeIdentity(10); current.camera.klass = current.cameraClasses[0].address;
        lease = {current, 1000};
        configure(Kind::Add, expectedInterfaceOffset, expectedWeightOffset);
        value = {current.mid, contract.interfaceClass, {current.mid.address, 0x45678900}, true};
    }
    void configure(Kind kind, std::uint32_t interfaceOffset, std::uint32_t weightOffset = 0) {
        contract = {};
        contract.kind = kind; contract.function = makeIdentity(kind == Kind::Add ? 50u : 51u);
        contract.ownerClass = current.cameraClasses[1]; contract.interfaceClass = makeIdentity(40);
        // These exact audited RVAs are intentionally not eight-byte aligned.
        contract.nativeEntry = 0x140000000ull + (kind == Kind::Add ? 0x5585f5cull : 0x5586212ull);
        contract.blendableName = 501; contract.weightName = 502;
        contract.interfaceType = {0x60000100, 1001, 0x10000};
        contract.floatType = {0x60000200, 1002, 0x20000};
        contract.functionFlags = {0x04020401, 0x04020401};
        contract.interfaceFlags = {parmFlag, parmFlag}; contract.weightFlags = {parmFlag, parmFlag};
        function = {};
        function.object = contract.function; function.ownerClass = contract.ownerClass;
        function.nativeEntry = contract.nativeEntry; function.flags = 0x04020401;
        function.returnOffset = 0xffff; function.parmsSize = 128;
        function.fieldCount = function.numParms = kind == Kind::Add ? 2u : 1u;
        PropertySnapshot interface;
        interface.address = 0x70000100; interface.ownerFunction = function.object.address;
        interface.name = contract.blendableName; interface.type = contract.interfaceType;
        interface.interfaceClass = contract.interfaceClass; interface.flags = parmFlag;
        interface.offset = interfaceOffset; interface.size = 16; interface.arrayDim = 1;
        function.fields[0] = interface;
        function.firstProperty = interface.address;
        if (kind == Kind::Add) {
            auto& weight = function.fields[1];
            weight.address = 0x70000200; weight.next = interface.address;
            weight.ownerFunction = function.object.address; weight.name = contract.weightName;
            weight.type = contract.floatType; weight.flags = parmFlag;
            weight.offset = weightOffset; weight.size = 4; weight.arrayDim = 1;
            // Chain order differs from both declaration roles and fields[] order.
            function.firstProperty = weight.address;
        }
        expectedInterfaceOffset = interfaceOffset; expectedWeightOffset = weightOffset;
        after = {current, function, true};
    }
    static void dispatch(void* opaque, const DispatchCall& call) {
        auto& f = *static_cast<Fixture*>(opaque);
        ++f.calls;
        f.dispatchedParameters = call.parameters;
        REQUIRE(call.camera == f.lease.captured.camera.address);
        REQUIRE(call.function == f.contract.function.address);
        REQUIRE(call.size == f.function.parmsSize);
        REQUIRE(reinterpret_cast<std::uintptr_t>(call.parameters) % 16 == 0);
        std::array<unsigned char, maxParameterBytes> expected{};
        std::memcpy(expected.data() + f.expectedInterfaceOffset, f.value.words.data(), 16);
        if (f.contract.kind == Kind::Add) std::memcpy(expected.data() + f.expectedWeightOffset, &f.request.weight, 4);
        REQUIRE(std::memcmp(expected.data(), call.parameters, expected.size()) == 0);
        REQUIRE(f.state.inFlight && f.state.cleanupDebt && f.state.uncertain && f.state.leaseBound);
        REQUIRE(f.state.lastSequence == f.request.sequence);
        f.observedIntent = true;
        if (f.duringDispatch) f.duringDispatch(f, call);
    }
    static PostSnapshot postcheck(void* opaque) {
        auto& f = *static_cast<Fixture*>(opaque); ++f.postCalls;
        if (f.duringPostcheck) f.duringPostcheck(f);
        return f.after;
    }
    Result run(Dispatcher dispatcher = &dispatch, Postcheck checker = &postcheck) {
        return invoke(contract, function, lease, current, value, request, state, dispatcher, checker, this);
    }
    void removeRequest() {
        configure(Kind::Remove, 40); request = {Action::Remove, request.sequence + 1, 0};
    }
};
void rejected(Fixture& f, Error error) {
    const auto r = f.run(); REQUIRE(r.outcome == Outcome::Rejected && r.error == error);
    REQUIRE(f.calls == 0 && f.postCalls == 0 && f.state.dispatchAttempts == 0 && !f.state.cleanupDebt);
}
void uncertain(Fixture& f, Error error) {
    const auto r = f.run(); REQUIRE(r.outcome == Outcome::DispatchedUnverified && r.error == error);
    REQUIRE(r.cleanupDebt && f.state.cleanupDebt && f.state.uncertain && !f.state.inFlight);
    REQUIRE(f.calls == 1 && f.state.dispatchAttempts == 1);
    f.request.sequence++;
    REQUIRE(f.run().error == Error::UncertainPriorCall);
    REQUIRE(f.calls == 1); // no implicit retry in the failing invocation or later ordinary Add
}
using Test = std::pair<const char*, std::function<void()>>;
}

int main() {
    const std::vector<Test> tests = {
        {"gapped reordered Add packs exact opaque words float zero padding and alignment", [] {
            Fixture f; const auto r = f.run(); REQUIRE(r.outcome == Outcome::Verified);
            REQUIRE(f.calls == 1 && f.postCalls == 1 && f.observedIntent && f.state.cleanupDebt && !f.state.uncertain);
        }},
        {"many independent legal layouts derive offsets rather than positional assumptions", [] {
            unsigned layouts = 0;
            for (std::uint32_t i = 0; i <= 112; i += 8) for (std::uint32_t w = 0; w <= 124; w += 4) {
                if (i < w + 4 && w < i + 16) continue;
                Fixture f; f.configure(Kind::Add, i, w);
                REQUIRE(f.run().outcome == Outcome::Verified); ++layouts;
            }
            REQUIRE(layouts == 420);
        }},
        {"gapped Remove has no float and clears only its own verified debt", [] {
            Fixture f; REQUIRE(f.run().outcome == Outcome::Verified); f.removeRequest();
            const auto r = f.run(); REQUIRE(r.outcome == Outcome::Verified && !r.cleanupDebt && !f.state.cleanupDebt);
            REQUIRE(f.calls == 2 && f.state.dispatchAttempts == 2);
        }},
        {"invalid action cannot bypass uncertain-call rejection", [] { Fixture f; f.request.action = static_cast<Action>(99); rejected(f, Error::BadContract); }},
        {"invalid function kind is rejected before packing", [] { Fixture f; f.contract.kind = static_cast<Kind>(99); rejected(f, Error::BadContract); }},
        {"wrong native thunk rejects while real uneven instruction addresses remain accepted", [] { Fixture f; f.function.nativeEntry++; rejected(f, Error::BadFunction); }},
        {"wrong exact function identity rejects", [] { Fixture f; f.function.object.serial++; rejected(f, Error::BadIdentity); }},
        {"wrong UFunction owner rejects", [] { Fixture f; f.function.ownerClass.name++; rejected(f, Error::BadOwner); }},
        {"owner absent from captured camera superclass chain rejects", [] {
            Fixture f; f.current.classCount = 1; f.lease.captured = f.current; rejected(f, Error::BadOwner);
        }},
        {"native and exact function flag contract enforced", [] { Fixture f; f.function.flags &= ~nativeFlag; rejected(f, Error::BadFlags); }},
        {"static mutator rejected even if bad supplied policy permits it", [] { Fixture f; f.contract.functionFlags.allowed |= 0x2000; f.function.flags |= 0x2000; rejected(f, Error::BadFlags); }},
        {"void return sentinel required", [] { Fixture f; f.function.returnOffset = 0; rejected(f, Error::BadReturn); }},
        {"extra missing and enormous parameter counts reject", [] {
            for (unsigned count : {0u, 1u, 3u, 0xffffffffu}) { Fixture f; f.function.numParms = count; rejected(f, Error::BadArity); }
        }},
        {"bounded parameter storage rejects zero and oversized buffers", [] {
            for (unsigned size : {0u, 257u, 0xffffffffu}) { Fixture f; f.function.parmsSize = size; rejected(f, Error::BadRegion); }
        }},
        {"size16 StructProperty cannot impersonate InterfaceProperty", [] { Fixture f; f.function.fields[0].type = {0x60000300, 1003, 0x40000}; rejected(f, Error::BadType); }},
        {"float type identity checked independently of size4", [] { Fixture f; f.function.fields[1].type = {0x60000400, 1004, 0x80000}; rejected(f, Error::BadType); }},
        {"wrong BlendableInterface class rejects", [] { Fixture f; f.function.fields[0].interfaceClass.name++; rejected(f, Error::BadInterface); }},
        {"wrong property owner rejects", [] { Fixture f; f.function.fields[0].ownerFunction += 8; rejected(f, Error::BadChain); }},
        {"property names identify semantics independently of list order", [] { Fixture f; f.function.fields[0].name = 999; rejected(f, Error::BadParameterName); }},
        {"out return reference and unexpected property flags reject", [] {
            for (auto flag : {outParmFlag, returnParmFlag, referenceParmFlag, std::uint64_t{0x20}}) {
                Fixture f; f.function.fields[0].flags |= flag; rejected(f, Error::BadFlags);
            }
            Fixture f; f.function.fields[1].flags = 0; rejected(f, Error::BadFlags);
        }},
        {"overlapping parameter regions reject", [] { Fixture f; f.function.fields[1].offset = 28; rejected(f, Error::BadRegion); }},
        {"negative-as-unsigned oversized offset cannot wrap the range guard", [] { Fixture f; f.function.fields[0].offset = 0xfffffff8; rejected(f, Error::BadRegion); }},
        {"array dimensions and interface alignment checked", [] {
            Fixture f; f.function.fields[0].arrayDim = 2; rejected(f, Error::BadRegion);
            Fixture g; g.function.fields[0].offset = 25; rejected(g, Error::BadInterface);
        }},
        {"cyclic missing duplicate and trailing property links reject", [] {
            Fixture a; a.function.fields[0].next = a.function.firstProperty; rejected(a, Error::BadChain);
            Fixture b; b.function.fields[1].next = 0x99999000; rejected(b, Error::BadChain);
            Fixture c; c.function.fields[1].address = c.function.fields[0].address; c.function.firstProperty = c.function.fields[0].address; rejected(c, Error::BadChain);
            Fixture d; d.function.fields[0].next = 0x99999000; rejected(d, Error::BadChain);
        }},
        {"missing provider wrong first word null or invalid interface word reject", [] {
            Fixture a; a.value.providerVerified = false; rejected(a, Error::MissingProvider);
            Fixture b; b.value.words[0] += 8; rejected(b, Error::MissingProvider);
            Fixture c; c.value.words[1] = 0; rejected(c, Error::MissingProvider);
            Fixture d; d.value.words[1] = 0x800000000000; rejected(d, Error::MissingProvider);
            Fixture e; e.value.object.serial++; rejected(e, Error::MissingProvider);
            Fixture g; g.value.interfaceClass.name++; rejected(g, Error::MissingProvider);
        }},
        {"nonfinite and out-of-range Add weights reject", [] {
            for (float weight : {std::numeric_limits<float>::quiet_NaN(), std::numeric_limits<float>::infinity(), -.01f, 1.01f}) {
                Fixture f; f.request.weight = weight; rejected(f, Error::BadWeight);
            }
        }},
        {"dynamic object serial zero and stale camera MID world identities reject", [] {
            Fixture zero; zero.current.mid.serial = 0; zero.lease.captured = zero.current; rejected(zero, Error::BadScope);
            for (unsigned which = 0; which < 3; ++which) {
                Fixture f;
                if (which == 0) f.current.camera.serial++;
                if (which == 1) f.current.mid.name++;
                if (which == 2) f.current.world.klass += 8;
                rejected(f, Error::BadScope);
            }
        }},
        {"owner world outer template and superclass-cycle scope proofs enforced", [] {
            Fixture a; a.current.cameraOwner += 8; rejected(a, Error::BadScope);
            Fixture b; b.current.cameraWorld += 8; rejected(b, Error::BadScope);
            Fixture c; c.current.materialOuter += 8; rejected(c, Error::BadScope);
            Fixture d; d.current.cameraTemplate = true; rejected(d, Error::BadScope);
            Fixture e; e.current.worldTearingDown = true; rejected(e, Error::BadScope);
            Fixture g; g.current.cameraClasses[1] = g.current.cameraClasses[0]; rejected(g, Error::BadScope);
        }},
        {"wrong thread absent EngineTick expired and changed epochs reject", [] {
            Fixture a; a.current.thread++; rejected(a, Error::BadScope);
            Fixture b; b.current.engineTick = false; rejected(b, Error::BadScope);
            Fixture c; c.current.now = c.lease.expiresAt; rejected(c, Error::BadScope);
            Fixture d; d.current.epoch++; rejected(d, Error::BadScope);
            Fixture e; e.current.generation++; rejected(e, Error::BadScope);
            Fixture g; g.current.leaseToken++; rejected(g, Error::BadScope);
        }},
        {"same-address class metadata recycling and changed superclass proof reject", [] {
            Fixture a; a.current.cameraClasses[0].serial++; rejected(a, Error::BadScope);
            Fixture b; b.current.cameraClasses[0].name++; rejected(b, Error::BadScope);
            Fixture c; c.current.classCount = 1; rejected(c, Error::BadScope);
        }},
        {"missing callback rejects before debt or dispatch", [] {
            Fixture f; REQUIRE(f.run(nullptr).error == Error::MissingProvider); REQUIRE(f.calls == 0 && !f.state.cleanupDebt);
            REQUIRE(f.run(&Fixture::dispatch, nullptr).error == Error::MissingProvider);
        }},
        {"callback exception retains uncertain cleanup debt without retry", [] {
            Fixture f; f.duringDispatch = [](Fixture&, const DispatchCall&) { throw std::runtime_error("write then throw"); };
            uncertain(f, Error::DispatchException); REQUIRE(f.postCalls == 0);
        }},
        {"postcheck exception cannot turn dispatch into rejection", [] {
            Fixture f; f.duringPostcheck = [](Fixture&) { throw std::runtime_error("post-read failure"); }; uncertain(f, Error::PostcheckException);
        }},
        {"postcall stale identity descriptor failure expiration and reversed clock retain debt", [] {
            Fixture a; a.after.scope.mid.serial++; uncertain(a, Error::PostcheckFailed);
            Fixture b; b.after.function.fields[0].offset += 8; uncertain(b, Error::PostcheckFailed);
            Fixture c; c.after.operationVerified = false; uncertain(c, Error::PostcheckFailed);
            Fixture d; d.after.scope.now = d.lease.expiresAt; uncertain(d, Error::PostcheckFailed);
            Fixture e; e.current.now = 120; e.after.scope.now = 119; uncertain(e, Error::PostcheckFailed);
            Fixture g; g.after.scope.classCount = 1; uncertain(g, Error::PostcheckFailed);
        }},
        {"parameter input logical padding and both canaries detect unexpected writes", [] {
            for (int offset : {24, 100, -1, 256}) {
                Fixture f; f.duringDispatch = [offset](Fixture&, const DispatchCall& c) { c.parameters[offset] ^= 1; };
                uncertain(f, Error::BufferChanged); REQUIRE(f.postCalls == 0);
            }
        }},
        {"reentrant mutation rejected while outer dispatch completes", [] {
            Fixture f; f.duringDispatch = [](Fixture& g, const DispatchCall&) {
                const auto r = g.run(); REQUIRE(r.outcome == Outcome::Rejected && r.error == Error::Reentry);
            };
            REQUIRE(f.run().outcome == Outcome::Verified && f.calls == 1);
        }},
        {"postcheck cannot mutate a retained parameter pointer or canary", [] {
            for (int offset : {24, -1, 256}) {
                Fixture f; f.duringPostcheck = [offset](Fixture& g) { g.dispatchedParameters[offset] ^= 1; };
                uncertain(f, Error::BufferChanged);
            }
        }},
        {"sealed request action cannot clear Add debt by alias mutation", [] {
            Fixture f; f.duringDispatch = [](Fixture& g, const DispatchCall&) { g.request.action = Action::Remove; };
            REQUIRE(f.run().outcome == Outcome::Verified); REQUIRE(f.state.cleanupDebt && !f.state.uncertain);
        }},
        {"sealed function and lease cannot be rewritten during callback to bless new identity", [] {
            Fixture f; f.duringDispatch = [](Fixture& g, const DispatchCall&) {
                g.function.fields[0].offset += 8; g.after.function = g.function;
                g.lease.captured.mid.serial++; g.current.mid.serial++; g.after.scope = g.current;
            };
            const auto r = f.run(); REQUIRE(r.outcome == Outcome::DispatchedUnverified && r.error == Error::PostcheckFailed);
            REQUIRE(f.state.cleanupDebt && f.state.uncertain && f.state.boundLease.captured.mid.serial == makeIdentity(2).serial);
        }},
        {"postcheck mutation of request does not clear Add debt", [] {
            Fixture f; f.duringPostcheck = [](Fixture& g) { g.request.action = Action::Remove; };
            REQUIRE(f.run().outcome == Outcome::Verified && f.state.cleanupDebt);
        }},
        {"foreign lease cannot clear another camera cleanup debt", [] {
            Fixture a; REQUIRE(a.run().outcome == Outcome::Verified);
            Fixture b; b.current.leaseToken++; b.lease.captured = b.current; b.after.scope = b.current;
            b.state = a.state; b.removeRequest();
            REQUIRE(b.run().error == Error::WrongLease && b.calls == 0 && b.state.cleanupDebt);
            REQUIRE(a.state.cleanupDebt);
        }},
        {"lease remains bound after verified cleanup", [] {
            Fixture f; REQUIRE(f.run().outcome == Outcome::Verified); f.removeRequest(); REQUIRE(f.run().outcome == Outcome::Verified);
            f.current.generation++; f.lease.captured = f.current; f.after.scope = f.current; f.request.sequence++;
            REQUIRE(f.run().error == Error::WrongLease && f.calls == 2 && !f.state.cleanupDebt);
        }},
        {"cleanup needs existing own debt and zero Quench weight", [] {
            Fixture a; a.removeRequest(); rejected(a, Error::NoCleanupDebt);
            Fixture b; b.request.action = Action::Quench; b.request.weight = 1; rejected(b, Error::BadContract);
        }},
        {"uncertain dispatch permits only two explicit cleanup attempts", [] {
            Fixture f; f.duringDispatch = [](Fixture&, const DispatchCall&) { throw std::runtime_error("uncertain"); };
            REQUIRE(f.run().outcome == Outcome::DispatchedUnverified && f.calls == 1);
            f.request = {Action::Quench, 2, 0}; REQUIRE(f.run().outcome == Outcome::DispatchedUnverified);
            f.removeRequest(); REQUIRE(f.run().outcome == Outcome::DispatchedUnverified);
            f.request.sequence++; REQUIRE(f.run().error == Error::CleanupLimit);
            REQUIRE(f.calls == 3 && f.state.cleanupAttempts == 2 && f.state.cleanupDebt);
        }},
        {"verified Quench retains row debt until verified Remove", [] {
            Fixture f; REQUIRE(f.run().outcome == Outcome::Verified);
            f.request = {Action::Quench, 2, 0}; REQUIRE(f.run().outcome == Outcome::Verified && f.state.cleanupDebt);
            f.removeRequest(); REQUIRE(f.run().outcome == Outcome::Verified && !f.state.cleanupDebt && f.calls == 3);
        }},
        {"sequence replay rejects before any repeated mutation", [] {
            Fixture f; REQUIRE(f.run().outcome == Outcome::Verified); REQUIRE(f.run().error == Error::Replay && f.calls == 1);
        }},
        {"abandon before dispatch invokes no provider", [] {
            Fixture f; abandon(f.state); rejected(f, Error::Abandoned);
        }},
        {"abandon inside dispatch skips all postcheck and later native callbacks", [] {
            Fixture f; f.duringDispatch = [](Fixture& g, const DispatchCall&) { abandon(g.state); };
            const auto r = f.run(); REQUIRE(r.outcome == Outcome::DispatchedUnverified && r.error == Error::Abandoned);
            REQUIRE(f.postCalls == 0 && f.state.cleanupDebt); f.request.sequence++;
            REQUIRE(f.run().error == Error::Abandoned && f.calls == 1 && f.postCalls == 0);
        }}
    };
    unsigned passed = 0;
    for (const auto& test : tests) {
        try { test.second(); ++passed; std::cout << "PASS " << test.first << '\n'; }
        catch (const std::exception& e) { std::cerr << "FAIL " << test.first << ": " << e.what() << '\n'; return 1; }
    }
    std::cout << "PASS " << passed << " tools-only camera descriptor/packing/outcome contracts; 420 legal layouts. "
        "Supplied snapshots and opaque interface fixtures only; no live UE ABI, GC, camera, shader or timing verification.\n";
    return 0;
}
