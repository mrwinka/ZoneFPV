#pragma once
// TOOLS ONLY. No target/module reference survives a synchronous operation.
// Outer file-protocol sessions are correlation/budgets, NEVER camera authority.
#include "native_camera_diagnostic_windows.h"
#include <array>
#include <atomic>
#include <charconv>
#include <memory>
#include <sstream>
#include <string>
#include <string_view>

namespace zonefpv::camera_diagnostic::glue {
enum class Operation { Open, Query, Close };
inline const char* operationName(Operation op) {
    return op == Operation::Open ? "OPEN" : op == Operation::Query ? "QUERY" : "CLOSE";
}
struct Command { Operation operation = Operation::Open; std::uint64_t token = 0; Request query{}; };
inline bool parse(std::string_view text, Operation expected, Command& out) {
    out = {};
    if (text.empty() || text.size() > 384 || text.find('\0') != text.npos) return false;
    if (text.back() == '\n') text.remove_suffix(1);
    constexpr std::string_view prefix = "ZFPVCG1 ";
    if (text.substr(0, prefix.size()) != prefix) return false;
    text.remove_prefix(prefix.size());
    const auto separator = text.find(' ');
    if (separator == text.npos || text.substr(0, separator) != operationName(expected)) return false;
    text.remove_prefix(separator + 1);
    const std::size_t count = expected == Operation::Open ? 1 : expected == Operation::Close ? 3 : 7;
    std::array<std::uint64_t, 7> values{};
    for (std::size_t i = 0; i < count; ++i) {
        const auto space = text.find(' '); const auto part = text.substr(0, space);
        if (part.empty() || part.front() == '+' || part.front() == '-') return false;
        const auto converted = std::from_chars(part.data(), part.data() + part.size(), values[i], i == 0 || i == 3 ? 10 : 16);
        if (converted.ec != std::errc{} || converted.ptr != part.data() + part.size()) return false;
        if (i + 1 < count) { if (space == text.npos) return false; text.remove_prefix(space + 1); }
        else if (space != text.npos) return false;
    }
    if (!values[0] || values[0] > 9007199254740991ull) return false;
    Command result; result.operation = expected; result.token = values[0];
    if (expected != Operation::Open) {
        result.query.session = {values[1], values[2]};
        if (!sessionValid(result.query.session)) return false;
    }
    if (expected == Operation::Query) {
        result.query.sequence = values[3]; result.query.camera = values[4];
        result.query.cameraActor = values[5]; result.query.world = values[6];
        if (!values[3] || !cp::pointer(values[4]) || !cp::pointer(values[5]) || !cp::pointer(values[6])) return false;
    }
    out = result; return true;
}
class Host {
public:
    virtual ~Host() = default;
    virtual Session session() const = 0;
    virtual Report inspect(Request) = 0;
    virtual void close() noexcept = 0;
};
struct Opened { std::unique_ptr<Host> host{}; const char* status = "host_unavailable"; unsigned bindingStatus = 0; };
class Factory { public: virtual ~Factory() = default; virtual Opened open() = 0; };
class Files {
public:
    virtual ~Files() = default;
    virtual bool clearStatus() = 0;
    virtual bool consume(std::string& text) = 0; // bounded, one-shot request
    virtual bool publish(std::string_view text) = 0; // checked atomic replace
};
struct Envelope {
    Operation operation = Operation::Open; std::uint64_t token = 0;
    const char* status = "invalid_request"; Session outer{};
    std::uint64_t sequence = 0, next = 1; bool active = false;
    unsigned bindingStatus = 0; std::string report = "null";
};
inline std::string encode(const Envelope& value) {
    std::ostringstream out; out.imbue(std::locale::classic());
    out << "{\"schema\":\"ZFPVCG1\",\"operation\":\"" << operationName(value.operation)
        << "\",\"request_id\":" << value.token << ",\"status\":\"" << value.status
        << "\",\"outer_session_hi\":\"" << std::hex << value.outer.high << "\",\"outer_session_lo\":\"" << value.outer.low
        << "\",\"outer_sequence\":" << std::dec << value.sequence << ",\"next_sequence\":" << value.next
        << ",\"outer_active\":" << (value.active ? "true" : "false")
        << ",\"current_camera_authority\":\"unavailable\",\"engine_tick_attestation\":\"unavailable_calling_thread_only\""
        << ",\"mutation_allowed\":false,\"target_references_survive_call\":false,\"host_lifecycle\":\"fresh_host_per_export\""
        << ",\"binding_status\":" << value.bindingStatus << ",\"report\":" << value.report << "}\n";
    return out.str();
}
// Only trivial outer state persists. In particular no unique_ptr, callback,
// target address, metadata snapshot or retained module handle is cached here.
class Server {
public:
    static constexpr std::size_t maximumStatusBytes = 65536;
    bool invoke(Operation operation, Files& files, Factory& factory, std::uint64_t now, std::uint64_t thread) noexcept {
        try { return execute(operation, files, factory, now, thread); }
        catch (...) { return false; } // includes response/string construction
    }
private:
    bool execute(Operation operation, Files& files, Factory& factory, std::uint64_t now, std::uint64_t thread) {
        if (busy_.test_and_set(std::memory_order_acquire)) return false;
        struct Unlock { std::atomic_flag& flag; ~Unlock() { flag.clear(std::memory_order_release); } } unlock{busy_};
        Envelope response; response.operation = operation;
        try {
            // A failed reset cannot execute native factory/getters or publish
            // a request-correlated success using an old status file.
            if (!files.clearStatus()) return false;
            std::string text; Command command;
            if (!files.consume(text) || !parse(text, operation, command)) return publish(files, response);
            response.token = command.token; response.sequence = command.query.sequence;
            if (active_ && (now < started_ || now - started_ >= CandidateHost::lifetimeMilliseconds)) active_ = false;
            if (operation == Operation::Open) {
                if (active_) { response.status = "already_open"; return finish(files, response); }
                Opened opened = factory.open(); response.bindingStatus = opened.bindingStatus;
                if (!opened.host) { response.status = opened.status; return finish(files, response); }
                HostScope host{std::move(opened.host)};
                const auto nonce = host.value->session();
                if (!sessionValid(nonce) || !thread || now > std::numeric_limits<std::uint64_t>::max() - CandidateHost::lifetimeMilliseconds) {
                    host.reset(); response.status = "host_unavailable"; return finish(files, response);
                }
                outer_ = nonce; started_ = now; thread_ = thread; sequence_ = 0; active_ = true;
                response.status = "opened";
                host.reset(); // release ALL target references before publication
                const bool result = finish(files, response);
                if (!result) active_ = false;
                return result;
            }
            response.outer = command.query.session;
            if (command.query.session != outer_) { response.status = "wrong_session"; return finish(files, response, false); }
            if (!thread || thread != thread_) { response.status = "wrong_thread"; return finish(files, response); }
            if (operation == Operation::Close) {
                active_ = false; response.status = "closed"; return finish(files, response);
            }
            if (!active_) { response.status = sequence_ >= CandidateHost::maximumQueries ? "query_limit" : "expired_or_closed"; return finish(files, response); }
            if (sequence_ >= CandidateHost::maximumQueries) { active_ = false; response.status = "query_limit"; return finish(files, response); }
            if (command.query.sequence != sequence_ + 1) { response.status = "wrong_sequence"; return finish(files, response); }
            // Consume accepted outer attempts BEFORE factory/inspect, including
            // errors. The frozen inner host is fresh and receives sequence 1.
            ++sequence_; if (sequence_ == CandidateHost::maximumQueries) active_ = false;
            Opened opened = factory.open(); response.bindingStatus = opened.bindingStatus;
            if (!opened.host) { response.status = opened.status; return finish(files, response); }
            HostScope host{std::move(opened.host)};
            Request inner = command.query; inner.session = host.value->session(); inner.sequence = 1;
            if (!sessionValid(inner.session)) { host.reset(); response.status = "host_unavailable"; return finish(files, response); }
            const auto report = host.value->inspect(inner);
            host.reset(); // encoding/file errors cannot keep target refs alive
            if (report.session != inner.session || report.sequence != 1) { response.status = "host_reply_mismatch"; return finish(files, response); }
            response.report = encodeReport(report); response.status = "query_complete";
            return finish(files, response);
        } catch (...) {
            // Accepted sequence is not rolled back. No host survives unwind.
            if (operation == Operation::Open) active_ = false;
            response.status = "operation_exception"; response.report = "null";
            try { return finish(files, response); } catch (...) { return false; }
        }
    }
    struct HostScope {
        std::unique_ptr<Host> value;
        ~HostScope() { reset(); }
        void reset() noexcept { if (value) { value->close(); value.reset(); } }
    };
    std::atomic_flag busy_ = ATOMIC_FLAG_INIT;
    Session outer_{}; std::uint64_t started_ = 0, thread_ = 0, sequence_ = 0; bool active_ = false;
    static bool publish(Files& files, const Envelope& response) {
        const auto text = encode(response);
        return text.size() <= maximumStatusBytes && files.publish(text);
    }
    bool finish(Files& files, Envelope& response, bool exposeSession = true) {
        if (exposeSession) response.outer = outer_;
        response.active = active_; response.next = sequence_ + 1;
        return publish(files, response);
    }
};
} // namespace zonefpv::camera_diagnostic::glue
